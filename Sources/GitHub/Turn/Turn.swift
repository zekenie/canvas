import Foundation

/// Whose turn it is on a pull request, why and since when: the card's first line, the group's count and the agent's read, all of them this
/// one value (`TurnRule`).
public struct Turn: Equatable, Sendable {
    public enum Whose: String, Codable, Sendable { case yours, theirs, done }
    /// Why, for what's asked of it by code; what a person reads is `words`.
    public enum Reason: String, Codable, CaseIterable, Sendable {
        case merged, closed
        // Somebody else's.
        case answeredYou, pushedSinceYourReview, askedAgain, waitingOnYou, askedOfTeam, youApproved, waitingOnAuthor
        // Your own.
        case changesAsked, checkFailed, conflicts, behind, commented, merging, checksWait, checksRunning, needsReviewer, ready, readyForMaintainer, blocked
        /// Your own, or somebody else's.
        case draft, waitingOnSomeone
        /// Ready, but above one that isn't merged in its stack.
        case approvedAfter
    }
    public var whose: Whose
    public var reason: Reason
    /// "sam asked for changes", without a number.
    public var words: String
    /// Since when; nil where nobody can say.
    public var since: Date?

    public init(_ whose: Whose, _ reason: Reason, _ words: String, since: Date? = nil) {
        self.whose = whose
        self.reason = reason
        self.words = words
        self.since = since
    }
}

/// The rule: pure, first match wins. Automations never count.
public enum TurnRule {
    /// Whose turn it is on `pull` for `viewer`. `stack` is the one it's in, where it's known: what GitHub pushes itself when a lower one merges
    /// is no news, and one above the next to merge isn't ready yet.
    public static func turn(of pull: PullFacts, viewer: String, noticed: Noticed = Noticed(), in stack: StackFacts? = nil) -> Turn {
        switch pull.state {
        case .merged: Turn(.done, .merged, "Merged", since: pull.mergedAt)
        case .closed: Turn(.done, .closed, "Closed", since: pull.closedAt)
        case .open:
            pull.author.isLogin(viewer) ? own(pull, viewer: viewer, noticed: noticed, in: stack) : others(pull, viewer: viewer, in: stack)
        }
    }

    private static func own(_ pull: PullFacts, viewer: String, noticed: Noticed, in stack: StackFacts?) -> Turn {
        // A review asked for again is answered: it's the reviewer's to hold.
        if let review = pull.changesRequests.first(where: { $0.counts && !$0.by.isLogin(viewer) && !pull.isAsked($0.by.login) }) {
            return Turn(.yours, .changesAsked, "\(review.by.login) asked for changes", since: review.at)
        }
        if let failed = pull.checks.failedWords {
            return Turn(.yours, .checkFailed, failed, since: pull.checks.failed.compactMap(\.endedAt).min())
        }
        if pull.hasConflicts { return Turn(.yours, .conflicts, "Conflicts with \(pull.base)", since: noticed.conflictsSince) }
        if pull.isBehind { return Turn(.yours, .behind, "Behind \(pull.base)", since: noticed.behindSince) }
        if let word = lastComment(on: pull, viewer: viewer) { return Turn(.yours, .commented, "\(word.by) commented", since: word.at) }
        if pull.isDraft { return Turn(.theirs, .draft, "Draft", since: pull.createdAt) }
        if let since = pull.queuedAt ?? pull.autoMergeAt { return Turn(.theirs, .merging, "Merging", since: since) }
        if let since = pull.checks.waitsSince { return Turn(.theirs, .checksWait, "Checks waiting for approval", since: since) }
        if let turn = waitingOnAsked(pull) { return turn }
        if pull.checks.running > 0 {
            let since = pull.checks.startedAt ?? pull.checks.all.filter { $0.result == .running }.compactMap(\.startedAt).min()
            return Turn(.theirs, .checksRunning, "Checks running", since: since)
        }
        if pull.decision == .reviewRequired { return Turn(.theirs, .needsReviewer, "Needs a reviewer", since: pull.readyAt ?? pull.createdAt) }

        let approvals = pull.reviews.filter { $0.says == .approved }.map(\.at)
        let since = (approvals + [pull.checks.endedAt].compactMap { $0 }).max()
        let isClean = pull.mergeable == .yes && [.clean, .hasHooks, .unstable].contains(pull.mergeState) && pull.decision != .changesRequested
        // Above the next to merge, GitHub may well call it blocked: an approval still says what it is.
        if let next = stack?.next, isAbove(next.name, pull.name, in: stack), pull.decision == .approved || isClean {
            let word = pull.decision == .approved || !approvals.isEmpty ? "Approved" : "Ready"
            return Turn(.theirs, .approvedAfter, "\(word), after \(next.name.short)", since: since)
        }
        // GitHub is still working it out: never ready meanwhile, and nothing is in the way that anybody could say.
        if pull.mergeable == .unknown || pull.mergeState == .unknown { return Turn(.theirs, .waitingOnSomeone, "Waiting on GitHub") }
        guard isClean else { return Turn(.theirs, .blocked, "Blocked") }
        return pull.canMerge ? Turn(.yours, .ready, "Ready to merge", since: since)
            : Turn(.theirs, .readyForMaintainer, "Ready, waiting on a maintainer", since: since)
    }

