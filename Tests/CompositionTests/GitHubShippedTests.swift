import AppKit
import Arrows
import Boards
@_spi(Host) import Canvas
import CanvasTesting
import Drawings
import Engineering
import Foundation
import GitHub
import LanguageModels
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles

// The GitHub kit as shipped: a card drawn by an agent says what GitHub does once it has answered, on the whole product's registry; drawn in as
// canvas-pr draws, it opens there; and off, the kit takes its ways in away and leaves its cards working. GitHub is a scripted one.

@MainActor private func shop() -> ScriptedGitHub {
    let github = ScriptedGitHub(login: "zed")
    let day: TimeInterval = 86_400, now = Date()
    github.put(PullFacts(name: PullName("acme/shop#431")!, id: "PR_431", title: "Add refunds to orders",
                         author: Person("priya"), createdAt: now - 3 * day, head: String(repeating: "9c1d2ef0", count: 5), headAt: now - 2 * day,
                         mergeState: .clean, asked: [Ask(.person("zed"), by: "priya", at: now - day)],
                         checks: Checks([Check("unit", .passed), Check("e2e", .passed)])))
    return github
}

/// The search whose card has more than it shows (`everyFaceOfGitHub`).
let everySearch = SearchText("is:open label:incident")!

/// A GitHub with something for every face of the kit's: #431 and #428 asked of zed, a stack of six of zed's, acme/shop itself and a search.
@MainActor func everyFaceOfGitHub() -> ScriptedGitHub {
    let github = shop(), now = Date()
    var other = github.pulls[PullName("acme/shop#431")!]!
    other.name = PullName("acme/web#428")!
    other.id = "PR_428"
    let rows = (447...452).map { number in
        StackFacts.Row(name: PullName("acme/shop#\(number)")!, id: "PR_\(number)", state: .open)
    }
    github.put([other] + rows.map { row in
        PullFacts(name: row.name, id: row.id, title: "Part \(row.name.number)", author: Person("zed"), createdAt: now - 90_000,
                  head: String(repeating: "9c1d2ef0", count: 5), headAt: now - 80_000, mergeState: .clean, checks: Checks([Check("unit", .passed)]),
                  stack: StackFacts(number: 7, id: "S_7", rows: rows))
    })
    github.put(RepoFacts(name: RepoName("acme/shop")!, id: "R_shop", main: BranchFacts(head: String(repeating: "6b0a3f10", count: 5), headAt: now - 7_000), open: 8))
    github.items[ItemName("acme/shop#460")!] = ItemFacts(title: "Checkout hangs on Safari", by: "lena", at: now - 9_000, state: .open)
    github.plate = Plate(mine: [], asked: ["acme/shop#431", "acme/web#428"].map { text in
        let pull = github.pulls[PullName(text)!]!
        return Plate.Entry(name: pull.name, id: pull.id, title: pull.title, updatedAt: now)
    }, team: [], reviewed: [])
    github.searches[everySearch] = SearchFacts(count: 20, found: (0..<8).map { index in
        SearchFacts.Found(name: FoundName(repo: RepoName("acme/shop")!, number: 460 + index, isIssue: index % 2 == 0), title: "Part \(index)", state: .open, updatedAt: now)
    })
    return github
}

@MainActor private func desk(_ github: ScriptedGitHub) -> EditorHarness {
    let h = EditorHarness { ShippedPlugins.makeEditorOnGitHub(github, scheduler: $0) }
    h.editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
    return h
}

extension ShippedPlugins {
    @MainActor fileprivate static func makeEditorOnGitHub(_ github: ScriptedGitHub, scheduler: any Scheduler) -> CanvasEditor {
        makeEditor(document: CanvasDocument(), scheduler: scheduler, model: ScriptedLanguageModel(), gitHub: github)
    }
}

/// Lets the hub ask and be answered: the editors' timers a second on, and the main queue run.
@MainActor private func settle(_ h: EditorHarness, until done: () -> Bool) {
    for _ in 0..<50 where !done() {
        h.scheduler.advance(by: .seconds(1))
        settleRunLoop()
    }
}

@MainActor private func card(_ h: EditorHarness) throws -> AnyShapeRecord {
    try require(h.editor.document.shapes.first { $0.kind == PullRequestCard.kind })
}

