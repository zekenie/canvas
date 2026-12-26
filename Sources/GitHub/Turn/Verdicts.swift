import Foundation

/// What a person answered, kept on this Mac (Hub's `Answers`).
public enum Answer<Yes: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    case never
    case yes(Yes)
    case no
    /// The agent stopped by itself: "paused until you say yes again".
    case paused
}

/// A yes to land: the commits it covers, each pull request's at the time, and the branch they were to go into.
public struct LandYes: Codable, Equatable, Sendable {
    public var commits: [String: String]
    /// Nil in an answer kept before this was.
    public var base: String?
    public var at: Date

    public init(commits: [PullName: String], base: String? = nil, at: Date) {
        self.commits = Dictionary(uniqueKeysWithValues: commits.map { ($0.key.key, $0.value) })
        self.base = base
        self.at = at
    }
    public func commit(of name: PullName) -> String? { commits[name.key] }
}

public struct RerunYes: Codable, Equatable, Sendable {
    public var at: Date
    public init(at: Date) { self.at = at }
}

/// Whether the agent may merge a card's next pull request now, and with what; or every reason it may not.
public enum LandVerdict: Equatable, Sendable {
    /// `inStack`: GitHub's own stack, which takes the call that moves the ones above.
    case yes(PullName, commit: String, method: String, inStack: Bool)
    case no([String])
}

public enum RerunVerdict: Equatable, Sendable {
    case yes
    case no(String)
}

/// May the agent do it: pure, never yes on facts that aren't fresh, and no wherever it can't tell.
public enum Verdicts {
    /// How long after a commit got there, or after the last check of it ended, one that passed on the commit before may still turn up, where no
    /// run under way says it will: another service's has none.
    static let reportsWithin: TimeInterval = 15 * 60

