@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Foundation
import GitHub
import TestKit

// The rest of GitHub's pages: how each is asked for and read, what its card says, and how it's kept.

private let page = "https://github.com/acme/shop"
private func item(_ text: String) -> ItemName { ItemName(text)! }

/// A card's lines as "mark words | trailing".
private func lines(_ name: String, _ facts: ItemFacts, viewer: String? = "zed", asOf: Date? = nil) -> [String] {
    Faces.item(item(name), headline: "", .facts(facts, asOf: asOf), viewer: viewer, now: acmeNow, locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "Europe/London")!)
        .lines.map { line in
            (line.mark.map { "\($0) " } ?? "") + line.words + (line.trailing.map { " | \($0)" } ?? "") + (line.comments.map { " (\($0))" } ?? "")
        }
}

@MainActor let itemFaceTests = Suite("Faces of other links", [
    test("an issue says how it stands and who opened it, a commit what its checks came to, and none is ever bright") {
        expectEqual(lines("acme/shop#460", ItemFacts(title: "Safari", by: "lena", at: .ago(hours: 3), state: .open, comments: 2)), ["issue Open | 3 hours", "lena #460 (2)"])
        expectEqual(lines("acme/shop#460", ItemFacts(title: "Safari", by: "zed", at: .ago(days: 1), state: .done)), ["done Closed | yesterday", "you #460"])
        expectEqual(lines("acme/shop#460", ItemFacts(title: "Safari", at: .ago(days: 1), state: .notPlanned))[0], "notPlanned Closed as not planned | yesterday")
        let commit = ItemFacts(title: "Round refunds", by: "priya", at: .ago(hours: 2), checks: Checks(passing(at: .ago(hours: 1))), additions: 12, deletions: 4)
        expectEqual(lines("acme/shop@9c1d2ef", commit)[1], "priya 9c1d2ef | +12 −4")
        expect(lines("acme/shop@9c1d2ef", commit)[0].hasPrefix("passed ") && lines("acme/shop@9c1d2ef", commit)[0].hasSuffix("checks passed | 2 hours"))
        let red = ItemFacts(title: "Round refunds", at: .ago(hours: 2), checks: Checks(with(.failed, "build", at: .ago(hours: 1))))
        expectEqual(lines("acme/shop@9c1d2ef", red)[0], "failed build failed | 2 hours")
        let face = Faces.item(item("acme/shop@9c1d2ef"), headline: "", .facts(red, asOf: nil), viewer: "zed", now: acmeNow)
        expectEqual(face.tone, .dim, "a failed check of it is nobody's turn")
        expectEqual(face.title, "Round refunds")
    },
    test("a branch says how far it is from main, a file its last change, a release, a run and a person what they are") {
        func branch(_ ahead: Int, _ behind: Int) -> [String] {
            lines("acme/shop:refunds-v2", ItemFacts(title: "x", at: .ago(minutes: 40), checks: nil, main: "main", ahead: ahead, behind: behind, branch: "refunds-v2"))
        }
        expectEqual(branch(14, 2), ["No checks | 40 min", "14 ahead of main | 2 behind"])
        expectEqual([branch(0, 3)[1], branch(1, 0)[1], branch(0, 0)[1]], ["3 behind main", "1 ahead of main", "Even with main"])
        expectEqual(lines("acme/shop:main", ItemFacts(title: "x", at: .ago(minutes: 40), main: "main", ahead: 0, behind: 0, branch: "main"))[1], "Default branch")
        expectEqual(lines("\(page)/blob/main/orders/refund.py", ItemFacts(title: "Round refunds", by: "priya", at: .ago(hours: 2), bytes: 7000)),
                    ["Round refunds | 2 hours", "priya | 7 kB"])
        expectEqual(lines("\(page)/tree/main/orders", ItemFacts(title: "Round refunds", by: "priya", at: .ago(hours: 2), entries: 9))[1], "priya | 9 items")
        expectEqual(lines("acme/shop v4.12.0", ItemFacts(title: "Receipts", by: "sam", at: .ago(days: 1), release: .latest)), ["release Latest release | yesterday", "sam v4.12.0"])
        expectEqual(lines("acme/shop run 9210", ItemFacts(title: "Deploy", at: .ago(minutes: 20), run: .failed, number: 921, branch: "main")), ["failed Failed | 20 min", "main #921"])
        expectEqual(lines("priya", ItemFacts(title: "Priya Nair", by: "priya", open: 3, organization: "acme")), ["pulls 3 open pull requests", "priya | acme"])
        expectEqual(lines("acme", ItemFacts(title: "Acme", by: "acme", repositories: 41)), ["41 repositories", "acme"])
    },
    test("before GitHub answers it has bars; out of reach it says so; a page that's only a page says where it is at once") {
        func face(_ text: String, _ known: Known<ItemFacts>, headline: String = "") -> CardFace { Faces.item(item(text), headline: headline, known, viewer: nil, now: acmeNow) }
        expect(face("acme/shop#460", .waiting).isWaiting)
        expectEqual(face("acme/shop#460", .waiting, headline: "Safari").title, "Safari", "what the board keeps of it")
        expectEqual(face("acme/shop#460", .trouble(.offline, last: nil)).lines.map(\.words), ["Offline"])
        let wiki = face("\(page)/wiki/Refund-runbook", .facts(ItemFacts(title: ""), asOf: nil))
        expectEqual([wiki.title, wiki.lines.first?.words], ["Refund-runbook", "acme/shop/wiki"])
    },
])

