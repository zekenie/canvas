import CanvasRPC
import Foundation
import GitHub
import os
import TestKit

/// GitHub's answers, written by hand: each question is answered by `reply`, and kept.
final class AnsweringTransport: GitHubTransport {
    struct Asked: Sendable {
        var document: String
        var variables: [String: JSON]
    }

    private struct State {
        var asked: [Asked] = []
        var lookedAgain = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let reply: @Sendable (Asked) throws(GitHubTrouble) -> GitHubReply

    init(_ reply: @escaping @Sendable (Asked) throws(GitHubTrouble) -> GitHubReply) { self.reply = reply }

    /// Every question answered with the same body.
    convenience init(_ body: String, allowance: GitHubAllowance? = nil) {
        self.init { _ throws(GitHubTrouble) in GitHubReply(body: Data(body.utf8), allowance: allowance) }
    }

    var asked: [Asked] { state.withLock { $0.asked } }
    var lookedAgain: Int { state.withLock { $0.lookedAgain } }

    private func answer(_ asked: Asked) throws(GitHubTrouble) -> GitHubReply {
        state.withLock { $0.asked.append(asked) }
        return try reply(asked)
    }

    func graphql(_ document: String, _ variables: [String: JSON]) async throws(GitHubTrouble) -> GitHubReply {
        try answer(Asked(document: document, variables: variables))
    }
    func get(_ path: String) async throws(GitHubTrouble) -> GitHubReply { try answer(Asked(document: path, variables: [:])) }
    func lookAgain() async { state.withLock { $0.lookedAgain += 1 } }
}

func reply(_ body: String) -> GitHubReply { GitHubReply(body: Data(body.utf8)) }

/// What a call gives, or why it gave nothing.
@MainActor
func answered<Value: Sendable>(_ body: @escaping @Sendable () async throws(GitHubTrouble) -> Value) throws -> Result<Value, GitHubTrouble> {
    try awaitResult(timeout: 20) {
        do throws(GitHubTrouble) {
            return .success(try await body())
        } catch {
            return .failure(error)
        }
    }
}

/// The time `text` says, as GitHub writes one.
func time(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

/// A check run of GitHub Actions', as GitHub lists one.
func checkRun(_ name: String, _ conclusion: String?, status: String = "COMPLETED", job: Int = 1, run: Int? = 900, workflow: String = "CI", event: String = "pull_request",
              suite: String = "COMPLETED", attempt: Int = 1) -> String {
    let workflow = run.map { #"{"databaseId":\#($0),"runAttempt":\#(attempt),"event":"\#(event)","workflow":{"name":"\#(workflow)"}}"# } ?? "null"
    return """
    {"__typename":"CheckRun","name":"\(name)","status":"\(status)","conclusion":\(conclusion.map { "\"\($0)\"" } ?? "null"),
     "startedAt":"2026-12-09T09:00:00Z","completedAt":\(status == "COMPLETED" ? #""2026-12-09T09:05:00Z""# : "null"),"databaseId":\(job),
     "checkSuite":{"status":"\(suite)","workflowRun":\(workflow)}}
    """
}

/// Another service's status.
func statusContext(_ name: String, _ state: String) -> String {
    #"{"__typename":"StatusContext","context":"\#(name)","state":"\#(state)","createdAt":"2026-12-09T09:01:00Z"}"#
}

func suite(_ status: String = "COMPLETED", _ conclusion: String? = "SUCCESS", at: String = "2026-12-09T09:00:00Z", run: Int? = 900) -> String {
    """
    {"status":"\(status)","conclusion":\(conclusion.map { "\"\($0)\"" } ?? "null"),"createdAt":"\(at)","workflowRun":\(run.map { #"{"databaseId":\#($0)}"# } ?? "null")}
    """
}

/// A head commit as GitHub tells of it. `after` is the cursor of a next page of checks; `total` is how many GitHub says there are.
func headCommit(id: String = "C_1", oid: String = commit("9c1d2ef"), rollup: String? = "SUCCESS", checks: [String] = [], suites: [String] = [], total: Int? = nil,
                suitesTotal: Int? = nil, after: String? = nil) -> String {
    let contexts = """
    {"totalCount":\(total ?? checks.count),"pageInfo":{"hasNextPage":\(after != nil),"endCursor":\(after.map { "\"\($0)\"" } ?? "null")},"nodes":[\(checks.joined(separator: ","))]}
    """
    return """
    {"id":"\(id)","oid":"\(oid)","committedDate":"2026-12-09T08:00:00Z","checkSuites":{"totalCount":\(suitesTotal ?? suites.count),"nodes":[\(suites.joined(separator: ","))]},
     "statusCheckRollup":\(rollup.map { #"{"state":"\#($0)","contexts":\#(contexts)}"# } ?? "null")}
    """
}

/// A pull request with the little GitHub always says of one, as GitHub tells of it; `members` stand in for the others, each by its name.
func pullNode(_ members: [String: String] = [:], number: Int = 431, id: String = "PR_shop_431", head: String = headCommit()) -> String {
    var all = [
        "id": "\"\(id)\"", "number": "\(number)", "title": "\"Add refunds to orders\"", "state": "\"OPEN\"", "isDraft": "false",
        "createdAt": "\"2026-12-06T10:00:00Z\"", "mergedAt": "null", "closedAt": "null", "additions": "29", "deletions": "1", "totalCommentsCount": "0",
        "author": #"{"login":"priya","__typename":"User"}"#, "mergedBy": "null",
        "repository": #"{"nameWithOwner":"acme/shop","viewerPermission":"WRITE","viewerDefaultMergeMethod":"SQUASH","defaultBranchRef":{"name":"main"},"mergeCommitAllowed":true,"squashMergeAllowed":true,"rebaseMergeAllowed":false}"#,
        "baseRefName": "\"main\"", "headRefName": "\"priya/refunds\"", "headRefOid": "\"\(commit("9c1d2ef"))\"", "isCrossRepository": "false",
        "mergeable": "\"MERGEABLE\"", "reviewDecision": "null", "autoMergeRequest": "null", "mergeQueueEntry": "null", "stack": "null",
        "reviewRequests": #"{"nodes":[]}"#, "viewerLatestReview": "null", "latestOpinionatedReviews": #"{"nodes":[]}"#, "reviewThreads": #"{"nodes":[]}"#,
        "comments": #"{"nodes":[]}"#, "asks": #"{"nodes":[]}"#, "pushes": #"{"nodes":[]}"#, "commits": #"{"nodes":[{"commit":\#(head)}]}"#,
    ]
    all.merge(members) { $1 }
    return "{" + all.map { "\"\($0.key)\":\($0.value)" }.joined(separator: ",") + "}"
}

/// The answer to a question for whole pull requests.
func pullsBody(_ nodes: [String], merging: [(String, String)] = []) -> String {
    let states = merging.map { #"{"id":"\#($0.0)","mergeStateStatus":"\#($0.1)"}"# }
    return #"{"data":{"nodes":[\#(nodes.joined(separator: ","))],"merging":[\#(states.joined(separator: ","))]}}"#
}

/// The one pull request a client makes of `node`.
@MainActor
func decoded(_ node: String) throws -> PullFacts {
    let client = GHClient(transport: AnsweringTransport(pullsBody([node])))
    // Answered by the node's own id, whatever was asked.
    return try require(try answered { () throws(GitHubTrouble) in try await client.pulls(["PR_shop_431"], merging: []) }.get().values.first)
}

/// A script in a folder of its own that stands in for `gh`: it writes down how each run was given (arguments, standard input, environment,
/// directory) and answers what the test said. Nothing it does reaches GitHub or the person's own `gh`.
struct FakeGH {
    let folder: URL
    var executable: URL { folder.appending(path: "gh", directoryHint: .notDirectory) }

    init(in folder: URL) throws {
        self.folder = folder
        let script = #"""
        #!/bin/sh
        dir="$(dirname "$0")"
        echo $$ >> "$dir/started"
        : > "$dir/args"
        for a in "$@"; do printf '%s\n' "$a" >> "$dir/args"; done
        env > "$dir/env"
        pwd > "$dir/pwd"
        cat > "$dir/stdin"
        [ -f "$dir/hang" ] && echo $$ > "$dir/pid" && exec sleep 30
        if [ -f "$dir/wait" ]; then while [ ! -f "$dir/go" ]; do sleep 0.02; done; fi
        [ -f "$dir/out" ] && cat "$dir/out"
        [ -f "$dir/err" ] && cat "$dir/err" >&2
        exit "$(cat "$dir/status" 2>/dev/null || echo 0)"
        """#
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
    }

    /// The transport that runs it, in an app whose environment has `more` besides.
    func transport(_ more: [String: String] = [:], timeout: TimeInterval = 10) -> GHTransport {
        GHTransport(environment: more.merging([GHTransport.programKey: executable.path]) { $1 }, timeout: timeout, clock: { acmeNow })
    }

    func answer(_ out: String, err: String = "", status: Int32 = 0) throws {
        try write("out", out)
        try write("err", err)
        try write("status", String(status))
    }

    func write(_ file: String, _ text: String) throws { try text.write(to: folder.appending(path: file), atomically: true, encoding: .utf8) }
    func read(_ file: String) -> String { (try? String(contentsOf: folder.appending(path: file), encoding: .utf8)) ?? "" }

    var arguments: [String] { read("args").split(separator: "\n").map(String.init) }
    var environment: [String: String] {
        Dictionary(read("env").split(separator: "\n").compactMap { line in
            line.firstIndex(of: "=").map { (String(line[..<$0]), String(line[line.index(after: $0)...])) }
        }, uniquingKeysWith: { $1 })
    }
    var started: Int { read("started").split(separator: "\n").count }
    var pid: pid_t? { pid_t(read("pid").trimmingCharacters(in: .whitespacesAndNewlines)) }
}

/// What `gh api --include` prints of an answer.
func printed(_ body: String, status: String = "200 OK", headers: [String: String] = [:]) -> String {
    "HTTP/2.0 \(status)\n" + headers.map { "\($0.key): \($0.value)\r\n" }.joined() + "Content-Type: application/json\r\n\r\n" + body
}

@MainActor
func withFakeGH(_ body: (FakeGH) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "GitHubTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(try FakeGH(in: folder))
}