    /// For a card of `stack`, or of one pull request (`stack` nil, `rows` it alone). `rows` are the lowest first. `base` is the branch it goes
    /// into. A no carries every reason that stands, so nobody fixes one and finds the next.
    public static func land(stack: Known<StackFacts>?, rows: [Known<PullFacts>], base: Known<BranchFacts>, answer: Answer<LandYes>, viewer: String?,
                            noticed: [PullName: Noticed], now: Date) -> LandVerdict {
        var reasons: [String] = []
        func no(_ reason: String) { if !reasons.contains(reason) { reasons.append(reason) } }
        var yes: LandYes?
        switch answer {
        case .never: no("not allowed yet")
        case .no: no("the person said no")
        case .paused: no("paused until you say yes again")
        case .yes(let given): yes = given
        }
        if viewer == nil { no("whose account this is isn't known yet") }

        var chain: StackFacts?
        let known: Known<PullFacts>?
        if let stack {
            guard let facts = stack.facts else { return .no(reasons + ["the stack isn't known yet"]) }
            if stack.fresh == nil { no("what's known of the stack isn't fresh") }
            if !facts.isGitHubs { no("this stack was made by hand") }
            guard let next = facts.next else {
                return .no(reasons + [facts.rows.allSatisfy { $0.state == .merged } ? "all merged" : "nothing in it is open"])
            }
            chain = facts
            known = rows.first { $0.facts?.name == next.name }
            if known == nil { no("\(next.name.short) isn't known yet") }
        } else {
            known = rows.count == 1 ? rows[0] : nil
            if known?.facts == nil { no("the pull request isn't known yet") }
        }
        guard let known, let pull = known.facts else { return .no(reasons) }

        let number = pull.name.short, repo = pull.name.repo.text
        if known.fresh == nil { no("what's known of \(number) isn't fresh") }
        if pull.state != .open { return .no(reasons + ["\(number) is \(pull.state.rawValue)"]) }
        if chain == nil, pull.stack != nil { no("\(number) is in a stack") }
        // Alone, it goes where the repository's work does or it isn't for an agent: any other branch may be a pull request's below it, in a
        // chain made by hand, or a release's.
        if chain == nil {
            if let main = pull.defaultBranch { if pull.base != main { no("\(number) goes into \(pull.base), not \(main)") } } else { no("which branch \(repo) goes by isn't known") }
        }
        if let viewer, !pull.author.isLogin(viewer) { no("\(number) isn't yours") }
        if !pull.canMerge { no(pull.isFromFork ? "\(number) is from a fork you can't merge" : "you can't merge into \(repo)") }
        if pull.isDraft { no("\(number) is a draft") }

        if let yes {
            if let said = yes.commit(of: pull.name) {
                if !TurnRule.onlyGitHubPushed(from: said, to: pull, in: chain) { no("\(number) has new commits since they said yes") }
            } else {
                no("\(number) was not there when they said yes")
            }
            let into = chain?.base ?? pull.base
            if let agreed = yes.base, agreed != into { no("\(number) goes into \(into), not \(agreed) as when they said yes") }
        }

        if let chain, pull.base != chain.base { no("\(number) goes into \(pull.base), not \(chain.base)") }
        if let branch = base.facts, branch.name == pull.base {
            if base.fresh == nil { no("what's known of \(pull.base) isn't fresh") }
            if !branch.checks.failed.isEmpty { no("\(pull.base) is failing") }
        } else {
            no("\(pull.base) isn't known yet")
        }

        let checks = pull.checks, seen = noticed[pull.name] ?? Noticed()
        if let failed = checks.failedWords { no("\(number) \(failed)") }
        if checks.running > 0 { no("\(number) checks are running") }
        if checks.waitsSince != nil { no("\(number) checks are waiting for approval") }
        if checks.passed == 0 { no("\(number) has no check that passed on this commit") }
        if checks.isCut { no("\(number) has more checks than can be seen") }
        if checks.unlisted == nil { no("\(number) runs under way aren't known yet") }
        // Only while it could still come: a job that was renamed, or that doesn't run for this commit, never will.
        let quietSince = [pull.headAt, seen.headSeenAt, checks.endedAt].compactMap { $0 }.max() ?? pull.headAt
        if checks.running > 0 || now.timeIntervalSince(quietSince) < reportsWithin {
            for name in seen.passedBefore where !checks.all.contains(where: { $0.name == name }) { no("\(number) \(name) hasn't reported yet") }
        }

        // A request for changes stands until whoever made it says otherwise, asked again or not.
        for review in pull.changesRequests { no("\(number) \(review.by.login) asked for changes") }
        if pull.changesRequests.isEmpty, pull.decision == .changesRequested { no("\(number) has changes asked for") }

        if pull.hasConflicts { no("\(number) has conflicts with \(pull.base)") }
        if pull.isBehind { no("\(number) is behind \(pull.base)") }
        if pull.mergeable == .unknown || pull.mergeState == .unknown {
            no("GitHub is still working out whether \(number) can merge")
        } else if pull.mergeState != .clean {
            no("GitHub doesn't say \(number) is clean")
        }

        if let viewer, pull.author.isLogin(viewer) {
            // Each read for itself, since the turn rule names only the first.
            for word in TurnRule.asks(of: pull, viewer: viewer) where !word.isOutsiders && word.what != .review { no("\(number) \(word.by) commented") }
            if pull.queuedAt != nil || pull.autoMergeAt != nil { no("\(number) is already set to merge") }
            let waited = pull.asked.compactMap(\.of.waitedOn)
            for name in waited { no("\(number) waiting on \(name)") }
            if waited.isEmpty, pull.decision == .reviewRequired { no("\(number) needs a reviewer") }
            // Whatever is above, nothing but ready by the turn rule is ever landed.
            let turn = TurnRule.turn(of: pull, viewer: viewer, noticed: seen, in: chain)
            if turn.reason != .ready, reasons.isEmpty { no("\(number) isn't ready to merge") }
        }

        guard let method = pull.mergeMethod else { return .no(reasons + ["how \(repo) merges isn't known"]) }
        return reasons.isEmpty ? .yes(pull.name, commit: pull.head, method: method, inStack: chain != nil) : .no(reasons)
    }

    /// For one failed check of an open pull request on the board: a first try, of a run that has ended, that the pull request itself started.
    /// Never a push's, a release's or a deployment's.
    public static func rerun(_ check: Check, of pull: Known<PullFacts>, answer: Answer<RerunYes>) -> RerunVerdict {
        switch answer {
        case .never: return .no("never asked")
        case .no: return .no("the person said no")
        case .paused: return .no("paused until you say yes again")
        case .yes: break
        }
        guard let facts = pull.fresh else { return .no("what's known of it isn't fresh") }
        guard facts.state == .open else { return .no("the pull request is \(facts.state.rawValue)") }
        guard check.job != nil else { return .no("not a GitHub Actions job") }
        // As the facts have it now, whatever the caller read before: a job of an earlier commit or try isn't among them.
        guard let current = facts.checks.all.first(where: { $0.job == check.job }) else { return .no("not a check of its latest commit") }
        guard current.result == .failed else { return .no("it hasn't failed") }
        guard current.run != nil else { return .no("not a GitHub Actions job") }
        guard current.event == "pull_request" else { return .no("not a pull request run") }
        guard let attempt = current.attempt else { return .no("which try this is isn't known") }
        guard attempt == 1 else { return .no("already re-run once") }
        guard current.runEnded else { return .no("its run hasn't finished") }
        return .yes
    }
}