    private static func others(_ pull: PullFacts, viewer: String, in stack: StackFacts?) -> Turn {
        let author = pull.author.login
        if let word = lastComment(on: pull, viewer: viewer) { return Turn(.yours, .answeredYou, "\(word.by) answered you", since: word.at) }
        func pushed(since commit: String?) -> Bool {
            guard let commit else { return false }
            return !onlyGitHubPushed(from: commit, to: pull, in: stack)
        }
        if pushed(since: pull.myReview?.commit) { return Turn(.yours, .pushedSinceYourReview, "\(author) pushed since your review", since: pull.headAt) }
        if let ask = pull.asked.last(where: { $0.of.isPerson(viewer) }) {
            guard pull.myReview != nil else { return Turn(.yours, .waitingOnYou, "Waiting on you", since: ask.at) }
            let by = ask.by.flatMap { $0.hasSuffix("[bot]") || $0.caseInsensitiveCompare(viewer) == .orderedSame ? nil : $0 } ?? author
            return Turn(.yours, .askedAgain, "\(by) asked again", since: ask.at)
        }

        // Changes asked for: the author holds it until they push, then whoever asked does.
        let standing = pull.changesRequests.filter { $0.counts && !pull.isAsked($0.by.login) }
        if let review = standing.first(where: { !pushed(since: $0.commit) }) {
            return Turn(.theirs, .waitingOnAuthor, "Waiting on \(author)", since: review.at)
        }
        if let review = standing.first {
            // The viewer's own, with a later word of theirs on what was pushed: the author's again.
            if review.by.isLogin(viewer) { return Turn(.theirs, .waitingOnAuthor, "Waiting on \(author)", since: pull.myReview?.at) }
            return Turn(.theirs, .waitingOnSomeone, "Waiting on \(review.by.login)", since: pull.headAt)
        }
        if let ask = pull.asked.last(where: { $0.of.isTeam }), let team = ask.of.waitedOn {
            return Turn(.theirs, .askedOfTeam, "Asked of \(team)", since: ask.at)
        }
        let approval = pull.reviews.last { $0.by.isLogin(viewer) && $0.says == .approved } ?? pull.myReview.flatMap { $0.says == .approved ? $0 : nil }
        if let approval { return Turn(.theirs, .youApproved, "You approved", since: approval.at) }
        if pull.isDraft { return Turn(.theirs, .draft, "Draft", since: pull.createdAt) }
        if let review = pull.myReview { return Turn(.theirs, .waitingOnAuthor, "Waiting on \(author)", since: review.at) }
        return waitingOnAsked(pull) ?? Turn(.theirs, .waitingOnAuthor, "Waiting on \(author)", since: pull.readyAt ?? pull.createdAt)
    }

    /// The newest request nobody has answered.
    private static func waitingOnAsked(_ pull: PullFacts) -> Turn? {
        guard let ask = pull.asked.last(where: { $0.of.waitedOn != nil }), let name = ask.of.waitedOn else { return nil }
        return Turn(.theirs, .waitingOnSomeone, "Waiting on \(name)", since: ask.at)
    }

    /// The newest comment of the team's waiting for the viewer's answer.
    private static func lastComment(on pull: PullFacts, viewer: String) -> WaitingWord? {
        asks(of: pull, viewer: viewer).last { !$0.isOutsiders && $0.what != .review }
    }

    private static func isAbove(_ lower: PullName, _ upper: PullName, in stack: StackFacts?) -> Bool {
        guard let rows = stack?.rows, let below = rows.firstIndex(where: { $0.name == lower }), let above = rows.firstIndex(where: { $0.name == upper }) else {
            return false
        }
        return above > below
    }

