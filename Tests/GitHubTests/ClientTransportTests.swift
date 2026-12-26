import CanvasRPC
import Foundation
import GitHub
import TestKit

/// What every run starts with: written as one line, since `gh`'s word for it alone, in quotes, is another module's id.
private func words(_ line: String) -> [String] { line.split(separator: " ").map(String.init) }

/// The body a run of `gh` was given, read back.
private func body(of gh: FakeGH) throws -> [String: JSON] { try JSON(text: gh.read("stdin")).objectValue ?? [:] }

/// What asking `gh` once comes to when it prints this and ends so.
@MainActor
private func trouble(_ gh: FakeGH, _ out: String, err: String = "", status: Int32 = 1) throws -> GitHubTrouble? {
    try gh.answer(out, err: err, status: status)
    let transport = gh.transport()
    switch try answered({ () throws(GitHubTrouble) in try await transport.graphql("query { viewer { login } }", [:]) }) {
    case .success: return nil
    case .failure(let trouble): return trouble
    }
}

@MainActor let clientTransportTests = Suite("Asking through gh", [
    test("a GraphQL question is gh api graphql on github.com, the document and its variables the body on standard input") {
        try withFakeGH { gh in
            try gh.answer(printed(#"{"data":{"viewer":{"login":"zed"}}}"#))
            let client = GHClient(transport: gh.transport())
            expectEqual(try answered { () throws(GitHubTrouble) in try await client.viewer() }, .success("zed"))
            expectEqual(gh.arguments, words("api --hostname github.com --include graphql --input -"))
            expectEqual(gh.read("stdin"), #"{"query":"query { viewer { login } }","variables":{}}"#)
            expect(gh.read("pwd").contains("InfiniteCanvas-gh"), "a folder of its own: \(gh.read("pwd"))")
        }
    },
    test("values go in variables, never in the document's text") {
        try withFakeGH { gh in
            try gh.answer(printed(#"{"data":{"r0":{"pullRequest":{"id":"PR_shop_431"}}}}"#))
            let client = GHClient(transport: gh.transport())
            expectEqual(try answered { () throws(GitHubTrouble) in try await client.ids(of: [name("acme/shop#431")]) }, .success([name("acme/shop#431"): "PR_shop_431"]))
            let sent = try body(of: gh)
            expectEqual(Set(sent.keys), ["query", "variables"])
            expectEqual(sent["query"]?.stringValue,
                        "query($owner0: String!, $name0: String!, $number0: Int!) { r0: repository(owner: $owner0, name: $name0) { pullRequest(number: $number0) { id } } }")
            expectEqual(sent["variables"], ["owner0": "acme", "name0": "shop", "number0": 431])
            expect(gh.read("stdin").contains(#""number0":431"#), "a whole number: \(gh.read("stdin"))")
        }
    },
    test("gh is given who and where the person is, where its configuration is and its own switches, and never a token") {
        try withFakeGH { gh in
            try gh.answer(printed("{}"))
            let transport = gh.transport([
                "HOME": "/Users/zed", "LANG": "en_US.UTF-8", "GH_CONFIG_DIR": "/Users/zed/.gh", "XDG_CONFIG_HOME": "/Users/zed/.xdg", "HTTPS_PROXY": "http://proxy:8080",
                "GH_TOKEN": "secret", "GITHUB_TOKEN": "secret", "GH_ENTERPRISE_TOKEN": "secret", "GH_HOST": "ghe.acme.com", "GH_DEBUG": "oauth", "ANTHROPIC_API_KEY": "secret",
            ])
            _ = try answered { () throws(GitHubTrouble) in try await transport.graphql("query { viewer { login } }", [:]) }
            let given = gh.environment
            // The shell that stands in for gh says these of its own.
            let shell: Set<String> = ["PWD", "SHLVL", "_", "OLDPWD"]
            expectEqual(Set(given.keys).subtracting(shell),
                        ["HOME", "LANG", "GH_CONFIG_DIR", "XDG_CONFIG_HOME", "HTTPS_PROXY", "PATH", "GH_PROMPT_DISABLED", "GH_NO_UPDATE_NOTIFIER", "NO_COLOR"])
            expectEqual(given["GH_CONFIG_DIR"], "/Users/zed/.gh")
            expect(!gh.read("env").contains("secret"))
        }
    },
    test("an answer's headers say what's left of the hour, and when it renews") {
        try withFakeGH { gh in
            try gh.answer(printed(#"{"data":{"viewer":{"login":"zed"}}}"#, headers: ["X-Ratelimit-Remaining": "4650", "X-Ratelimit-Reset": "1796825000"]))
            let client = GHClient(transport: gh.transport())
            _ = try answered { () throws(GitHubTrouble) in try await client.viewer() }
            let left = try awaitResult { await client.allowance }
            expectEqual(left, GitHubAllowance(left: 4650, renewsAt: Date(timeIntervalSince1970: 1_796_825_000)))
        }
    },
    test("GraphQL's own errors, with which gh ends with 1, still come with their answer") {
        try withFakeGH { gh in
            let answer = #"{"data":{"r0":null},"errors":[{"type":"NOT_FOUND","message":"Could not resolve to a Repository with the name 'acme/gone'."}]}"#
            try gh.answer(printed(answer), err: "gh: Could not resolve to a Repository with the name 'acme/gone'.\n", status: 1)
            let client = GHClient(transport: gh.transport())
            expectEqual(try answered { () throws(GitHubTrouble) in try await client.ids(of: [name("acme/gone#1")]) }, .success([:]))
        }
    },
    test("signed out, offline and every other trouble are told apart by how gh ends and what it prints") {
        try withFakeGH { gh in
            expectEqual(try trouble(gh, "", err: "To get started with GitHub CLI, please run:  gh auth login\n", status: 4), .signedOut)
            expectEqual(try trouble(gh, printed(#"{"message":"Bad credentials"}"#, status: "401 Unauthorized"), err: "gh: Bad credentials (HTTP 401)\n"), .signedOut)
            expectEqual(try trouble(gh, "", err: "error connecting to api.github.com\ncheck your internet connection or https://githubstatus.com\n"), .offline)
            expectEqual(try trouble(gh, "", err: #"Post "https://api.github.com/graphql": proxyconnect tcp: dial tcp 127.0.0.1:1: connect: connection refused"# + "\n"), .offline)
            expectEqual(try trouble(gh, printed(#"{"message":"Not Found"}"#, status: "404 Not Found"), err: "gh: Not Found (HTTP 404)\n"), .notFound)
            expectEqual(try trouble(gh, printed("<html>Unicorn!</html>", status: "502 Bad Gateway"), err: "gh: HTTP 502\n"), .tooMuch)
            expectEqual(try trouble(gh, printed("", status: "504 Gateway Timeout"), err: "gh: HTTP 504\n"), .tooMuch)
            expectEqual(try trouble(gh, printed("", status: "500 Internal Server Error"), err: "gh: HTTP 500\n"), .server(500))
            expectEqual(try trouble(gh, printed(#"{"message":"Resource protected by organization SAML enforcement."}"#, status: "403 Forbidden")), .server(403))
        }
    },
    test("a limit says when it ends: the hour's by its reset, a secondary one by how long to wait, or in a minute") {
        try withFakeGH { gh in
            let used = ["X-Ratelimit-Remaining": "0", "X-Ratelimit-Reset": "1796825000"]
            expectEqual(try trouble(gh, printed(#"{"message":"API rate limit exceeded"}"#, status: "403 Forbidden", headers: used)), .limited(until: Date(timeIntervalSince1970: 1_796_825_000)))
            expectEqual(try trouble(gh, printed(#"{"message":"You have exceeded a secondary rate limit."}"#, status: "403 Forbidden", headers: ["Retry-After": "90"])),
                        .limited(until: acmeNow.addingTimeInterval(90)))
            expectEqual(try trouble(gh, printed(#"{"message":"You have exceeded a secondary rate limit."}"#, status: "403 Forbidden", headers: ["X-Ratelimit-Remaining": "4000"])),
                        .limited(until: acmeNow.addingTimeInterval(60)))
            expectEqual(try trouble(gh, printed("", status: "429 Too Many Requests")), .limited(until: acmeNow.addingTimeInterval(60)))
        }
    },
    test("a stand-in that prints no status line is read by its exit status and its words") {
        try withFakeGH { gh in
            expectEqual(try trouble(gh, #"{"data":{}}"#, status: 0), nil)
            expectEqual(try trouble(gh, "", err: "gh: HTTP 502\n"), .tooMuch)
            expectEqual(try trouble(gh, "", err: "gh: Bad credentials (HTTP 401)\n"), .signedOut)
            expectEqual(try trouble(gh, "", err: "gh: API rate limit exceeded\n"), .limited(until: acmeNow.addingTimeInterval(60)))
        }
    },
    test("with no gh to run it isn't installed") {
        let transport = GHTransport(environment: [GHTransport.programKey: "/nonexistent/gh"])
        expectEqual(try answered { () throws(GitHubTrouble) in try await transport.graphql("query { viewer { login } }", [:]) }.map(\.body), .failure(.notInstalled))
    },
    test("a run past its time is stopped, and was too much to ask") {
        try withFakeGH { gh in
            try gh.write("hang", "")
            let transport = gh.transport(timeout: 0.3)
            expectEqual(try answered { () throws(GitHubTrouble) in try await transport.graphql("query { viewer { login } }", [:]) }.map(\.body), .failure(.tooMuch))
        }
    },
    test("cancelling the task that asks stops gh, and throws cancelled") {
        try withFakeGH { gh in
            try gh.write("hang", "")
            let transport = gh.transport()
            var outcome: GitHubTrouble?
            let task = Task { @MainActor in
                do throws(GitHubTrouble) { _ = try await transport.graphql("query { viewer { login } }", [:]) } catch { outcome = error }
            }
            expect(spinRunLoop(until: { gh.pid != nil }, timeout: 10))
            let pid = try require(gh.pid)
            task.cancel()
            expect(spinRunLoop(until: { outcome != nil }, timeout: 10))
            expectEqual(outcome, .cancelled)
            expect(spinRunLoop(until: { kill(pid, 0) != 0 }, timeout: 10), "gh was left running")
        }
    },
    test("at most four runs of gh go at once, the rest after them") {
        try withFakeGH { gh in
            try gh.answer(printed("{}"))
            try gh.write("wait", "")
            let transport = gh.transport()
            var done = 0
            for number in 0..<7 {
                Task { @MainActor in
                    do throws(GitHubTrouble) { _ = try await transport.graphql("query { viewer { login } }", [:]) } catch { expect(false, "\(error)") }
                    done += 1
                }
            }
            expect(spinRunLoop(until: { gh.started == 4 }, timeout: 10))
            let quiet = Date(timeIntervalSinceNow: 0.3)
            expect(spinRunLoop(until: { Date() > quiet }))
            expectEqual(gh.started, 4)
            try gh.write("go", "")
            expect(spinRunLoop(until: { done == 7 }, timeout: 10))
            expectEqual(gh.started, 7)
        }
    },
])
