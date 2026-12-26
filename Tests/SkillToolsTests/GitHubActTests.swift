import CanvasRPC
import Foundation
import SkillTesting
import TestKit

// The canvas-github skill's script (.claude/skills/canvas-github/scripts/github-act), the one way the skill merges or re-runs, run as an
// agent runs it with stand-ins for `gh` and `canvas` first on its PATH (Scripts/github_stand_in.py): nothing here reaches GitHub, the
// person's `gh` or the app. Every run says how many calls that write it made: one where it wrote, none anywhere else.

private let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
private let script = root.appendingPathComponent(".claude/skills/canvas-github/scripts/github-act")

private let sha = String(repeating: "9c1d2ef0ab", count: 4)
private let movedTo = String(repeating: "d161700abc", count: 4)
private let pullCardID = "#9E07B4A6", stackCardID = "#D20F6C9B", repoCardID = "#A93F0B12"

/// A folder with the two stand-ins on its PATH, what they're to answer, and what was asked of them.
@MainActor private struct Desk {
    let folder: URL

    init() throws {
        folder = try scratchFolder("github-act")
        let standIn = root.appendingPathComponent("Tests/SkillToolsTests/Scripts/github_stand_in.py").path
        for tool in ["gh", "canvas"] {
            let program = folder.appendingPathComponent("bin/\(tool)")
            try write("#!/bin/sh\nexec \(python) \"\(standIn)\" \(tool) \"$@\"\n", to: program)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        }
    }

    /// Nothing of the person's: the stand-ins first, `gh` with no configuration and no token.
    func environment(_ more: [String: String] = [:]) -> [String: String] {
        ["PATH": "\(folder.appendingPathComponent("bin").path):/usr/bin:/bin", "STAND_IN": folder.path, "CANVAS_CLI": "", "GH_HOST": "", "GH_TOKEN": "",
         "GITHUB_TOKEN": "", "GH_CONFIG_DIR": folder.appendingPathComponent("gh-config").path, "GITHUB_ACT_WAIT": ""].merging(more) { _, new in new }
    }

    func world(_ world: [String: JSON]) throws {
        try write(JSON.object(world).compactText, to: folder.appendingPathComponent("world.json"))
    }

    func act(_ arguments: [String], environment more: [String: String] = [:]) throws -> ProcessOutput {
        try run(script, arguments, environment: environment(more), timeout: 60)
    }

    func land(_ card: String = pullCardID, environment more: [String: String] = [:]) throws -> ProcessOutput {
        try act(["land", "--card", card], environment: more)
    }

    func rerun(_ job: Int = 9217, card: String = pullCardID) throws -> ProcessOutput {
        try act(["rerun", "--card", card, "--job", "\(job)"])
    }

