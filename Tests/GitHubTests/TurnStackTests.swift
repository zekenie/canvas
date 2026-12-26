import Foundation
import GitHub
import TestKit

private let logins = ["acme/shop#447", "acme/shop#450", "acme/shop#451", "acme/shop#452"]

/// A forced push `seconds` after the lower ones merged.
private func push(_ before: String, _ after: String, by: String = "zed", seconds: Double = 7, merged: Date = .ago(hours: 1)) -> Push {
    Push(by: by, at: merged.addingTimeInterval(seconds), before: commit(before), after: commit(after))
}

private func pushedAlone(_ pushes: [Push], head: String = "ccccccc", in facts: StackFacts? = stack(logins, merged: 2), from: String = "aaaaaaa") -> Bool {
    let row = pull("acme/shop#451") { $0.head = commit(head); $0.pushes = pushes }
    return TurnRule.onlyGitHubPushed(from: commit(from), to: row, in: facts)
}

@MainActor let turnStackTests = Suite("Turn in a stack", [
    test("a push GitHub makes as a lower one merges is no push, one after another too") {
        // #447 went in half an hour before #450.
        var facts = stack(logins, merged: 2)
        facts.rows[0].mergedAt = .ago(minutes: 90)
        expect(pushedAlone([], head: "aaaaaaa"))
        expect(pushedAlone([push("aaaaaaa", "ccccccc")]))
        expect(pushedAlone([push("aaaaaaa", "bbbbbbb", merged: .ago(minutes: 90)), push("bbbbbbb", "ccccccc", seconds: 40)], in: facts))
        expect(pushedAlone([push("aaaaaaa", "ccccccc", by: "Zed", seconds: 59)]))
    },
    test("any other push is a push") {
        expect(!pushedAlone([]))
        expect(!pushedAlone([push("aaaaaaa", "ccccccc", by: "lena")]))
        expect(!pushedAlone([push("aaaaaaa", "ccccccc", seconds: 61)]))
        expect(!pushedAlone([push("aaaaaaa", "ccccccc", seconds: -30)]))
        // Somebody's before GitHub's, after it, and between two.
        expect(!pushedAlone([push("bbbbbbb", "ccccccc")]))
        expect(!pushedAlone([push("aaaaaaa", "bbbbbbb")]))
        expect(!pushedAlone([push("aaaaaaa", "bbbbbbb"), push("bbbbbbb", "ccccccc", by: "lena")]))
        expect(!pushedAlone([push("aaaaaaa", "bbbbbbb"), push("ddddddd", "ccccccc")]))
    },
    test("GitHub pushes once for all that merged together below: the next one by whoever merged is their own") {
        expect(!pushedAlone([push("aaaaaaa", "bbbbbbb"), push("bbbbbbb", "ccccccc", seconds: 40)]))
        let one = stack(["acme/shop#450", "acme/shop#451"], merged: 1)
        expect(pushedAlone([push("aaaaaaa", "ccccccc")], in: one))
        expect(!pushedAlone([push("aaaaaaa", "bbbbbbb"), push("bbbbbbb", "ccccccc", seconds: 40)], in: one))
        // GitHub's own was before what's asked about, and theirs came after.
        expect(!pushedAlone([push("ddddddd", "aaaaaaa"), push("aaaaaaa", "ccccccc", seconds: 40)], in: one))
        expect(!pushedAlone([push("aaaaaaa", "bbbbbbb"), push("bbbbbbb", "ddddddd", seconds: 20), push("ddddddd", "ccccccc", seconds: 40)]))
    },
    test("only a stack GitHub knows is pushed for anybody, and only by what merged below") {
        expect(!pushedAlone([push("aaaaaaa", "ccccccc")], in: nil))
        expect(!pushedAlone([push("aaaaaaa", "ccccccc")], in: stack(logins, merged: 2, number: nil)))
        expect(!pushedAlone([push("aaaaaaa", "ccccccc")], in: stack(logins)))
        expect(!pushedAlone([push("aaaaaaa", "ccccccc")], in: stack(["acme/shop#451", "acme/shop#447"], merged: 0)))
    },
    test("a restack after your review is not news") {
        let row = pull("acme/shop#451") { pull in
            pull.head = commit("ccccccc")
            pull.pushes = [push("9c1d2ef", "ccccccc")]
            pull.myReview = review("zed", .approved)
        }
        expectEqual(TurnRule.turn(of: row, viewer: "zed", in: stack(logins, merged: 2)).words, "You approved")
        expectEqual(TurnRule.turn(of: row, viewer: "zed").reason, .pushedSinceYourReview)
    },
    test("ready above the next to merge says after which, and isn't yours yet") {
        let third = readyPull("acme/shop#451")
        let facts = stack(logins, merged: 1)
        expectEqual(TurnRule.turn(of: third, viewer: "zed", in: facts), Turn(.theirs, .approvedAfter, "Approved, after #450", since: .ago(hours: 2)))
        // The next to merge itself is ready.
        expectEqual(TurnRule.turn(of: readyPull("acme/shop#450"), viewer: "zed", in: facts).reason, .ready)
        // GitHub calls one above blocked, or hasn't worked it out: approved is still what it is.
        var blocked = third
        blocked.mergeState = .blocked
        expectEqual(TurnRule.turn(of: blocked, viewer: "zed", in: facts).words, "Approved, after #450")
        blocked.mergeState = .unknown
        expectEqual(TurnRule.turn(of: blocked, viewer: "zed", in: facts).words, "Approved, after #450")
        var unreviewed = third
        unreviewed.decision = nil
        unreviewed.reviews = []
        expectEqual(TurnRule.turn(of: unreviewed, viewer: "zed", in: facts).words, "Ready, after #450")
    },
    test("what is in the way of one above is still said") {
        var third = readyPull("acme/shop#451")
        third.checks = Checks(with(.failed, "migrations"))
        expectEqual(TurnRule.turn(of: third, viewer: "zed", in: stack(logins, merged: 1)).words, "migrations failed")
    },
])
