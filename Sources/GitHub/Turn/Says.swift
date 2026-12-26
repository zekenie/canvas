import Foundation

/// Whether an agent's line still shows: while GitHub matches what it was about. Nothing is ever written to drop one.
public enum Says {
    /// `about` is the card's `saysAbout`. The first token is the card's own, or one of its rows'; each other is another pull request of its
    /// repository. `pull` and `repo` answer what's known of them, and `noticed` and `noticedOnMain` which check a job since replaced was of.
    ///
    /// What's known is judged whether it's fresh or not (offline, or GitHub giving no answer now), so a line that showed goes on showing until
    /// GitHub says something else. Of what nothing is known there was nothing to show: the line waits for it.
    public static func shows(_ about: String?, on card: Subject, pull: (PullName) -> Known<PullFacts>, repo: (RepoName) -> Known<RepoFacts>,
                             noticed: (PullName) -> Noticed = { _ in Noticed() }, noticedOnMain: (RepoName) -> Noticed = { _ in Noticed() }) -> Bool {
        guard let tokens = AboutToken.all(in: about), let first = tokens.first else { return false }
        let home: RepoName
        switch card {
        case .pull(let name):
            guard first.number == name.number else { return false }
            home = name.repo
        case .stack(let name, let rows):
            home = name.pull.repo
            guard rows.contains(where: { $0.number == first.number && $0.repo == home }) else { return false }
        case .repository(let name):
            guard first.number == nil else { return false }
            home = name
        }
        return tokens.enumerated().allSatisfy { index, token in
            guard let number = token.number else {
                guard let main = repo(home).facts?.main, token.isCommit(main.head) else { return false }
                return token.jobs.allSatisfy { isStill($0, in: main.checks, at: main.head, noticedOnMain(home)) }
            }
            let name = PullName(repo: home, number: number)
            guard let facts = pull(name).facts, token.isCommit(facts.head) else { return false }
            // The card's own is over once it merges; another it names is as true of it merged.
            guard facts.state == .open || (index > 0 && facts.state == .merged) else { return false }
            return token.jobs.allSatisfy { isStill($0, in: facts.checks, at: facts.head, noticed(name)) }
        }
    }

    /// Whether `job` is the latest run of its check at `head`. One replaced by a later run is still so while that one hasn't answered.
    private static func isStill(_ job: Int, in checks: Checks, at head: String, _ seen: Noticed) -> Bool {
        if checks.all.contains(where: { $0.job == job }) { return true }
        guard seen.head == head, let check = seen.failedHere.first(where: { $0.value == job })?.key else { return false }
        return checks.all.contains { $0.name == check && $0.result == .running }
    }

    /// The token a line about a pull request, or a repository, copies.
    public static func token(for pull: PullFacts) -> AboutToken {
        AboutToken(number: pull.name.number, commit: pull.head, jobs: pull.checks.failed.compactMap(\.job))
    }
    public static func token(for repo: RepoFacts) -> AboutToken {
        AboutToken(number: nil, commit: repo.main.head, jobs: repo.main.checks.failed.compactMap(\.job))
    }

    /// What the line is on.
    public enum Subject: Equatable, Sendable {
        case pull(PullName)
        case stack(StackName, rows: [PullName])
        case repository(RepoName)
    }
}