    /// How soon after a merge GitHub pushes the ones above: measured at seven seconds, and a person's own push may come soon after.
    private static let restackWindow: TimeInterval = 60

    /// Whether every push from `commit` to the head of `pull` was GitHub's own, made as a lower one of `stack` merged. Only a stack GitHub
    /// knows: one made by hand is never pushed for anybody.
    public static func onlyGitHubPushed(from commit: String, to pull: PullFacts, in stack: StackFacts?) -> Bool {
        if commit == pull.head { return true }
        guard let stack, stack.isGitHubs, let index = stack.rows.firstIndex(where: { $0.name == pull.name }) else { return false }
        var merged = stack.rows[..<index].filter { $0.state == .merged }
        // A forced push tells who and from where to where. GitHub's are by whoever merged, just after, one for all that had merged by then:
        // another by the same person is their own. An ordinary push after or between them leaves no trace here, so the chain doesn't reach the head.
        var at = commit
        for push in pull.pushes {
            let isRestack = merged.contains { row in
                guard let by = row.mergedBy, let mergedAt = row.mergedAt else { return false }
                return by.caseInsensitiveCompare(push.by) == .orderedSame && (0...restackWindow).contains(push.at.timeIntervalSince(mergedAt))
            }
            guard isRestack else { continue }
            // Used up by one made before `commit` too.
            merged.removeAll { $0.mergedAt.map { $0 <= push.at } ?? true }
            if push.before == at { at = push.after }
        }
        return at == pull.head
    }

    /// What waits for the viewer's answer on a pull request, oldest first: a teammate's comments since their last word, a request for changes
    /// with nothing on any line; and, marked, anybody else's.
    ///
    /// On the viewer's own, a thread waits until it's resolved or answered in it, and asking for somebody's review again answers what they
    /// said before. On somebody else's, only what came after the viewer's own words, where they have said something.
    public static func asks(of pull: PullFacts, viewer: String) -> [WaitingWord] {
        let isOwn = pull.author.isLogin(viewer)
        let lastWord = pull.lastWord(of: viewer)
        var words: [WaitingWord] = []
        func isAnswered(_ person: Person, at date: Date) -> Bool {
            guard isOwn else { return false }
            return (pull.asked + pull.askedBefore).contains { ask in
                guard ask.of.isPerson(person.login), let asked = ask.at, ask.by.map({ $0.caseInsensitiveCompare(viewer) == .orderedSame }) ?? true else {
                    return false
                }
                return date <= asked
            }
        }
        func take(_ what: WaitingWord.What, _ remark: Remark, after: Date?) {
            guard !remark.by.isBot, !remark.by.isLogin(viewer), remark.at > after ?? .distantPast, !isAnswered(remark.by, at: remark.at) else { return }
            words.append(WaitingWord(what, id: remark.id, by: remark.by.login, at: remark.at,
                                     isOutsiders: !pull.isTeam(remark.by, isMember: remark.isMember)))
        }

        if isOwn || lastWord != nil {
            for remark in pull.remarks { take(.comment, remark, after: lastWord) }
        }
        for thread in pull.threads where !thread.isResolved {
            let mine = thread.remarks.lastIndex { $0.by.isLogin(viewer) }
            guard isOwn || thread.isMine || mine != nil else { continue }
            for remark in thread.remarks[(mine.map { $0 + 1 } ?? 0)...] { take(.onLine, remark, after: isOwn ? nil : lastWord) }
        }
        if isOwn {
            for review in pull.changesRequests where review.onLines == 0 && !review.by.isLogin(viewer) && !pull.isAsked(review.by.login) {
                words.append(WaitingWord(.review, id: review.id, by: review.by.login, at: review.at,
                                         isOutsiders: !pull.isTeam(review.by, isMember: review.counts)))
            }
        }
        return words.sorted { $0.at < $1.at }
    }
}

/// A comment or a review waiting for the viewer's answer, by its id.
public struct WaitingWord: Equatable, Sendable {
    public enum What: String, Codable, Sendable { case comment, onLine, review }
    public var what: What
    public var id: Int?
    public var by: String
    public var at: Date
    /// By nobody of the team: it's counted, and never makes it anyone's turn.
    public var isOutsiders: Bool

    public init(_ what: What, id: Int?, by: String, at: Date, isOutsiders: Bool = false) {
        self.what = what
        self.id = id
        self.by = by
        self.at = at
        self.isOutsiders = isOutsiders
    }
}
