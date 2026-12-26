import Foundation
import GitHub
import TestKit

private let logins = ["acme/shop#447", "acme/shop#450", "acme/shop#451"]
private let main = BranchFacts(head: commit("6b0a3f1"), headAt: .ago(hours: 2), checks: Checks(passing()))

/// A yes to these at the commit every made-up pull request starts at, going into `base` where it says.
private func yes(_ names: String..., at letters: String = "9c1d2ef", into base: String? = nil) -> Answer<LandYes> {
    .yes(LandYes(commits: Dictionary(uniqueKeysWithValues: names.map { (name($0), commit(letters)) }), base: base, at: .ago(hours: 1)))
}

/// Landing one of zed's on its own card.
private func land(_ pull: PullFacts, answer: Answer<LandYes>? = nil, viewer: String? = "zed", base: Known<BranchFacts> = .facts(main, asOf: nil),
                  noticed: Noticed = Noticed()) -> LandVerdict {
    Verdicts.land(stack: nil, rows: [.facts(pull, asOf: nil)], base: base, answer: answer ?? yes(pull.name.text), viewer: viewer,
                  noticed: [pull.name: noticed], now: acmeNow)
}

private func no(_ pull: PullFacts, noticed: Noticed = Noticed()) -> [String] {
    if case .no(let reasons) = land(pull, noticed: noticed) { reasons } else { [] }
}

/// The login stack: #447 merged by zed an hour ago, #450 next, #451 above it, all of zed's and ready.
private func login(_ change: (inout PullFacts) -> Void = { _ in }) -> (StackFacts, [Known<PullFacts>]) {
    let rows = [pull("acme/shop#447", by: "zed") { $0.state = .merged }, readyPull("acme/shop#450", change), readyPull("acme/shop#451")]
    return (stack(logins, merged: 1), rows.map { .facts($0, asOf: nil) })
}

private func land(_ facts: StackFacts, _ rows: [Known<PullFacts>], answer: Answer<LandYes> = yes("acme/shop#450", "acme/shop#451"),
                  known: Known<StackFacts>? = nil) -> LandVerdict {
    Verdicts.land(stack: known ?? .facts(facts, asOf: nil), rows: rows, base: .facts(main, asOf: nil), answer: answer, viewer: "zed", noticed: [:], now: acmeNow)
}

