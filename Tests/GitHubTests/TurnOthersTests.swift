import Foundation
import GitHub
import TestKit

private func turn(_ pull: PullFacts, in stack: StackFacts? = nil) -> Turn { TurnRule.turn(of: pull, viewer: "zed", in: stack) }

/// One of priya's.
private func theirs(_ change: (inout PullFacts) -> Void = { _ in }) -> PullFacts { pull("acme/shop#431", by: "priya", change) }

@MainActor let turnOthersTests = Suite("Turn, somebody else's", [
    test("asked of you by name it waits on you, drafts too, since you were asked") {
        let asked = theirs { $0.asked = [ask("zed", at: .ago(days: 2))]; $0.isDraft = true }
        expectEqual(turn(asked), Turn(.yours, .waitingOnYou, "Waiting on you", since: .ago(days: 2)))
    },
    test("asked again after your review, whoever asked says so") {
        var pull = theirs { pull in
            pull.asked = [ask("zed", at: .ago(hours: 1), by: "priya")]
            pull.myReview = review("zed", .commented)
        }
        expectEqual(turn(pull), Turn(.yours, .askedAgain, "priya asked again", since: .ago(hours: 1)))
        pull.asked = [ask("zed", by: "lena")]
        expectEqual(turn(pull).words, "lena asked again")
        pull.asked = [ask("zed", by: "assigner[bot]")]
        expectEqual(turn(pull).words, "priya asked again")
    },
    test("a push since your review is your turn, approved or not, since it arrived") {
        for says in [Review.Verdict.approved, .changesRequested, .commented] {
            let pushed = theirs { $0.myReview = review("zed", says, of: "1111111") }
            expectEqual(turn(pushed), Turn(.yours, .pushedSinceYourReview, "priya pushed since your review", since: pushed.headAt), "\(says)")
        }
        expectEqual(turn(theirs { $0.myReview = review("zed", .approved); $0.reviews = [review("zed", .approved)] }).words, "You approved")
    },
    test("an answer from the team after your last word is your turn, in a thread you wrote in or on the whole") {
        var pull = theirs { pull in
            pull.myReview = review("zed", .commented, at: .ago(hours: 5))
            pull.threads = [thread(remark("zed", at: .ago(hours: 5)), remark("priya", at: .ago(hours: 2)), mine: true)]
        }
        expectEqual(turn(pull), Turn(.yours, .answeredYou, "priya answered you", since: .ago(hours: 2)))
        pull.threads[0].isResolved = true
        expectEqual(turn(pull).reason, .waitingOnAuthor)
        pull.threads = [thread(remark("priya"), remark("lena"))]
        expectEqual(turn(pull).reason, .waitingOnAuthor)
        pull.remarks = [remark("lena", at: .ago(hours: 1))]
        expectEqual(turn(pull).words, "lena answered you")
        pull.remarks.append(remark("zed", at: .ago(minutes: 30)))
        expectEqual(turn(pull).reason, .waitingOnAuthor)
        // With no word of yours there is nothing to answer.
        expectEqual(turn(theirs { $0.remarks = [remark("priya")] }).reason, .waitingOnAuthor)
    },
    test("the author answers you though no member of the repository, and a stranger doesn't") {
        var pull = theirs { pull in
            pull.author = Person("newcomer")
            pull.myReview = review("zed", .commented, at: .ago(hours: 5))
            pull.remarks = [remark("bargain-bo", member: false)]
        }
        expectEqual(turn(pull).words, "Waiting on newcomer")
        pull.remarks.append(remark("newcomer", member: false))
        expectEqual(turn(pull).words, "newcomer answered you")
    },
    test("asked of a team alone it says the team, and isn't yours") {
        let team = theirs { $0.asked = [Ask(.team("acme/platform"), at: .ago(hours: 3))] }
        expectEqual(turn(team), Turn(.theirs, .askedOfTeam, "Asked of acme/platform", since: .ago(hours: 3)))
        expectEqual(turn(theirs { $0.asked = [Ask(.someone)] }).words, "Asked of a team")
    },
    test("once changes are asked the author holds it, and whoever asked once the author has pushed") {
        var pull = theirs { $0.reviews = [review("sam", .changesRequested, at: .ago(hours: 6))]; $0.asked = [Ask(.team("acme/platform"))] }
        expectEqual(turn(pull), Turn(.theirs, .waitingOnAuthor, "Waiting on priya", since: .ago(hours: 6)))
        pull.reviews = [review("sam", .changesRequested, at: .ago(days: 3), of: "1111111")]
        expectEqual(turn(pull), Turn(.theirs, .waitingOnSomeone, "Waiting on sam", since: pull.headAt))
        // Asked again, sam is simply asked.
        pull.asked = [ask("sam", at: .ago(hours: 1))]
        expectEqual(turn(pull), Turn(.theirs, .waitingOnSomeone, "Waiting on sam", since: .ago(hours: 1)))
        // Of two who asked, one who hasn't had a push since leaves it with the author.
        pull.asked = []
        pull.reviews.append(review("lena", .changesRequested, at: .ago(hours: 2)))
        expectEqual(turn(pull).words, "Waiting on priya")
    },
    test("your own request for changes waits on the author, also after you looked at what they pushed and only commented") {
        let mine = review("zed", .changesRequested, at: .ago(hours: 6))
        let asked = theirs { $0.reviews = [mine]; $0.myReview = mine }
        expectEqual(turn(asked), Turn(.theirs, .waitingOnAuthor, "Waiting on priya", since: .ago(hours: 6)))
        let looked = theirs { pull in
            pull.reviews = [review("zed", .changesRequested, at: .ago(days: 2), of: "1111111")]
            pull.myReview = review("zed", .commented, at: .ago(hours: 1))
        }
        expectEqual(turn(looked), Turn(.theirs, .waitingOnAuthor, "Waiting on priya", since: .ago(hours: 1)))
    },
    test("you approved, also after a later comment of yours") {
        let approved = theirs { $0.reviews = [review("zed", .approved, at: .ago(hours: 4))]; $0.myReview = review("zed", .commented) }
        expectEqual(turn(approved), Turn(.theirs, .youApproved, "You approved", since: .ago(hours: 4)))
    },
    test("otherwise it waits on whoever is asked, else on the author, and a draft says so") {
        expectEqual(turn(theirs { $0.asked = [ask("sam", at: .ago(hours: 20))] }), Turn(.theirs, .waitingOnSomeone, "Waiting on sam", since: .ago(hours: 20)))
        let nobody = theirs { $0.readyAt = .ago(days: 1) }
        expectEqual(turn(nobody), Turn(.theirs, .waitingOnAuthor, "Waiting on priya", since: .ago(days: 1)))
        expectEqual(turn(theirs { $0.isDraft = true }).words, "Draft")
        // Reviewed already: it's the author's, whoever else is asked.
        expectEqual(turn(theirs { $0.myReview = review("zed", .commented); $0.asked = [ask("sam")] }).words, "Waiting on priya")
    },
])
