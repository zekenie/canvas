import Boards
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import DecisionModels
import Foundation
import GitHub
import LanguageModels
import Queries
import ShippedTesting
import TestKit

// What GitHub says of its cards, asked of the whole product as an agent and a person ask it: queries over the three kinds at once, groups and
// sums, formulas on a frame and on a note, which follow what GitHub says next with no commit, and a group's question as it's drawn.

@MainActor private final class Shop {
    let github = everyFaceOfGitHub()
    let h: EditorHarness

    init() throws {
        let github = github, decisions = ScriptedDecisionModel()
        decisions.fallback = { _ in .success(DecisionAnswers(model: "scripted", yes: ["q": 0.5])) }
        h = EditorHarness {
            ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, model: ScriptedLanguageModel(), decisionModel: decisions, gitHub: github)
        }
        h.editor.viewportDidResize(to: CGSize(width: 1600, height: 1000))
        _ = try drawnInProcess("""
        frame "Mine" size: 900x900 asks: "mine for zed"
        pull-request "acme/shop#431" in "Mine"
        pull-request "acme/web#428" in "Mine" below "acme/shop#431"
        stack "acme/shop#447 stack" right of "Mine"
        repository "acme/shop" below "acme/shop#447 stack"
        """, on: h.editor)
        until { try self.count("[state], repository[branch]") == 4 }
    }

    /// Time passes till `done`, or fifty seconds have.
    func until(_ done: () throws -> Bool, file: StaticString = #fileID, line: UInt = #line) {
        for _ in 0..<50 {
            if (try? done()) == true { return }
            h.scheduler.advance(by: .seconds(1))
            settleRunLoop()
        }
        expect(false, "it never came", file: file, line: line)
    }

    func run(_ command: String, _ params: JSONObject) throws -> JSON {
        let editor = h.editor
        return try awaitResult { try await editor.registry.hostCommands.run(command, .object(params), editor) }
    }

    func count(_ query: String) throws -> Double? { try run("query", ["query": .string(query), "count": true])["count"]?.numberValue }

    /// What a formula of `title`'s comes to, as a query's row says it.
    func computed(_ title: String, _ field: String) throws -> JSON? {
        try run("query", ["query": .string("[title=\"\(title)\"]"), "fields": ["computed"]])["rows"]?.arrayValue?.first?["computed"]?[field]
    }
}

@MainActor let gitHubQueriesShippedTests = Suite("GitHub's values, as shipped", [
    test("one query reads the three kinds, and groups and adds up what they say") {
        let shop = try Shop()
        expectEqual(try shop.count("[turn=yours]"), 3, "two asked of zed, and zed's own stack")
        expectEqual(try shop.count("pull-request[author=priya][checks=passed]"), 2)
        expectEqual(try shop.count("frame pull-request[state=open]"), 2)
        expectEqual(try shop.count("stack[pulls.author=zed]"), 1)
        let byRepository = try shop.run("query", ["query": "pull-request", "by": ["repository"], "sum": ["passed"]])
        expectEqual(byRepository["grouped"], [["repository": "acme/shop", "count": 1, "sum(passed)": 2], ["repository": "acme/web", "count": 1, "sum(passed)": 2]])
        expectEqual(byRepository["sum(passed)"], 4)
        let kinds = try shop.run("query", ["query": "[turn]", "by": ["kind", "turn"]])["grouped"]?.arrayValue ?? []
        expectEqual(kinds.first?["kind"], "pull-request")
        expectEqual(kinds.first?["count"], 2)
    },
    test("a formula on a frame counts what's the person's, one on a note how much of a plan has merged; both follow GitHub with nothing committed") {
        let shop = try Shop()
        _ = try drawnInProcess("""
        frame "Mine" formulas: {"yours": "count(inside[turn = 'yours'])"}
        sticky-note "Refunds plan" left of "Mine" formulas: {"done": "count(outgoing[state = 'merged']) / count(outgoing)"}
        edge "Refunds plan" -> "acme/shop#431"
        edge "Refunds plan" -> "acme/web#428"
        """, on: shop.h.editor)
        shop.until { try shop.computed("Mine", "yours") == 2 && shop.computed("Refunds plan", "done") == 0 }
        let revision = shop.h.editor.revision
        shop.github.change(PullName("acme/shop#431")!) { ($0.state, $0.mergedAt, $0.closedAt) = (.merged, Date(), Date()) }
        shop.h.editor.gitHub?.hub.refreshNow()
        shop.until { try shop.computed("Mine", "yours") == 1 && shop.computed("Refunds plan", "done") == 0.5 }
        expectEqual(shop.h.editor.revision, revision)
        let text = String(decoding: try BoardCodec(registry: shop.h.editor.registry).encode(shop.h.editor.file), as: UTF8.self)
        for fact in ["priya", "9c1d2ef0"] { expect(!text.contains(fact), "\(fact) in the file") }
    },
    test("a search on the board is read as the cards are, by a query and by a formula that follows it") {
        let shop = try Shop()
        shop.github.searches[SearchText("label:incident")!] = SearchFacts(count: 3)
        _ = try drawnInProcess(#"""
        github-search "label:incident" below "acme/shop"
        sticky-note "Incidents" left of "Mine" formulas: {"open": "sum(outgoing.count)"}
        edge "Incidents" -> "label:incident"
        """#, on: shop.h.editor)
        shop.until { try shop.count("github-search[count=3]") == 1 && shop.computed("Incidents", "open") == 3 }
        shop.github.searches[SearchText("label:incident")!] = SearchFacts(count: 5)
        shop.h.editor.gitHub?.hub.refreshNow()
        shop.until { try shop.computed("Incidents", "open") == 5 }
    },
    test("what's worked out for what a query finds, and what's decided of it, say which cards nobody has said") {
        let shop = try Shop()
        _ = try drawnInProcess(#"pull-request "acme/shop#999" below "acme/shop""#, on: shop.h.editor)
        let answer = try shop.run("calculate", ["query": "pull-request[state=open]", "formula": "additions"])
        expectEqual(answer["count"], 2)
        expectEqual(answer["warnings"]?.arrayValue?.map { $0["reason"] }, ["unanswered"])
        expectEqual(try shop.run("calculate", ["query": "pull-request[number=431]", "formula": "additions"])["warnings"], nil)
        let decided = try shop.run("decide", ["query": "pull-request[state=open]", "question": "Is it risky?"])
        expectEqual(decided["warnings"]?.arrayValue?.map { $0["reason"] }, ["unanswered"])
    },
    test("a group's question may be a query, refused as it's drawn where it can't be asked, and its chip says what's missing") {
        let shop = try Shop()
        let error = try refusedInProcess(#"frame "Red" size: 400x300 asks: "[chekcs=failed] for zed""#, on: shop.h.editor)
        expect(error.message.contains("chekcs") && error.message.contains("asks"), error.message)
        expect(try refusedInProcess(#"frame "Red" size: 400x300 asks: "frame pull-request for zed""#, on: shop.h.editor).message.contains("says of itself"))
        _ = try drawnInProcess(#"""
        delete "acme/web#428"
        frame "Green" size: 400x300 below "Mine" asks: "[checks=passed][repository$=web] for zed"
        """#, on: shop.h.editor)
        let group = try require(shop.h.editor.document.shapes.first { $0[GroupAsks.self]?.what == .query("[checks=passed][repository$=web]") }).id
        shop.until { shop.h.editor.gitHubGroups?.missing(from: group) != nil }
        expectEqual(shop.h.editor.gitHubGroups?.missing(from: group), [], "taken off by zed, and not asked for since")
    },
])