/// What a client makes of `reply`, and what it asked.
@MainActor private func asked(_ name: String, _ bodies: [(String, String)]) throws -> (ItemFacts?, [AnsweringTransport.Asked]) {
    let transport = AnsweringTransport { asked throws(GitHubTrouble) in
        guard let body = bodies.first(where: { asked.document.contains($0.0) }) else { throw .notFound }
        return reply(body.1)
    }
    let client = GHClient(transport: transport), item = item(name)
    return (try answered { () throws(GitHubTrouble) in try await client.item(item) }.get(), transport.asked)
}

@MainActor let itemClientTests = Suite("Asking about other links", [
    test("an issue, and one whose number is a pull request's; one that isn't there is nothing") {
        let (found, questions) = try asked("acme/shop#460", [("issueOrPullRequest", """
            {"data":{"repository":{"issueOrPullRequest":{"__typename":"Issue","title":"Safari","state":"CLOSED","stateReason":"NOT_PLANNED","createdAt":"2026-12-01T10:00:00Z",
             "closedAt":"2026-12-08T10:00:00Z","author":{"login":"lena"},"comments":{"totalCount":4}}}}}
            """)])
        expectEqual(found, ItemFacts(title: "Safari", by: "lena", at: time("2026-12-08T10:00:00Z"), state: .notPlanned, comments: 4))
        expectEqual(questions.first?.variables["number"], 460)
        let (pull, _) = try asked("acme/shop#431", [("issueOrPullRequest", """
            {"data":{"repository":{"issueOrPullRequest":{"__typename":"PullRequest","title":"Refunds","state":"OPEN","isDraft":true,"createdAt":"2026-12-01T10:00:00Z",
             "closedAt":null,"author":null}}}}
            """)])
        expectEqual(pull?.isPull, true)
        expectEqual(pull?.state, .draft)
        let gone = #"{"data":{"repository":{"issueOrPullRequest":null}},"errors":[{"type":"NOT_FOUND","message":"no"}]}"#
        expectEqual(try asked("acme/shop#9", [("issueOrPullRequest", gone)]).0, nil)
    },
    test("a commit with its checks, a branch with how far it is, and a link to a folder of one") {
        let head = headCommit(checks: [checkRun("unit", "SUCCESS")], suites: [suite()]).dropFirst()
        let said = #"{"messageHeadline":"Round refunds","additions":12,"deletions":4,"author":{"name":"P","user":{"login":"priya"}},"# + head
        let (commit, _) = try asked("acme/shop@9c1d2ef", [("object(expression: $ref)", #"{"data":{"repository":{"object":\#(said)}}}"#)])
        expectEqual([commit?.title, commit?.by], ["Round refunds", "priya"])
        expectEqual([commit?.additions, commit?.deletions, commit?.checks?.passed], [12, 4, 1])
        let branch = #"{"data":{"repository":{"ref":{"name":"refunds-v2","target":\#(said)},"defaultBranchRef":{"name":"main","compare":{"aheadBy":14,"behindBy":2}}}}}"#
        let (found, questions) = try asked("acme/shop:refunds-v2", [("defaultBranchRef", branch)])
        expectEqual([found?.branch, found?.main], ["refunds-v2", "main"])
        expectEqual([found?.ahead, found?.behind, found?.additions], [14, 2, nil])
        expectEqual(questions.first?.variables["ref"], "refs/heads/refunds-v2")
        let none = #"{"data":{"repository":{"ref":null,"defaultBranchRef":{"name":"main","compare":null}}}}"#
        let folder = #"{"data":{"repository":{"at0":{"__typename":"Tree","entries":[{"name":"a"},{"name":"b"}]},"last0":{"history":{"nodes":[{"messageHeadline":"Add","committedDate":"2026-12-08T10:00:00Z","author":null}]}}}}}"#
        let (tree, _) = try asked("\(page)/tree/main/orders", [("defaultBranchRef", none), ("at0", folder)])
        expectEqual(tree?.entries, 2)
        expectEqual(tree?.title, "Add")
    },
    test("a file's size and last change, never its text; a release; a person; and a run of Actions, which has no question but a page's") {
        let file = #"{"data":{"repository":{"at0":{"__typename":"Blob","byteSize":7000},"last0":{"history":{"nodes":[{"messageHeadline":"Round","committedDate":"2026-12-08T10:00:00Z","author":{"name":"Priya","user":null}}]}}}}}"#
        let (found, questions) = try asked("\(page)/blob/main/orders/refund.py", [("at0", file)])
        expectEqual(found, ItemFacts(title: "Round", by: "Priya", at: time("2026-12-08T10:00:00Z"), bytes: 7000))
        expect(questions.allSatisfy { !$0.document.contains("text") }, "its text is never asked for")
        let release = #"{"data":{"repository":{"release":{"name":"","tagName":"v4.12.0","isLatest":true,"isPrerelease":false,"isDraft":false,"createdAt":"2026-12-08T09:00:00Z","publishedAt":"2026-12-08T10:00:00Z","author":{"login":"sam"}}}}}"#
        expectEqual(try asked("acme/shop v4.12.0", [("release(tagName", release)]).0,
                    ItemFacts(title: "v4.12.0", by: "sam", at: time("2026-12-08T10:00:00Z"), release: .latest))
        let person = #"{"data":{"repositoryOwner":{"__typename":"User","login":"priya","name":"Priya Nair","pullRequests":{"totalCount":3},"organizations":{"nodes":[{"login":"acme"}]}}}}"#
        expectEqual(try asked("priya", [("repositoryOwner", person)]).0, ItemFacts(title: "Priya Nair", by: "priya", open: 3, organization: "acme"))
        for (status, conclusion, run) in [("completed", "\"failure\"", .failed), ("completed", "\"success\"", .passed), ("in_progress", "null", .running),
                                          ("waiting", "null", .waiting)] as [(String, String, ItemFacts.Run)] {
            let body = """
                {"name":"Deploy","status":"\(status)","conclusion":\(conclusion),"run_number":921,"head_branch":"main","run_started_at":"2026-12-08T10:00:00Z",
                 "updated_at":"2026-12-08T10:09:00Z","jobs_url":"x"}
                """
            let (found, questions) = try asked("acme/shop run 77", [("repos/acme/shop/actions/runs/77", body)])
            expectEqual(found?.run, run)
            expectEqual([found?.title, found?.branch], ["Deploy", "main"])
            expectEqual(questions.map(\.document), ["repos/acme/shop/actions/runs/77"])
        }
        expectEqual(try asked("acme/shop run 78", []).0, nil, "one that isn't there")
    },
    test("what's around somebody, and each way of looking, by names, titles, who and when alone") {
        let thing = #"{"__typename":"PullRequest","number":428,"title":"React 20","state":"OPEN","isDraft":true,"updatedAt":"2026-12-08T10:00:00Z","headRefName":"sam/react","author":{"login":"sam"},"repository":{"nameWithOwner":"acme/web"},"labels":{"nodes":[{"name":"deps"}]}}"#
        let transport = AnsweringTransport { asked throws(GitHubTrouble) in
            let owned = #"{"nodes":[{"nameWithOwner":"acme/web"},{"nameWithOwner":"acme/shop"}]}"#
            return switch true {
            case asked.document.contains("viewer {"): reply(#"{"data":{"viewer":{"login":"zed","repositories":\#(owned),"repositoriesContributedTo":{"nodes":[{"nameWithOwner":"acme/shop"}]}},"search":{"nodes":[\#(thing),{"__typename":"App"}]}}}"#)
            case asked.document.contains("type: USER"): reply(#"{"data":{"search":{"nodes":[{"__typename":"User","login":"priya","name":"Priya Nair"},{"__typename":"Organization","login":"acme","name":null}]}}}"#)
            case asked.document.contains("type: REPOSITORY"): reply(#"{"data":{"search":{"nodes":[{"nameWithOwner":"acme/shop","description":"The shop","pushedAt":"2026-12-08T10:00:00Z"}]}}}"#)
            case asked.document.contains("closedByPull"): reply(#"{"data":{"repository":{"issue":{"closedByPullRequestsReferences":{"nodes":[\#(thing)]}}}}}"#)
            case asked.document.contains("refPrefix"): reply(#"{"data":{"repository":{"nameWithOwner":"acme/shop","refs":{"nodes":[{"name":"staging","target":{"committedDate":"2026-12-08T10:00:00Z"}}]}}}}"#)
            case asked.document.contains("releases(first"): reply(#"{"data":{"repository":{"nameWithOwner":"acme/shop","releases":{"nodes":[{"name":"Receipts","tagName":"v4.12.0","isLatest":true,"isPrerelease":false,"isDraft":false,"createdAt":"2026-12-08T10:00:00Z","publishedAt":null},{"name":"Next","tagName":"v5","isLatest":false,"isPrerelease":false,"isDraft":true,"createdAt":"2026-12-08T10:00:00Z","publishedAt":null}]}}}}"#)
            default: reply(#"{"data":{"search":{"nodes":[\#(thing),null]}}}"#)
            }
        }
        let client = GHClient(transport: transport)
        let around = try answered { () throws(GitHubTrouble) in try await client.around() }.get()
        expectEqual(around.login, "zed")
        expectEqual(around.repositories.map(\.text), ["acme/shop", "acme/web"], "where they've worked first, each once")
        expectEqual(around.open.map(\.detail), ["pull request, draft, by sam, branch sam/react, updated 2026-12-08, labels deps"])
        @MainActor func look(_ lookup: GitHubLookup) throws -> [GitHubFind] { try answered { () throws(GitHubTrouble) in try await client.look(for: lookup) }.get() }
        expectEqual(try look(.things("react")).map(\.link), [.pull(name("acme/web#428"))])
        expectEqual(try look(.fixes(name("acme/web#400"))).map(\.link), [.pull(name("acme/web#428"))])
        expectEqual(try look(.repositories("shop")), [GitHubFind(.repository(repo("acme/shop")), title: "The shop", detail: "repository, pushed 2026-12-08")])
        expectEqual(try look(.people("priya")).map(\.detail), ["person", "organization"])
        expectEqual(try look(.branches(repo("acme/shop"), "stag")).map(\.link), [.item(item("acme/shop:staging"))])
        expectEqual(try look(.releases(repo("acme/shop"))).map(\.link), [.item(item("acme/shop v4.12.0"))], "no draft")
        for asked in transport.asked { for word in ["body", "text", "comments", "patch"] { expect(!asked.document.contains(word), "\(word) is never asked for") } }
    },
])

@MainActor let itemHubTests = Suite("Hub: other links", [
    test("each is asked about once it's shown, one at a time, and again in a while; a page that's only a page never is") {
        let world = try World()
        world.github.items[item("acme/shop#460")] = ItemFacts(title: "Safari", by: "lena", at: acmeNow, state: .open)
        let board = world.open([itemCard("acme/shop#460"), itemCard("priya", at: 1), itemCard("\(page)/wiki/Runbook", at: 2)])
        world.pass(1)
        @MainActor func asked() -> [ItemName] { world.github.calls.compactMap { if case .item(let name) = $0 { name } else { nil } } }
        expectEqual(Set(asked()), [item("acme/shop#460"), item("priya")])
        expectEqual(asked().count, 2)
        world.github.items[item("acme/shop#460")]?.state = .done
        world.pass(700)
        expect(asked().filter { $0 == item("acme/shop#460") }.count >= 2)
        let id = try require(board.editor.document.shapes.first?.id)
        expectEqual(board.editor.gitHub?.face(of: try require(board.editor.document[id]))?.lines.first?.words, "Closed")
    },
    test("what it's called is kept in the card in the step of the next change somebody makes, and nothing else ever is") {
        let world = try World()
        world.github.items[item("acme/shop#460")] = ItemFacts(title: "Safari", by: "lena", at: acmeNow, state: .open)
        let board = world.open([itemCard("acme/shop#460")]), id = try require(board.editor.document.shapes.first?.id)
        world.pass(1)
        @MainActor func headline() -> String? { board.editor.document[id]?.typed(as: ItemCard.self)?.props.headline }
        expectEqual(headline(), "", "GitHub alone writes nothing")
        board.editor.transact { $0.translate([id], by: CGPoint(x: 5, y: 0)) }
        expectEqual(headline(), "Safari")
    },
    test("what's known of it is there after a launch, before GitHub is asked") {
        let folder = temporaryFolder()
        do {
            let world = try World(folder: folder)
            world.github.items[item("acme/shop#460")] = ItemFacts(title: "Safari", by: "lena", at: acmeNow, state: .open)
            let board = world.open([itemCard("acme/shop#460")])
            world.pass(5)
            world.close(board)
            world.hub.flush()
        }
        let again = try World(folder: folder)
        again.github.holds = true
        let board = again.open([itemCard("acme/shop#460")])
        let record = try require(board.editor.document.shapes.first)
        expectEqual(board.editor.gitHub?.face(of: record)?.title, "Safari")
        again.github.holds = false
        again.github.release()
        again.settle()
    },
])
