import Foundation

// What the turn rule, the cards and the verdicts each read off a pull request, so none reads it another way.

extension PullFacts {
    /// The last time `viewer` said anything on it that's kept here: a comment on the whole or on a line, or a review.
    func lastWord(of viewer: String) -> Date? {
        let said = remarks + threads.flatMap(\.remarks)
        return (said.filter { $0.by.isLogin(viewer) }.map(\.at) + (myReview.map { [$0.at] } ?? [])).max()
    }

    /// One whose words may make it somebody's turn: a member of the repository, its author, somebody asked to review it, or somebody whose
    /// review counts there. Anybody else's words are only counted.
    func isTeam(_ person: Person, isMember: Bool) -> Bool {
        isMember || person.isLogin(author.login) || (asked + askedBefore).contains { $0.of.isPerson(person.login) }
            || reviews.contains { $0.counts && $0.by.isLogin(person.login) }
    }

    /// Each person's latest review of the whole, where it asks for changes.
    var changesRequests: [Review] { reviews.filter { $0.says == .changesRequested && !$0.by.isBot } }

    /// Whether `login` is asked now and hasn't answered.
    func isAsked(_ login: String) -> Bool { asked.contains { $0.of.isPerson(login) } }

    var hasConflicts: Bool { mergeable == .conflicting || mergeState == .dirty }
    var isBehind: Bool { mergeState == .behind }
}

extension Checks {
    /// "e2e failed", and how many more did: the first GitHub lists names them.
    var failedWords: String? {
        failed.first.map { failed.count > 1 ? "\($0.name) failed, \(failed.count - 1) more" : "\($0.name) failed" }
    }
}

extension Reviewer {
    /// Its name in "Waiting on …"; nil for an automation, which nobody waits on.
    var waitedOn: String? {
        switch self {
        case .person(let login): login.hasSuffix("[bot]") ? nil : login
        case .team(let team): team
        case .someone: "a team"
        }
    }

    var isTeam: Bool {
        switch self {
        case .person: false
        case .team, .someone: true
        }
    }
}
