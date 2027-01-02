import Foundation

// What's asked of GitHub to find what somebody's words mean, and what it gives: names, titles, who and when. Never a description, a comment or code.

/// One question of that kind, a read as every other.
public enum GitHubLookup: Hashable, Sendable {
    /// Pull requests and issues, by a search in GitHub's own syntax.
    case things(String)
    case repositories(String)
    /// People and organizations.
    case people(String)
    /// A repository's releases, the newest first.
    case releases(RepoName)
    /// A repository's branches whose names have these letters.
    case branches(RepoName, String)
    /// The pull requests that close an issue, which is given by its number as a pull request's is.
    case fixes(PullName)
}

/// Something found: what it is, its title, and the rest of what tells it from others, in words.
public struct GitHubFind: Hashable, Sendable {
    public let link: GitHubLink
    public let title: String
    /// "pull request, open, by priya, updated 2026-12-30".
    public let detail: String

    public init(_ link: GitHubLink, title: String, detail: String) {
        self.link = link
        self.title = title
        self.detail = detail
    }
}

/// What's around the person: where they work, and the open pull requests and issues they're part of. What somebody means is mostly one of these.
public struct GitHubAround: Equatable, Sendable {
    public var login: String
    /// The latest worked in first.
    public var repositories: [RepoName]
    public var open: [GitHubFind]

    public init(login: String = "", repositories: [RepoName] = [], open: [GitHubFind] = []) {
        self.login = login
        self.repositories = repositories
        self.open = open
    }
}
