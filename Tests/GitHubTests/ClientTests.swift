import CanvasRPC
import Foundation
import GitHub
import TestKit

/// `count` checks, numbered from `first`.
private func runs(_ first: Int, _ count: Int) -> [String] { (first..<first + count).map { checkRun("unit \($0)", "SUCCESS", job: $0) } }

/// The answer to a question for the next pages of commits' checks.
private func pageBody(_ pages: [(checks: [String], after: String?)]) -> String {
    let members = pages.enumerated().map { index, page in
        """
        "c\(index)":{"statusCheckRollup":{"contexts":{"totalCount":999,"pageInfo":{"hasNextPage":\(page.after != nil),
          "endCursor":\(page.after.map { "\"\($0)\"" } ?? "null")},"nodes":[\(page.checks.joined(separator: ","))]}}}
        """
    }
    return #"{"data":{\#(members.joined(separator: ","))}}"#
}

private func faults(_ type: String?, _ message: String, data: String = "null") -> String {
    #"{"data":\#(data),"errors":[{\#(type.map { #""type":"\#($0)","# } ?? "")"message":"\#(message)"}]}"#
}

private func repositoryNode(_ name: String, id: String, checks: [String] = [], release: String = "null") -> String {
    """
    {"id":"\(id)","nameWithOwner":"\(name)","createdAt":"2025-01-02T03:04:05Z","viewerPermission":"ADMIN","latestRelease":\(release),"pullRequests":{"totalCount":7},
     "defaultBranchRef":{"name":"trunk","target":\(headCommit(id: "C_\(id)", oid: commit("6b0a3f1"), checks: checks, suites: [suite(at: "2026-12-09T08:05:00Z")]))}}
    """
}

private func listed(_ number: Int) -> String {
    #"{"id":"PR_shop_\#(number)","number":\#(number),"title":"Change \#(number)","updatedAt":"2026-12-09T08:00:00Z","repository":{"nameWithOwner":"acme/shop"}}"#
}

private func searchPage(_ numbers: Range<Int>, after: String? = nil) -> String {
    #"{"pageInfo":{"hasNextPage":\#(after != nil),"endCursor":\#(after.map { "\"\($0)\"" } ?? "null")},"nodes":[\#(numbers.map(listed).joined(separator: ","))]}"#
}

private func pulseNode(updated: String = "2026-12-09T08:00:00Z", passed: Int = 3, suiteAt: String = "2026-12-09T08:00:00Z") -> String {
    """
    {"id":"PR_shop_431","updatedAt":"\(updated)","headRefOid":"\(commit("9c1d2ef"))","mergeable":"CONFLICTING","commits":{"nodes":[{"commit":{
     "statusCheckRollup":{"state":"SUCCESS","contexts":{"checkRunCountsByState":[{"state":"SUCCESS","count":\(passed)}],"statusContextCountsByState":[]}},
     "checkSuites":{"nodes":[{"status":"COMPLETED","conclusion":"SUCCESS","updatedAt":"\(suiteAt)","workflowRun":{"databaseId":900}}]}}}]}}
    """
}

