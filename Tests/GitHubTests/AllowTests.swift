import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Foundation
import GitHub
import Selection
import TestKit

private let green = ["yes #450"]

extension Agents {
    /// The login stack, said yes to, its verdict a yes.
    fileprivate func allowedLogin() throws -> ShapeID {
        let id = loginStack()
        try allowLogin(id)
        expectEqual(try land(id), green)
        return id
    }

    /// Changes what GitHub says of one of its pull requests, and lets a minute go by.
    fileprivate func change(_ text: String, _ change: (inout PullFacts) -> Void) {
        github.change(name(text), change)
        clock.advance(120)
    }
}

/// A test of the login stack, allowed, then one thing changed on GitHub: what the verdict then says, among its reasons.
@MainActor private func refused(_ reason: String, after change: (Agents) -> Void, file: StaticString = #fileID, line: UInt = #line) throws {
    let a = try Agents()
    let id = try a.allowedLogin()
    change(a)
    let no = try a.land(id)
    expect(no.contains(reason), "\(no) should say \(reason)", file: file, line: line)
    expect(no != green, "\(no)", file: file, line: line)
}

@MainActor let allowTests = Suite("canvas github allow", [
    test("nothing may be landed until they're asked; no and pause are each their own no, and a yes lifts either") {
        let a = try Agents()
        let id = a.loginStack(), card = Agents.id(id)
        expectEqual(try a.land(id), ["not allowed yet"])
        expectEqual(try a.answer("github allow land", "--card", card, "--no"), ["card": .string(card), "mayLand": "no"])
        expectEqual(try a.land(id), ["the person said no"])
        expectEqual(try a.answer("github allow land", "--card", card, "--pause"), ["card": .string(card), "mayLand": "paused"])
        expectEqual(try a.land(id), ["paused until you say yes again"])
        let yes = try a.answer("github allow land", "--card", card, "--at", "450@9c1d2ef 451@9c1d2ef")
        expectEqual(yes, ["card": .string(card), "mayLand": "yes", "commits": ["#450 at 9c1d2ef", "#451 at 9c1d2ef"]])
        let land = try require(try a.shown(id)["land"])
        expectEqual(land, ["number": 450, "sha": .string(commit("9c1d2ef")), "method": "squash", "inStack": true])
    },
    test("a yes taken back between two reads is gone at the second") {
        let a = try Agents()
        let id = try a.allowedLogin()
        expectEqual(try a.answer("github allow land", "--card", Agents.id(id), "--forget")["mayLand"], "never asked")
        expectEqual(try a.land(id), ["not allowed yet"])
        expectEqual(a.hub.answers.all().count, 0)
    },
    test("--at is refused when a commit moved, a row was added or left out, or what it names isn't open here") {
        let a = try Agents()
        let id = a.loginStack(), card = Agents.id(id)
        @MainActor func refusal(_ at: String) throws -> String { try a.refusal("github allow land", "--card", card, "--at", at) }
        expect(try refusal("450@03be7a1 451@9c1d2ef").hasPrefix("changed_since: #450 has moved: it's 450@9c1d2ef"))
        expect(try refusal("450@9c1d2ef").hasPrefix("changed_since: #451 was left out"))
        expect(try refusal("447@9c1d2ef 450@9c1d2ef 451@9c1d2ef").hasPrefix("changed_since: #447"))
        expect(try refusal("450@9c1d2ef 451@9c1d2ef 460@9c1d2ef").hasPrefix("changed_since: #460"))
        expect(try refusal("450 451").hasPrefix("invalid_value"))
        expect(try refusal("9c1d2ef").hasPrefix("invalid_value"))
        expect(try a.refusal("github allow land", "--card", card).hasPrefix("invalid_value"))
        expect(try a.refusal("github allow land", "--card", card, "--no", "--pause").hasPrefix("invalid_value"))
        expectEqual(a.hub.answers.all().count, 0)
        expectEqual(try a.land(id), ["not allowed yet"])
    },
    test("a commit pushed after the yes ends it") {
        try refused("#450 has new commits since they said yes") { $0.change("acme/shop#450") { $0.head = commit("03be7a1") } }
        // On a row above the next one the next still lands; it's refused when its turn comes.
        let a = try Agents()
        let id = try a.allowedLogin()
        a.change("acme/shop#451") { $0.head = commit("03be7a1") }
        expectEqual(try a.land(id), green)
        a.change("acme/shop#450") { $0.state = .merged }
        let facts = stack(["acme/shop#447", "acme/shop#450", "acme/shop#451"], merged: 2)
        a.change("acme/shop#447") { $0.stack = facts }
        a.change("acme/shop#451") { $0.stack = facts }
        a.change("acme/shop#450") { $0.stack = facts }
        let no = try a.land(id)
        expect(no.contains("#451 has new commits since they said yes"), "\(no)")
    },
    test("a row added after the yes, at the next place, was not there when they said yes") {
        let a = try Agents()
        let id = try a.allowedLogin()
        let facts = stack(["acme/shop#447", "acme/shop#449", "acme/shop#450", "acme/shop#451"], merged: 1)
        for text in ["acme/shop#447", "acme/shop#450", "acme/shop#451"] { a.change(text) { $0.stack = facts } }
        var added = readyPull("acme/shop#449")
        added.stack = facts
        a.github.put(added)
        a.clock.advance(120)
        let no = try a.land(id)
        expect(no.contains("#449 was not there when they said yes"), "\(no)")
    },
    test("a stack changed under the yes is a no: another base, made by hand, or the pull request out of it") {
        try refused("#450 goes into release, not main") { $0.change("acme/shop#450") { $0.base = "release" } }
        let a = try Agents()
        let id = try a.allowedLogin()
        for text in ["acme/shop#447", "acme/shop#450", "acme/shop#451"] { a.change(text) { $0.stack = nil } }
        let no = try a.land(id)
        expect(no != green, "\(no)")
        let said = try a.refusal("github allow land", "--card", Agents.id(id), "--at", "450@9c1d2ef 451@9c1d2ef")
        expect(said.hasPrefix("changed_since") || said.hasPrefix("invalid_value") || said.hasPrefix("stale"), said)
    },
    test("a whole stack sent to another branch after the yes is a no, until they say yes to that") {
        let a = try Agents()
        let id = try a.allowedLogin()
        a.github.branches["acme/shop/release"] = BranchFacts(name: "release", head: commit("6b0a3f1"), headAt: .ago(hours: 3))
        var facts = stack(["acme/shop#447", "acme/shop#450", "acme/shop#451"], merged: 1)
        facts.base = "release"
        for text in ["acme/shop#447", "acme/shop#450", "acme/shop#451"] { a.change(text) { $0.stack = facts; $0.base = "release" } }
        expectEqual(try a.land(id), ["#450 goes into release, not main as when they said yes"])
        expectEqual(try a.allowances(id).first, "Land When Green")
        try a.allowLogin(id)
        expectEqual(try a.land(id), green)
    },
    test("somebody else's pull request can't be said yes to") {
        let a = try Agents()
        a.github.put(pull("acme/shop#431") { $0.decision = .approved })
        let id = a.card("acme/shop#431"), card = Agents.id(id)
        let said = try a.refusal("github allow land", "--card", card, "--at", "431@9c1d2ef")
        expect(said.hasPrefix("invalid_value: #431 isn't yours"), said)
        expectEqual(a.hub.answers.all().count, 0)
    },
    test("nothing stale is a yes, and nothing stale can be said yes to") {
        let a = try Agents()
        let id = try a.allowedLogin(), card = Agents.id(id)
        a.clock.advance(1000)
        a.github.trouble = .offline
        let no = try a.land(id)
        expect(no.contains("what's known of #450 isn't fresh"), "\(no)")
        expect(try a.refusal("github allow land", "--card", card, "--at", "450@9c1d2ef 451@9c1d2ef").hasPrefix("stale"))
        // Their own no needs nothing from GitHub.
        expectEqual(try a.answer("github allow land", "--card", card, "--no")["mayLand"], "no")
    },
    test("a red main is a no, and so is a failed check, a draft and a request for changes") {
        try refused("main is failing") { a in
            let red = Checks(with(.failed, "e2e"))
            a.github.branches["acme/shop/main"] = BranchFacts(name: "main", head: commit("6b0a3f1"), headAt: .ago(hours: 1), checks: red)
            a.clock.advance(1000)
        }
        try refused("#450 e2e failed") { $0.change("acme/shop#450") { $0.checks = Checks(with(.failed, "e2e")) } }
        try refused("#450 is a draft") { $0.change("acme/shop#450") { $0.isDraft = true } }
        try refused("#450 lena asked for changes") { $0.change("acme/shop#450") { $0.reviews = [review("lena", .changesRequested)] } }
    },
    test("a yes is one account's: signed in as another, nothing is allowed") {
        let a = try Agents()
        let id = try a.allowedLogin()
        a.github.login = "amy"
        a.clock.advance(1000)
        let no = try a.land(id)
        expect(no.contains("not allowed yet") && no.contains("#450 isn't yours"), "\(no)")
    },
    test("a yes is one board file's: the same stack on another file's board was never asked") {
        let a = try Agents()
        _ = try a.allowedLogin()
        let other = try Agents(folder: a.folder)
        let id = other.loginStack()
        expectEqual(try other.land(id), ["not allowed yet"])
    },
    test("two cards of one stack answer together: a yes on one counts on both, and a no or a pause on either stops both") {
        let a = try Agents()
        let first = a.loginStack(), second = a.stackCard("acme/shop#450")
        try a.allowLogin(first)
        expectEqual(try a.land(first), green)
        expectEqual(try a.land(second), green)
        for (flag, said) in [("--pause", "paused until you say yes again"), ("--no", "the person said no")] {
            try a.answer("github allow land", "--card", Agents.id(second), flag)
            expectEqual(try a.land(first), [said], "\(flag)")
            expectEqual(try a.land(second), [said], "\(flag)")
            try a.allowLogin(first)
            expectEqual(try a.land(second), green, "\(flag)")
        }
        try a.answer("github allow land", "--card", Agents.id(second), "--forget")
        expectEqual(try a.land(first), ["not allowed yet"])
    },
    test("a pull request's card in a stack can't be said yes to, a repository's has nothing to merge, and a stack made by hand is refused") {
        let a = try Agents()
        a.loginStack()
        a.github.put(shop())
        let row = a.card("acme/shop#450"), repository = a.repositoryCard("acme/shop")
        expect(try a.refusal("github allow land", "--card", Agents.id(row), "--at", "450@9c1d2ef").hasPrefix("invalid_value: #450 is in a stack"))
        expect(try a.refusal("github allow land", "--card", Agents.id(repository), "--no").hasPrefix("invalid_value"))
        let b = try Agents()
        let hand = stack(["acme/shop#450", "acme/shop#451"], number: nil)
        var lower = readyPull("acme/shop#450"), upper = readyPull("acme/shop#451")
        (lower.stack, upper.stack) = (hand, hand)
        b.github.put([lower, upper])
        let made = b.stackCard("acme/shop#450")
        let said = try b.refusal("github allow land", "--card", Agents.id(made), "--at", "450@9c1d2ef 451@9c1d2ef")
        expect(said.hasPrefix("invalid_value: this stack was made by hand"), said)
        expect(try b.land(made).contains("this stack was made by hand"))
    },
    test("a pull request alone is said yes to by its own card, and lands with the repository's method") {
        let a = try Agents()
        a.github.put(readyPull())
        let id = a.card("acme/shop#458")
        try a.answer("github allow land", "--card", Agents.id(id), "--at", "458@9c1d2ef;9217")
        expectEqual(try require(try a.shown(id)["land"]), ["number": 458, "sha": .string(commit("9c1d2ef")), "method": "squash", "inStack": false])
    },
    test("without knowing whose account this is, no answer is kept") {
        let a = try Agents()
        a.github.trouble = .signedOut
        let id = a.card("acme/shop#458")
        expect(try a.refusal("github allow land", "--card", Agents.id(id), "--no").hasPrefix("unavailable"))
        expect(try a.refusal("github allow rerun").hasPrefix("unavailable"))
        expectEqual(a.hub.answers.all().count, 0)
    },
    test("a re-run is theirs to give, for the board or one repository, and counts on a teammate's pull request") {
        let a = try Agents()
        a.github.put(pull("acme/shop#431") { $0.checks = Checks(with(.failed, "e2e")) })
        let id = a.card("acme/shop#431")
        @MainActor func rerun() throws -> JSON? {
            let card: JSON = try a.shown(id)
            return card["checks"]?["failed"]?.arrayValue?.first?["rerun"]
        }
        expectEqual(try rerun(), ["no": "never asked"])
        expectEqual(try a.answer("github allow rerun"), ["mayRerun": ["acme/shop": "yes"]])
        expectEqual(try rerun(), true)
        expectEqual(try a.answer("github allow rerun", "--pause"), ["mayRerun": ["acme/shop": "paused"]])
        expectEqual(try rerun(), ["no": "paused until you say yes again"])
        expectEqual(try a.answer("github allow rerun", "--no"), ["mayRerun": ["acme/shop": "no"]])
        expectEqual(try rerun(), ["no": "the person said no"])
        expectEqual(try a.answer("github allow rerun", "--forget"), ["mayRerun": ["acme/shop": "never asked"]])
        expectEqual(try a.answer("github allow rerun", "--repo", "acme/shop"), ["mayRerun": ["acme/shop": "yes"]])
        expectEqual(try rerun(), true)
        // A second try is never run a third time.
        a.change("acme/shop#431") { $0.checks = Checks(with(.failed, "e2e").map { var check = $0; check.attempt = 2; return check }) }
        expectEqual(try rerun(), ["no": "already re-run once"])
        expect(try a.refusal("github allow rerun", "--repo", "acme").hasPrefix("invalid_value"))
        expect(try a.refusal("github allow rerun", "--no", "--forget").hasPrefix("invalid_value"))
    },
])
