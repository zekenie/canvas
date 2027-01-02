import CanvasRPC
import Foundation

// What GitHub says of the rest of what it has a page of, one at a time: each is its own question. A file's text, a log and a release's notes are never asked for.

extension GHQueries {
    /// The one who made a commit, by their account where GitHub knows it.
    private static let author = "author { name user { login } }"
    private static let repository = "repository(owner: $owner, name: $name)"

    static let issue = """
        query($owner: String!, $name: String!, $number: Int!) { \(repository) { issueOrPullRequest(number: $number) { __typename
          ... on Issue { title state stateReason createdAt closedAt author { login } comments { totalCount } }
          ... on PullRequest { title state isDraft createdAt closedAt author { login } } } } }
        """

    static let commit = """
        query($owner: String!, $name: String!, $ref: String!) { \(repository) { object(expression: $ref) {
          ... on Commit { messageHeadline additions deletions \(author) ...Head } } } }
        \(head)
        """

    static let branchPage = """
        query($owner: String!, $name: String!, $ref: String!, $branch: String!) { \(repository) {
          ref(qualifiedName: $ref) { name target { ... on Commit { messageHeadline \(author) ...Head } } }
          defaultBranchRef { name compare(headRef: $branch) { aheadBy behindBy } } } }
        \(head)
        """

    /// A path in a branch, a tag or a commit, `count` ways its link may be read: `at0` is `$at0`, a branch and a path as Git writes them, and `last0` the last
    /// commit of `$ref0` that changed `$path0`. What a folder has is only counted.
    static func places(_ count: Int) -> String {
        let variables = (0..<count).map { "$at\($0): String!, $ref\($0): String!, $path\($0): String!" }
        let asked = (0..<count).map {
            """
            at\($0): object(expression: $at\($0)) { __typename ... on Blob { byteSize } ... on Tree { entries { name } } }
            last\($0): object(expression: $ref\($0)) { ... on Commit { history(first: 1, path: $path\($0)) { nodes { messageHeadline committedDate \(author) } } } }
            """
        }
        return "query($owner: String!, $name: String!, \(variables.joined(separator: ", "))) { \(repository) {\n\(asked.joined(separator: "\n"))\n} }"
    }

    static let release = """
        query($owner: String!, $name: String!, $tag: String!) { \(repository) { release(tagName: $tag) {
          name tagName isLatest isPrerelease isDraft createdAt publishedAt author { login } } } }
        """

    static let account = """
        query($login: String!) { repositoryOwner(login: $login) { __typename login
          ... on Organization { name repositories { totalCount } }
          ... on User { name pullRequests(states: OPEN) { totalCount } organizations(first: 1) { nodes { login } } } } }
        """
}

extension GHAnswer {
    /// An answer about one thing of a repository, which may not be there.
    struct InRepository<Value: Decodable>: Decodable { var repository: Value? }

    struct IssuePage: Decodable {
        var issueOrPullRequest: Issue?

        struct Issue: Decodable {
            var type: String
            var title: String
            var state: String
            var stateReason: String?
            var isDraft: Bool?
            var createdAt: Date
            var closedAt: Date?
            var author: Login?
            var comments: Count?
            private enum CodingKeys: String, CodingKey {
                case title, state, stateReason, isDraft, createdAt, closedAt, author, comments
                case type = "__typename"
            }
        }
    }

    struct Author: Decodable {
        var name: String?
        var user: Login?
        var called: String? { user?.login ?? name }
    }

    /// A commit, said as well as asked about: `Head` is the rest of the same object.
    struct Said: Decodable {
        var messageHeadline: String
        var additions: Int?
        var deletions: Int?
        var author: Author?
        var head: Head

