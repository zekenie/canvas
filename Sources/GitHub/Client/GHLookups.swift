import CanvasRPC
import Foundation

// Looking for what somebody's words mean: a few of each, by what GitHub thinks is nearest.

extension GHQueries {
    private static let pull = """
        __typename ... on PullRequest {
          number title state isDraft updatedAt headRefName author { login } repository { nameWithOwner } labels(first: 5) { nodes { name } } }
        """
    /// A pull request or an issue, as it's told from others.
    private static let thing = """
        \(pull)
        ... on Issue { number title state stateReason updatedAt author { login } repository { nameWithOwner } labels(first: 5) { nodes { name } } }
        """

    static let things = "query($search: String!) { search(query: $search, type: ISSUE_ADVANCED, first: 12) { nodes { \(thing) } } }"

    static let repositoriesFound = """
        query($search: String!) { search(query: $search, type: REPOSITORY, first: 10) { nodes { ... on Repository { nameWithOwner description pushedAt } } } }
        """

    static let people = """
        query($search: String!) { search(query: $search, type: USER, first: 10) { nodes { __typename
          ... on User { login name } ... on Organization { login name } } } }
        """

    static let releases = """
        query($owner: String!, $name: String!) { repository(owner: $owner, name: $name) { nameWithOwner
          releases(first: 12, orderBy: {field: CREATED_AT, direction: DESC}) { nodes { name tagName isLatest isPrerelease isDraft createdAt publishedAt } } } }
        """

    static let branches = """
        query($owner: String!, $name: String!, $search: String!) { repository(owner: $owner, name: $name) { nameWithOwner
          refs(refPrefix: "refs/heads/", query: $search, first: 20) { nodes { name target { ... on Commit { committedDate } } } } } }
        """

    static let fixes = """
        query($owner: String!, $name: String!, $number: Int!) { repository(owner: $owner, name: $name) { issue(number: $number) {
          closedByPullRequestsReferences(first: 10, includeClosedPrs: true) { nodes { \(pull) } } } } }
        """

    static let around = """
        query($search: String!) { viewer { login
          repositories(first: 30, orderBy: {field: PUSHED_AT, direction: DESC}, affiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER],
            ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER]) { nodes { nameWithOwner } }
          repositoriesContributedTo(first: 30, orderBy: {field: PUSHED_AT, direction: DESC},
            contributionTypes: [COMMIT, ISSUE, PULL_REQUEST, PULL_REQUEST_REVIEW]) { nodes { nameWithOwner } } }
          search(query: $search, type: ISSUE_ADVANCED, first: 30) { nodes { \(thing) } } }
        """
}

extension GHAnswer {
    /// A few of anything, those this account can't see left out.
    struct Few<Value: Decodable>: Decodable {
        var nodes: [Value?]?
        var all: [Value] { nodes?.compactMap { $0 } ?? [] }
    }

    struct Hits<Value: Decodable>: Decodable { var search: Few<Value>? }

    struct Owned: Decodable { var nameWithOwner: String }

    /// A pull request or an issue: nothing of it where it's neither.
    struct Thing: Decodable {
        var type: String
        var number: Int?
        var title: String?
        var state: String?
        var stateReason: String?
        var isDraft: Bool?
        var updatedAt: Date?
        var headRefName: String?
        var author: Login?
        var repository: Owned?
        var labels: Few<Label>?
        struct Label: Decodable { var name: String }

        private enum CodingKeys: String, CodingKey {
            case number, title, state, stateReason, isDraft, updatedAt, headRefName, author, repository, labels
            case type = "__typename"
        }

        var found: GitHubFind? {
            guard let number, let title, let state, let repo = repository.flatMap({ RepoName($0.nameWithOwner) }) else { return nil }
            let isPull = type == "PullRequest"
            var said = [isPull ? "pull request" : "issue", isDraft == true && state == "OPEN" ? "draft" : state.lowercased(),
                        stateReason == "NOT_PLANNED" ? "not planned" : nil, author.map { "by \($0.login)" }, headRefName.map { "branch \($0)" },
                        updatedAt.map { "updated \(GHFind.day($0))" }]
            let labels = labels?.all.map(\.name) ?? []
            if !labels.isEmpty { said.append("labels \(labels.joined(separator: " + "))") }
            let link: GitHubLink = isPull ? .pull(PullName(repo: repo, number: number)) : .item(ItemName(.issue(number), in: repo))
            return GitHubFind(link, title: title, detail: said.compactMap { $0 }.joined(separator: ", "))
        }
    }

    struct RepositoryFound: Decodable {
        var nameWithOwner: String?
        var description: String?
        var pushedAt: Date?
    }

    struct Person: Decodable {
        var type: String
        var login: String?
        var name: String?
        private enum CodingKeys: String, CodingKey {
            case login, name
            case type = "__typename"
        }
    }

    struct Releases: Decodable {
        var nameWithOwner: String
        var releases: Few<Release>?

