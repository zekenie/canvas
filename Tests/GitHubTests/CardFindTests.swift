@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Find
import GitHub
import Mentions
import TestKit

/// A board with the kit and Find, its cards saying what `desk` says by hand.
@MainActor private func finding(_ desk: CardDesk) throws -> EditorHarness {
    let faces = CardFaces { [weak desk] record, _ in
        record.typed(as: PullRequestCard.self)?.props.pull.flatMap { desk?.faces[$0] }
            ?? record.typed(as: StackCard.self)?.props.of.flatMap { desk?.stacks[$0.pull] }
    }
    let h = try EditorHarness(plugins: desk.plugins() + [FindPlugin(), GitHubFindPlugin(faces: faces)], file: CanvasFile())
    h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
    h.editor.turn(GitHubKit.self, on: true)
    h.editor.undoHistory.seal()
    return h
}

@MainActor let cardFindTests = Suite("Words on the cards", [
    test("@ finds a pull request by its title as well as its name, and lists the title beside it") {
        let desk = CardDesk(), h = try desk.harness()
        let card = h.add(PullRequestCard(frame: CGRect(x: 100, y: 100, width: 360, height: 121), pull: PullName("acme/shop#431"),
                                         headline: "Keep the zoom when a board reopens"))
        let mentions = try require(h.editor.mentions)
        for query in ["the zoom", "acme/shop#431"] {
            let found = mentions.candidates(matching: query, in: AnyMentionable.self, for: []).matches
            expectEqual(found.map(\.id), [card], query)
            expectEqual(found.first?.appearance.label, "acme/shop#431")
            expectEqual(found.first?.appearance.detail, "Keep the zoom when a board reopens")
        }
        expectEqual(mentions.candidates(matching: "zmkp", in: AnyMentionable.self, for: []).matches.map(\.id), [], "loose letters of a title find nothing")
    },
    test("a pull request's title, its lines and who and which are found and placed on their rows") {
        let desk = CardDesk(), h = try finding(desk)
        desk.faces[name("acme/shop#431")] = HandFaces.pushed
        let id = h.card("acme/shop#431")
        @MainActor func rect(_ words: String) throws -> CGRect {
            let found = try require(h.editor.findWords(words, on: id), "\(words)")
            let rects = h.editor.rects(of: found)
            expectEqual(rects.count, 1, "\(words)")
            return try require(rects.first)
        }
        // The card is at (100, 100): its title's row is 108 to 130, its lines 24 apart from 139.
        let title = try rect("refunds to orders")
        expect(title.minX > 130 && title.maxX < 420 && title.midY > 108 && title.midY < 132, "\(title)")
        let pushed = try rect("pushed since")
        expect(pushed.minX > 130 && pushed.midY > 139 && pushed.midY < 163, "\(pushed)")
        let checks = try rect("checks passed")
        expect(checks.midY > 163 && checks.midY < 187, "\(checks)")
        // Who and which are set apart, so words that run over both have a rect for each.
        let both = h.editor.rects(of: try require(h.editor.findWords("priya #431", on: id)))
        expectEqual(both.count, 2)
        if let who = both.first, let which = both.last { expect(who.midY > 187 && which.midY == who.midY && which.minX > who.maxX, "\(both)") }
    },
    test("an agent's line is found on its band, and the line it takes the place of isn't") {
        let desk = CardDesk(), h = try finding(desk)
        desk.faces[name("acme/shop#431")] = HandFaces.said
        let id = h.card("acme/shop#431")
        let found = try require(h.editor.findWords("already used", on: id))
        expect(try require(h.editor.rects(of: found).first).midY > 187)
        expectEqual(h.editor.findWords("+310", on: id), nil)
        expectEqual(h.editor.findWords("you", on: id), nil)
    },
    test("what's cut off a long title has no place, and what shows does") {
        let desk = CardDesk(), h = try finding(desk)
        desk.faces[name("acme/shop#431")] = CardFace(title: "Move every account over to the new way of signing in before the old sessions expire")
        let id = h.card("acme/shop#431")
        let shown = try require(h.editor.findWords("every account", on: id)), cut = try require(h.editor.findWords("sessions expire", on: id))
        expect(!h.editor.rects(of: shown).isEmpty)
        expectEqual(h.editor.rects(of: cut), [])
    },
    test("a stack's rows are found where they are drawn, its name in the pill over it") {
        let desk = CardDesk(), h = try finding(desk)
        desk.stacks[name("acme/shop#451")] = HandFaces.stack
        let id = h.stack("acme/shop#451")
        let first = try require(h.editor.findWords("sessions table", on: id)), second = try require(h.editor.findWords("to the new login", on: id))
        let top = try require(h.editor.rects(of: first).first), next = try require(h.editor.rects(of: second).first)
        expect(next.midY > top.midY + 30, "\(top) \(next)")
        expect(h.editor.findWords("Merged Sunday", on: id).map { !h.editor.rects(of: $0).isEmpty } == true)
    },
    test("what GitHub newly says is searched without a commit") {
        let desk = CardDesk()
        desk.github.put(pull("acme/shop#431", "Add refunds to orders"))
        let h = try EditorHarness(plugins: desk.plugins() + [FindPlugin(), GitHubFindPlugin()], file: CanvasFile())
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(GitHubKit.self, on: true)
        let id = h.card("acme/shop#431")
        expectEqual(h.editor.findWords("refunds to orders", on: id), nil)
        desk.settle(h)
        expect(h.editor.findWords("refunds to orders", on: id) != nil)
    },
])
