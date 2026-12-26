import CanvasRPC
import Foundation
import GitHub
import TestKit

/// A pull request with something of everything, as GitHub would tell of it.
private let busy = pullNode([
    "author": #"{"login":"priya","__typename":"User"}"#, "totalCommentsCount": "9", "reviewDecision": "\"CHANGES_REQUESTED\"",
    "autoMergeRequest": #"{"enabledAt":"2026-12-09T11:00:00Z"}"#, "mergeQueueEntry": #"{"enqueuedAt":"2026-12-09T11:30:00Z"}"#, "isCrossRepository": "true",
    "baseRefName": "\"priya/refunds-1\"",
    "reviewRequests": #"""
    {"nodes":[{"requestedReviewer":{"__typename":"User","login":"zed"}},{"requestedReviewer":{"__typename":"Team","combinedSlug":"acme/platform"}},
              {"requestedReviewer":null},{"requestedReviewer":{"__typename":"Bot"}}]}
    """#,
    "asks": #"""
    {"nodes":[{"__typename":"ReviewRequestedEvent","createdAt":"2026-12-07T09:00:00Z","actor":{"login":"priya"},"requestedReviewer":{"__typename":"User","login":"Zed"}},
              {"__typename":"ReadyForReviewEvent","createdAt":"2026-12-07T08:00:00Z"},
              {"__typename":"ReviewRequestedEvent","createdAt":"2026-12-08T09:00:00Z","actor":{"login":"sam"},"requestedReviewer":{"__typename":"User","login":"zed"}},
              {"__typename":"ReviewRequestedEvent","createdAt":"2026-12-08T10:00:00Z","actor":null,"requestedReviewer":{"__typename":"User","login":"maya"}}]}
    """#,
    "pushes": #"""
    {"nodes":[{"createdAt":"2026-12-08T12:00:00Z","actor":{"login":"sam"},"beforeCommit":{"oid":"aaa"},"afterCommit":{"oid":"bbb"}},
              {"createdAt":"2026-12-08T13:00:00Z","actor":{"login":"sam"},"beforeCommit":null,"afterCommit":{"oid":"ccc"}}]}
    """#,
    "latestOpinionatedReviews": #"""
    {"nodes":[{"fullDatabaseId":"7002","state":"CHANGES_REQUESTED","submittedAt":"2026-12-08T15:00:00Z","commit":{"oid":"bbb"},"authorCanPushToRepository":true,
               "comments":{"totalCount":0},"author":{"login":"sam","__typename":"User"}},
              {"fullDatabaseId":"7001","state":"APPROVED","submittedAt":"2026-12-08T14:00:00Z","commit":null,"authorCanPushToRepository":false,
               "comments":{"totalCount":2},"author":{"login":"ci-bot","__typename":"Bot"}},
              {"fullDatabaseId":"7000","state":"DISMISSED","submittedAt":"2026-12-07T14:00:00Z","commit":null,"authorCanPushToRepository":true,
               "comments":{"totalCount":0},"author":{"login":"lena","__typename":"User"}}]}
    """#,
    "viewerLatestReview": #"""
    {"fullDatabaseId":"7005","state":"COMMENTED","submittedAt":"2026-12-08T16:00:00Z","commit":{"oid":"bbb"},"authorCanPushToRepository":true,
     "comments":{"totalCount":1},"author":{"login":"zed","__typename":"User"}}
    """#,
    "reviewThreads": #"""
    {"nodes":[{"isResolved":false,"comments":{"nodes":[
        {"fullDatabaseId":"81","createdAt":"2026-12-08T09:00:00Z","state":"SUBMITTED","viewerDidAuthor":true,"authorAssociation":"MEMBER","author":{"login":"zed","__typename":"User"}},
        {"fullDatabaseId":"82","createdAt":"2026-12-08T09:01:00Z","state":"SUBMITTED","viewerDidAuthor":false,"authorAssociation":"MEMBER","author":{"login":"sam","__typename":"User"}},
        {"fullDatabaseId":"83","createdAt":"2026-12-08T09:02:00Z","state":"SUBMITTED","viewerDidAuthor":false,"authorAssociation":"NONE","author":{"login":"drive-by","__typename":"User"}},
        {"fullDatabaseId":"84","createdAt":"2026-12-08T09:03:00Z","state":"SUBMITTED","viewerDidAuthor":false,"authorAssociation":"COLLABORATOR","author":{"login":"maya","__typename":"User"}},
        {"fullDatabaseId":"85","createdAt":"2026-12-08T09:04:00Z","state":"SUBMITTED","viewerDidAuthor":false,"authorAssociation":"OWNER","author":null},
        {"fullDatabaseId":"86","createdAt":"2026-12-08T09:05:00Z","state":"SUBMITTED","viewerDidAuthor":false,"authorAssociation":"CONTRIBUTOR","author":{"login":"lint","__typename":"Bot"}},
        {"fullDatabaseId":"87","createdAt":"2026-12-08T09:06:00Z","state":"PENDING","viewerDidAuthor":true,"authorAssociation":"MEMBER","author":{"login":"zed","__typename":"User"}}]}},
      {"isResolved":true,"comments":{"nodes":[
        {"fullDatabaseId":"91","createdAt":"2026-12-08T09:00:00Z","state":"PENDING","viewerDidAuthor":true,"authorAssociation":"MEMBER","author":{"login":"zed","__typename":"User"}}]}}]}
    """#,
    "comments": #"""
    {"nodes":[{"fullDatabaseId":"9000000007","createdAt":"2026-12-08T17:00:00Z","authorAssociation":"NONE","author":{"login":"stranger","__typename":"User"}}]}
    """#,
    "stack": #"""
    {"id":"PRS_1","number":12,"baseRefName":"main","entries":{"nodes":[
      {"position":2,"pullRequest":{"id":"PR_shop_447","number":447,"state":"OPEN","mergedAt":null,"mergedBy":null,"repository":{"nameWithOwner":"acme/shop"}}},
      {"position":1,"pullRequest":{"id":"PR_shop_440","number":440,"state":"MERGED","mergedAt":"2026-12-09T07:00:00Z","mergedBy":{"login":"sam"},"repository":{"nameWithOwner":"acme/shop"}}},
      {"position":3,"pullRequest":null}]}}
    """#,
], number: 447, id: "PR_shop_447", head: headCommit(rollup: "SUCCESS", checks: [checkRun("unit", "SUCCESS", job: 9100)], suites: [suite(at: "2026-12-09T08:30:00Z")]))

private func ask(_ login: String, by: String? = nil, _ at: String? = nil) -> Ask { Ask(.person(login), by: by, at: at.map(time)) }

/// The checks a client makes of a head commit.
@MainActor
private func checks(_ head: String) throws -> Checks { try decoded(pullNode(head: head)).checks }

@MainActor let clientDecodingTests = Suite("Reading GitHub's pull requests", [
    test("a pull request's facts are everything GitHub says of it") {
        let facts = try decoded(busy)
        let expected = PullFacts(
            name: name("acme/shop#447"), id: "PR_shop_447", title: "Add refunds to orders", author: Person("priya"), state: .open, isDraft: false,
            createdAt: time("2026-12-06T10:00:00Z"), readyAt: time("2026-12-07T08:00:00Z"), additions: 29, deletions: 1, head: commit("9c1d2ef"),
            headAt: time("2026-12-09T08:30:00Z"), headBranch: "priya/refunds", isFromFork: true, base: "priya/refunds-1",
            pushes: [Push(by: "sam", at: time("2026-12-08T12:00:00Z"), before: "aaa", after: "bbb")], mergeable: .yes, mergeState: .unknown, decision: .changesRequested,
            canMerge: true, mergeMethod: "squash", autoMergeAt: time("2026-12-09T11:00:00Z"), queuedAt: time("2026-12-09T11:30:00Z"),
            asked: [Ask(.someone), Ask(.team("acme/platform")), ask("zed", by: "sam", "2026-12-08T09:00:00Z")],
            askedBefore: [ask("Zed", by: "priya", "2026-12-07T09:00:00Z"), ask("zed", by: "sam", "2026-12-08T09:00:00Z"), ask("maya", "2026-12-08T10:00:00Z")].map { $0 },
            reviews: [Review(id: 7001, by: Person("ci-bot", isBot: true), says: .approved, at: time("2026-12-08T14:00:00Z"), counts: false, onLines: 2),
                      Review(id: 7002, by: Person("sam"), says: .changesRequested, at: time("2026-12-08T15:00:00Z"), commit: "bbb")],
            myReview: Review(id: 7005, by: Person("zed"), says: .commented, at: time("2026-12-08T16:00:00Z"), commit: "bbb", onLines: 1),
            threads: [CommentThread(isResolved: false, isMine: true, remarks: [
                Remark(id: 82, by: Person("sam"), at: time("2026-12-08T09:01:00Z")),
                Remark(id: 83, by: Person("drive-by"), at: time("2026-12-08T09:02:00Z"), isMember: false),
                Remark(id: 84, by: Person("maya"), at: time("2026-12-08T09:03:00Z")),
                Remark(id: 85, by: Person("ghost"), at: time("2026-12-08T09:04:00Z")),
                Remark(id: 86, by: Person("lint", isBot: true), at: time("2026-12-08T09:05:00Z"), isMember: false),
            ])],
            remarks: [Remark(id: 9_000_000_007, by: Person("stranger"), at: time("2026-12-08T17:00:00Z"), isMember: false)], comments: 9,
            checks: Checks([Check("unit", .passed, startedAt: time("2026-12-09T09:00:00Z"), endedAt: time("2026-12-09T09:05:00Z"), job: 9100, run: 900, event: "pull_request", attempt: 1)],
                           startedAt: time("2026-12-09T08:30:00Z")),
            stack: StackFacts(number: 12, id: "PRS_1", base: "main", rows: [
                StackFacts.Row(name: name("acme/shop#440"), id: "PR_shop_440", state: .merged, mergedAt: time("2026-12-09T07:00:00Z"), mergedBy: "sam"),
                StackFacts.Row(name: name("acme/shop#447"), id: "PR_shop_447"),
            ]))
        // Asked in the order of when, those GitHub no longer dates first.
        expectEqual(facts.asked.map(\.of), [.team("acme/platform"), .someone, .person("zed")])
        expectEqual(facts.asked.last, expected.asked.last)
        var same = facts
        same.asked = expected.asked
        expectEqual(same, expected)
    },
    test("merged and closed, a draft, conflicts and what GitHub hasn't worked out yet") {
        let merged = try decoded(pullNode(["state": "\"MERGED\"", "mergedAt": "\"2026-12-08T10:00:00Z\"", "mergedBy": #"{"login":"sam"}"#, "closedAt": "\"2026-12-08T10:00:00Z\"",
                                           "mergeable": "\"UNKNOWN\"", "author": "null"]))
        expectEqual(merged.state, .merged)
        expectEqual(merged.mergedBy, "sam")
        expectEqual(merged.finishedAt, time("2026-12-08T10:00:00Z"))
        expectEqual(merged.mergeable, .unknown)
        expectEqual(merged.author, Person("ghost"))
        let closed = try decoded(pullNode(["state": "\"CLOSED\"", "isDraft": "true", "mergeable": "\"CONFLICTING\"", "totalCommentsCount": "null",
                                           "reviewDecision": "\"REVIEW_REQUIRED\""]))
        expectEqual(closed.state, .closed)
        expect(closed.isDraft)
        expectEqual(closed.mergeable, .conflicting)
        expectEqual(closed.decision, .reviewRequired)
        expectEqual(closed.comments, 0)
    },
    test("how it may be merged is what was last used there while it's allowed, else the first the repository allows") {
        @MainActor func method(_ preferred: String, merge: Bool, squash: Bool, rebase: Bool, permission: String = "READ") throws -> (String?, Bool) {
            let repository = """
            {"nameWithOwner":"Acme/Shop","viewerPermission":"\(permission)","viewerDefaultMergeMethod":"\(preferred)","mergeCommitAllowed":\(merge),
             "squashMergeAllowed":\(squash),"rebaseMergeAllowed":\(rebase)}
            """
            let facts = try decoded(pullNode(["repository": repository]))
            expectEqual(facts.name.text, "Acme/Shop#431", "in GitHub's own letters")
            return (facts.mergeMethod, facts.canMerge)
        }
        expectEqual(try method("REBASE", merge: true, squash: true, rebase: true).0, "rebase")
        expectEqual(try method("SQUASH", merge: true, squash: false, rebase: true).0, "merge")
        expectEqual(try method("MERGE", merge: false, squash: false, rebase: true).0, "rebase")
        expectEqual(try method("MERGE", merge: false, squash: false, rebase: false).0, nil)
        for permission in ["ADMIN", "MAINTAIN", "WRITE", "TRIAGE", "READ"] {
            expectEqual(try method("MERGE", merge: true, squash: true, rebase: true, permission: permission).1, ["ADMIN", "MAINTAIN", "WRITE"].contains(permission))
        }
    },
    test("a check is passed, failed, running or skipped by what GitHub concluded") {
        let conclusions = ["SUCCESS", "NEUTRAL", "FAILURE", "TIMED_OUT", "STARTUP_FAILURE", "SKIPPED", "STALE", "ACTION_REQUIRED"]
        let runs = conclusions.enumerated().map { checkRun($0.element, $0.element, job: $0.offset) }
            + ["QUEUED", "IN_PROGRESS", "WAITING", "PENDING", "REQUESTED"].enumerated().map { checkRun($0.element, nil, status: $0.element, job: 20 + $0.offset) }
            + ["SUCCESS", "FAILURE", "ERROR", "PENDING", "EXPECTED"].map { statusContext("s \($0)", $0) }
        let found = try checks(headCommit(rollup: "FAILURE", checks: runs))
        expectEqual(found.all.map(\.result), [.passed, .passed, .failed, .failed, .failed, .skipped, .skipped, .running,
                                              .running, .running, .running, .running, .running,
                                              .passed, .failed, .failed, .running, .running])
        expectEqual(found.isCut, false)
    },
    test("a commit with more runs than were read is one whose checks can't all be seen") {
        for (total, isCut) in [(1, false), (2, true)] {
            let found = try checks(headCommit(checks: [checkRun("unit", "SUCCESS", job: 1)], suites: [suite()], suitesTotal: total))
            expectEqual(found.isCut, isCut, "\(total)")
        }
    },
    test("a cancelled check is a failure only where the rollup fails and nothing else says why") {
        let cancelled = checkRun("e2e", "CANCELLED", job: 1)
        expectEqual(try checks(headCommit(rollup: "FAILURE", checks: [cancelled, checkRun("unit", "SUCCESS", job: 2)])).all.map(\.result), [.failed, .passed])
        expectEqual(try checks(headCommit(rollup: "FAILURE", checks: [cancelled, checkRun("unit", "FAILURE", job: 2)])).all.map(\.result), [.skipped, .failed])
        expectEqual(try checks(headCommit(rollup: "SUCCESS", checks: [cancelled])).all.map(\.result), [.skipped])
    },
    test("the same check twice on a commit is its latest run; the same name in another workflow, or for another event, is another check") {
        let found = try checks(headCommit(checks: [checkRun("unit", "FAILURE", job: 5), checkRun("unit", "SUCCESS", job: 8), checkRun("unit", "FAILURE", job: 6),
                                                   checkRun("unit", "FAILURE", job: 9, workflow: "Nightly"), checkRun("unit", "SKIPPED", job: 10, event: "push")]))
        expectEqual(found.all.map(\.job), [8, 9, 10])
        expectEqual(found.all.map(\.result), [.passed, .failed, .skipped])
    },
    test("only a check of GitHub Actions' has a job and a run, and its run has ended only when its suite has") {
        let found = try checks(headCommit(checks: [checkRun("unit", "FAILURE", job: 900_000_000_001, run: 90_000_000_002, suite: "IN_PROGRESS"),
                                                   checkRun("cla", "SUCCESS", job: 7, run: nil)]))
        expectEqual(found.all.map(\.job), [900_000_000_001, nil])
        expectEqual(found.all.map(\.run), [90_000_000_002, nil])
        expectEqual(found.all.map(\.runEnded), [false, true])
        expectEqual(found.all.map(\.attempt), [1, nil])
    },
    test("checks of a commit that isn't the head say nothing of it") {
        let behind = try decoded(pullNode(["headRefOid": "\"\(commit("0f0f0f0"))\""], head: headCommit(checks: [checkRun("unit", "SUCCESS")])))
        expectEqual(behind.head, commit("0f0f0f0"))
        expectEqual(behind.checks, Checks())
    },
    test("the head got there when its first suite did, else when it was committed; a run that waits says since when; an idle app's suite is nothing") {
        let waiting = try decoded(pullNode(head: headCommit(suites: [
            suite("QUEUED", nil, at: "2026-12-09T08:10:00Z", run: nil), suite("COMPLETED", "ACTION_REQUIRED", at: "2026-12-09T08:40:00Z"),
            suite("COMPLETED", "ACTION_REQUIRED", at: "2026-12-09T08:35:00Z"), suite("IN_PROGRESS", nil, at: "2026-12-09T08:20:00Z")])))
        expectEqual(waiting.headAt, time("2026-12-09T08:10:00Z"))
        expectEqual(waiting.checks.startedAt, time("2026-12-09T08:20:00Z"))
        expectEqual(waiting.checks.waitsSince, time("2026-12-09T08:35:00Z"))
        expectEqual(waiting.checks.running, 1, "the run in progress, and not the idle app's suite")
        let bare = try decoded(pullNode(head: headCommit(rollup: nil)))
        expectEqual(bare.headAt, time("2026-12-09T08:00:00Z"))
        expectEqual(bare.checks, Checks())
    },
    test("a run under way with no check of its own running counts as one that is, whatever GitHub calls its wait") {
        let lint = checkRun("lint", "SUCCESS", job: 1)
        @MainActor func running(_ runs: [String], _ suites: String...) throws -> Int {
            let found: Checks = try checks(headCommit(checks: runs, suites: suites))
            return found.running
        }
        for status in ["QUEUED", "IN_PROGRESS", "WAITING", "PENDING", "REQUESTED"] {
            expectEqual(try running([lint], suite(), suite(status, nil, run: 901)), 1, status)
        }
        // Its next job isn't listed while the first has ended, and once one is, it's that one that counts.
        expectEqual(try running([checkRun("build", "SUCCESS", job: 2, suite: "IN_PROGRESS")], suite("IN_PROGRESS", nil)), 1)
        expectEqual(try running([checkRun("e2e", nil, status: "IN_PROGRESS", job: 3, suite: "IN_PROGRESS")], suite("IN_PROGRESS", nil)), 1)
        expectEqual(try running([lint], suite(), suite("QUEUED", nil, run: nil)), 0, "an app with nothing to do")
        let facts = try decoded(pullNode(["author": #"{"login":"zed","__typename":"User"}"#], head: headCommit(checks: [lint], suites: [suite("QUEUED", nil, run: 901)])))
        expectEqual(TurnRule.turn(of: facts, viewer: "zed").reason, .checksRunning)
    },
    test("an app asked to review is nobody waited on") {
        let asked = try decoded(pullNode([
            "author": #"{"login":"zed","__typename":"User"}"#,
            "reviewRequests": #"{"nodes":[{"requestedReviewer":{"__typename":"Bot"}}]}"#,
            "asks": #"{"nodes":[{"__typename":"ReviewRequestedEvent","createdAt":"2026-12-07T09:00:00Z","actor":{"login":"zed"},"requestedReviewer":{"__typename":"Bot"}}]}"#,
        ], head: headCommit(checks: [checkRun("unit", "SUCCESS")])))
        expectEqual(asked.asked, [])
        expectEqual(asked.askedBefore, [])
        var ready = asked
        ready.mergeState = .clean
        expectEqual(TurnRule.turn(of: ready, viewer: "zed").reason, .ready)
        // A team this account can't see still is.
        let hidden = try decoded(pullNode(["reviewRequests": #"{"nodes":[{"requestedReviewer":null}]}"#]))
        expectEqual(hidden.asked, [Ask(.someone)])
    },
    test("checks kept before runs under way were counted are read, and don't say how many are") {
        let kept = Data(#"{"all":[{"name":"unit","result":"passed","runEnded":true}],"isCut":false}"#.utf8)
        let checks = try JSONDecoder().decode(Checks.self, from: kept)
        expectEqual(checks.passed, 1)
        expectEqual(checks.unlisted, nil)
        expectEqual(checks.running, 0)
    },
])
