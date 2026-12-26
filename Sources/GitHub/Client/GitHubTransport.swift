import CanvasRPC
import Foundation

/// How GitHub is read: a GraphQL document with its variables. `GHTransport` runs the person's `gh`; a test's answers
/// what it wrote down.
public protocol GitHubTransport: Sendable {
    /// Asks a GraphQL document with its variables. Throws where no answer came; GraphQL's own errors are in the body.
    func graphql(_ document: String, _ variables: [String: JSON]) async throws(GitHubTrouble) -> GitHubReply
    /// Looks again for what asks, where it wasn't there.
    func lookAgain() async
}

/// What came back for one question.
public struct GitHubReply: Sendable {
    public var body: Data
    /// What was left of the hour's requests to that part of GitHub's API, and when it renews, where the answer said.
    public var allowance: GitHubAllowance?

    public init(body: Data, allowance: GitHubAllowance? = nil) {
        self.body = body
        self.allowance = allowance
    }
}