@MainActor let verdictTests = Suite("Verdicts, landing", [
    test("yes is the number, the commit, the way it merges and whether GitHub moves the ones above") {
        expectEqual(land(readyPull()), .yes(name("acme/shop#458"), commit: commit("9c1d2ef"), method: "squash", inStack: false))
        let (facts, rows) = login { $0.mergeMethod = "rebase" }
        expectEqual(land(facts, rows), .yes(name("acme/shop#450"), commit: commit("9c1d2ef"), method: "rebase", inStack: true))
    },
    test("never without a yes, after a no, or while paused") {
        expectEqual(land(readyPull(), answer: .never), .no(["not allowed yet"]))
        expectEqual(land(readyPull(), answer: .no), .no(["the person said no"]))
        expectEqual(land(readyPull(), answer: .paused), .no(["paused until you say yes again"]))
    },
    test("every reason that stands is in the answer") {
        let pull = readyPull { pull in
            pull.isDraft = true
            pull.mergeable = .conflicting
            pull.mergeState = .dirty
            pull.checks = Checks(with(.failed, "e2e"))
            pull.checks.all[0] = Check("unit", .running)
            pull.reviews = [review("sam", .changesRequested)]
        }
        expectEqual(land(pull, answer: .never), .no([
            "not allowed yet", "#458 is a draft", "#458 e2e failed", "#458 checks are running", "#458 sam asked for changes", "#458 has conflicts with main",
            "GitHub doesn't say #458 is clean",
        ]))
    },
    test("what the card's first line wouldn't say is in the answer too") {
        let pull = readyPull { pull in
            pull.checks = Checks(with(.failed, "e2e"))
            pull.remarks = [remark("sam"), remark("sam"), remark("bargain-bo", member: false)]
            pull.asked = [ask("lena"), ask("maya")]
            pull.queuedAt = .ago(minutes: 5)
        }
        expectEqual(no(pull), ["#458 e2e failed", "#458 sam commented", "#458 is already set to merge", "#458 waiting on lena", "#458 waiting on maya"])
    },
    test("never on a request for changes that stands, asked again or not, a stranger's too") {
        let asked = readyPull { $0.reviews = [review("sam", .changesRequested)]; $0.asked = [ask("sam")] }
        expect(no(asked).contains("#458 sam asked for changes"))
        let stranger = readyPull { $0.reviews.append(review("bargain-bo", .changesRequested, counts: false)) }
        expectEqual(no(stranger), ["#458 bargain-bo asked for changes"])
        expectEqual(no(readyPull { $0.decision = .changesRequested; $0.reviews = [] }), ["#458 has changes asked for"])
    },
    test("never on checks that haven't all answered on this commit") {
        expectEqual(no(readyPull { $0.checks = Checks() }), ["#458 has no check that passed on this commit"])
        expectEqual(no(readyPull { $0.checks = Checks([Check("e2e", .skipped)]) }), ["#458 has no check that passed on this commit"])
        expectEqual(no(readyPull { $0.checks = Checks(with(.running, "e2e")) }), ["#458 checks are running"])
        expectEqual(no(readyPull { $0.checks.waitsSince = .ago(hours: 1) }), ["#458 checks are waiting for approval"])
        expectEqual(no(readyPull { $0.checks.isCut = true }), ["#458 has more checks than can be seen"])
        // One with a run under way that has listed nothing yet; and from before that was asked.
        expectEqual(no(readyPull { $0.checks = Checks(passing(1), unlisted: 1) }), ["#458 checks are running"])
        expectEqual(no(readyPull { $0.checks.unlisted = nil }), ["#458 runs under way aren't known yet"])
    },
    test("a check that passed on the commit before is waited for while it could still come, and no longer") {
        let noticed = Noticed(passedBefore: ["unit", "e2e", "smoke"])
        expectEqual(no(readyPull { $0.headAt = .ago(minutes: 14) }, noticed: noticed), ["#458 smoke hasn't reported yet"])
        expectEqual(no(readyPull { $0.headAt = .ago(minutes: 14); $0.checks = Checks(passing(3)) }, noticed: noticed),
                    ["#458 e2e hasn't reported yet", "#458 smoke hasn't reported yet"])
        // Renamed, or not run for this commit: with every run over, it never comes.
        expectEqual(land(readyPull { $0.headAt = .ago(minutes: 16) }, noticed: noticed),
                    .yes(name("acme/shop#458"), commit: commit("9c1d2ef"), method: "squash", inStack: false))
        // Made an hour ago and pushed just now, or with one that ended just now: what comes after it isn't said yet.
        var pushed = noticed
        pushed.headSeenAt = .ago(minutes: 3)
        expectEqual(no(readyPull { $0.headAt = .ago(minutes: 60) }, noticed: pushed), ["#458 smoke hasn't reported yet"])
        expectEqual(no(readyPull { $0.headAt = .ago(minutes: 60); $0.checks = Checks(passing(at: .ago(minutes: 2))) }, noticed: noticed),
                    ["#458 smoke hasn't reported yet"])
        pushed.headSeenAt = .ago(minutes: 16)
        expectEqual(land(readyPull { $0.headAt = .ago(minutes: 60); $0.checks = Checks(passing(at: .ago(minutes: 16))) }, noticed: pushed),
                    .yes(name("acme/shop#458"), commit: commit("9c1d2ef"), method: "squash", inStack: false))
        let running = readyPull { $0.headAt = .ago(minutes: 16); $0.checks = Checks(passing(), unlisted: 1) }
        expectEqual(no(running, noticed: noticed), ["#458 checks are running", "#458 smoke hasn't reported yet"])
    },
    test("never while GitHub doesn't call it clean, or hasn't worked it out") {
        for state in [PullFacts.MergeState.blocked, .unstable, .hasHooks, .draft] {
            expectEqual(no(readyPull { $0.mergeState = state }), ["GitHub doesn't say #458 is clean"], state.rawValue)
        }
        expectEqual(no(readyPull { $0.mergeState = .behind }), ["#458 is behind main", "GitHub doesn't say #458 is clean"])
        expectEqual(no(readyPull { $0.mergeState = .unknown }), ["GitHub is still working out whether #458 can merge"])
        expectEqual(no(readyPull { $0.mergeable = .unknown }), ["GitHub is still working out whether #458 can merge"])
    },
    test("never past somebody still asked, a teammate unanswered, a reviewer wanted or a merge already set") {
        expectEqual(no(readyPull { $0.asked = [ask("lena")] }), ["#458 waiting on lena"])
        expectEqual(no(readyPull { $0.remarks = [remark("sam")] }), ["#458 sam commented"])
        expectEqual(no(readyPull { $0.decision = .reviewRequired }), ["#458 needs a reviewer"])
        expectEqual(no(readyPull { $0.autoMergeAt = .ago(hours: 1) }), ["#458 is already set to merge"])
    },
    test("never with the base branch failing, unknown or not fresh") {
        var red = main
        red.checks = Checks(with(.failed, "build"))
        expectEqual(land(readyPull(), base: .facts(red, asOf: nil)), .no(["main is failing"]))
        expectEqual(land(readyPull(), base: .facts(main, asOf: .ago(minutes: 9))), .no(["what's known of main isn't fresh"]))
        expectEqual(land(readyPull(), base: .waiting), .no(["main isn't known yet"]))
        // Another branch's facts say nothing of the one it goes into.
        expectEqual(land(readyPull { $0.base = "release" }), .no(["#458 goes into release, not main", "release isn't known yet"]))
    },
    test("one alone never goes anywhere but the repository's main branch: another may be a pull request's below it") {
        var lower = main
        lower.name = "zed/457"
        expectEqual(land(readyPull { $0.base = "zed/457" }, base: .facts(lower, asOf: nil)), .no(["#458 goes into zed/457, not main"]))
        expectEqual(land(readyPull { $0.defaultBranch = nil }), .no(["which branch acme/shop goes by isn't known"]))
    },
    test("never on facts that aren't fresh or aren't there") {
        let pull = readyPull()
        for known in [Known.facts(pull, asOf: .ago(minutes: 9)), .trouble(.offline, last: pull), .trouble(.server(502), last: pull)] {
            expectEqual(Verdicts.land(stack: nil, rows: [known], base: .facts(main, asOf: nil), answer: yes("acme/shop#458"), viewer: "zed", noticed: [:], now: acmeNow),
                        .no(["what's known of #458 isn't fresh"]))
        }
        expectEqual(Verdicts.land(stack: nil, rows: [.waiting], base: .waiting, answer: yes("acme/shop#458"), viewer: "zed", noticed: [:], now: acmeNow),
                    .no(["the pull request isn't known yet"]))
        expectEqual(land(pull, viewer: nil), .no(["whose account this is isn't known yet"]))
        let (facts, rows) = login()
        expectEqual(land(facts, rows, known: .facts(facts, asOf: .ago(minutes: 9))), .no(["what's known of the stack isn't fresh"]))
        expectEqual(land(facts, rows, known: .waiting), .no(["the stack isn't known yet"]))
        expectEqual(land(facts, [rows[0]]), .no(["#450 isn't known yet"]))
    },
    test("never for one that isn't yours, that you can't merge, or that is over") {
        var priyas = readyPull()
        priyas.author = Person("priya")
        expectEqual(no(priyas), ["#458 isn't yours"])
        expectEqual(no(readyPull { $0.canMerge = false }), ["you can't merge into acme/shop"])
        expectEqual(no(readyPull { $0.canMerge = false; $0.isFromFork = true }), ["#458 is from a fork you can't merge"])
        expectEqual(no(readyPull { $0.state = .merged }), ["#458 is merged"])
        expectEqual(no(readyPull { $0.state = .closed }), ["#458 is closed"])
        expectEqual(no(readyPull { $0.mergeMethod = nil }), ["how acme/shop merges isn't known"])
    },
    test("never with commits they weren't told about, or one they didn't say yes to") {
        expectEqual(land(readyPull { $0.head = commit("bbbbbbb") }), .no(["#458 has new commits since they said yes"]))
        expectEqual(land(readyPull(), answer: yes("acme/shop#431")), .no(["#458 was not there when they said yes"]))
    },
    test("a commit GitHub pushed as a lower one merged is still what they said yes to, in GitHub's own stacks") {
        let restacked: (inout PullFacts) -> Void = { pull in
            pull.head = commit("bbbbbbb")
            pull.pushes = [Push(by: "zed", at: Date.ago(hours: 1).addingTimeInterval(7), before: commit("9c1d2ef"), after: commit("bbbbbbb"))]
        }
        let (facts, rows) = login(restacked)
        expectEqual(land(facts, rows), .yes(name("acme/shop#450"), commit: commit("bbbbbbb"), method: "squash", inStack: true))
        var theirs = facts
        theirs.rows[0].mergedBy = "lena"
        expectEqual(land(theirs, rows), .no(["#450 has new commits since they said yes"]))
    },
    test("never what the one who merged the lower one pushed themselves right after GitHub did") {
        let (facts, rows) = login { pull in
            pull.head = commit("ccccccc")
            pull.pushes = [Push(by: "zed", at: Date.ago(hours: 1).addingTimeInterval(7), before: commit("9c1d2ef"), after: commit("bbbbbbb")),
                           Push(by: "zed", at: Date.ago(hours: 1).addingTimeInterval(50), before: commit("bbbbbbb"), after: commit("ccccccc"))]
        }
        expectEqual(land(facts, rows), .no(["#450 has new commits since they said yes"]))
        expectEqual(land(facts, rows, answer: yes("acme/shop#450", "acme/shop#451", at: "bbbbbbb")), .no(["#450 has new commits since they said yes"]))
    },
    test("never into another branch than the one they said yes to, a stack's own too") {
        var (facts, rows) = login { $0.base = "release" }
        facts.base = "release"
        let release = BranchFacts(name: "release", head: commit("6b0a3f1"), headAt: .ago(hours: 2), checks: Checks(passing()))
        func verdict(_ answer: Answer<LandYes>) -> LandVerdict {
            Verdicts.land(stack: .facts(facts, asOf: nil), rows: rows, base: .facts(release, asOf: nil), answer: answer, viewer: "zed", noticed: [:], now: acmeNow)
        }
        expectEqual(verdict(yes("acme/shop#450", into: "main")), .no(["#450 goes into release, not main as when they said yes"]))
        let landed = LandVerdict.yes(name("acme/shop#450"), commit: commit("9c1d2ef"), method: "squash", inStack: true)
        expectEqual(verdict(yes("acme/shop#450", into: "release")), landed)
        expectEqual(verdict(yes("acme/shop#450")), landed, "an answer from before it was kept")
        let trunk = readyPull { $0.base = "trunk"; $0.defaultBranch = "trunk" }
        let known = Known.facts(BranchFacts(name: "trunk", head: commit("6b0a3f1"), headAt: .ago(hours: 2), checks: Checks(passing())), asOf: nil)
        expectEqual(land(trunk, answer: yes("acme/shop#458", into: "main"), base: known), .no(["#458 goes into trunk, not main as when they said yes"]))
    },
    test("never for a chain made by hand, a pull request of a stack asked for alone, or a stack with nothing open") {
        var (facts, rows) = login()
        facts.number = nil
        expectEqual(land(facts, rows), .no(["this stack was made by hand"]))
        expectEqual(no(readyPull { $0.stack = stack(["acme/shop#447", "acme/shop#458"], merged: 1) }), ["#458 is in a stack"])
        expectEqual(land(stack(logins, merged: 3), rows), .no(["all merged"]))
    },
    test("only the next to merge is landed, and it goes into the stack's own branch") {
        let (facts, rows) = login { $0.base = "acme/sessions" }
        expectEqual(land(facts, rows), .no(["#450 goes into acme/sessions, not main", "acme/sessions isn't known yet"]))
        let (again, drafts) = login { $0.isDraft = true }
        expectEqual(land(again, drafts), .no(["#450 is a draft"]))
    },
])

