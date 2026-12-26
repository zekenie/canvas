import Foundation
import GitHub

// A made-up team and its work, for every test of the kit: zed (whose account it is), priya, sam, lena and maya, in acme/shop and acme/web.
// Nothing here was ever recorded from GitHub.

/// Wednesday 9 December 2026, 13:20 in London: when every test is, unless it says.
let acmeNow = Date(timeIntervalSince1970: 1_796_822_400)

extension Date {
    /// So long before `acmeNow`.
    static func ago(days: Double = 0, hours: Double = 0, minutes: Double = 0) -> Date {
        acmeNow.addingTimeInterval(-(days * 86400 + hours * 3600 + minutes * 60))
    }
}

/// A commit's whole name from its first letters.
func commit(_ letters: String) -> String { letters + String(repeating: "0", count: max(0, 40 - letters.count)) }

/// `count` checks that passed, the first few by the names acme's have.
func passing(_ count: Int = 24, at: Date = .ago(hours: 3)) -> [Check] {
    let names = ["unit", "lint", "typecheck", "migrations", "e2e", "build"]
    return (0..<count).map { Check($0 < names.count ? names[$0] : "unit \($0)", .passed, startedAt: at.addingTimeInterval(-300), endedAt: at, job: 9100 + $0, run: 900, event: "pull_request", attempt: 1) }
}

/// `checks` with those of `names` in place of the ones that passed.
func with(_ result: Check.Result, _ names: String..., in checks: [Check] = passing(), at: Date = .ago(minutes: 1), job: Int = 9217) -> [Check] {
    checks.map { check in
        guard let index = names.firstIndex(of: check.name) else { return check }
        return Check(check.name, result, startedAt: at.addingTimeInterval(-300), endedAt: result == .running ? nil : at, job: job + index, run: 921, event: "pull_request", attempt: 1,
                     runEnded: result != .running)
    }
}

/// A pull request of acme's: `name` ("acme/shop#431"), by priya unless it says, open, its checks passed, nobody asked.
func pull(_ name: String, _ title: String = "Add refunds to orders", by author: String = "priya", _ change: (inout PullFacts) -> Void = { _ in }) -> PullFacts {
    let name = PullName(name)!
    var pull = PullFacts(name: name, id: "PR_\(name.repo.name)_\(name.number)", title: title, author: Person(author), createdAt: .ago(days: 3), additions: 29, deletions: 1,
                         head: commit("9c1d2ef"), headAt: .ago(days: 2), headBranch: "\(author)/\(name.number)", mergeState: .clean, decision: .reviewRequired, checks: Checks(passing(), startedAt: .ago(hours: 4)))
    change(&pull)
    return pull
}

func name(_ text: String) -> PullName { PullName(text)! }
func repo(_ text: String) -> RepoName { RepoName(text)! }

/// A review of the head, unless `of` says another commit.
func review(_ by: String, _ says: Review.Verdict, at: Date = .ago(hours: 2), of letters: String = "9c1d2ef", counts: Bool = true, onLines: Int = 1,
            id: Int? = nil) -> Review {
    Review(id: id, by: Person(by), says: says, at: at, commit: commit(letters), counts: counts, onLines: onLines)
}

func remark(_ by: String, at: Date = .ago(hours: 1), id: Int? = nil, member: Bool = true, bot: Bool = false) -> Remark {
    Remark(id: id, by: Person(by, isBot: bot), at: at, isMember: member)
}

func thread(_ remarks: Remark..., resolved: Bool = false, mine: Bool = false) -> CommentThread {
    CommentThread(isResolved: resolved, isMine: mine, remarks: remarks)
}

func ask(_ login: String, at: Date? = .ago(days: 1), by: String? = nil) -> Ask { Ask(.person(login), by: by, at: at) }

/// One of zed's that nothing stands in the way of: priya approved it.
func readyPull(_ name: String = "acme/shop#458", _ change: (inout PullFacts) -> Void = { _ in }) -> PullFacts {
    pull(name, "Show stock on the cart page", by: "zed") { pull in
        pull.decision = .approved
        pull.reviews = [review("priya", .approved)]
        change(&pull)
    }
}

/// GitHub's stack of these, the lowest first; those of `merged` went in an hour ago, by zed.
func stack(_ names: [String], merged: Int = 0, number: Int? = 7, by: String = "zed", at: Date = .ago(hours: 1)) -> StackFacts {
    StackFacts(number: number, id: number.map { "S_\($0)" }, rows: names.enumerated().map { index, name in
        let pull = PullName(name)!
        return StackFacts.Row(name: pull, id: "PR_\(pull.repo.name)_\(pull.number)", state: index < merged ? .merged : .open,
                              mergedAt: index < merged ? at : nil, mergedBy: index < merged ? by : nil)
    })
}

/// acme/shop, its main branch passing.
func shop(_ change: (inout RepoFacts) -> Void = { _ in }) -> RepoFacts {
    var shop = RepoFacts(name: repo("acme/shop"), id: "R_shop",
                         main: BranchFacts(head: commit("6b0a3f1"), headAt: .ago(hours: 2), checks: Checks(passing(at: .ago(minutes: 48)))),
                         release: RepoFacts.Release(tag: "v4.12.0", at: .ago(days: 1)), open: 18)
    change(&shop)
    return shop
}