@MainActor let clientTests = Suite("The client", [
    test("asking who's signed in looks for gh again first") {
        let transport = AnsweringTransport(#"{"data":{"viewer":{"login":"zed"}}}"#)
        let client = GHClient(transport: transport)
        expectEqual(try answered { () throws(GitHubTrouble) in try await client.viewer() }, .success("zed"))
        expectEqual(transport.lookedAgain, 1)
    },
    test("nothing to ask about asks nothing") {
        let transport = AnsweringTransport("{}")
        let client = GHClient(transport: transport)
        expectEqual(try answered { () throws(GitHubTrouble) in try await client.ids(of: []) }, .success([:]))
        expectEqual(try answered { () throws(GitHubTrouble) in try await client.pulls([], merging: ["PR_shop_1"]) }, .success([:]))
        expectEqual(try answered { () throws(GitHubTrouble) in try await client.pulses([], merging: []) }, .success([:]))
        expectEqual(try answered { () throws(GitHubTrouble) in try await client.repositories([]) }, .success([:]))
        expectEqual(transport.asked.count, 0)
    },
    test("a batch is one question, each name by its own alias, and what isn't found is left out of the answer") {
        let names = (1...GitHubBatch.whole).map { name("acme/shop#\($0)") }
        let found = (0..<names.count).map { $0 == 3 ? #""r3":{"pullRequest":null}"# : $0 == 4 ? #""r4":null"# : #""r\#($0)":{"pullRequest":{"id":"PR_\#($0 + 1)"}}"# }
        let transport = AnsweringTransport(#"{"data":{\#(found.joined(separator: ","))},"errors":[{"type":"NOT_FOUND","message":"Could not resolve."}]}"#)
        let client = GHClient(transport: transport)
        let ids = try answered { () throws(GitHubTrouble) in try await client.ids(of: names) }.get()
        expectEqual(ids.count, 8)
        expectEqual(ids[name("acme/shop#1")], "PR_1")
        expectEqual(ids[name("acme/shop#4")], nil)
        expectEqual(ids[name("acme/shop#5")], nil)
        expectEqual(transport.asked.count, 1)
        expectEqual(transport.asked[0].variables.count, 30)
        expect(transport.asked[0].document.contains("r9: repository(owner: $owner9, name: $name9)"))
    },
    test("whole facts are asked by id, the slow merge state only of those that need it, and pull requests that aren't there are left out") {
        let transport = AnsweringTransport(pullsBody([pullNode(), "null", "{}"], merging: [("PR_shop_431", "BEHIND")]))
        let client = GHClient(transport: transport)
        let ids = ["PR_shop_431", "PR_gone", "I_an_issue"]
        let pulls = try answered { () throws(GitHubTrouble) in try await client.pulls(ids, merging: ["PR_shop_431", "PR_not_asked_about"]) }.get()
        expectEqual(Array(pulls.keys), ["PR_shop_431"])
        expectEqual(pulls["PR_shop_431"]?.mergeState, .behind)
        expectEqual(transport.asked.map(\.variables), [["ids": ["PR_shop_431", "PR_gone", "I_an_issue"], "merging": ["PR_shop_431"]]])
        let document = try require(transport.asked[0].document)
        expect(document.hasPrefix("query($ids: [ID!]!, $merging: [ID!]!)"))
        expect(document.contains("merging: nodes(ids: $merging) { ... on PullRequest { id mergeStateStatus } }"))
        expect(!document.contains("body"), "no words are ever asked for")
        for (word, state) in [("CLEAN", PullFacts.MergeState.clean), ("HAS_HOOKS", .hasHooks), ("UNSTABLE", .unstable), ("BLOCKED", .blocked), ("DIRTY", .dirty),
                              ("DRAFT", .draft), ("UNKNOWN", .unknown)] {
            let client = GHClient(transport: AnsweringTransport(pullsBody([pullNode()], merging: [("PR_shop_431", word)])))
            expectEqual(try answered { () throws(GitHubTrouble) in try await client.pulls(["PR_shop_431"], merging: ["PR_shop_431"]) }.get()["PR_shop_431"]?.mergeState, state)
        }
    },
    test("checks past a page are asked by their commit and cursor, up to the most kept, and more than that is said") {
        let transport = AnsweringTransport { asked throws(GitHubTrouble) in
            if asked.variables["ids"] != nil { return reply(pullsBody([pullNode(head: headCommit(checks: runs(0, 100), total: 450, after: "one"))])) }
            let second = asked.variables["after0"] == "one"
            return reply(pageBody([(runs(second ? 100 : 200, 100), second ? "two" : "three")]))
        }
        let client = GHClient(transport: transport)
        let checks = try answered { () throws(GitHubTrouble) in try await client.pulls(["PR_shop_431"], merging: []) }.get()["PR_shop_431"]?.checks
        expectEqual(checks?.all.count, Checks.most)
        expectEqual(checks?.all.last?.job, 299)
        expectEqual(checks?.isCut, true)
        expectEqual(transport.asked.dropFirst().map(\.variables), [["commit0": "C_1", "after0": "one"], ["commit0": "C_1", "after0": "two"]])
        expect(transport.asked[1].document.contains("c0: node(id: $commit0)") == true)
    },
    test("a check says which try of its run it is from, what started that and whether it has ended") {
        let head = headCommit(rollup: "FAILURE", checks: [checkRun("unit", "FAILURE", job: 1, run: 921, suite: "IN_PROGRESS", attempt: 2), checkRun("deploy", "FAILURE", job: 2, run: 922, event: "push"),
                                                          checkRun("license", "SUCCESS", job: 3, run: nil)])
        let client = GHClient(transport: AnsweringTransport { _ in reply(pullsBody([pullNode(head: head)])) })
        let checks = try require(try answered { () throws(GitHubTrouble) in try await client.pulls(["PR_shop_431"], merging: []) }.get()["PR_shop_431"]?.checks.all)
        expectEqual(checks.map(\.attempt), [2, 1, nil])
        expectEqual(checks.map(\.runEnded), [false, true, true])
        expectEqual(checks.map(\.event), ["pull_request", "push", nil])
    },
    test("GraphQL's errors come to their trouble, and what can't be seen is only left out") {
        @MainActor func outcome(_ body: String, renews: Date? = nil) throws -> Result<String, GitHubTrouble> {
            let client = GHClient(transport: AnsweringTransport(body, allowance: renews.map { GitHubAllowance(left: 0, renewsAt: $0) }), clock: { acmeNow })
            return try answered { () throws(GitHubTrouble) in try await client.viewer() }
        }
        let renews = acmeNow.addingTimeInterval(1800)
        expectEqual(try outcome(faults("RATE_LIMITED", "API rate limit exceeded for user ID 1."), renews: renews), .failure(.limited(until: renews)))
        expectEqual(try outcome(faults("RATE_LIMIT", "API rate limit already exceeded.")), .failure(.limited(until: nil)))
        expectEqual(try outcome(faults(nil, "You have exceeded a secondary rate limit."), renews: renews), .failure(.limited(until: acmeNow.addingTimeInterval(60))))
        expectEqual(try outcome(faults("RESOURCE_LIMITS_EXCEEDED", "Resource limits for this query exceeded.")), .failure(.tooMuch))
        expectEqual(try outcome(faults("MAX_NODE_LIMIT_EXCEEDED", "This query requests too many nodes.")), .failure(.tooMuch))
        expectEqual(try outcome(faults(nil, "Something went wrong while executing your query. This may be the result of a timeout.")), .failure(.tooMuch))
        expectEqual(try outcome(faults("INSUFFICIENT_SCOPES", "Your token has not been granted the required scopes.")), .failure(.server(403)))
        expectEqual(try outcome(faults("UNPROCESSABLE", "No.", data: #"{"viewer":{"login":"zed"}}"#)), .failure(.server(200)))
        expectEqual(try outcome(faults("FORBIDDEN", "Not yours.", data: #"{"viewer":{"login":"zed"}}"#)), .success("zed"))
        expectEqual(try outcome(faults("NOT_FOUND", "Could not resolve to a Repository with the name 'acme/timeout'.", data: #"{"viewer":{"login":"zed"}}"#)), .success("zed"))
        expectEqual(try outcome(#"{"data":null}"#), .failure(.server(200)))
        expectEqual(try outcome("<html>no</html>"), .failure(.server(200)))
    },
    test("a pulse's print changes with anything it was told, and with nothing else") {
        @MainActor func pulse(_ node: String, state: String = "BLOCKED", merging: Set<String> = ["PR_shop_431"]) throws -> PullPulse {
            let states = merging.isEmpty ? "" : #"{"id":"PR_shop_431","mergeStateStatus":"\#(state)"}"#
            let transport = AnsweringTransport(#"{"data":{"nodes":[\#(node),null],"merging":[\#(states)]}}"#)
            let client = GHClient(transport: transport)
            let pulses = try answered { () throws(GitHubTrouble) in try await client.pulses(["PR_shop_431", "PR_gone"], merging: merging) }.get()
            expectEqual(transport.asked.map(\.variables), [["ids": ["PR_shop_431", "PR_gone"], "merging": merging.isEmpty ? [] : ["PR_shop_431"]]])
            expectEqual(pulses.count, 1)
            return try require(pulses["PR_shop_431"])
        }
        let first = try pulse(pulseNode())
        expectEqual(first.head, commit("9c1d2ef"))
        expectEqual(first.mergeable, .conflicting)
        expectEqual(first.mergeState, .blocked)
        expectEqual(try pulse(pulseNode()).print, first.print)
        expect(try pulse(pulseNode(updated: "2026-12-09T08:00:01Z")).print != first.print)
        expect(try pulse(pulseNode(passed: 4)).print != first.print, "a check finishing doesn't touch updatedAt")
        expect(try pulse(pulseNode(suiteAt: "2026-12-09T08:30:00Z")).print != first.print, "a run run again ends with the counts it had")
        expect(try pulse(pulseNode(), state: "CLEAN").print != first.print)
        expectEqual(try pulse(pulseNode(), merging: []).mergeState, .unknown)
    },
    test("repositories are asked together, each its main branch's checks, latest release and count of open pull requests") {
        let release = #"{"tagName":"v2.1.0","publishedAt":"2026-12-01T12:00:00Z"}"#
        let body = #"{"data":{"r0":\#(repositoryNode("Acme/Shop", id: "R_1", checks: [checkRun("deploy", "FAILURE", event: "push")], release: release)),"r1":null},"errors":[{"type":"NOT_FOUND","message":"Could not resolve."}]}"#
        let transport = AnsweringTransport(body)
        let client = GHClient(transport: transport)
        let found = try answered { () throws(GitHubTrouble) in try await client.repositories([repo("acme/shop"), repo("acme/gone")]) }.get()
        expectEqual(Array(found.keys), [repo("acme/shop")])
        let shop = try require(found[repo("acme/shop")])
        expectEqual(shop.name.text, "Acme/Shop")
        expectEqual(shop.open, 7)
        expect(shop.canMerge)
        expectEqual(shop.release, RepoFacts.Release(tag: "v2.1.0", at: time("2026-12-01T12:00:00Z")))
        expectEqual(shop.main.name, "trunk")
        expectEqual(shop.main.head, commit("6b0a3f1"))
        expectEqual(shop.main.headAt, time("2026-12-09T08:05:00Z"))
        expectEqual(shop.main.checks.failed.map(\.name), ["deploy"])
        expectEqual(transport.asked.map(\.variables), [["owner0": "acme", "name0": "shop", "owner1": "acme", "name1": "gone"]])
    },
    test("a branch is asked by its whole ref, and one that isn't there is nothing") {
        let target = headCommit(checks: [checkRun("unit", "SUCCESS")])
        let transport = AnsweringTransport(#"{"data":{"repository":{"ref":{"name":"release","target":\#(target)}}}}"#)
        let client = GHClient(transport: transport)
        let found = try answered { () throws(GitHubTrouble) in try await client.branch("release", of: repo("acme/shop")) }.get()
        expectEqual(found?.head, commit("9c1d2ef"))
        expectEqual(found?.checks.passed, 1)
        expectEqual(transport.asked.map(\.variables), [["owner": "acme", "name": "shop", "ref": "refs/heads/release"]])
        for body in [#"{"data":{"repository":{"ref":null}}}"#, #"{"data":{"repository":null}}"#] {
            let client = GHClient(transport: AnsweringTransport(body))
            expectEqual(try answered { () throws(GitHubTrouble) in try await client.branch("gone", of: repo("acme/shop")) }, .success(nil))
        }
    },
    test("a repository's open pull requests are read page by page, and listed by number") {
        let transport = AnsweringTransport { asked throws(GitHubTrouble) in
            let first = asked.variables["after"] == JSON.null
            let number = first ? 450 : 431
            return reply("""
            {"data":{"repository":{"nameWithOwner":"acme/shop","pullRequests":{"pageInfo":{"hasNextPage":\(first),"endCursor":"one"},"nodes":[
              {"id":"PR_shop_\(number)","number":\(number),"headRefName":"b\(number)","baseRefName":"main","isCrossRepository":\(first)}]}}}}
            """)
        }
        let client = GHClient(transport: transport)
        let open = try answered { () throws(GitHubTrouble) in try await client.openPulls(of: repo("acme/shop")) }.get()
        expectEqual(open, [OpenPull(name: name("acme/shop#431"), id: "PR_shop_431", headBranch: "b431", base: "main"),
                           OpenPull(name: name("acme/shop#450"), id: "PR_shop_450", headBranch: "b450", base: "main", isFromFork: true)])
        expectEqual(transport.asked.map { $0.variables["after"] }, [JSON.null, "one"])
    },
    test("the plate is four searches, then only those with more, up to the most a list has") {
        let transport = AnsweringTransport { asked throws(GitHubTrouble) in
            // `mine` goes on past the most; `reviewed` has a second page.
            if asked.variables["asked"] != nil {
                return reply(#"{"data":{"mine":\#(searchPage(0..<100, after: "m1")),"asked":\#(searchPage(500..<501)),"team":\#(searchPage(0..<0)),"reviewed":\#(searchPage(600..<601, after: "r1"))}}"#)
            }
            let from = asked.variables["mineAfter"] == "m1" ? 100 : 200
            let reviewed = asked.variables["reviewed"] != nil ? #","reviewed":\#(searchPage(601..<602))"# : ""
            return reply(#"{"data":{"mine":\#(searchPage(from..<from + 100, after: from == 100 ? "m2" : "m3"))\#(reviewed)}}"#)
        }
        let client = GHClient(transport: transport)
        let plate = try answered { () throws(GitHubTrouble) in try await client.plate(of: "zed") }.get()
        expectEqual(plate.mine.count, Plate.most)
        expectEqual(plate.asked.map(\.name), [name("acme/shop#500")])
        expectEqual(plate.asked.first, Plate.Entry(name: name("acme/shop#500"), id: "PR_shop_500", title: "Change 500", updatedAt: time("2026-12-09T08:00:00Z")))
        expectEqual(plate.team, [])
        expectEqual(plate.reviewed.map(\.name.number), [600, 601])
        expect(plate.isCut)
        expectEqual(transport.asked.count, 3)
        let first = transport.asked[0].variables
        expectEqual(first["mine"], "is:pr is:open archived:false author:zed sort:updated-desc")
        expectEqual(first["asked"], "is:pr is:open archived:false draft:false user-review-requested:zed sort:updated-desc")
        expectEqual(first["team"], "is:pr is:open archived:false draft:false review-requested:zed -user-review-requested:zed sort:updated-desc")
        expectEqual(first["reviewed"], "is:pr is:open archived:false reviewed-by:zed -author:zed sort:updated-desc")
        expectEqual(first["mineAfter"], JSON.null)
        expectEqual(Set(transport.asked[1].variables.keys), ["mine", "mineAfter", "reviewed", "reviewedAfter"])
        expectEqual(Set(transport.asked[2].variables.keys), ["mine", "mineAfter"])
        expect(!transport.asked[2].document.contains("reviewed:"))
    },
    test("a stack is asked by GitHub's id for it, and one that's gone is nothing") {
        let body = #"""
        {"data":{"node":{"id":"PRS_1","number":12,"baseRefName":"main","entries":{"nodes":[
          {"position":1,"pullRequest":{"id":"PR_shop_440","number":440,"state":"CLOSED","mergedAt":null,"mergedBy":null,"repository":{"nameWithOwner":"acme/shop"}}}]}}}}
        """#
        let transport = AnsweringTransport(body)
        let client = GHClient(transport: transport)
        expectEqual(try answered { () throws(GitHubTrouble) in try await client.stack(id: "PRS_1") },
                    .success(StackFacts(number: 12, id: "PRS_1", base: "main", rows: [StackFacts.Row(name: name("acme/shop#440"), id: "PR_shop_440", state: .closed)])))
        expectEqual(transport.asked.map(\.variables), [["id": "PRS_1"]])
        for gone in [#"{"data":{"node":null},"errors":[{"type":"NOT_FOUND","message":"Could not resolve."}]}"#, #"{"data":{"node":{}}}"#] {
            let client = GHClient(transport: AnsweringTransport(gone))
            expectEqual(try answered { () throws(GitHubTrouble) in try await client.stack(id: "PRS_0") }, .success(nil))
        }
    },
])
