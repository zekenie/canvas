import Foundation

/// A stack: pull requests each based on the one below it, the lowest first, merged ones too.
public struct StackFacts: Codable, Equatable, Sendable {
    /// GitHub's own number for it; nil for a chain made by hand, worked out from the open pull requests' branches.
    public var number: Int?
    /// GitHub's id for it, which finds it when the pull request a card names has left it.
    public var id: String?
    /// The branch the lowest goes into.
    public var base: String
    public var rows: [Row]

    public struct Row: Codable, Equatable, Sendable {
        public var name: PullName
        public var id: String
        public var state: PullFacts.State
        public var mergedAt: Date?
        public var mergedBy: String?

        public init(name: PullName, id: String, state: PullFacts.State = .open, mergedAt: Date? = nil, mergedBy: String? = nil) {
            self.name = name
            self.id = id
            self.state = state
            self.mergedAt = mergedAt
            self.mergedBy = mergedBy
        }
    }

    public init(number: Int? = nil, id: String? = nil, base: String = "main", rows: [Row]) {
        self.number = number
        self.id = id
        self.base = base
        self.rows = rows
    }

    /// GitHub knows it as a stack: it moves the ones above when one merges.
    public var isGitHubs: Bool { number != nil }
    /// The lowest still open: the one that merges next.
    public var next: Row? { rows.first { $0.state == .open } }
}

/// A repository, and a branch of one.
public struct RepoFacts: Codable, Equatable, Sendable {
    public var name: RepoName
    public var id: String
    public var main: BranchFacts
    public var release: Release?
    public var open: Int
    public var canMerge: Bool

    public struct Release: Codable, Equatable, Sendable {
        public var tag: String
        public var at: Date

        public init(tag: String, at: Date) {
            self.tag = tag
            self.at = at
        }
    }

    public init(name: RepoName, id: String, main: BranchFacts, release: Release? = nil, open: Int = 0, canMerge: Bool = true) {
        self.name = name
        self.id = id
        self.main = main
        self.release = release
        self.open = open
        self.canMerge = canMerge
    }
}

public struct BranchFacts: Codable, Equatable, Sendable {
    public var name: String
    public var head: String
    public var headAt: Date
    public var checks: Checks

    public init(name: String = "main", head: String, headAt: Date, checks: Checks = Checks()) {
        self.name = name
        self.head = head
        self.headAt = headAt
        self.checks = checks
    }
}

/// What's on somebody's plate, on a board or not, as GitHub's search has it. Each is also a pull request to be asked about by its id.
public struct Plate: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var name: PullName
        public var id: String
        public var title: String
        public var updatedAt: Date

        public init(name: PullName, id: String, title: String, updatedAt: Date) {
            self.name = name
            self.id = id
            self.title = title
            self.updatedAt = updatedAt
        }
    }
    /// The viewer's own; asked of them by name; asked of a team of theirs alone; reviewed by them and still open.
    public var mine: [Entry]
    public var asked: [Entry]
    public var team: [Entry]
    public var reviewed: [Entry]
    /// There are more than it lists.
    public var isCut: Bool

    /// The most each list has.
    public static let most = 300

    public init(mine: [Entry] = [], asked: [Entry] = [], team: [Entry] = [], reviewed: [Entry] = [], isCut: Bool = false) {
        self.mine = mine
        self.asked = asked
        self.team = team
        self.reviewed = reviewed
        self.isCut = isCut
    }

    public var everyone: [Entry] { mine + asked + team + reviewed }
}

/// What a search finds: how many, and the first of them in the order GitHub gives them.
public struct SearchFacts: Codable, Equatable, Sendable {
    public struct Found: Codable, Equatable, Sendable {
        /// An issue is open, `done` or `notPlanned`; the rest are a pull request's.
        public enum State: String, Codable, Sendable { case open, draft, merged, closed, done, notPlanned }
        public var name: FoundName
        public var title: String
        public var state: State
        public var updatedAt: Date

