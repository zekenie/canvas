import Foundation

/// What a line on a card was true of, as the read hands it out and a script copies it back (`saysAbout`): a pull request at a commit, and
/// the jobs that had failed there (`451@9c1d2ef;9217,9218`), or a repository's main branch (`main@6b0a3f1;9301`, whatever the branch is
/// called). Of the card's own repository. Ids alone: a name or a check called anything can't get in.
public struct AboutToken: Hashable, Sendable {
    /// Nil for the repository's default branch.
    public var number: Int?
    /// The commit, its first letters (seven or more).
    public var commit: String
    /// The failed jobs it was about.
    public var jobs: [Int]

    public init(number: Int?, commit: String, jobs: [Int] = []) {
        self.number = number
        self.commit = String(commit.prefix(Self.letters))
        self.jobs = jobs
    }

    /// How many letters of a commit a token says.
    static let letters = 7
    static let pattern = "(?:[1-9][0-9]{0,8}|main)@[0-9a-f]{7,40}(?:;[0-9]{1,18}(?:,[0-9]{1,18})*)?"

    public init?(_ text: some StringProtocol) {
        let text = String(text)
        guard text.range(of: "^\(Self.pattern)$", options: .regularExpression) != nil, let at = text.firstIndex(of: "@") else { return nil }
        let rest = text[text.index(after: at)...].split(separator: ";", maxSplits: 1)
        number = text[..<at] == "main" ? nil : Int(text[..<at])
        commit = String(rest[0])
        jobs = rest.count == 2 ? rest[1].split(separator: ",").compactMap { Int($0) } : []
    }

    /// Every token of a `saysAbout`, in order; nil where any of it isn't one.
    public static func all(in text: String?) -> [AboutToken]? {
        guard let text, !text.isEmpty else { return nil }
        let words = text.split(separator: " "), tokens = words.compactMap { AboutToken($0) }
        return tokens.count == words.count && !tokens.isEmpty ? tokens : nil
    }

    public var text: String { "\(number.map(String.init) ?? "main")@\(commit)" + (jobs.isEmpty ? "" : ";" + jobs.map(String.init).joined(separator: ",")) }

    public func isCommit(_ whole: String) -> Bool { !commit.isEmpty && whole.hasPrefix(commit) }
}
