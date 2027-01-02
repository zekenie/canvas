import Foundation

/// What the kit asks GitHub, each a read: nothing here can change anything there. The app's is `GHClient`, which runs the `gh` the person
/// signed in with, so the app never holds a token; a test's is `ScriptedGitHub`.
///
/// What isn't found is left out of an answer, whoever asked; any other trouble is thrown for the whole of a call, which asks at most
/// `GitHubBatch.most` things (the hub makes the batches, and halves one that was too much).
public protocol GitHubClient: Sendable {
    /// Whose account this is, looked for again if it wasn't there (`gh` installed or signed in since).
    func viewer() async throws(GitHubTrouble) -> String
    /// GitHub's ids of pull requests, by name.
    func ids(of names: [PullName]) async throws(GitHubTrouble) -> [PullName: String]
    /// Whole facts, by id. `merging`: those whose `mergeState` is asked too, which is slow (the viewer's own, and stacks' rows).
    func pulls(_ ids: [String], merging: Set<String>) async throws(GitHubTrouble) -> [String: PullFacts]
    func pulses(_ ids: [String], merging: Set<String>) async throws(GitHubTrouble) -> [String: PullPulse]
    func repositories(_ names: [RepoName]) async throws(GitHubTrouble) -> [RepoName: RepoFacts]
    /// A branch other than the main one: a stack's base.
    func branch(_ name: String, of repo: RepoName) async throws(GitHubTrouble) -> BranchFacts?
    func openPulls(of repo: RepoName) async throws(GitHubTrouble) -> [OpenPull]
    func plate(of viewer: String) async throws(GitHubTrouble) -> Plate
    /// What a search finds. One GitHub can't read finds nothing: it never says what's wrong with it.
    func search(_ text: SearchText) async throws(GitHubTrouble) -> SearchFacts
    /// Anything else with a page of its own; nil where it isn't there.
    func item(_ name: ItemName) async throws(GitHubTrouble) -> ItemFacts?
    /// What the person is part of, for telling what they mean.
    func around() async throws(GitHubTrouble) -> GitHubAround
    /// A few of what a question finds, the nearest first. One GitHub can't read finds nothing.
    func look(for lookup: GitHubLookup) async throws(GitHubTrouble) -> [GitHubFind]
    /// A stack by GitHub's id, for one whose card names a pull request that left it.
    func stack(id: String) async throws(GitHubTrouble) -> StackFacts?
    /// How many requests this account has left this hour, and when it's given more, as GitHub last said.
    var allowance: GitHubAllowance? { get async }
}

public struct GitHubAllowance: Equatable, Sendable {
    public var left: Int
    public var renewsAt: Date

    public init(left: Int, renewsAt: Date) {
        self.left = left
        self.renewsAt = renewsAt
    }
}

/// How much is asked in one call, as measured.
public enum GitHubBatch {
    public static let whole = 10
    public static let pulses = 40
}