@MainActor let gitHubShippedTests = Suite("GitHub, as shipped", [
    test("a card an agent drew says whose turn it is once GitHub has answered; drawn again it's the same card, and nothing GitHub says is in the file") {
        let github = shop(), h = desk(github)
        _ = try drawnInProcess(#"pull-request "acme/shop#431""#, on: h.editor)
        let made = try card(h)
        expectEqual(h.editor.registry.title(of: made), "acme/shop#431")
        settle(h) { h.editor.gitHub?.face(of: made)?.lines.isEmpty == false }
        let face = try require(h.editor.gitHub?.face(of: try card(h)))
        expectEqual(face.title, "Add refunds to orders")
        expectEqual(face.lines.first?.words, "Waiting on you")
        expectEqual(face.tone, .bright)
        let kept = try card(h)
        _ = try drawnInProcess(#"pull-request "ACME/shop#431""#, on: h.editor)
        expectEqual(h.editor.document.shapes.filter { $0.kind == PullRequestCard.kind }.map(\.id), [kept.id])
        let text = String(decoding: try BoardCodec(registry: h.editor.registry).encode(h.editor.file), as: UTF8.self)
        expect(text.contains("acme/shop#431"))
        for fact in ["Waiting", "PR_431", "9c1d2ef0", "e2e"] { expect(!text.contains(fact), "\(fact) in the file") }
    },
    test("what canvas-pr draws inside a card is what opening it shows, and with nothing inside there's no board to go into") {
        let github = shop(), h = desk(github)
        _ = try drawnInProcess(#"pull-request "acme/shop#431""#, on: h.editor)
        let id = try card(h).id
        expect(h.editor.file.children[id]?.shapes.isEmpty != false)
        _ = try drawnInProcess(#"sticky-note "refunds" in "acme/shop#431""#, on: h.editor)
        expectEqual(h.editor.file.children[id]?.shapes.map(\.kind), [StickyNote.kind])
    },
    test("an arrow with only one end on a finished card keeps it, from it or to it") {
        let github = shop(), merged = Date() - 3 * 86_400
        var done = try require(github.pulls[PullName("acme/shop#431")!])
        (done.state, done.mergedAt, done.closedAt) = (.merged, merged, merged)
        github.put(done)
        let h = desk(github)
        _ = try drawnInProcess(#"pull-request "acme/shop#431""#, on: h.editor)
        let id = try card(h).id, groups = try require(h.editor.gitHubGroups)
        settle(h) { groups.clearing(of: id) == .ready }
        expectEqual(groups.clearing(of: id), .ready)
        let loose = ArrowTerminal.free(CGPoint(x: 1100, y: 700))
        let held = ArrowTerminal.bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))
        for ends in [(held, loose), (loose, held)] {
            let arrow = ShapeRecord(Arrow(start: ends.0, end: ends.1))
            h.editor.transact("Arrow") { $0.insert(arrow) }
            expectEqual(groups.clearing(of: id), .kept("an arrow points to it", arrow.id))
            expectEqual(groups.clear(), [])
            expect(h.editor.document[id] != nil && h.editor.document[arrow.id] != nil)
            h.editor.undo()
            expectEqual(groups.clearing(of: id), .ready)
        }
    },
    test("GitHub is off in a new file: no tool, no command; a card there stays drawn and still asks") {
        let github = shop(), h = desk(github)
        let registry = h.editor.registry
        let tools = registry.tools.filter { registry.kit(ofTool: $0.id) == GitHubKit.id }.map(\.id)
        expect(!tools.isEmpty && tools.allSatisfy { !h.editor.isToolEnabled($0) })
        _ = try drawnInProcess(#"pull-request "acme/shop#431""#, on: h.editor)
        let made = try card(h)
        settle(h) { h.editor.gitHub?.face(of: made)?.lines.isEmpty == false }
        expect(!h.editor.canPerform(.openOnGitHub), "nothing selected")
        h.editor.selectedShapeIDs = [made.id]
        expect(h.editor.canPerform(.openOnGitHub), "its page, with the kit off")
        h.editor.turn(GitHubKit.self, on: true)
        expect(tools.allSatisfy { h.editor.isToolEnabled($0) })
    },
])
