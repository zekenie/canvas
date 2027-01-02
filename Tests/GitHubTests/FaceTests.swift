import Foundation
import GitHub
import TestKit

private let british = Locale(identifier: "en_GB")
private let london = TimeZone(identifier: "Europe/London")!

private func face(_ pull: PullFacts, viewer: String? = "zed", noticed: Noticed = Noticed(), in stack: StackFacts? = nil, says: String? = nil) -> CardFace {
    Faces.pull(pull.name, headline: "", .facts(pull, asOf: nil), viewer: viewer, noticed: noticed, in: stack, says: says, now: acmeNow, locale: british,
               timeZone: london)
}

private func face(_ known: Known<PullFacts>, headline: String = "Add refunds to orders") -> CardFace {
    Faces.pull(name("acme/shop#431"), headline: headline, known, viewer: "zed", now: acmeNow, locale: british, timeZone: london)
}

/// The line under the turn.
private func second(_ pull: PullFacts, noticed: Noticed = Noticed()) -> CardFace.Line? {
    let lines = face(pull, noticed: noticed).lines
    return lines.count == 3 ? lines[1] : nil
}

@MainActor let faceTests = Suite("Faces of pull requests", [
    test("how long ago, in the pictures' forms") {
        func age(_ seconds: Double) -> String { Faces.age(acmeNow.addingTimeInterval(-seconds), now: acmeNow) }
        expectEqual([-60, 0, 59, 60, 40 * 60, 3600, 7200, 86399].map(age), ["now", "now", "now", "1 min", "40 min", "1 hour", "2 hours", "23 hours"])
        expectEqual([1.0, 3, 13, 14, 20, 21, 62, 63, 364, 365, 800].map { age($0 * 86400) },
                    ["1 day", "3 days", "13 days", "2 weeks", "2 weeks", "3 weeks", "8 weeks", "2 months", "12 months", "1 year", "2 years"])
    },
    test("as of says the time, with the day once it isn't today's, in the person's locale and time zone") {
        func asOf(_ date: Date) -> String { Faces.asOf(date, now: acmeNow, locale: british, timeZone: london) }
        expectEqual(asOf(.ago(hours: 2)), "as of 11:20")
        expectEqual(asOf(.ago(days: 1)), "as of Tue 13:20")
        expectEqual(asOf(.ago(days: 9)), "as of 30 Nov 13:20")
        expectEqual(Faces.asOf(.ago(hours: 2), now: acmeNow, locale: british, timeZone: TimeZone(identifier: "Europe/Paris")!), "as of 12:20")
        func american(_ date: Date) -> String { Faces.asOf(date, now: acmeNow, locale: Locale(identifier: "en_US"), timeZone: london) }
        expectEqual(american(.ago(hours: 2)), "as of 11:20", "the only 11:20 there has been today")
        expect(american(.ago(hours: 13)).hasPrefix("as of 12:20") && american(.ago(hours: 13)).hasSuffix("AM"))
    },
    test("whose turn with its mark and age, the checks, then who, which, how much is said and how big") {
        let pull = pull("acme/shop#431") { pull in
            pull.asked = [ask("zed", at: .ago(days: 2))]
            pull.additions = 836
            pull.deletions = 1904
            pull.comments = 2
        }
        let face = face(pull, says: "#440 already used migration 0142")
        expectEqual(face.title, "Add refunds to orders")
        expect(face.isYours)
        expectEqual(face.head, commit("9c1d2ef"))
        expectEqual(face.says, "#440 already used migration 0142")
        expectEqual(face.lines, [
            CardFace.Line(.yourTurn, "Waiting on you", trailing: "2 days"),
            CardFace.Line(.passed, "24 checks passed"),
            CardFace.Line(nil, "priya #431", trailing: "+836 \u{2212}1,904", isQuiet: true, comments: 2),
        ])
    },
    test("your own is by you, and somebody else's turn isn't yours") {
        let face = face(pull("acme/shop#458", by: "zed") { $0.asked = [ask("sam", at: .ago(hours: 20))] })
        expect(!face.isYours)
        expectEqual(face.lines.first, CardFace.Line(nil, "Waiting on sam", trailing: "20 hours"))
        expectEqual(face.lines.last, CardFace.Line(nil, "you #458", trailing: "+29 \u{2212}1", isQuiet: true))
    },
    test("the second line says the worst the first doesn't") {
        let conflicted = pull("acme/shop#431") { $0.mergeable = .conflicting; $0.checks = Checks(with(.failed, "e2e")) }
        expectEqual(second(conflicted), CardFace.Line(.failed, "e2e failed", trailing: "1 of 24"))
        var own = conflicted
        own.author = Person("zed")
        expectEqual(face(own).lines[0].words, "e2e failed")
        expectEqual(second(own), CardFace.Line(.conflicts, "Conflicts with main"))
        own.mergeable = .yes
        expectEqual(second(own), CardFace.Line(.passed, "23 of 24 passed"))
        own.mergeState = .behind
        expectEqual(second(own), CardFace.Line(.behind, "Behind main"))
        expectEqual(second(pull("acme/shop#431") { $0.mergeState = .behind }), CardFace.Line(.behind, "Behind main"))
    },
    test("running checks are counted, once") {
        let running = with(.running, "unit", "e2e", "build")
        let waiting = pull("acme/shop#458", by: "zed") { $0.asked = [ask("sam")]; $0.checks = Checks(running) }
        expectEqual(second(waiting), CardFace.Line(.running, "Checks running", trailing: "21 of 24"))
        let alone = pull("acme/shop#458", by: "zed") { $0.checks = Checks(running) }
        expectEqual(face(alone).lines[0].words, "Checks running")
        expectEqual(second(alone), CardFace.Line(.running, "21 of 24 passed"))
        let unlisted = pull("acme/shop#458", by: "zed") { $0.checks = Checks(passing(), unlisted: 1) }
        expectEqual(face(unlisted).lines[0].words, "Checks running")
        expectEqual(second(unlisted), CardFace.Line(.running, "24 of 25 passed"))
        let waits = pull("acme/shop#431") { $0.checks = Checks(passing(2), waitsSince: .ago(hours: 1)) }
        expectEqual(second(waits), CardFace.Line(.running, "Checks waiting for approval"))
    },
    test("a check that passed only when run again says so, by this Mac's sight of it or by its try") {
        var again = pull("acme/shop#431")
        let e2e = Noticed(failedHere: ["e2e": 8000], head: commit("9c1d2ef"))
        expectEqual(second(again, noticed: e2e)?.words, "24 passed, e2e on the second try")
        // Seen on another commit, it says nothing of this one.
        expectEqual(second(again, noticed: Noticed(failedHere: ["e2e": 8000], head: commit("1111111")))?.words, "24 checks passed")
        again.checks.all[4].attempt = 2
        expectEqual(second(again)?.words, "24 passed, e2e on the second try")
        again.checks.all[0].attempt = 2
        expectEqual(second(again)?.words, "24 passed, 2 on the second try")
        again.checks.all[0].attempt = 1
        again.checks.all[4].attempt = 3
        expectEqual(second(again)?.words, "24 passed, e2e on try 3")
    },
    test("two workflows with a check of one name: only the one that was run again is on its second try") {
        let build = Noticed(failedHere: ["build": 9217], head: commit("9c1d2ef"))
        let other = Check("build", .passed, job: 9300, run: 930, event: "pull_request", attempt: 1)
        let first = pull("acme/shop#431") { $0.checks = Checks(with(.passed, "build", job: 9400) + [other]) }
        expectEqual(second(first, noticed: build)?.words, "25 checks passed")
        let again = pull("acme/shop#431") { $0.checks = first.checks; $0.checks.all[5].attempt = 2 }
        expectEqual(second(again, noticed: build)?.words, "25 passed, build on the second try")
    },
    test("no checks is no line rather than a claim, nor are more than can be seen counted as passed") {
        for checks in [Checks(), Checks([Check("e2e", .skipped)]), Checks(passing(3), isCut: true)] {
            let face = face(pull("acme/shop#431") { $0.checks = checks })
            expectEqual(face.lines.count, 2)
        }
        expectEqual(second(pull("acme/shop#431") { $0.checks = Checks(passing(1)) })?.words, "1 check passed")
    },
    test("merged says into which branch, and when; closed says no checks") {
        let merged = face(pull("acme/shop#436") { $0.state = .merged; $0.mergedAt = .ago(days: 1) })
        expect(!merged.isYours)
        expectEqual(Array(merged.lines.prefix(2)), [CardFace.Line(.merged, "Merged", trailing: "yesterday"), CardFace.Line(.branch, "into main")])
        let closed = face(pull("acme/shop#436") { $0.state = .closed; $0.closedAt = .ago(hours: 2) })
        expectEqual(closed.lines.map(\.words), ["Closed", "priya #436"])
        expectEqual(closed.lines[0].trailing, "2 hours")
    },
    test("with nobody known as the viewer it says facts and no you") {
        let unknown = face(readyPull(), viewer: nil)
        expect(!unknown.isYours)
        expectEqual(unknown.lines.map(\.words), ["24 checks passed", "zed #458"])
        expectEqual(face(pull("acme/shop#431") { $0.isDraft = true }, viewer: nil).lines.first?.words, "Draft")
    },
    test("never asked before, it shows the headline and bars") {
        expectEqual(face(.waiting), CardFace(title: "Add refunds to orders", isWaiting: true))
        expectEqual(face(.waiting, headline: ""), CardFace(isWaiting: true))
    },
    test("facts that aren't fresh are the person's turn still, and say from when, where the age was") {
        let asked = pull("acme/shop#431") { $0.asked = [ask("zed")] }
        let stale = face(.facts(asked, asOf: .ago(hours: 2)))
        expect(stale.isYours)
        expectEqual(stale.lines[0], CardFace.Line(.yourTurn, "Waiting on you", trailing: "as of 11:20"))
        let offline = face(.trouble(.offline, last: asked))
        expect(offline.isYours)
        expectEqual(offline.lines[0].trailing, "offline")
        expectEqual(face(.trouble(.offline, last: nil)).lines, [CardFace.Line(.offline, "Offline")])
    },
    test("every trouble has its words, nobody's turn, with the title last seen") {
        let asked = pull("acme/shop#431", "Refunds") { $0.asked = [ask("zed")] }
        let cases: [(GitHubTrouble, [String])] = [
            (.notInstalled, ["GitHub CLI isn't installed"]), (.signedOut, ["Not signed in", "gh auth login"]), (.notFound, ["Not found, or no access"]),
            (.limited(until: .ago(minutes: -50)), ["GitHub's limit is used up until 14:10"]), (.limited(until: nil), ["GitHub's limit is used up"]),
        ]
        for (trouble, words) in cases {
            let never = face(.trouble(trouble, last: nil))
            expectEqual(never.lines.map(\.words), words)
            expectEqual(never.title, "Add refunds to orders")
            expect(!never.isYours)
            let before = face(.trouble(trouble, last: asked))
            expectEqual(before.lines.map(\.words), words + ["priya #431"])
            expectEqual(before.title, "Refunds")
            expect(!before.isYours)
        }
    },
    test("an answer that didn't come keeps what was known, whose turn it was too, and says so where the age was, or alone where nothing was") {
        let asked = pull("acme/shop#431") { $0.asked = [ask("zed")] }
        for trouble in [GitHubTrouble.tooMuch, .server(502), .cancelled] {
            let face = face(.trouble(trouble, last: asked))
            expect(face.isYours)
            expectEqual(face.lines[0], CardFace.Line(.yourTurn, "Waiting on you", trailing: "no answer"))
        }
        expectEqual(face(.trouble(.server(502), last: nil)).lines.map(\.words), ["GitHub didn't answer"])
        expect(face(.trouble(.cancelled, last: nil)).isWaiting)
    },
])
