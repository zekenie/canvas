import Foundation

/// GitHub for tests: what's there is what a test puts there (`pulls`, `repositories`, `plate`, `searches`), and every call is kept. While `trouble` is set
/// every call throws it; while `holds`, every call waits for `release()`, as do those `isSlow` says. Never runs `gh` or reaches the network.
///
/// Calls land on the main actor: a test that makes one runs the main run loop until it's done (TestKit's `spinRunLoop(until:)`).
@MainActor
public final class ScriptedGitHub: GitHubClient {
    public enum Call: Equatable, Sendable {
        case viewer
        case ids([PullName])
        case pulls([String])
        case pulses([String])
        case repositories([RepoName])
        case branch(String, RepoName)
        case openPulls(RepoName)
        case plate
        case stack(String)
        case search(SearchText)
        case item(ItemName)
        case around
        case look(GitHubLookup)
    }

    public var login: String
    public private(set) var pulls: [PullName: PullFacts] = [:]
    /// How often each was changed: its print.
    private var changed: [PullName: Int] = [:]
    public var repos: [RepoName: RepoFacts] = [:]
    public var branches: [String: BranchFacts] = [:]
    public var stacks: [String: StackFacts] = [:]
    public var openPulls: [RepoName: [OpenPull]] = [:]
    public var plate = Plate()
    /// What each search finds; nothing for one that isn't here.
    public var searches: [SearchText: SearchFacts] = [:]
    /// What's known of an issue, a commit and the rest; an issue whose number is a pull request's here says so by itself.
    public var items: [ItemName: ItemFacts] = [:]
    public var surroundings = GitHubAround()
    /// What each question finds; nothing for one that isn't here.
    public var finds: [GitHubLookup: [GitHubFind]] = [:]
    /// What answers a question, or a search, that nothing was written down for.
    public var looked: (@MainActor (GitHubLookup) -> [GitHubFind])?
    public var searched: (@MainActor (SearchText) -> SearchFacts)?
    public var trouble: GitHubTrouble?
    /// What one call of them throws, where it throws.
    public var fails: (@MainActor (Call) -> GitHubTrouble?)?
    /// Thrown by a call that asks for more than this at once, as GitHub does when a batch is too much.
    public var mostAtOnce = Int.max
    public var left: GitHubAllowance?
    public var holds = false
    /// The calls that wait for `release()` while the others are answered.
    public var isSlow: (@MainActor (Call) -> Bool)?
    public private(set) var calls: [Call] = []
    private var held: [CheckedContinuation<Void, Never>] = []

    public init(login: String = "zed", pulls: [PullFacts] = []) {
        self.login = login
        put(pulls)
    }

    /// Puts pull requests there, each in place of the one of its name.
    public func put(_ facts: [PullFacts]) {
        for pull in facts where pulls[pull.name] != pull {
            pulls[pull.name] = pull
            changed[pull.name, default: 0] += 1
        }
    }
    public func put(_ facts: PullFacts) { put([facts]) }
    public func change(_ name: PullName, _ change: (inout PullFacts) -> Void) {
        guard var pull = pulls[name] else { return }
        change(&pull)
        put(pull)
    }
    public func remove(_ name: PullName) { pulls[name] = nil }
    public func put(_ repo: RepoFacts) { repos[repo.name] = repo }

    public var waiting: Int { held.count }
    public func release() {
        let waiting = held
        held = []
        for call in waiting { call.resume() }
    }
    public func forgetCalls() { calls = [] }

    private func answer(_ call: Call, asks count: Int = 1) async throws(GitHubTrouble) {
        calls.append(call)
        if holds || isSlow?(call) == true { await withCheckedContinuation { held.append($0) } }
        if Task.isCancelled { throw .cancelled }
        if let trouble { throw trouble }
        if let trouble = fails?(call) { throw trouble }
        if count > mostAtOnce { throw .tooMuch }
    }