        private enum CodingKeys: CodingKey { case messageHeadline, additions, deletions, author }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            messageHeadline = try container.decode(String.self, forKey: .messageHeadline)
            additions = try container.decodeIfPresent(Int.self, forKey: .additions)
            deletions = try container.decodeIfPresent(Int.self, forKey: .deletions)
            author = try container.decodeIfPresent(Author.self, forKey: .author)
            head = try Head(from: decoder)
        }
    }

    struct CommitPage: Decodable { var object: Found<Said>? }

    struct BranchPage: Decodable {
        var ref: Ref?
        var defaultBranchRef: Main?

        struct Ref: Decodable {
            var name: String
            var target: Said
        }
        struct Main: Decodable {
            var name: String
            var compare: Compared?
        }
        struct Compared: Decodable {
            var aheadBy: Int
            var behindBy: Int
        }
    }

    /// `at0` and `last0`, and on: either may not be there.
    struct Place: Decodable {
        struct Entry: Decodable { var name: String }
        struct Commit: Decodable {
            var messageHeadline: String
            var committedDate: Date
            var author: Author?
        }
        var byteSize: Int?
        var entries: [Entry]?
        var history: List<Commit>?
    }

    struct ReleasePage: Decodable {
        var release: Release?

        struct Release: Decodable {
            var name: String?
            var tagName: String
            var isLatest: Bool
            var isPrerelease: Bool
            var isDraft: Bool
            var createdAt: Date
            var publishedAt: Date?
            var author: Login?
        }
    }

    struct Account: Decodable {
        var repositoryOwner: Owner?

        struct Owner: Decodable {
            var login: String
            var name: String?
            var repositories: Count?
            var pullRequests: Count?
            var organizations: List<Login>?
        }
    }

    /// The REST API's, which has no run of GitHub Actions' in GraphQL by the number its page goes by.
    struct RunPage: Decodable {
        var name: String?
        var status: String
        var conclusion: String?
        var runNumber: Int
        var headBranch: String?
        var runStartedAt: Date?
        var updatedAt: Date
        private enum CodingKeys: String, CodingKey {
            case name, status, conclusion
            case runNumber = "run_number", headBranch = "head_branch", runStartedAt = "run_started_at", updatedAt = "updated_at"
        }
    }
}

extension GHClient {
    public func item(_ name: ItemName) async throws(GitHubTrouble) -> ItemFacts? {
        if case .account(let login) = name.thing { return try await account(login) }
        guard let repo = name.repo else { return nil }
        switch name.thing {
        case .issue(let number): return try await issue(number, of: repo)
        case .commit(let hash): return try await commit(hash, of: repo)
        case .tree(let rest):
            if let branch = try await branchPage(rest, of: repo) { return branch }
            // A folder of a branch, else a tag's or a commit's whole tree.
            if let folder = try await place(rest, of: repo) { return folder }
            return try await commit(rest, of: repo)
        case .file(let rest): return try await place(rest, of: repo)
        case .release(let tag): return try await release(tag, of: repo)
        case .run(let id): return try await run(id, of: repo)
        case .account, .page: return nil
        }
    }

    private static func owned(_ repo: RepoName, _ more: [String: JSON]) -> [String: JSON] {
        more.merging(["owner": .string(repo.owner), "name": .string(repo.name)]) { _, own in own }
    }

    private func issue(_ number: Int, of repo: RepoName) async throws(GitHubTrouble) -> ItemFacts? {
        let answer: GHAnswer.InRepository<GHAnswer.IssuePage> = try await ask(GHQueries.issue, Self.owned(repo, ["number": .number(Double(number))]))
        guard let found = answer.repository?.issueOrPullRequest else { return nil }
        let isPull = found.type == "PullRequest"
        let state = SearchFacts.Found.State(found.state, isDraft: found.isDraft, reason: found.stateReason, isIssue: !isPull)
        return ItemFacts(title: found.title, by: found.author?.login, at: found.closedAt ?? found.createdAt, state: state, isPull: isPull,
                         comments: found.comments?.totalCount)
    }

    private func facts(_ commit: GHAnswer.Said) async throws(GitHubTrouble) -> ItemFacts {
        let checks = try await allChecks([commit.head])[commit.head.id] ?? []
        return ItemFacts(title: commit.messageHeadline, by: commit.author?.called, at: commit.head.committedDate, checks: commit.head.checks(checks),
                         additions: commit.additions, deletions: commit.deletions)
    }

    private func commit(_ ref: String, of repo: RepoName) async throws(GitHubTrouble) -> ItemFacts? {
        let answer: GHAnswer.InRepository<GHAnswer.CommitPage> = try await ask(GHQueries.commit, Self.owned(repo, ["ref": .string("\(ref)^{commit}")]))
        guard let found = answer.repository?.object?.value else { return nil }
        return try await facts(found)
    }

