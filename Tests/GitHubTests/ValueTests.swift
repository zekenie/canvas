@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Foundation
import GitHub
import Queries
import TestKit
import Topology

// What GitHub says of a card as values with names, asked as `canvas query` asks them: by the same rules as the card's face, never written,
// and never read as nothing where nobody has said.

@MainActor
private func world() throws -> World { try World(plugins: [TopologyPlugin(), QueriesPlugin(), GitHubValuesPlugin()]) }

@MainActor
private func answer(_ query: String, on board: EditorHarness, file: StaticString = #fileID, line: UInt = #line) throws -> QueryResult {
    let queries = try require(board.editor.queries, file: file, line: line)
    return try awaitResult(file: file, line: line) { try await queries.run(QueryRequest(query, limit: QueryRequest.every)) }
}

/// What each query matches, by the names of the cards.
@MainActor
private func expectFinds(_ cases: KeyValuePairs<String, [String]>, on board: EditorHarness, file: StaticString = #fileID, line: UInt = #line) {
    for (query, names) in cases {
        do {
            let found = try answer(query, on: board, file: file, line: line).rows.compactMap { board.editor.file.record($0.id)?.propertiesJSON }
                .compactMap { ($0["pull"] ?? $0["of"] ?? $0["repo"] ?? $0["query"])?.stringValue }
            expectEqual(found, names, query, file: file, line: line)
        } catch {
            expect(false, "\(query): \(error)", file: file, line: line)
        }
    }
}

/// What queries were told moved, a time each.
@MainActor private final class Moves { var told: [[ShapeID: Set<String>]] = [] }