        public init(name: FoundName, title: String, state: State = .open, updatedAt: Date) {
            self.name = name
            self.title = title
            self.state = state
            self.updatedAt = updatedAt
        }
    }
    /// However many it lists.
    public var count: Int
    public var found: [Found]

    /// The most it lists: more than a card has room for, and as few as an agent reads through.
    public static let most = 50

    public init(count: Int? = nil, found: [Found] = []) {
        self.count = count ?? found.count
        self.found = found
    }
}

/// The little asked of every pull request every minute, to tell which moved: whole facts are asked for only those.
public struct PullPulse: Codable, Equatable, Sendable {
    /// Everything it says, in one string, so two are compared and never read.
    public var print: String
    public var head: String
    public var mergeable: PullFacts.Mergeable
    public var mergeState: PullFacts.MergeState

    public init(print: String, head: String, mergeable: PullFacts.Mergeable = .yes, mergeState: PullFacts.MergeState = .unknown) {
        self.print = print
        self.head = head
        self.mergeable = mergeable
        self.mergeState = mergeState
    }
}

/// An open pull request's branches, from which a chain made by hand is worked out.
public struct OpenPull: Codable, Equatable, Sendable {
    public var name: PullName
    public var id: String
    public var headBranch: String
    public var base: String
    public var isFromFork: Bool

    public init(name: PullName, id: String, headBranch: String, base: String, isFromFork: Bool = false) {
        self.name = name
        self.id = id
        self.headBranch = headBranch
        self.base = base
        self.isFromFork = isFromFork
    }
}

/// What this Mac noticed itself, as GitHub gives no date or no trace for it.
public struct Noticed: Codable, Equatable, Sendable {
    /// Since when it has had conflicts, or been behind; nil where it was so already when first seen.
    public var conflictsSince: Date?
    public var behindSince: Date?
    /// The names of the checks seen to pass on the commit before this one, which isn't landed while any of them could still report on it.
    public var passedBefore: [String]
    /// The checks seen to fail on this commit, by name with the job: one that passes now passed on a later try.
    public var failedHere: [String: Int]
    /// The commit `failedHere` is of.
    public var head: String?
    /// When this Mac first saw that commit: GitHub dates a commit by when it was made, which may be long before it was pushed.
    public var headSeenAt: Date?

    public init(conflictsSince: Date? = nil, behindSince: Date? = nil, passedBefore: [String] = [], failedHere: [String: Int] = [:], head: String? = nil,
                headSeenAt: Date? = nil) {
        self.conflictsSince = conflictsSince
        self.behindSince = behindSince
        self.passedBefore = passedBefore
        self.failedHere = failedHere
        self.head = head
        self.headSeenAt = headSeenAt
    }
}

/// Why GitHub gave no answer.
public enum GitHubTrouble: Codable, Hashable, Sendable, Error {
    /// There's no `gh` on this Mac.
    case notInstalled
    /// `gh` isn't signed in to github.com.
    case signedOut
    /// No network, or none to GitHub.
    case offline
    /// It isn't there, or this account can't see it: GitHub doesn't say which.
    case notFound
    /// This account's requests are used up until then.
    case limited(until: Date?)
    /// It took too long, or asked for too much at once: less is asked next time.
    case tooMuch
    /// GitHub answered with something else; its status, never its words.
    case server(Int)
    case cancelled
}

/// What's known of a thing on GitHub at a moment, as a card shows it.
public enum Known<Facts: Equatable & Sendable>: Equatable, Sendable {
    /// Never asked before, and asked now.
    case waiting
    /// `asOf` is nil while they're fresh; else when they were (offline, or still catching up).
    case facts(Facts, asOf: Date?)
    /// It can't be told, and what was last known, if anything.
    case trouble(GitHubTrouble, last: Facts?)

    public var facts: Facts? {
        switch self {
        case .waiting: nil
        case .facts(let facts, _): facts
        case .trouble(_, let last): last
        }
    }
    /// The facts, only while they're fresh: what a verdict or a count goes by.
    public var fresh: Facts? {
        if case .facts(let facts, asOf: nil) = self { facts } else { nil }
    }
}
