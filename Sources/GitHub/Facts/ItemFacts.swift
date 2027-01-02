import Foundation

/// What GitHub says of anything else with a page: what each of them has, and nothing where one has none. No text of theirs is in it but a title, a
/// commit's first line, and names.
public struct ItemFacts: Codable, Equatable, Sendable {
    /// A release, next to the others.
    public enum Release: String, Codable, Sendable { case latest, early, draft, other }
    /// A workflow run, as it ended or hasn't.
    public enum Run: String, Codable, Sendable { case passed, failed, running, waiting, cancelled, skipped }

    /// An issue's title, a commit's first line, a release's name, a workflow's, a person's; for a branch's or a file's, its last commit's first line.
    public var title: String
    /// Who wrote it, committed it last or published it, and when that was; of an issue that closed, when it did.
    public var by: String?
    public var at: Date?
    /// How an issue stands; a pull request's, where the number is one's.
    public var state: SearchFacts.Found.State?
    public var isPull: Bool
    public var comments: Int?
    /// A commit's, and the last one's of a branch.
    public var checks: Checks?
    public var additions: Int?
    public var deletions: Int?
    /// A branch against the main one.
    public var main: String?
    public var ahead: Int?
    public var behind: Int?
    /// A file's bytes, and how many things a folder has in it.
    public var bytes: Int?
    public var entries: Int?
    public var release: Release?
    public var run: Run?
    /// A run's number in its workflow, and the branch it was of.
    public var number: Int?
    public var branch: String?
    /// A person's open pull requests and the first organization they're in; an organization's repositories.
    public var open: Int?
    public var organization: String?
    public var repositories: Int?

    public init(title: String, by: String? = nil, at: Date? = nil, state: SearchFacts.Found.State? = nil, isPull: Bool = false, comments: Int? = nil,
                checks: Checks? = nil, additions: Int? = nil, deletions: Int? = nil, main: String? = nil, ahead: Int? = nil, behind: Int? = nil,
                bytes: Int? = nil, entries: Int? = nil, release: Release? = nil, run: Run? = nil, number: Int? = nil, branch: String? = nil,
                open: Int? = nil, organization: String? = nil, repositories: Int? = nil) {
        self.title = title
        self.by = by
        self.at = at
        self.state = state
        self.isPull = isPull
        self.comments = comments
        self.checks = checks
        self.additions = additions
        self.deletions = deletions
        self.main = main
        self.ahead = ahead
        self.behind = behind
        self.bytes = bytes
        self.entries = entries
        self.release = release
        self.run = run
        self.number = number
        self.branch = branch
        self.open = open
        self.organization = organization
        self.repositories = repositories
    }
}
