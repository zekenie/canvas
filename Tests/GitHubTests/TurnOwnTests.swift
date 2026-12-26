import Foundation
import GitHub
import TestKit

/// zed's turn rule on one of zed's own.
private func turn(_ pull: PullFacts, noticed: Noticed = Noticed(), in stack: StackFacts? = nil) -> Turn {
    TurnRule.turn(of: pull, viewer: "zed", noticed: noticed, in: stack)
}

private func mine(_ change: (inout PullFacts) -> Void = { _ in }) -> PullFacts { pull("acme/shop#458", by: "zed", change) }

@MainActor let turnOwnTests = Suite("Turn, your own", [
    test("merged and closed are nobody's turn, since when it happened") {
        expectEqual(turn(mine { $0.state = .merged; $0.mergedAt = .ago(days: 1) }), Turn(.done, .merged, "Merged", since: .ago(days: 1)))
        expectEqual(turn(mine { $0.state = .closed; $0.closedAt = .ago(hours: 2) }), Turn(.done, .closed, "Closed", since: .ago(hours: 2)))
    },
    test("each thing in the way comes before all those after it") {
        var all = mine { pull in
            pull.reviews = [review("sam", .changesRequested, at: .ago(days: 1))]
            pull.checks = Checks(with(.failed, "e2e", at: .ago(minutes: 20), job: 9217), startedAt: .ago(hours: 4))
            pull.checks.all[0] = Check("unit", .running, startedAt: .ago(minutes: 3))
            pull.mergeable = .conflicting
            pull.mergeState = .behind
            pull.remarks = [remark("lena", at: .ago(hours: 1))]
            pull.isDraft = true
            pull.queuedAt = .ago(minutes: 9)
            pull.checks.waitsSince = .ago(minutes: 8)
            pull.asked = [ask("priya", at: .ago(hours: 5))]
        }
        let seen = Noticed(conflictsSince: .ago(hours: 6), behindSince: .ago(hours: 7))
        expectEqual(turn(all, noticed: seen), Turn(.yours, .changesAsked, "sam asked for changes", since: .ago(days: 1)))
        all.reviews = []
        expectEqual(turn(all, noticed: seen), Turn(.yours, .checkFailed, "e2e failed", since: .ago(minutes: 20)))
        all.checks.all[4] = Check("e2e", .passed)
        expectEqual(turn(all, noticed: seen), Turn(.yours, .conflicts, "Conflicts with main", since: .ago(hours: 6)))
        all.mergeable = .yes
        expectEqual(turn(all, noticed: seen), Turn(.yours, .behind, "Behind main", since: .ago(hours: 7)))
        all.mergeState = .clean
        expectEqual(turn(all, noticed: seen), Turn(.yours, .commented, "lena commented", since: .ago(hours: 1)))
        all.remarks = []
        expectEqual(turn(all), Turn(.theirs, .draft, "Draft", since: all.createdAt))
        all.isDraft = false
        expectEqual(turn(all), Turn(.theirs, .merging, "Merging", since: .ago(minutes: 9)))
        all.queuedAt = nil
        expectEqual(turn(all), Turn(.theirs, .checksWait, "Checks waiting for approval", since: .ago(minutes: 8)))
        all.checks.waitsSince = nil
        // Somebody asked is said though checks still run.
        expectEqual(turn(all), Turn(.theirs, .waitingOnSomeone, "Waiting on priya", since: .ago(hours: 5)))
        all.asked = []
        expectEqual(turn(all), Turn(.theirs, .checksRunning, "Checks running", since: .ago(hours: 4)))
        all.checks.all[0] = Check("unit", .passed, endedAt: .ago(hours: 3))
        // A run under way with nothing listed yet is running too.
        all.checks.unlisted = 1
        expectEqual(turn(all), Turn(.theirs, .checksRunning, "Checks running", since: .ago(hours: 4)))
        all.checks.unlisted = 0
        expectEqual(turn(all), Turn(.theirs, .needsReviewer, "Needs a reviewer", since: all.createdAt))
    },
    test("two failed checks or more are counted after the first one's name, since the earliest ended") {
        let failed = mine { pull in
            pull.checks = Checks(with(.failed, "lint", "e2e", "build", at: .ago(minutes: 30), job: 1))
            pull.checks.all[5].endedAt = .ago(minutes: 50)
        }
        expectEqual(turn(failed), Turn(.yours, .checkFailed, "lint failed, 2 more", since: .ago(minutes: 50)))
    },
    test("a request for changes stands until the reviewer is asked again, and only one that counts there makes it your turn") {
        let asked = mine { $0.reviews = [review("sam", .changesRequested)]; $0.asked = [ask("sam")] }
        expectEqual(turn(asked).words, "Waiting on sam")
        let outsider = mine { $0.reviews = [review("bargain-bo", .changesRequested, counts: false)] }
        expectEqual(turn(outsider).reason, .needsReviewer)
        let bot = mine { $0.reviews = [Review(by: Person("linter", isBot: true), says: .changesRequested, at: .ago(hours: 1))] }
        expectEqual(turn(bot).reason, .needsReviewer)
    },
    test("a teammate's comment is your turn until you answer it, and asking for their review again answers it") {
        var pull = mine { $0.remarks = [remark("sam", at: .ago(hours: 3), id: 11)] }
        expectEqual(turn(pull), Turn(.yours, .commented, "sam commented", since: .ago(hours: 3)))
        pull.remarks.append(remark("zed", at: .ago(hours: 2)))
        expectEqual(turn(pull).reason, .needsReviewer)
        pull.remarks = [remark("sam", at: .ago(hours: 3))]
        pull.asked = [ask("sam", at: .ago(hours: 1), by: "zed")]
        expectEqual(turn(pull).words, "Waiting on sam")
        // What they say after being asked waits again.
        pull.remarks.append(remark("sam", at: .ago(minutes: 10)))
        expectEqual(turn(pull).words, "sam commented")
        // Answered before and asked again: still answered once sam is no longer asked.
        pull.remarks = [remark("sam", at: .ago(hours: 3))]
        pull.asked = []
        pull.askedBefore = [ask("sam", at: .ago(hours: 1))]
        expectEqual(turn(pull).reason, .needsReviewer)
    },
    test("a comment on a line waits until the thread is resolved or answered in it, whatever else you said since") {
        var pull = mine { $0.threads = [thread(remark("priya", at: .ago(hours: 5)))]; $0.remarks = [remark("zed", at: .ago(hours: 1))] }
        expectEqual(turn(pull).words, "priya commented")
        pull.threads = [thread(remark("priya", at: .ago(hours: 5)), remark("zed", at: .ago(hours: 4)), mine: true)]
        expectEqual(turn(pull).reason, .needsReviewer)
        pull.threads = [thread(remark("priya", at: .ago(hours: 5)), resolved: true)]
        expectEqual(turn(pull).reason, .needsReviewer)
    },
    test("a stranger's comment and a bot's never make it anybody's turn, nor hide what is in the way") {
        let pull = mine { pull in
            pull.mergeable = .conflicting
            pull.remarks = [remark("bargain-bo", member: false), remark("deploys", bot: true)]
        }
        expectEqual(turn(pull).reason, .conflicts)
        var calm = pull
        calm.mergeable = .yes
        expectEqual(turn(calm).reason, .needsReviewer)
    },
    test("somebody asked to review, or who has, is one of the team though no member") {
        let asked = mine { $0.askedBefore = [ask("nina", at: .ago(days: 2))]; $0.remarks = [remark("nina", member: false)] }
        expectEqual(turn(asked).words, "nina commented")
        let reviewed = mine { $0.reviews = [review("nina", .approved)]; $0.decision = .approved; $0.remarks = [remark("nina", member: false)] }
        expectEqual(turn(reviewed).words, "nina commented")
    },
    test("what waits for your answer lists each comment with its id, a request for changes with nothing on a line, and marks outsiders") {
        let pull = mine { pull in
            pull.remarks = [remark("zed", at: .ago(hours: 9), id: 1), remark("sam", at: .ago(hours: 8), id: 2),
                            remark("bargain-bo", at: .ago(hours: 7), id: 3, member: false), remark("deploys", at: .ago(hours: 6), id: 4, bot: true)]
            pull.threads = [thread(remark("lena", at: .ago(hours: 5), id: 5), remark("sam", at: .ago(hours: 4), id: 6)),
                            thread(remark("maya", id: 7), resolved: true)]
            pull.reviews = [review("priya", .changesRequested, at: .ago(hours: 3), onLines: 0, id: 8),
                            review("sam", .changesRequested, at: .ago(hours: 2), onLines: 2, id: 9)]
        }
        let asks = TurnRule.asks(of: pull, viewer: "zed")
        expectEqual(asks.map(\.id), [2, 3, 5, 6, 8])
        expectEqual(asks.map(\.what), [.comment, .comment, .onLine, .onLine, .review])
        expectEqual(asks.map(\.isOutsiders), [false, true, false, false, false])
    },
    test("automations asked to review are nobody to wait on") {
        let pull = mine { $0.asked = [ask("copilot[bot]")] }
        expectEqual(turn(pull).reason, .needsReviewer)
    },
    test("a team asked, and one whose name can't be seen, are waited on") {
        expectEqual(turn(mine { $0.asked = [Ask(.team("acme/platform"), at: .ago(hours: 1))] }).words, "Waiting on acme/platform")
        expectEqual(turn(mine { $0.asked = [Ask(.someone)] }), Turn(.theirs, .waitingOnSomeone, "Waiting on a team"))
    },
    test("ready to merge is yours if you can merge, else it waits on a maintainer, since the later of the approval and the checks") {
        expectEqual(turn(readyPull()), Turn(.yours, .ready, "Ready to merge", since: .ago(hours: 2)))
        expectEqual(turn(readyPull { $0.checks = Checks(passing(at: .ago(minutes: 5))) }).since, .ago(minutes: 5))
        let theirs = readyPull { $0.canMerge = false }
        expectEqual(turn(theirs), Turn(.theirs, .readyForMaintainer, "Ready, waiting on a maintainer", since: .ago(hours: 2)))
        expectEqual(turn(readyPull { $0.mergeState = .unstable }).reason, .ready)
        expectEqual(turn(readyPull { $0.mergeState = .hasHooks }).reason, .ready)
        // No review required, none given.
        expectEqual(turn(mine { $0.decision = nil }).reason, .ready)
    },
    test("while GitHub is still working out whether it can merge it is never ready") {
        expectEqual(turn(readyPull { $0.mergeState = .unknown }), Turn(.theirs, .waitingOnSomeone, "Waiting on GitHub"))
        expectEqual(turn(readyPull { $0.mergeable = .unknown }).words, "Waiting on GitHub")
    },
    test("what GitHub holds back for a reason it doesn't say is blocked") {
        expectEqual(turn(readyPull { $0.mergeState = .blocked }), Turn(.theirs, .blocked, "Blocked"))
        expectEqual(turn(readyPull { $0.mergeState = .draft }).reason, .blocked)
        expectEqual(turn(readyPull { $0.decision = .changesRequested; $0.reviews = [] }).reason, .blocked)
    },
])
