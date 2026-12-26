import CryptoKit
import Foundation

/// What a person answered an agent that asked whether it may merge or re-run, kept on this Mac: one small file an answer under `allowed/`,
/// read when asked and never held, so taking one back is deleting it. Each is for one account, one board file (`GitHubBoardID`) and, for
/// landing, one card by its name; re-running is the whole board's, or one repository's on it.
public struct Answers: Sendable {
    /// Where they are; nil keeps none, and every question reads as never asked.
    public let folder: URL?

    public init(folder: URL?) { self.folder = folder }

    public enum About: Codable, Hashable, Sendable {
        /// The card's name: `acme/shop#447 stack`, `acme/shop#431`.
        case landing(card: String)
        /// Nil for every repository on the board.
        case rerunning(repository: String?)
    }

    public enum Said: Codable, Equatable, Sendable {
        case land(Answer<LandYes>)
        case rerun(Answer<RerunYes>)
    }

    public struct Entry: Codable, Equatable, Sendable {
        public var account: String
        public var board: String
        /// What the board was called when it was answered, for a list of them.
        public var boardName: String
        public var about: About
        public var said: Said
        public var at: Date
    }

    public func landing(card: String, board: String, account: String) -> Answer<LandYes> {
        if case .land(let answer)? = read(account, board, .landing(card: card.lowercased()))?.said { answer } else { .never }
    }

    /// For `repository`: its own answer if it has one, else the board's.
    public func rerunning(repository: RepoName?, board: String, account: String) -> Answer<RerunYes> {
        for key in [repository?.key, nil] {
            if case .rerun(let answer)? = read(account, board, .rerunning(repository: key))?.said { return answer }
        }
        return .never
    }

    /// `.never` takes it back. Returns whether it's kept as asked.
    @discardableResult
    public func set(_ answer: Answer<LandYes>, card: String, board: String, boardName: String = "", account: String, at: Date) -> Bool {
        let about = About.landing(card: card.lowercased())
        if case .never = answer { return remove(account, board, about) }
        return keep(Entry(account: account, board: board, boardName: boardName, about: about, said: .land(answer), at: at))
    }

    /// An answer for the whole board is also each repository's: what was said of one before goes.
    @discardableResult
    public func set(_ answer: Answer<RerunYes>, repository: RepoName?, board: String, boardName: String = "", account: String, at: Date) -> Bool {
        if repository == nil {
            for entry in all() where entry.account.caseInsensitiveCompare(account) == .orderedSame && entry.board == board {
                if case .rerunning(.some) = entry.about, !takeBack(entry) { return false }
            }
        }
        let about = About.rerunning(repository: repository?.key)
        if case .never = answer { return remove(account, board, about) }
        return keep(Entry(account: account, board: board, boardName: boardName, about: about, said: .rerun(answer), at: at))
    }

    /// Every answer kept, the newest first.
    public func all() -> [Entry] {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter { $0.hasSuffix(".json") }.compactMap { entry(at: folder.appending(path: $0)) }.sorted { $0.at > $1.at }
    }

    @discardableResult
    public func takeBack(_ entry: Entry) -> Bool { remove(entry.account, entry.board, entry.about) }

    // MARK: Files

    /// A file's name says nothing and holds nothing a name could: a hash of what it answers.
    private func url(_ account: String, _ board: String, _ about: About) -> URL? {
        let asked: [String] = switch about {
        case .landing(let card): ["land", card]
        case .rerunning(let repository): ["rerun", repository ?? ""]
        }
        let key = ([account.lowercased(), board] + asked).joined(separator: "\n")
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder?.appending(path: "\(name).json", directoryHint: .notDirectory)
    }

    private func entry(at url: URL) -> Entry? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
    }

    private func read(_ account: String, _ board: String, _ about: About) -> Entry? { url(account, board, about).flatMap(entry(at:)) }

    private func keep(_ entry: Entry) -> Bool {
        guard let url = url(entry.account, entry.board, entry.about), let data = try? JSONEncoder().encode(entry) else { return false }
        return (try? HubFiles.write(data, to: url)) != nil
    }

    private func remove(_ account: String, _ board: String, _ about: About) -> Bool {
        guard let url = url(account, board, about) else { return false }
        try? FileManager.default.removeItem(at: url)
        return !FileManager.default.fileExists(atPath: url.path)
    }
}
