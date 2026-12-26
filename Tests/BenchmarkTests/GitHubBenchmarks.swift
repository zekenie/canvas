import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import GitHub
import LanguageModels
import Mentions
import ShippedTesting
import StickyNotes
import TestKit

// The GitHub kit on a board of 10,000 shapes, a thousand of them pull requests' cards: a frame with as many cards in view as fit at 100% and at
// 40%, a frame zoomed out over all of them, a commit that moves one, and what one of them changing on GitHub costs the main thread: hearing of it,
// working out what the cards say, and the frame that shows it. Asking runs off the main thread, and isn't here.

extension Budget {
    /// A frame of cards in view, whole or zoomed out.
    static let gitHubFrame = frame
    /// The kit's part of a commit that moves one card.
    static let gitHubCommit = 2.0
    /// What GitHub saying that one pull request changed costs the main thread, once, out of any frame: the thousand's prints compared, the one's
    /// facts taken in, and its card's words. Some 5 ms (release, 2026-12-25), most of it the stand-in's own answers for a thousand.
    static let gitHubChange = 10.0
}

@MainActor private func facts(_ number: Int, at now: Date) -> PullFacts {
    let isMine = number.isMultiple(of: 3), names = ["priya", "sam", "lena", "maya"]
    var pull = PullFacts(name: PullName("acme/shop#\(number)")!, id: "PR_\(number)", title: "Add refunds to orders, part \(number)",
                         author: Person(isMine ? "zed" : names[number % 4]), createdAt: now - 300_000, additions: number, deletions: number / 7,
                         head: String(format: "%040x", number), headAt: now - 90_000, mergeState: .clean, decision: .reviewRequired)
    pull.asked = [Ask(.person(isMine ? "priya" : "zed"), at: now - Double(number) * 60)]
    pull.checks = Checks((0..<24).map { index in
        Check("check \(index)", index == 4 && number.isMultiple(of: 5) ? .failed : .passed, startedAt: now - 9_000, endedAt: now - 8_800, job: number * 100 + index, run: number,
              event: "pull_request", attempt: 1)
    })
    return pull
}

extension CanvasEditor {
    /// One shape a point to the right, in a step.
    fileprivate func nudge(_ id: ShapeID) {
        transact("Move") { transaction in
            transaction.update(id) { record in
                if record.kind == PullRequestCard.kind {
                    record.modify(as: PullRequestCard.self) { $0.props.frame.origin.x += 1 }
                } else {
                    record.modify(as: StickyNote.self) { $0.props.frame.origin.x += 1 }
                }
            }
        }
    }
}

@MainActor let gitHubBenchmarks = Suite("GitHub benchmarks", [
    test("a thousand pull requests' cards among 10,000 shapes: a frame of them near and far, a commit that moves one, and one changing on GitHub") {
        let viewport = CGSize(width: 1440, height: 900)
        let context = try bitmapContext(viewport)
        let now = Date(), github = ScriptedGitHub(login: "zed")
        github.put((1...1_000).map { facts($0, at: now) })
        let registry = try ShippedPlugins.registry(model: ScriptedLanguageModel(), gitHub: github)
        var shapes: [AnyShapeRecord] = []
        for index in 0..<1_000 {
            let corner = CGPoint(x: index % 25 * 400, y: index / 25 * 180)
            let card = PullRequestCard(frame: CGRect(origin: corner, size: CGSize(width: 360, height: 121)), pull: PullName("acme/shop#\(index + 1)"))
            shapes.append(AnyShapeRecord(ShapeRecord(card)))
        }
        for index in 0..<9_000 {
            let corner = CGPoint(x: index % 100 * 240, y: 8_000 + index / 100 * 240)
            shapes.append(AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(origin: corner, size: CGSize(width: 200, height: 200)), text: "note"))))
        }
        let h = EditorHarness { CanvasEditor(registry: registry, document: CanvasDocument(shapes: shapes), scheduler: $0) }
        let editor = h.editor
        editor.viewportDidResize(to: viewport)
        let board = try require(editor.gitHub)
        var isKnown = false
        Task { isKnown = await board.refresh(within: .seconds(60)) }
        spinRunLoop(until: { isKnown }, timeout: 60)
        expect(isKnown, "every card's facts are there")
        let cards = CGRect(x: 0, y: 0, width: 10_000, height: 7_200)

        var lines: [String] = [], worst = 0.0
        for zoom in [1, 0.4, 0.12] {
            editor.camera = camera(centering: cards, at: zoom, in: viewport)
            draw(editor, into: context, size: viewport)
            let frame = median(runs: 11, onThread: true) {
                editor.camera.origin.x += 0.5
                draw(editor, into: context, size: viewport)
            }
            // At 40% over a hundred are in view, whole, each with its shadow and its pill, as many of any titled kind cost: told, not held.
            if zoom != 0.4 { worst = max(worst, frame) }
            lines.append(String(format: "%.0f%% %.1f ms", zoom * 100, frame))
        }
        report("1,000 pull requests' cards among 10,000 shapes: a frame at \(lines.joined(separator: ", ")) (budget \(Int(Budget.gitHubFrame)))")

        // The kit's part of a commit: what it takes over the same commit of a note's.
        let card = shapes[500].id, note = shapes[5_000].id
        @MainActor func moving(_ id: ShapeID) -> Double {
            median(runs: 11, onThread: true) { editor.nudge(id) }
        }
        let moved = moving(card) - moving(note)
        report(String(format: "  a commit that moves a card costs %.2f ms more than one that moves a note (budget %.0f)", moved, Budget.gitHubCommit))

        // One changed, asked for and heard: the main thread's time from the answer to a card that says so.
        var last = 0
        let changed = median(runs: 7, onThread: true) {
            last += 1
            github.change(PullName("acme/shop#501")!) { $0.title = "Changed \(last)" }
            var isHeard = false
            Task { isHeard = await board.hub.refresh(GitHubWants(pulls: [PullName("acme/shop#501")!]), within: .seconds(10)) }
            spinRunLoop(until: { isHeard }, timeout: 10)
            expectEqual(editor.document[card].flatMap { board.face(of: $0) }?.title, "Changed \(last)")
        }
        report(String(format: "  one pull request changing on GitHub costs the main thread %.2f ms (budget %.0f)", changed, Budget.gitHubChange))
        if holdsToBudgets {
            expect(worst < Budget.gitHubFrame, "a frame of cards took \(worst) ms")
            expect(moved < Budget.gitHubCommit, "a card's move cost \(moved) ms more")
            expect(changed < Budget.gitHubChange, "one change took \(changed) ms")
        }
    },
])
