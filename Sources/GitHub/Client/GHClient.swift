import CanvasRPC
import Foundation

/// GitHub as the app asks it: GraphQL reads through a transport, the person's `gh` (`GHTransport`) unless a test gives another.
public actor GHClient: GitHubClient {
    let transport: any GitHubTransport
    private let clock: @Sendable () -> Date
    private let timeZone: TimeZone
    public private(set) var allowance: GitHubAllowance?

    /// `timeZone` is the person's, for what day a search's `@today` is.
    public init(transport: any GitHubTransport = GHTransport(), clock: @escaping @Sendable () -> Date = { Date() }, timeZone: TimeZone = .autoupdatingCurrent) {
        self.transport = transport
        self.clock = clock
        self.timeZone = timeZone
    }

    /// The most open pull requests a repository's are listed for, the latest to change.
    static let mostOpen = 500

    public func viewer() async throws(GitHubTrouble) -> String {
        await transport.lookAgain()
        let answer: GHAnswer.Viewer = try await ask(GHQueries.viewer)
        guard let login = answer.viewer?.login else { throw .server(200) }
        return login
    }

    public func ids(of names: [PullName]) async throws(GitHubTrouble) -> [PullName: String] {
        if names.isEmpty { return [:] }
        var variables: [String: JSON] = [:]
        for (index, name) in names.enumerated() {
            variables["owner\(index)"] = .string(name.repo.owner)
            variables["name\(index)"] = .string(name.repo.name)
            variables["number\(index)"] = .number(Double(name.number))
        }
        let answer: [String: GHAnswer.Named?] = try await ask(GHQueries.ids(names.count), variables)
        var ids: [PullName: String] = [:]
        for (index, name) in names.enumerated() { ids[name] = answer["r\(index)"]??.pullRequest?.id }
        return ids
    }

    public func pulls(_ ids: [String], merging: Set<String>) async throws(GitHubTrouble) -> [String: PullFacts] {
        if ids.isEmpty { return [:] }
        let answer: GHAnswer.Pulls = try await ask(GHQueries.pulls, Self.variables(ids, merging: merging))
        let found = answer.nodes.compactMap(\.value)
        let checks = try await allChecks(found.compactMap { $0.commits.nodes.first?.commit })
        let states = Self.states(answer.merging)
        var facts: [String: PullFacts] = [:]
        for pull in found {
            guard let commit = pull.commits.nodes.first?.commit else { continue }
            facts[pull.id] = pull.facts(mergeState: states[pull.id], checks: checks[commit.id] ?? [])
        }
        return facts
    }

    public func pulses(_ ids: [String], merging: Set<String>) async throws(GitHubTrouble) -> [String: PullPulse] {
        if ids.isEmpty { return [:] }
        // Read as it comes: the print is all of it, whatever it says.
        let answer: [String: [JSON]] = try await ask(GHQueries.pulses, Self.variables(ids, merging: merging))
        var states: [String: String] = [:]
        for node in answer["merging"] ?? [] {
            if let id = node["id"]?.stringValue { states[id] = node["mergeStateStatus"]?.stringValue }
        }
        var pulses: [String: PullPulse] = [:]
        for node in answer["nodes"] ?? [] {
            guard let id = node["id"]?.stringValue, let head = node["headRefOid"]?.stringValue else { continue }
            pulses[id] = PullPulse(print: node.compactText + (states[id] ?? ""), head: head, mergeable: GHAnswer.Pull.mergeable(node["mergeable"]?.stringValue ?? ""),
                                   mergeState: GHAnswer.Pull.mergeState(states[id]))
        }
        return pulses
    }

    public func repositories(_ names: [RepoName]) async throws(GitHubTrouble) -> [RepoName: RepoFacts] {
        if names.isEmpty { return [:] }
        var variables: [String: JSON] = [:]
        for (index, name) in names.enumerated() {
            variables["owner\(index)"] = .string(name.owner)
            variables["name\(index)"] = .string(name.name)
        }
        let answer: [String: GHAnswer.Repository?] = try await ask(GHQueries.repositories(names.count), variables)
        let checks = try await allChecks(answer.values.compactMap { $0?.defaultBranchRef?.target })
        var repositories: [RepoName: RepoFacts] = [:]
        for (index, name) in names.enumerated() {
            guard let found = answer["r\(index)"] ?? nil else { continue }
            repositories[name] = found.facts(checks: found.defaultBranchRef.flatMap { checks[$0.target.id] } ?? [])
        }
        return repositories
    }

    public func branch(_ name: String, of repo: RepoName) async throws(GitHubTrouble) -> BranchFacts? {
        let answer: GHAnswer.Branch = try await ask(GHQueries.branch, ["owner": .string(repo.owner), "name": .string(repo.name), "ref": .string("refs/heads/\(name)")])
        guard let ref = answer.repository?.ref else { return nil }
        return ref.facts(checks: try await allChecks([ref.target])[ref.target.id] ?? [])
    }

    public func openPulls(of repo: RepoName) async throws(GitHubTrouble) -> [OpenPull] {
        var found: [OpenPull] = []
        var after: JSON = .null
        repeat {
            let answer: GHAnswer.OpenPulls = try await ask(GHQueries.openPulls, ["owner": .string(repo.owner), "name": .string(repo.name), "after": after])
            guard let holder = answer.repository, let name = RepoName(holder.nameWithOwner) else { break }
            found += holder.pullRequests.nodes.map {
                OpenPull(name: PullName(repo: name, number: $0.number), id: $0.id, headBranch: $0.headRefName, base: $0.baseRefName, isFromFork: $0.isCrossRepository)
            }
            after = Self.next(holder.pullRequests.pageInfo)
        } while after != .null && found.count < Self.mostOpen
        return found.sorted { $0.name < $1.name }
    }

    public func plate(of viewer: String) async throws(GitHubTrouble) -> Plate {
        let open = "is:pr is:open archived:false"
        // The plate's four lists, by the names its query gives them.
        let searches = [
            "mine": "\(open) author:\(viewer)",
            "asked": "\(open) draft:false user-review-requested:\(viewer)",
            "team": "\(open) draft:false review-requested:\(viewer) -user-review-requested:\(viewer)",
            "reviewed": "\(open) reviewed-by:\(viewer) -author:\(viewer)",
        ]
        var found: [String: [Plate.Entry]] = [:]
        var after: [String: JSON] = searches.mapValues { _ in .null }
        var isCut = false
        while !after.isEmpty {
            let lists = after.keys.sorted()
            var variables: [String: JSON] = [:]
            for list in lists {
                variables[list] = .string("\(searches[list]!) sort:updated-desc")
                variables["\(list)After"] = after[list]
            }
            let answer: [String: GHAnswer.List<GHAnswer.Listed>] = try await ask(GHQueries.plate(lists), variables)
            after = [:]
            for list in lists {
                guard let page = answer[list] else { continue }
                let entries = found[list, default: []] + page.nodes.compactMap(\.entry)
                found[list] = Array(entries.prefix(Plate.most))
                let next = Self.next(page.pageInfo)
                if entries.count > Plate.most || (entries.count == Plate.most && next != .null) {
                    isCut = true
                } else if next != .null {
                    after[list] = next
                }
            }
        }
        return Plate(mine: found["mine"] ?? [], asked: found["asked"] ?? [], team: found["team"] ?? [], reviewed: found["reviewed"] ?? [], isCut: isCut)
    }

    public func search(_ text: SearchText) async throws(GitHubTrouble) -> SearchFacts {
        let answer: GHAnswer.Search = try await ask(GHQueries.search, ["search": .string(text.asked(at: clock(), in: timeZone)), "most": .number(Double(SearchFacts.most))])
        return answer.search.facts
    }

    public func stack(id: String) async throws(GitHubTrouble) -> StackFacts? {
        let answer: GHAnswer.StackNode = try await ask(GHQueries.stack, ["id": .string(id)])
        return answer.node?.value?.facts
    }

    // MARK: Asking

    func note(_ reply: GitHubReply) { if let left = reply.allowance { allowance = left } }

    func ask<Asked: Decodable>(_ document: String, _ variables: [String: JSON] = [:]) async throws(GitHubTrouble) -> Asked {
        let reply = try await transport.graphql(document, variables)
        note(reply)
        let answer: GHAnswer.Graph<Asked>
        do {
            answer = try Self.decoder().decode(GHAnswer.Graph<Asked>.self, from: reply.body)
        } catch {
            throw .server(200)
        }
        if let trouble = trouble(of: answer.errors ?? [], renews: reply.allowance?.renewsAt ?? allowance?.renewsAt) { throw trouble }
        guard let data = answer.data else { throw .server(200) }
        return data
    }

    /// What GraphQL's errors come to. What isn't there, or can't be seen, is only left out of the answer.
    private func trouble(of faults: [GHAnswer.Fault], renews: Date?) -> GitHubTrouble? {
        for fault in faults {
            let type = fault.type ?? "", words = (fault.message ?? "").lowercased()
            // First, as these quote the name asked for, which may hold any word looked for below.
            if type == "NOT_FOUND" || type == "FORBIDDEN" { continue }
            if type.hasPrefix("RATE_LIMIT") || words.contains("rate limit") {
                return .limited(until: words.contains("secondary") ? clock().addingTimeInterval(GHTransport.limitWait) : renews)
            }
            if type == "RESOURCE_LIMITS_EXCEEDED" || type == "MAX_NODE_LIMIT_EXCEEDED" || words.contains("timeout") || words.contains("timed out")
                || words.contains("something went wrong while executing your query") { return .tooMuch }
            if type == "INSUFFICIENT_SCOPES" { return .server(403) }
            return .server(200)
        }
        return nil
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private static func variables(_ ids: [String], merging: Set<String>) -> [String: JSON] {
        ["ids": .array(ids.map { .string($0) }), "merging": .array(ids.filter(merging.contains).map { .string($0) })]
    }

    private static func states(_ nodes: [GHAnswer.Found<GHAnswer.MergeState>]) -> [String: String] {
        Dictionary(nodes.compactMap(\.value).map { ($0.id, $0.mergeStateStatus) }) { first, _ in first }
    }

    /// The cursor of the page after, null where there's none.
    private static func next(_ page: GHAnswer.Page?) -> JSON {
        guard let page, page.hasNextPage, let cursor = page.endCursor else { return .null }
        return .string(cursor)
    }

    /// Every check of each commit, by the commit's id, page after page up to `Checks.most`.
    func allChecks(_ commits: [GHAnswer.Head]) async throws(GitHubTrouble) -> [String: [GHAnswer.Context]] {
        var checks: [String: [GHAnswer.Context]] = [:]
        var after: [String: JSON] = [:]
        for commit in commits {
            guard let contexts = commit.statusCheckRollup?.contexts else { continue }
            checks[commit.id] = contexts.nodes
            let next = Self.next(contexts.pageInfo)
            if next != .null { after[commit.id] = next }
        }
        while !after.isEmpty {
            let ids = after.keys.sorted()
            var variables: [String: JSON] = [:]
            for (index, id) in ids.enumerated() {
                variables["commit\(index)"] = .string(id)
                variables["after\(index)"] = after[id]
            }
            let answer: [String: GHAnswer.MoreChecks?] = try await ask(GHQueries.moreChecks(ids.count), variables)
            after = [:]
            for (index, id) in ids.enumerated() {
                guard let contexts = answer["c\(index)"]??.statusCheckRollup?.contexts else { continue }
                checks[id] = Array((checks[id, default: []] + contexts.nodes).prefix(Checks.most))
                let next = Self.next(contexts.pageInfo)
                if next != .null && checks[id]!.count < Checks.most { after[id] = next }
            }
        }
        return checks
    }
}