@MainActor let valueTests = Suite("Values: what GitHub says of a card, by name", [
    test("a pull request's are tested, each by what it is, and listed beside what its card keeps") {
        let world = try world()
        world.github.put([
            pull("acme/shop#431") { $0.asked = [ask("zed")] },
            readyPull("acme/shop#458"),
            pull("acme/web#428", "Keep the cart when signing in", by: "sam") {
                $0.isDraft = true
                $0.checks = Checks(with(.failed, "e2e", "lint"))
                $0.additions = 400
                $0.mergeable = .conflicting
                $0.reviews = [review("lena", .changesRequested)]
            },
            pull("acme/shop#420", by: "zed") { $0.state = .merged; $0.mergedAt = .ago(days: 1); $0.mergedBy = "priya" },
        ])
        let board = world.open([pullCard("acme/shop#431"), pullCard("acme/shop#458", at: 1), pullCard("acme/web#428", at: 2), pullCard("acme/shop#420", at: 3)])
        world.pass(1)
        let refunds = "acme/shop#431", ready = "acme/shop#458", cart = "acme/web#428", merged = "acme/shop#420"
        expectFinds([
            "[turn=yours]": [refunds, ready], "[turn=done]": [merged], "[reason=ready]": [ready], "[reason=waitingOnYou]": [refunds],
            "pull-request[state=open]": [refunds, ready, cart], "[draft]": [cart], "[state=merged]": [merged], "[mergedAt>=2026-12-08]": [merged], "[mergedBy=priya]": [merged],
            "[author=zed]": [ready, merged], "[repository=\"acme/web\"]": [cart], "[number=431]": [refunds],
            "[checks=failed]": [cart], "[checks=passed]": [refunds, ready, merged], "[failed~=e2e]": [cart], "[passed<24]": [cart],
            "[additions>100]": [cart], "[conflicts]": [cart], "[decision=approved]": [ready], "[reviews.by=lena]": [cart], "[reviews.says=approved]": [ready],
            "[waitingOn~=zed]": [refunds], "[branch^=\"sam/\"]": [cart], "[headline*=cart]": [ready, cart], ":contains(\"when signing in\")": [cart],
            "[state=open]:not([checks=failed])": [refunds, ready],
        ], on: board)
        let row = try require(try answer("[number=428]", on: board).rows.first?.properties)
        expectEqual(row["headline"], "Keep the cart when signing in")
        expectEqual(row["reviews"], [["by": "lena", "says": "changesRequested", "at": .string(Date.ago(hours: 2).ISO8601Format())]])
        expectEqual(row["failed"], ["lint", "e2e"])
        expectEqual(row["mergedAt"], nil)
    },
    test("no fact is written: the file holds what it held") {
        let world = try world()
        world.github.put(pull("acme/shop#431"))
        let board = world.open([pullCard("acme/shop#431")])
        let before = board.editor.file, revision = board.editor.revision
        world.pass(1)
        _ = try answer("[state=open]", on: board)
        expectEqual(board.editor.file, before)
        expectEqual(board.editor.revision, revision)
    },
    test("one GitHub hasn't said anything of, has no more, or that can't be asked is passed over and said to be; what its name says is known") {
        let world = try world()
        world.github.put(pull("acme/shop#431"))
        let board = world.open([pullCard("acme/shop#431"), pullCard("acme/shop#999", at: 1)])
        let waiting = try answer("[state=open]", on: board)
        expectEqual(waiting.count, 0)
        expectEqual(waiting.warnings.map(\.reason), [.unanswered])
        expect(waiting.warnings[0].message.contains("2 shapes"), waiting.warnings[0].message)
        expect(waiting.warnings[0].message.contains("GitHub hasn’t answered"), waiting.warnings[0].message)
        expectEqual(try answer("[repository=\"acme/shop\"]", on: board).count, 2)
        world.pass(1)
        let told = try answer("[state=open]", on: board)
        expectEqual(told.count, 1)
        expect(told.warnings.first?.message.contains("Not found, or no access") == true, "\(told.warnings)")
        expectEqual(try answer("[number=431][state=open]", on: board).warnings, [], "nothing of the other was asked")
        world.github.trouble = .offline
        world.pass(700)
        let offline = try answer("[number=431]", on: board)
        expectEqual(offline.rows.first?.properties?["state"], "open", "what was last known stands")
        expect(offline.rows.first?.properties?["asOf"] != nil, "and says when it was so")
    },
    test("until it's known whose account this is, whose turn it is isn't known, though what's asked of GitHub is") {
        let world = try world()
        world.github.put(pull("acme/shop#431"))
        world.github.fails = { $0 == .viewer ? .server(500) : nil }
        let board = world.open([pullCard("acme/shop#431")])
        world.pass(1)
        let turn = try answer("[turn=yours]", on: board)
        expectEqual(turn.count, 0)
        expectEqual(turn.warnings.map(\.reason), [.unanswered])
    },
    test("checks GitHub listed only some of are never said to have passed") {
        let world = try world()
        world.github.put(pull("acme/shop#431") { $0.checks = Checks(passing(300), isCut: true) })
        let board = world.open([pullCard("acme/shop#431")])
        world.pass(1)
        let passed = try answer("[checks=passed]", on: board)
        expect(passed.warnings.first?.message.contains("listed only 300 of its checks") == true, "\(passed.warnings)")
        expectEqual(try answer("[state=open]", on: board).warnings.map(\.reason), [.unanswered], "a row that lists them says so")
        let counted = try awaitResult { try await board.editor.queries!.run(QueryRequest("[state=open]", countOnly: true)) }
        expectEqual(counted.warnings, [], "the rest is known")
        let failed = try answer("[failed]", on: board)
        expectEqual(failed.count, 0, "an empty list says nothing")
        expectEqual(failed.warnings.map(\.reason), [.unanswered])
    },
    test("a stack's: how far it is, whose turn, and its pull requests with everything a card of their own says") {
        let world = try world()
        let names = ["acme/shop#447", "acme/shop#448", "acme/shop#449"], facts = stack(names, merged: 1)
        world.github.put(names.enumerated().map { index, name in
            pull(name, "Part \(index + 1)", by: "zed") { pull in
                pull.stack = facts
                pull.additions = 100 * (index + 1)
                if index == 0 { pull.state = .merged; pull.mergedAt = .ago(hours: 1); pull.mergedBy = "zed" }
                if index == 2 { pull.checks = Checks(with(.failed, "e2e")) }
            }
        })
        let board = world.open([stackCard("acme/shop#447"), pullCard("acme/shop#448", at: 1)])
        world.pass(2)
        let whole = "acme/shop#447", second = "acme/shop#448"
        expectFinds([
            "stack[state=open]": [whole], "stack[merged=1][open=2]": [whole], "stack[turn=yours]": [whole], "stack[base=main]": [whole], "stack[pulls.checks=failed]": [whole],
            "stack[pulls.additions>250]": [whole], "stack[pulls.author=priya]": [], "[repository=\"acme/shop\"]": [whole, second],
        ], on: board)
        let pulls = try require(try answer("stack", on: board).rows.first?.properties?["pulls"]?.arrayValue)
        expectEqual(pulls.map { $0.objectValue?["pull"] }, names.map(JSONValue.string))
        expectEqual(pulls.map { $0.objectValue?["state"] }, ["merged", "open", "open"])
        let card = try require(try answer("pull-request", on: board).rows.first?.properties)
        expectEqual(pulls[1].objectValue?["reason"], card["reason"], "a row and its card say the same")
    },
    test("a stack whose turn one of its pull requests may yet change says so, and is the person's as soon as one is") {
        let world = try world()
        let names = ["acme/shop#447", "acme/shop#448"], facts = stack(names)
        world.github.put(pull(names[0], by: "priya") { $0.stack = facts })
        let board = world.open([stackCard(names[0])])
        world.pass(2)
        let waiting = try answer("stack[turn=yours]", on: board)
        expectEqual(waiting.count, 0)
        expectEqual(waiting.warnings.map(\.reason), [.unanswered], "nobody has said how the second is")
        world.github.put(pull(names[1], by: "zed") { $0.stack = facts; $0.checks = Checks(with(.failed, "e2e")) })
        board.editor.gitHub?.hub.refreshNow()
        world.pass(5)
        let told = try answer("stack[turn=yours]", on: board)
        expectEqual(told.count, 1)
        expectEqual(told.warnings.filter { $0.message.contains("how all its") }, [])
    },
    test("a repository's: how its main branch is, what's open and its release") {
        let world = try world()
        world.github.repos[repo("acme/shop")] = shop()
        world.github.repos[repo("acme/web")] = RepoFacts(name: repo("acme/web"), id: "R_web", main: BranchFacts(head: commit("77aa"), headAt: .ago(hours: 1), checks: Checks(with(.failed, "e2e"))))
        let board = world.open([repositoryCard("acme/shop"), repositoryCard("acme/web", at: 1)])
        world.pass(1)
        expectFinds(["repository[checks=passed]": ["acme/shop"], "[turn=yours]": ["acme/web"], "repository[open>10]": ["acme/shop"], "[release^=v4]": ["acme/shop"],
                     "repository[releasedAt<2027-01-01]": ["acme/shop"]], on: board)
    },
    test("a search's: how many it finds, and each it lists, a pull request or an issue") {
        let world = try world()
        world.github.searches[searched("label:incident")] = SearchFacts(count: 80, found: [
            found("acme/shop#431", "Refunds"), found("acme/web#7", "Cart", .draft), found("acme/web#460", "Safari", issue: true, .notPlanned),
        ])
        world.github.searches[searched("is:pr author:sam")] = SearchFacts(found: [found("acme/web#428", "Cart", .merged)])
        let board = world.open([searchCard("label:incident"), searchCard("is:pr author:sam", at: 1), searchCard("is:draft", at: 2)])
        world.pass(1)
        let incidents = "label:incident", sams = "is:pr author:sam", drafts = "is:draft"
        expectFinds(["github-search[count>1]": [incidents], "[count=0]": [drafts], "[found]": [incidents, sams], "[found.pull=\"acme/shop#431\"]": [incidents],
                     "[found.issue=\"acme/web#460\"]": [incidents], "[found.pull=\"acme/web#460\"]": [], "[found.state=merged]": [sams], "[found.state=closed]": [incidents],
                     "[found.draft]": [incidents], "[found.repository=\"acme/web\"]": [incidents, sams], "[query*=author]": [sams], "[turn]": []], on: board)
        let row = try require(try answer("[count=80]", on: board).rows.first?.properties)
        expectEqual(row["found"]?.arrayValue?.last, ["issue": "acme/web#460", "headline": "Safari", "repository": "acme/web", "state": "closed",
                                                    "updatedAt": row["found"]?.arrayValue?.last?["updatedAt"] ?? .null])
        let counted = try awaitResult { try await board.editor.queries!.run(QueryRequest("[count>1]", countOnly: true)) }
        expectEqual(counted.warnings, [], "how many is known, however few are listed")
        expectEqual(try answer("[found.pull=\"acme/shop#9\"]", on: board).warnings.map(\.reason), [.unanswered], "it may be among those GitHub didn't list")
    },
    test("a search nobody has answered is said to be so, and a query kept follows what it finds next") {
        let world = try world()
        world.github.fails = { if case .search = $0 { .server(502) } else { nil } }
        let board = world.open(), id = world.put(searchCard("is:open"), on: board)
        world.pass(1)
        let waiting = try answer("[count>0]", on: board)
        expectEqual(waiting.count, 0)
        expectEqual(waiting.warnings.map(\.reason), [.unanswered])
        let queries = try require(board.editor.queries), kept = try queries.stand("[count>0]")
        spinRunLoop(until: { kept.isSettled })
        world.github.fails = nil
        world.github.searches[searched("is:open")] = SearchFacts(found: [found("acme/shop#431")])
        board.editor.gitHub?.hub.refreshNow()
        world.pass(5)
        spinRunLoop(until: { kept.isSettled })
        expectEqual(kept.matches, [id])
    },
    test("a query kept follows GitHub: only the cards whose values moved are asked again, and nothing for one that says what it said") {
        let world = try world()
        world.github.put([pull("acme/shop#431"), pull("acme/shop#432")])
        let board = world.open()
        let first = world.put(pullCard("acme/shop#431"), on: board), second = world.put(pullCard("acme/shop#432", at: 1), on: board)
        world.pass(1)
        let queries = try require(board.editor.queries), kept = try queries.stand("[checks=failed]"), moved = Moves()
        spinRunLoop(until: { kept.isSettled })
        expectEqual(kept.matches, [])
        queries.onLiveValuesMoved { moved.told.append($0) }
        world.github.change(name("acme/shop#432")) { $0.checks = Checks(with(.failed, "e2e")) }
        world.pass(60)
        spinRunLoop(until: { kept.isSettled })
        expectEqual(kept.matches, [second])
        expectEqual(moved.told.map { Set($0.keys) }, [[second]])
        expectEqual(moved.told.first?[second]?.isSuperset(of: ["checks", "failed", "passed"]), true)
        expectEqual(moved.told.first?[second]?.contains("author"), false)
        moved.told = []
        world.pass(120)
        expectEqual(moved.told, [], "a card's age moves none")
        board.editor.transact { $0.update(second) { $0.modify(as: PullRequestCard.self) { $0.props.pull = name("acme/shop#431") } } }
        spinRunLoop(until: { kept.isSettled })
        expectEqual(kept.matches, [])
        expect(board.editor.document[first] != nil)
    },
])