    private func pull(id: String) -> PullFacts? { pulls.values.first { $0.id == id } }

    public func viewer() async throws(GitHubTrouble) -> String {
        try await answer(.viewer)
        return login
    }
    public func ids(of names: [PullName]) async throws(GitHubTrouble) -> [PullName: String] {
        try await answer(.ids(names), asks: names.count)
        return Dictionary(names.compactMap { name in pulls[name].map { (name, $0.id) } }) { first, _ in first }
    }
    public func pulls(_ ids: [String], merging: Set<String>) async throws(GitHubTrouble) -> [String: PullFacts] {
        try await answer(.pulls(ids), asks: ids.count)
        return Dictionary(ids.compactMap { id in
            pull(id: id).map { pull in
                var pull = pull
                if !merging.contains(id) { pull.mergeState = .unknown }
                return (id, pull)
            }
        }) { first, _ in first }
    }
    public func pulses(_ ids: [String], merging: Set<String>) async throws(GitHubTrouble) -> [String: PullPulse] {
        try await answer(.pulses(ids), asks: ids.count)
        return Dictionary(ids.compactMap { id in
            pull(id: id).map { pull in
                var seen = pull
                if !merging.contains(id) { seen.mergeState = .unknown }
                return (id, PullPulse(print: "\(changed[pull.name] ?? 0) \(seen.mergeState)", head: pull.head, mergeable: pull.mergeable, mergeState: seen.mergeState))
            }
        }) { first, _ in first }
    }
    public func repositories(_ names: [RepoName]) async throws(GitHubTrouble) -> [RepoName: RepoFacts] {
        try await answer(.repositories(names), asks: names.count)
        return Dictionary(names.compactMap { name in repos[name].map { (name, $0) } }) { first, _ in first }
    }
    public func branch(_ name: String, of repo: RepoName) async throws(GitHubTrouble) -> BranchFacts? {
        try await answer(.branch(name, repo))
        return branches["\(repo.key)/\(name)"] ?? repos[repo].flatMap { $0.main.name == name ? $0.main : nil }
    }
    public func openPulls(of repo: RepoName) async throws(GitHubTrouble) -> [OpenPull] {
        try await answer(.openPulls(repo))
        return openPulls[repo] ?? pulls.values.filter { $0.name.repo == repo && $0.state == .open }.sorted { $0.name < $1.name }
            .map { OpenPull(name: $0.name, id: $0.id, headBranch: $0.headBranch, base: $0.base, isFromFork: $0.isFromFork) }
    }
    public func plate(of viewer: String) async throws(GitHubTrouble) -> Plate {
        try await answer(.plate)
        return plate
    }
    public func stack(id: String) async throws(GitHubTrouble) -> StackFacts? {
        try await answer(.stack(id))
        return stacks[id] ?? pulls.values.lazy.compactMap(\.stack).first { $0.id == id }
    }
    public func search(_ text: SearchText) async throws(GitHubTrouble) -> SearchFacts {
        try await answer(.search(text))
        return searches[text] ?? searched?(text) ?? SearchFacts()
    }
    public func item(_ name: ItemName) async throws(GitHubTrouble) -> ItemFacts? {
        try await answer(.item(name))
        if let found = items[name] { return found }
        guard case .issue(let number) = name.thing, let pull = name.repo.flatMap({ pulls[PullName(repo: $0, number: number)] }) else { return nil }
        return ItemFacts(title: pull.title, by: pull.author.login, at: pull.createdAt, state: .open, isPull: true)
    }
    public func around() async throws(GitHubTrouble) -> GitHubAround {
        try await answer(.around)
        var around = surroundings
        around.login = login
        return around
    }
    public func look(for lookup: GitHubLookup) async throws(GitHubTrouble) -> [GitHubFind] {
        try await answer(.look(lookup))
        return finds[lookup] ?? looked?(lookup) ?? []
    }
    public var allowance: GitHubAllowance? { get async { left } }
}
