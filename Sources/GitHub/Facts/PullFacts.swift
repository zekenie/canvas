import Foundation

// What GitHub says, as values: no network, no board, no clock. A comment's words, a log and a description are never asked for, so none is
// here. Kept on this Mac between launches (Codable), never in a board's file.

/// Someone on GitHub.
public struct Person: Codable, Hashable, Sendable {
    public var login: String
    /// An app or an automation: never somebody whose turn it is, or who asks anything.
    public var isBot: Bool

    public init(_ login: String, isBot: Bool = false) {
        self.login = login
        self.isBot = isBot
    }

    /// The same person whatever the case, as GitHub has it.
    public func isLogin(_ other: String) -> Bool { login.caseInsensitiveCompare(other) == .orderedSame }
}

/// Who was asked to review.
public enum Reviewer: Codable, Hashable, Sendable {
    case person(String)
    /// `acme/platform`.
    case team(String)
    /// A team this account can't see the name of.
    case someone

    public func isPerson(_ login: String) -> Bool {
        if case .person(let name) = self { name.caseInsensitiveCompare(login) == .orderedSame } else { false }
    }
}

public struct PullFacts: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable { case open, merged, closed }
    public enum Mergeable: String, Codable, Sendable { case yes, conflicting, unknown }
    /// GitHub's own word on whether it may be merged now (`mergeStateStatus`).
    public enum MergeState: String, Codable, Sendable { case clean, hasHooks, unstable, behind, blocked, dirty, draft, unknown }
    public enum Decision: String, Codable, Sendable { case approved, changesRequested, reviewRequired }

    // Which one.
    /// In GitHub's own letters.
    public var name: PullName
    /// GitHub's id for it, which stays through a rename or a transfer.
    public var id: String
    public var title: String
    public var author: Person

    // Where it is.
    public var state: State
    public var isDraft: Bool
    public var createdAt: Date
    /// When it stopped being a draft, if it ever was one.
    public var readyAt: Date?
    public var mergedAt: Date?
    public var mergedBy: String?
    public var closedAt: Date?

    // Its code.
    public var additions: Int
    public var deletions: Int
    /// The commit at its head, whole, and when it got there: the earliest of the commit's checks, else the commit's own date.
    public var head: String
    public var headAt: Date
    public var headBranch: String
    /// Its branch is in another repository.
    public var isFromFork: Bool
    /// The branch it goes into, and the one its repository's work does; nil where that isn't known.
    public var base: String
    public var defaultBranch: String?
    /// The last forced pushes, oldest first.
    public var pushes: [Push]

    // Whether it can go in.
    public var mergeable: Mergeable
    /// Asked only of the viewer's own and of a stack's rows, so `unknown` for the rest.
    public var mergeState: MergeState
    public var decision: Decision?
    /// Whether this account may merge into the repository.
    public var canMerge: Bool
    /// What the repository merges by, by default, in the words the merge call takes: `merge`, `squash` or `rebase`.
    public var mergeMethod: String?
    /// When somebody set it to merge by itself, and when it went into the merge queue.
    public var autoMergeAt: Date?
    public var queuedAt: Date?

    // Who is asked, and what they said.
    /// Asked now and not yet answered, oldest first.
    public var asked: [Ask]
    /// The last requests ever made, answered ones too, oldest first.
    public var askedBefore: [Ask]
    /// The latest review of each person that says something of the whole (approved, changes asked), oldest first; and the viewer's own latest
    /// whatever it says.
    public var reviews: [Review]
    public var myReview: Review?
    /// The threads on its lines, and what's said on the whole, each oldest first: who, when and what id, never what.
    public var threads: [CommentThread]
    public var remarks: [Remark]
    /// Every comment there is, as GitHub counts them.
    public var comments: Int

    public var checks: Checks
    /// The stack GitHub says it's in.
    public var stack: StackFacts?

    public init(name: PullName, id: String, title: String, author: Person, state: State = .open, isDraft: Bool = false, createdAt: Date, readyAt: Date? = nil,
                mergedAt: Date? = nil, mergedBy: String? = nil, closedAt: Date? = nil, additions: Int = 0, deletions: Int = 0, head: String, headAt: Date,
                headBranch: String = "", isFromFork: Bool = false, base: String = "main", defaultBranch: String? = "main", pushes: [Push] = [], mergeable: Mergeable = .yes,
                mergeState: MergeState = .unknown, decision: Decision? = nil, canMerge: Bool = true, mergeMethod: String? = "squash", autoMergeAt: Date? = nil,
                queuedAt: Date? = nil, asked: [Ask] = [], askedBefore: [Ask] = [], reviews: [Review] = [], myReview: Review? = nil,
                threads: [CommentThread] = [], remarks: [Remark] = [], comments: Int = 0, checks: Checks = Checks(), stack: StackFacts? = nil) {
        self.name = name
        self.id = id
        self.title = title
        self.author = author
        self.state = state
        self.isDraft = isDraft
        self.createdAt = createdAt
        self.readyAt = readyAt
        self.mergedAt = mergedAt
        self.mergedBy = mergedBy
        self.closedAt = closedAt
        self.additions = additions
        self.deletions = deletions
        self.head = head
        self.headAt = headAt
        self.headBranch = headBranch
        self.isFromFork = isFromFork
        self.base = base
        self.defaultBranch = defaultBranch
        self.pushes = pushes
        self.mergeable = mergeable
        self.mergeState = mergeState
        self.decision = decision
        self.canMerge = canMerge
        self.mergeMethod = mergeMethod
        self.autoMergeAt = autoMergeAt
        self.queuedAt = queuedAt
        self.asked = asked
        self.askedBefore = askedBefore
        self.reviews = reviews
        self.myReview = myReview
        self.threads = threads
        self.remarks = remarks
        self.comments = comments
        self.checks = checks
        self.stack = stack
    }

    /// When it was merged or closed.
    public var finishedAt: Date? { mergedAt ?? closedAt }
}