        struct Release: Decodable {
            var name: String?
            var tagName: String
            var isLatest: Bool
            var isPrerelease: Bool
            var isDraft: Bool
            var createdAt: Date
            var publishedAt: Date?
        }
    }

    struct Branches: Decodable {
        var nameWithOwner: String
        var refs: Few<Ref>?

        struct Ref: Decodable {
            struct Target: Decodable { var committedDate: Date? }
            var name: String
            var target: Target?
        }
    }

    struct Fixed: Decodable {
        struct Issue: Decodable { var closedByPullRequestsReferences: Few<Thing>? }
        var issue: Issue?
    }

    struct Around: Decodable {
        struct Viewer: Decodable {
            var login: String
            var repositories: Few<Owned>?
            var repositoriesContributedTo: Few<Owned>?
        }
        var viewer: Viewer
        var search: Few<Thing>?
    }
}

private enum GHFind {
    /// A day as it's told, with no time: what's nearer than another is enough.
    static func day(_ date: Date) -> String { date.formatted(.iso8601.year().month().day()) }
}

extension GHClient {
    public func around() async throws(GitHubTrouble) -> GitHubAround {
        let answer: GHAnswer.Around = try await ask(GHQueries.around, ["search": "is:open involves:@me sort:updated-desc"])
        var repositories: [RepoName] = []
        for found in (answer.viewer.repositoriesContributedTo?.all ?? []) + (answer.viewer.repositories?.all ?? []) {
            if let name = RepoName(found.nameWithOwner), !repositories.contains(name) { repositories.append(name) }
        }
        return GitHubAround(login: answer.viewer.login, repositories: repositories, open: answer.search?.all.compactMap(\.found) ?? [])
    }

    public func look(for lookup: GitHubLookup) async throws(GitHubTrouble) -> [GitHubFind] {
        func owned(_ repo: RepoName, _ more: [String: JSON] = [:]) -> [String: JSON] {
            more.merging(["owner": .string(repo.owner), "name": .string(repo.name)]) { _, own in own }
        }
        switch lookup {
        case .things(let text):
            let answer: GHAnswer.Hits<GHAnswer.Thing> = try await ask(GHQueries.things, ["search": .string(text)])
            return answer.search?.all.compactMap(\.found) ?? []
        case .repositories(let text):
            let answer: GHAnswer.Hits<GHAnswer.RepositoryFound> = try await ask(GHQueries.repositoriesFound, ["search": .string(text)])
            return (answer.search?.all ?? []).compactMap { found in
                guard let name = found.nameWithOwner.flatMap({ RepoName($0) }) else { return nil }
                let said = ["repository", found.pushedAt.map { "pushed \(GHFind.day($0))" }].compactMap { $0 }.joined(separator: ", ")
                return GitHubFind(.repository(name), title: found.description ?? "", detail: said)
            }
        case .people(let text):
            let answer: GHAnswer.Hits<GHAnswer.Person> = try await ask(GHQueries.people, ["search": .string(text)])
            return (answer.search?.all ?? []).compactMap { found in
                guard let login = found.login else { return nil }
                return GitHubFind(.item(ItemName(.account(login))), title: found.name ?? "", detail: found.type == "Organization" ? "organization" : "person")
            }
        case .releases(let repo):
            let answer: GHAnswer.InRepository<GHAnswer.Releases> = try await ask(GHQueries.releases, owned(repo))
            guard let holder = answer.repository, let repo = RepoName(holder.nameWithOwner) else { return [] }
            return (holder.releases?.all ?? []).filter { !$0.isDraft }.map { release in
                let said = ["release", release.isLatest ? "latest" : release.isPrerelease ? "pre-release" : nil,
                            "published \(GHFind.day(release.publishedAt ?? release.createdAt))"]
                return GitHubFind(.item(ItemName(.release(release.tagName), in: repo)), title: release.name ?? "", detail: said.compactMap { $0 }.joined(separator: ", "))
            }
        case .branches(let repo, let text):
            let answer: GHAnswer.InRepository<GHAnswer.Branches> = try await ask(GHQueries.branches, owned(repo, ["search": .string(text)]))
            guard let holder = answer.repository, let repo = RepoName(holder.nameWithOwner) else { return [] }
            return (holder.refs?.all ?? []).map { branch in
                let said = ["branch", branch.target?.committedDate.map { "last commit \(GHFind.day($0))" }].compactMap { $0 }.joined(separator: ", ")
                return GitHubFind(.item(ItemName(.tree(branch.name), in: repo)), title: "", detail: said)
            }
        case .fixes(let issue):
            let answer: GHAnswer.InRepository<GHAnswer.Fixed> = try await ask(GHQueries.fixes, owned(issue.repo, ["number": .number(Double(issue.number))]))
            return answer.repository?.issue?.closedByPullRequestsReferences?.all.compactMap(\.found) ?? []
        }
    }
}