    private func branchPage(_ name: String, of repo: RepoName) async throws(GitHubTrouble) -> ItemFacts? {
        let asked: [String: JSON] = ["ref": .string("refs/heads/\(name)"), "branch": .string(name)]
        let answer: GHAnswer.InRepository<GHAnswer.BranchPage> = try await ask(GHQueries.branchPage, Self.owned(repo, asked))
        guard let branch = answer.repository?.ref else { return nil }
        var facts = try await facts(branch.target)
        let main = answer.repository?.defaultBranchRef
        (facts.branch, facts.main) = (branch.name, main?.name)
        (facts.ahead, facts.behind) = (main?.compare?.aheadBy, main?.compare?.behindBy)
        (facts.additions, facts.deletions) = (nil, nil)
        return facts
    }

    private func place(_ rest: String, of repo: RepoName) async throws(GitHubTrouble) -> ItemFacts? {
        let splits = ItemName.splits(of: rest)
        guard !splits.isEmpty else { return nil }
        var asked: [String: JSON] = [:]
        for (index, split) in splits.enumerated() {
            asked["at\(index)"] = .string("\(split.ref):\(split.path)")
            asked["ref\(index)"] = .string("\(split.ref)^{commit}")
            asked["path\(index)"] = .string(split.path)
        }
        let answer: GHAnswer.InRepository<[String: GHAnswer.Found<GHAnswer.Place>?]> = try await ask(GHQueries.places(splits.count), Self.owned(repo, asked))
        for index in splits.indices {
            guard let found = answer.repository?["at\(index)"]??.value else { continue }
            let last = answer.repository?["last\(index)"]??.value?.history?.nodes.first
            return ItemFacts(title: last?.messageHeadline ?? "", by: last?.author?.called, at: last?.committedDate, bytes: found.byteSize, entries: found.entries?.count)
        }
        return nil
    }

    private func release(_ tag: String, of repo: RepoName) async throws(GitHubTrouble) -> ItemFacts? {
        let answer: GHAnswer.InRepository<GHAnswer.ReleasePage> = try await ask(GHQueries.release, Self.owned(repo, ["tag": .string(tag)]))
        guard let found = answer.repository?.release else { return nil }
        let name = found.name.flatMap { $0.isEmpty ? nil : $0 } ?? found.tagName
        return ItemFacts(title: name, by: found.author?.login, at: found.publishedAt ?? found.createdAt,
                         release: found.isDraft ? .draft : found.isPrerelease ? .early : found.isLatest ? .latest : .other)
    }

    private func run(_ id: Int, of repo: RepoName) async throws(GitHubTrouble) -> ItemFacts? {
        let reply: GitHubReply
        do throws(GitHubTrouble) {
            reply = try await transport.get("repos/\(repo.text)/actions/runs/\(id)")
        } catch {
            if error == .notFound { return nil }
            throw error
        }
        guard let found = try? Self.decoder().decode(GHAnswer.RunPage.self, from: reply.body) else { throw .server(200) }
        let run: ItemFacts.Run = switch (found.status, found.conclusion) {
        case ("completed", "success"), ("completed", "neutral"): .passed
        case ("completed", "cancelled"): .cancelled
        case ("completed", "skipped"): .skipped
        case ("completed", "action_required"), ("waiting", _), ("requested", _), ("pending", _): .waiting
        case ("completed", _): .failed
        default: .running
        }
        return ItemFacts(title: found.name ?? "", at: found.status == "completed" ? found.updatedAt : found.runStartedAt ?? found.updatedAt, run: run,
                         number: found.runNumber, branch: found.headBranch)
    }

    private func account(_ login: String) async throws(GitHubTrouble) -> ItemFacts? {
        let answer: GHAnswer.Account = try await ask(GHQueries.account, ["login": .string(login)])
        guard let found = answer.repositoryOwner else { return nil }
        return ItemFacts(title: found.name.flatMap { $0.isEmpty ? nil : $0 } ?? found.login, by: found.login, open: found.pullRequests?.totalCount,
                         organization: found.organizations?.nodes.first?.login, repositories: found.repositories?.totalCount)
    }
}