    var calls: [JSON] {
        let text = (try? String(contentsOf: folder.appendingPathComponent("calls.jsonl"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").compactMap { try? JSON(text: String($0)) }
    }

    func calls(_ kind: String) -> [JSON] { calls.filter { $0["kind"]?.stringValue == kind } }

    /// The calls that wrote, each as its method, path and fields.
    var writes: [String] {
        calls("write").map { call in
            let words = call["words"]?.arrayValue?.compactMap(\.stringValue) ?? []
            let fields = words.indices.filter { words[$0] == "-f" }.map { words[$0 + 1] }
            return ([call["method"]?.stringValue ?? "?", call["path"]?.stringValue ?? "?"] + fields).joined(separator: " ")
        }
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
}

/// The body with a `Desk` of its own, removed after it.
@MainActor private func onDesk(_ body: (Desk) throws -> Void) throws {
    let desk = try Desk()
    defer { desk.remove() }
    try body(desk)
}

// What the app answers --------------------------------------------------------------------------------------------

private func read(_ card: JSON, stale: Bool = false, viewer: String = "zed", trouble: String? = nil) -> JSON {
    var answer: [String: JSON] = ["viewer": .string(viewer), "asOf": "2026-12-09T13:20:00Z", "stale": .bool(stale), "cards": [card]]
    if let trouble { answer["trouble"] = .string(trouble) }
    return .object(answer)
}

private func verdict(_ number: Int = 458, commit: String = sha, method: String = "squash", inStack: Bool = false) -> JSON {
    ["number": .number(Double(number)), "sha": .string(commit), "method": .string(method), "inStack": .bool(inStack)]
}

private func failed(_ name: String, job: Int, rerun: JSON) -> JSON {
    ["name": .string(name), "job": .number(Double(job)), "run": 921, "attempt": 1, "rerun": rerun]
}

private func pullCard(land: JSON? = verdict(), name: String = "acme/shop#458", failed: [JSON] = []) -> JSON {
    var card: [String: JSON] = ["id": .string(pullCardID), "kind": "pull-request", "name": .string(name), "head": .string(sha),
                                "checks": ["passed": 23, "running": 0, "failed": .array(failed)]]
    if let land { card["land"] = land }
    return .object(card)
}

private func stackCard(land: JSON = verdict(450, inStack: true), failedOn451: [JSON] = []) -> JSON {
    func row(_ number: Int, _ state: String, _ failed: [JSON] = []) -> JSON {
        ["name": .string("acme/shop#\(number)"), "state": .string(state), "head": .string(sha), "checks": ["passed": 24, "running": 0, "failed": .array(failed)]]
    }
    return ["id": .string(stackCardID), "kind": "stack", "name": "acme/shop#447 stack", "land": land,
            "rows": [row(447, "merged"), row(450, "open"), row(451, "open", failedOn451), row(452, "draft")]]
}

private let repositoryCard: JSON = ["id": .string(repoCardID), "kind": "repository", "name": "acme/shop",
                                    "failed": [["name": "deploy", "job": 9917, "rerun": ["no": "only a pull request's own checks"]]]]

private let merged: JSON = ["status": 200, "body": ["merged": true, "sha": "d57a594", "message": "Pull Request successfully merged"]]
private func request(_ status: String, _ message: String = "", answered: Int = 202) -> JSON {
    ["status": .number(Double(answered)), "body": ["status": .string(status), "details": ["uuid": "5d6e-41a2", "message": .string(message)]]]
}
private func polled(_ status: String, _ message: String = "") -> JSON { request(status, message, answered: 200) }
private func refusal(_ status: Int, _ message: String) -> JSON { ["status": .number(Double(status)), "body": ["message": .string(message)]] }

private let lands: [String: JSON] = ["reads": [read(pullCard())], "write": merged]

/// Not done: the words on standard error, status 1, and nothing written.
@MainActor private func expectNo(_ done: ProcessOutput, _ words: String, _ desk: Desk, writes: Int = 0, _ what: String = "") {
    expectEqual(done.status, 1, "\(what) \(done.output)\(done.error)")
    expectEqual(done.output, "", "\(what) says nothing was done")
    expect(done.error.hasPrefix("github-act: not ") && done.error.contains(words), "\(what) \(done.error)")
    expectEqual(desk.writes.count, writes, "\(what) writes: \(desk.writes)")
}

/// It can't tell what became of the one call: status 2, and it says to read again.
@MainActor private func expectUnknown(_ done: ProcessOutput, _ words: String, _ desk: Desk, _ what: String = "") {
    expectEqual(done.status, 2, "\(what) \(done.output)\(done.error)")
    expectEqual(done.output, "", "\(what) claims nothing")
    expect(done.error.hasPrefix("github-act: can't tell ") && done.error.contains(words) && done.error.contains("Read the card again; don't send it again."),
           "\(what) \(done.error)")
    expectEqual(desk.writes.count, 1, "\(what) writes once: \(desk.writes)")
}

@MainActor let gitHubActTests = Suite("canvas-github: github-act merges and re-runs only as the app's verdict says, once", [
    test("a pull request in no stack merges at the verdict's commit and by its method, and the script says what it did") {
        try onDesk { desk in
            try desk.world(lands)
            let done = try desk.land()
            expectEqual(done.status, 0, done.error)
            expectEqual(done.output, "landed acme/shop#458 at 9c1d2ef (squash)\n")
            expectEqual(desk.writes, ["PUT repos/acme/shop/pulls/458/merge sha=\(sha) merge_method=squash"])
            expectEqual(desk.calls.map { $0["kind"]?.stringValue ?? "" }, ["read", "user", "write"], "the verdict, whose account, the merge")
            expectEqual(desk.calls("read").first?["words"], ["github", "--card", .string(pullCardID)])
            for call in desk.calls where call["kind"] != "read" {
                expect(call["words"]?.compactText.contains("\"--hostname\",\"github.com\"") == true, "every gh call names github.com: \(call.compactText)")
            }
        }
    },
    test("--board goes to canvas as it is") {
        try onDesk { desk in
            try desk.world(lands)
            expectEqual(try desk.act(["land", "--board", "~/Boards/shop one.canvasboard", "--card", pullCardID]).status, 0)
            expectEqual(desk.calls("read").first?["words"], ["github", "--card", .string(pullCardID), "--board", "~/Boards/shop one.canvasboard"])
        }
    },
    test("a stack's next merges by merge-async with its commit, method and action, and waits until GitHub says it's in") {
        try onDesk { desk in
            try desk.world(["reads": [read(stackCard())], "write": request("pending"), "polls": [polled("pending"), polled("merged")]])
            let done = try desk.land(stackCardID, environment: ["GITHUB_ACT_WAIT": "20"])
            expectEqual(done.status, 0, done.error)
            expectEqual(done.output, "landed acme/shop#450 at 9c1d2ef (squash)\n")
            expectEqual(desk.writes, ["PUT repos/acme/shop/pulls/450/merge-async sha=\(sha) merge_method=squash merge_action=default"])
            expectEqual(desk.calls("poll").compactMap { $0["path"]?.stringValue }, Array(repeating: "repos/acme/shop/pulls/450/merge-async/5d6e-41a2", count: 2))
        }
    },
    test("merge-async that answers at once, merged or put in the merge queue, says which") {
        for (state, says) in [("merged", "landed acme/shop#450 at 9c1d2ef (squash)"),
                              ("enqueued", "queued acme/shop#450 at 9c1d2ef (squash): it's in the merge queue, not merged yet")] {
            try onDesk { desk in
                try desk.world(["reads": [read(stackCard())], "write": request(state, answered: 200)])
                let done = try desk.land(stackCardID)
                expectEqual(done.status, 0, done.error)
                expectEqual(done.output, says + "\n")
                expectEqual(desk.writes.count, 1)
                expectEqual(desk.calls("poll").count, 0)
            }
        }
    },
    test("merge-async that fails in the background is not landed, with GitHub's words") {
        try onDesk { desk in
            try desk.world(["reads": [read(stackCard())], "write": request("pending"), "polls": [polled("failed", "Head branch was\nmodified")]])
            let done = try desk.land(stackCardID, environment: ["GITHUB_ACT_WAIT": "20"])
            expectNo(done, "GitHub didn't merge acme/shop#450: Head branch was modified", desk, writes: 1)
        }
    },
    test("merge-async that never ends is waited for so long, then it can't tell, and nothing is sent again") {
        try onDesk { desk in
            try desk.world(["reads": [read(stackCard())], "write": request("pending"), "polls": [polled("pending")]])
            let start = Date()
            expectUnknown(try desk.land(stackCardID, environment: ["GITHUB_ACT_WAIT": "1"]), "GitHub is still merging acme/shop#450", desk)
            expect(Date().timeIntervalSince(start) < 30, "its own limit, not the caller's")
            expect(desk.calls("poll").count >= 1)
        }
    },
    test("merge-async whose request is gone, or unreadable while asked about, or has no id to ask by, can't be told") {
        let cases: [(JSON, [JSON], String)] = [
            (request("pending"), [refusal(404, "Not Found")], "no longer has the request"),
            (request("pending"), [refusal(502, "Server Error"), ["silent": "error connecting to api.github.com"]], "still merging"),
            (["status": 202, "body": ["status": "pending", "details": ["uuid": "../../../x"]]], [], "doesn't say what became of it"),
            (["status": 202, "body": [:]], [], "doesn't say what became of it"),
        ]
        for (write, polls, words) in cases {
            try onDesk { desk in
                try desk.world(["reads": [read(stackCard())], "write": write, "polls": .array(polls)])
                expectUnknown(try desk.land(stackCardID, environment: ["GITHUB_ACT_WAIT": "1"]), words, desk, words)
            }
        }
    },
    test("a merge GitHub refuses is not done, with its status and words") {
        for (status, message) in [(405, "Pull Request is not mergeable"), (409, "Head branch was modified. Review and try the merge again."),
                                  (403, "Resource not accessible by personal access token"), (404, "Not Found"), (422, "Validation Failed")] {
            try onDesk { desk in
                try desk.world(["reads": [read(pullCard())], "write": refusal(status, message)])
                expectNo(try desk.land(), "GitHub refused (\(status)): \(message)", desk, writes: 1, "\(status)")
            }
        }
        for (status, message) in [(400, "Pull request is closed"), (403, "Forbidden"), (422, "Validation Failed")] {
            try onDesk { desk in
                try desk.world(["reads": [read(stackCard())], "write": refusal(status, message)])
                expectNo(try desk.land(stackCardID), "GitHub refused (\(status)): \(message)", desk, writes: 1, "merge-async \(status)")
                expectEqual(desk.calls("poll").count, 0)
            }
        }
    },
    test("merge-async with a merge of it already waiting can't be told: it may yet go in") {
        try onDesk { desk in
            try desk.world(["reads": [read(stackCard())], "write": ["status": 409, "body": ["status": "pending", "details": ["uuid": "0a-1b"]]]])
            expectUnknown(try desk.land(stackCardID), "already has a merge of acme/shop#450 waiting", desk)
            expectEqual(desk.calls("poll").count, 0, "another's request is not this one's")
        }
    },
    test("a merge with no answer, a fault of GitHub's, or gh killed can't be told") {
        let cases: [(String, JSON, String)] = [
            ("no answer", ["silent": "error connecting to api.github.com"], "GitHub didn't answer (error connecting"),
            ("a fault", refusal(502, "Server Error"), "GitHub answered 502: Server Error"), ("killed", ["die": true], "GitHub didn't answer"),
            ("a 200 that doesn't say merged", ["status": 200, "body": [:]], "GitHub answered 200"), ("a timeout", refusal(408, "Timeout"), "GitHub answered 408"),
        ]
        for (what, write, words) in cases {
            try onDesk { desk in
                try desk.world(["reads": [read(pullCard())], "write": write])
                expectUnknown(try desk.land(), words, desk, what)
            }
        }
    },
    test("cut off while GitHub is being asked, it says it can't tell and sends nothing again; cut off before, that nothing was sent") {
        try onDesk { desk in
            try desk.world(lands.merging(["cutOff": "write"]) { $1 })
            expectUnknown(try desk.land(), "cut off after asking GitHub", desk)
        }
        for kind in ["read", "user"] {
            try onDesk { desk in
                try desk.world(lands.merging(["cutOff": .string(kind)]) { $1 })
                expectNo(try desk.land(), "cut off, and nothing was sent", desk, "at the \(kind)")
            }
        }
    },
    test("a no of the app's is a no, with every reason it gives") {
        let cases: [(JSON, String)] = [(["no": "not allowed yet"], "not landed: not allowed yet"),
                                       (["no": ["#458 checks are running", "#458 sam asked for changes"]], "#458 checks are running; #458 sam asked for changes")]
        for (no, words) in cases {
            try onDesk { desk in
                try desk.world(["reads": [read(pullCard(land: no))]])
                expectNo(try desk.land(), words, desk)
                expectEqual(desk.calls("user").count, 0, "gh isn't asked for a no")
            }
        }
    },
    test("a verdict that is anything but exactly a yes is a no") {
        func changed(_ key: String, _ value: JSON?) -> JSON {
            var object = verdict().objectValue ?? [:]
            object[key] = value
            return .object(object)
        }
        var verdicts: [(String, JSON?)] = [
            ("no verdict", nil), ("true", true), ("a word", "yes"), ("empty", [:]), ("a yes and a no", changed("no", "draft")), ("a no of nothing", ["no": []]),
            ("a member more", changed("force", true)), ("no method", changed("method", nil)), ("no inStack", changed("inStack", nil)),
            ("a number as text", changed("number", "458")), ("a number that's a yes", changed("number", true)), ("a fraction", changed("number", 458.5)),
            ("another's number", changed("number", 431)), ("inStack as a word", changed("inStack", "no")), ("inStack as a number", changed("inStack", 0)),
            ("a stack's way on one alone", changed("inStack", true)), ("another method", changed("method", "octopus")),
            ("a method with words after", changed("method", "squash; merge")),
        ]
        for (what, commit) in [("a short commit", "9c1d2ef"), ("39 letters", String(sha.dropLast())), ("41 letters", sha + "a"), ("capitals", sha.uppercased()),
                               ("not letters of one", String(repeating: "z", count: 40)), ("a newline after", sha + "\n"), ("a command", "$(touch /tmp/never)")] {
            verdicts.append((what, changed("sha", .string(commit))))
        }
        for (what, verdict) in verdicts {
            try onDesk { desk in
                try desk.world(["reads": [read(pullCard(land: verdict))], "write": merged])
                expectNo(try desk.land(), "not landed: ", desk, what)
            }
        }
    },
    test("nothing is done on a read that isn't fresh, a card in trouble, a card that isn't there, or an answer that isn't the read") {
        let other: JSON = ["id": "#11111111", "kind": "pull-request", "name": "acme/shop#458", "land": verdict()]
        let troubled: JSON = ["id": .string(pullCardID), "kind": "pull-request", "name": "acme/shop#458", "trouble": "Not signed in", "land": verdict()]
        let cases: [(JSON, String)] = [
            (read(pullCard(), stale: true, trouble: "offline"), "isn't fresh: offline"),
            (["viewer": "zed", "cards": [pullCard()]], "isn't fresh"),
            (read(troubled), "the card says: Not signed in"),
            (read(other), "the board has no card \(pullCardID)"),
            (["viewer": "zed", "stale": false, "cards": [pullCard(), pullCard()]], "the board has no card"),
            (["viewer": "zed", "stale": false], "the board has no card"),
            (read(pullCard(), viewer: ""), "doesn't say whose account"),
            (["text": "not json"], "isn't the read"),
            (["fail": "no board is open"], "canvas: no board is open"),
        ]
        for (answer, words) in cases {
            try onDesk { desk in
                try desk.world(["reads": [answer], "write": merged])
                expectNo(try desk.land(), words, desk, words)
            }
        }
    },
    test("a card that isn't a pull request or a stack has nothing to land") {
        try onDesk { desk in
            try desk.world(["reads": [read(repositoryCard)]])
            expectNo(try desk.land(repoCardID), "nothing to land", desk)
        }
    },
    test("it acts only as the account the app reads GitHub as, whatever GH_TOKEN says") {
        try onDesk { desk in
            try desk.world(lands.merging(["tokenLogin": "mallory"]) { $1 })
            expectNo(try desk.land(environment: ["GH_TOKEN": "a-stand-ins-word"]), "gh acts as mallory (GH_TOKEN is set), and the app reads GitHub as zed", desk)
            expect(!(try desk.land(environment: ["GH_TOKEN": "a-stand-ins-word"])).error.contains("a-stand-ins-word"), "the token is never said")
        }
        try onDesk { desk in
            try desk.world(lands.merging(["login": "mallory"]) { $1 })
            expectNo(try desk.land(), "gh acts as mallory, and", desk)
        }
        try onDesk { desk in
            try desk.world(lands.merging(["login": "Zed"]) { $1 })
            expectEqual(try desk.land().status, 0, "GitHub's names are the same in any case")
        }
    },
    test("with GH_HOST set to anything but github.com it asks nothing of anyone") {
        try onDesk { desk in
            try desk.world(lands)
            expectNo(try desk.land(environment: ["GH_HOST": "github.example.com"]), "GH_HOST is github.example.com", desk)
            expectEqual(desk.calls.count, 0)
            expectEqual(try desk.land(environment: ["GH_HOST": "github.com"]).status, 0)
        }
    },
    test("each run asks again: a verdict that was yes and is now no writes nothing more, and a commit that moved is the one sent") {
        try onDesk { desk in
            try desk.world(["reads": [read(pullCard()), read(pullCard(land: ["no": "#458 has new commits since they said yes"]))], "write": merged])
            expectEqual(try desk.land().status, 0)
            expectNo(try desk.land(), "new commits since they said yes", desk, writes: 1)
        }
        try onDesk { desk in
            try desk.world(["reads": [read(pullCard(land: ["no": "#458 checks are running"])), read(pullCard(land: verdict(commit: movedTo, method: "rebase")))],
                            "write": merged])
            expectNo(try desk.land(), "checks are running", desk)
            expectEqual(try desk.land().output, "landed acme/shop#458 at d161700 (rebase)\n")
            expectEqual(desk.writes, ["PUT repos/acme/shop/pulls/458/merge sha=\(movedTo) merge_method=rebase"])
        }
    },
    test("a name with quotes or a command in it is never sent, and nothing in one is ever run") {
        try onDesk { desk in
            let never = desk.folder.appendingPathComponent("never").path
            for name in ["acme/shop$(touch \(never))#458", "acme/shop\"#458", "acme/`touch \(never)`#458", "acme/..#458", "acme/shop/merge?x=#458",
                         "acme/shop#458\n", "; touch \(never)"] {
                try desk.world(["reads": [read(pullCard(name: name))], "write": merged])
                expectNo(try desk.land(), "isn't about this card", desk, name)
            }
            let check = "e2e \"$(id)\" 'x'; `id`"   // short: a check's name is cut at 200 letters
            try desk.world(["reads": [read(pullCard(failed: [failed(check, job: 9217, rerun: true)]))], "write": ["status": 201, "body": [:]]])
            let done = try desk.rerun()
            expectEqual(done.status, 0, done.error)
            expectEqual(done.output, "re-running \(check) on acme/shop#458 at 9c1d2ef\n", "a check's name is said as it is")
            expectEqual(desk.writes, ["POST repos/acme/shop/actions/jobs/9217/rerun"])
            expect(!FileManager.default.fileExists(atPath: never), "nothing was run")
        }
    },
    test("words that aren't exactly one of the two commands do nothing at all") {
        try onDesk { desk in
            try desk.world(lands)
            let card = pullCardID
            for words in [[], ["merge", "--card", card], ["land"], ["land", "--card"], ["land", card], ["land", "--card", card, "--force"],
                          ["land", "--card", card, "--card", card], ["land", "--card", card, "--sha", sha], ["land", "--card", card, "--job", "1"],
                          ["land", "--card", "$(id)"], ["land", "--card", card, "--board", "--json"], ["rerun", "--card", card],
                          ["rerun", "--card", card, "--job", "9217;id"], ["rerun", "--card", card, "--job", "-1"], ["rerun", "--job", "9217"]] {
                let done = try desk.act(words)
                expectEqual(done.status, 1, "\(words): \(done.error)")
                expect(done.error.hasPrefix("usage: github-act"), "\(words): \(done.error)")
            }
            expectEqual(desk.calls.count, 0)
        }
    },
    test("a failed job the read says may be re-run is run again, on a pull request's card or a row of a stack's") {
        try onDesk { desk in
            try desk.world(["reads": [read(stackCard(failedOn451: [failed("e2e", job: 9559, rerun: true)]))], "write": ["status": 201, "body": [:]]])
            let done = try desk.rerun(9559, card: stackCardID)
            expectEqual(done.status, 0, done.error)
            expectEqual(done.output, "re-running e2e on acme/shop#451 at 9c1d2ef\n")
            expectEqual(desk.writes, ["POST repos/acme/shop/actions/jobs/9559/rerun"])
        }
    },
    test("a job that may not be re-run, isn't a failed one of the card's, or is a repository's, isn't") {
        let cases: [(String, JSON, Int, String, String)] = [
            ("the app's no", pullCard(failed: [failed("e2e", job: 9217, rerun: ["no": "already re-run once"])]), 9217, pullCardID, "already re-run once"),
            ("a yes as a word", pullCard(failed: [failed("e2e", job: 9217, rerun: "true")]), 9217, pullCardID, "the app gives no yes"),
            ("a yes as a number", pullCard(failed: [failed("e2e", job: 9217, rerun: 1)]), 9217, pullCardID, "the app gives no yes"),
            ("no word on it", pullCard(failed: [["name": "e2e", "job": 9217]]), 9217, pullCardID, "the app gives no yes"),
            ("another job", pullCard(failed: [failed("e2e", job: 9217, rerun: true)]), 9218, pullCardID, "job 9218 isn't a failed check on this card"),
            ("nothing failed", pullCard(), 9217, pullCardID, "isn't a failed check"),
            ("twice", pullCard(failed: [failed("e2e", job: 9217, rerun: true), failed("unit", job: 9217, rerun: true)]), 9217, pullCardID, "not re-run: "),
            ("a repository's", repositoryCard, 9917, repoCardID, "only a pull request's own checks"),
        ]
        for (what, card, job, id, words) in cases {
            try onDesk { desk in
                try desk.world(["reads": [read(card)], "write": ["status": 201, "body": [:]]])
                expectNo(try desk.rerun(job, card: id), words, desk, what)
            }
        }
    },
    test("a re-run GitHub refuses is not done, and one with no answer can't be told") {
        let card = pullCard(failed: [failed("e2e", job: 9217, rerun: true)])
        try onDesk { desk in
            try desk.world(["reads": [read(card)], "write": refusal(403, "This workflow is already running")])
            expectNo(try desk.rerun(), "GitHub refused (403): This workflow is already running", desk, writes: 1)
        }
        try onDesk { desk in
            try desk.world(["reads": [read(card)], "write": ["silent": "error connecting"]])
            expectUnknown(try desk.rerun(), "GitHub didn't answer (error connecting", desk)
        }
    },
])