@MainActor let verdictRerunTests = Suite("Verdicts, re-running", [
    test("a first try of a pull request's own run that has ended, once you've said yes") {
        let pull = pull("acme/shop#450") { $0.checks = Checks(with(.failed, "e2e")) }
        let check = try require(pull.checks.failed.first)
        let yes = Answer<RerunYes>.yes(RerunYes(at: .ago(hours: 1)))
        expectEqual(Verdicts.rerun(check, of: .facts(pull, asOf: nil), answer: yes), .yes)
        expectEqual(Verdicts.rerun(check, of: .facts(pull, asOf: nil), answer: .never), .no("never asked"))
        expectEqual(Verdicts.rerun(check, of: .facts(pull, asOf: nil), answer: .no), .no("the person said no"))
        expectEqual(Verdicts.rerun(check, of: .facts(pull, asOf: nil), answer: .paused), .no("paused until you say yes again"))
    },
    test("never a second time, a push's, a release's or a deployment's, one still going, or on stale facts") {
        func verdict(_ change: (inout Check) -> Void, of pullChange: (inout PullFacts) -> Void = { _ in }, asOf: Date? = nil) -> RerunVerdict {
            var checks = with(.failed, "e2e")
            change(&checks[4])
            var failing = pull("acme/shop#450") { $0.checks = Checks(checks) }
            pullChange(&failing)
            return Verdicts.rerun(checks[4], of: .facts(failing, asOf: asOf), answer: .yes(RerunYes(at: acmeNow)))
        }
        expectEqual(verdict { $0.attempt = 2 }, .no("already re-run once"))
        expectEqual(verdict { $0.attempt = nil }, .no("which try this is isn't known"))
        for event in ["push", "release", "deployment", "workflow_dispatch", "pull_request_target"] {
            expectEqual(verdict { $0.event = event }, .no("not a pull request run"), event)
        }
        expectEqual(verdict { $0.event = nil }, .no("not a pull request run"))
        expectEqual(verdict { $0.runEnded = false }, .no("its run hasn't finished"))
        expectEqual(verdict { $0.job = nil }, .no("not a GitHub Actions job"))
        expectEqual(verdict { $0.run = nil }, .no("not a GitHub Actions job"))
        expectEqual(verdict { $0.result = .passed }, .no("it hasn't failed"))
        expectEqual(verdict({ _ in }, of: { $0.state = .merged }), .no("the pull request is merged"))
        expectEqual(verdict({ _ in }, asOf: .ago(minutes: 9)), .no("what's known of it isn't fresh"))
        // A job of an earlier commit or try is none of the checks known now.
        expectEqual(verdict({ _ in }, of: { $0.checks = Checks(with(.failed, "e2e", job: 9999)) }), .no("not a check of its latest commit"))
    },
])
