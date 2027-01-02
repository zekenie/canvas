import Foundation

extension GitHubHub {
    /// How long what's around the person stands.
    static let aroundStands: TimeInterval = 600

    /// Where the person works and what's open there, asked at most once in a while. Kept in memory alone: it's for telling what somebody means.
    func around() async throws(GitHubTrouble) -> GitHubAround {
        if let surroundings, now.timeIntervalSince(surroundings.at) < Self.aroundStands { return surroundings.around }
        let around = try await client.around()
        surroundings = (around, now)
        return around
    }
}