/// A forced push: from one commit to another, by whom.
public struct Push: Codable, Equatable, Sendable {
    public var by: String
    public var at: Date
    public var before: String
    public var after: String

    public init(by: String, at: Date, before: String, after: String) {
        self.by = by
        self.at = at
        self.before = before
        self.after = after
    }
}

/// A request for a review. `at` is nil where GitHub no longer says when (it's older than the last few it tells).
public struct Ask: Codable, Equatable, Sendable {
    public var of: Reviewer
    public var by: String?
    public var at: Date?

    public init(_ of: Reviewer, by: String? = nil, at: Date? = nil) {
        self.of = of
        self.by = by
        self.at = at
    }
}

public struct Review: Codable, Equatable, Sendable {
    public enum Verdict: String, Codable, Sendable { case approved, changesRequested, commented, dismissed }
    public var id: Int?
    public var by: Person
    public var says: Verdict
    public var at: Date
    /// The commit it was of, whole.
    public var commit: String?
    /// Whether the reviewer may push to the repository, so their review counts there.
    public var counts: Bool
    /// How many of its comments are on lines: with none, a request for changes says what it wants in its own words.
    public var onLines: Int

    public init(id: Int? = nil, by: Person, says: Verdict, at: Date, commit: String? = nil, counts: Bool = true, onLines: Int = 0) {
        self.id = id
        self.by = by
        self.says = says
        self.at = at
        self.commit = commit
        self.counts = counts
        self.onLines = onLines
    }
}

/// One comment: who and when, and its id for reading it by.
public struct Remark: Codable, Equatable, Sendable {
    public var id: Int?
    public var by: Person
    public var at: Date
    /// An owner, a member or a collaborator of the repository.
    public var isMember: Bool

    public init(id: Int? = nil, by: Person, at: Date, isMember: Bool = true) {
        self.id = id
        self.by = by
        self.at = at
        self.isMember = isMember
    }
}

/// Comments on a line of the code, as one conversation.
public struct CommentThread: Codable, Equatable, Sendable {
    public var isResolved: Bool
    /// The viewer wrote in it, now or before the last few comments kept here.
    public var isMine: Bool
    /// The last few, oldest first.
    public var remarks: [Remark]

    public init(isResolved: Bool = false, isMine: Bool = false, remarks: [Remark]) {
        self.isResolved = isResolved
        self.isMine = isMine
        self.remarks = remarks
    }
}

/// What a commit's checks came to.
public struct Checks: Codable, Equatable, Sendable {
    /// Each check of the commit, its last run, as GitHub lists them (at most `most`).
    public var all: [Check]
    /// There are more than `all` has.
    public var isCut: Bool
    /// A run waits for somebody to let it start, since when: a first-time contributor's.
    public var waitsSince: Date?
    public var startedAt: Date?
    /// How many runs are under way with no check of theirs listed as running: a job is listed only once it starts, so one that waits for
    /// another, or for its turn, isn't in `all`. Nil in facts kept on this Mac before this was.
    public var unlisted: Int?

    public static let most = 300

    public init(_ all: [Check] = [], isCut: Bool = false, waitsSince: Date? = nil, startedAt: Date? = nil, unlisted: Int = 0) {
        self.all = all
        self.isCut = isCut
        self.waitsSince = waitsSince
        self.startedAt = startedAt
        self.unlisted = unlisted
    }

    public var failed: [Check] { all.filter { $0.result == .failed } }
    /// Passed, or had nothing to say against it.
    public var passed: Int { all.count { $0.result == .passed } }
    /// Queued or under way, a run with none listed yet as one.
    public var running: Int { all.count { $0.result == .running } + (unlisted ?? 0) }
    /// All that say something: without the skipped.
    public var counted: Int { all.count { $0.result != .skipped } + (unlisted ?? 0) }
    /// When the last one ended.
    public var endedAt: Date? { all.compactMap(\.endedAt).max() }
}

public struct Check: Codable, Equatable, Sendable {
    /// `failed` is a failure, a timeout or a start that failed, `passed` a success or a neutral one, `running` one queued or under way.
    /// A cancelled one is `failed` only where GitHub's rollup has it so.
    public enum Result: String, Codable, Sendable { case passed, failed, running, skipped }
    public var name: String
    public var result: Result
    public var startedAt: Date?
    public var endedAt: Date?
    /// A check of GitHub Actions' has a job and the run it's in; another service's has neither.
    public var job: Int?
    public var run: Int?
    /// What started the run (`pull_request`, `push`), and which try of it this is, where it was asked.
    public var event: String?
    public var attempt: Int?
    /// Its run has ended, so its jobs can be run again.
    public var runEnded: Bool

    public init(_ name: String, _ result: Result, startedAt: Date? = nil, endedAt: Date? = nil, job: Int? = nil, run: Int? = nil, event: String? = nil,
                attempt: Int? = nil, runEnded: Bool = true) {
        self.name = name
        self.result = result
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.job = job
        self.run = run
        self.event = event
        self.attempt = attempt
        self.runEnded = runEnded
    }
}
