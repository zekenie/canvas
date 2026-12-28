import Canvas
import CanvasRPC
import Foundation

// A search of GitHub's pull requests and issues, in GitHub's own words: what's typed in the box over a repository's list. Nothing here knows
// what a qualifier means, since GitHub has more of them than this app will: only what it takes to ask it, and to say it as a link.

/// A search as it's typed on github.com, `is:open label:incident`. One line, never blank: GitHub answers a blank one with everything it has.
/// Two are the same only letter for letter, as `OR` joins and `or` is a word.
public struct SearchText: Hashable, Sendable {
    public let text: String

    /// The most letters of one.
    public static let most = 512

    /// Nil where `text` says nothing, or more than `most`. Its spaces and line breaks are one space each.
    public init?(_ text: String) {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !line.isEmpty, line.unicodeScalars.count <= Self.most else { return nil }
        self.text = line
    }

    /// The search `text` means where one is asked for: that of a page of github.com, or its own words, as GitHub's box takes any. Nil for a
    /// link to anything else there.
    public init?(typed text: String) {
        if case .search(let search) = GitHubLink(link: text) {
            self = search
        } else if !GitHubLink.isAddress(text), let search = SearchText(text) {
            self = search
        } else {
            return nil
        }
    }
}

extension SearchText: CustomStringConvertible {
    public var description: String { text }
}

extension SearchText: Codable, SchemaDescribed {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let search = Self(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "isn't a search (some words, \(Self.most) letters at most)")
        }
        self = search
    }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "pattern": "\\S", "maxLength": .number(Double(most)), "examples": ["is:open label:incident"]]
    }
}

// MARK: Its words

extension SearchText {
    /// Which of the two GitHub finds is asked for.
    enum Kind { case pulls, issues }

    /// A word of it, whether it's inside parentheses, and whether a `NOT` before it, or before those, leaves out what it says. A quoted run is
    /// part of the word it's in.
    private struct Word {
        var text = ""
        var isNested = false
        var isLeftOut = false
    }

    private static func words(of text: String) -> (words: [Word], isGrouped: Bool) {
        var words: [Word] = [], word = Word(), depth = 0, isQuoted = false, isGrouped = false
        // How deep the parentheses a `NOT` leaves out are, while in them.
        var leftOut: Int?
        func end() {
            if !word.text.isEmpty {
                word.isNested = depth > 0
                word.isLeftOut = leftOut != nil || words.last?.text == "NOT"
                words.append(word)
            }
            word = Word()
        }
        for character in text {
            if character == "\"" { isQuoted.toggle() }
            switch character {
            case _ where isQuoted: word.text.append(character)
            case "(", ")":
                isGrouped = true
                end()
                if character == "(" {
                    depth += 1
                    if leftOut == nil, words.last?.text == "NOT" { leftOut = depth }
                } else {
                    if leftOut == depth { leftOut = nil }
                    depth = max(0, depth - 1)
                }
            case _ where character.isWhitespace: end()
            default: word.text.append(character)
            }
        }
        end()
        return (words, isGrouped)
    }

    private var words: [Word] { Self.words(of: text).words }
    /// Those that say what it's for, not what it isn't.
    private var asked: [Word] { words.filter { !$0.isLeftOut } }

    /// What it says it's for, anywhere in it; nil where it says neither, or both.
    var kind: Kind? {
        var kinds: Set<Kind> = []
        for word in asked {
            switch word.text.lowercased() {
            case "is:pr", "is:pull-request", "type:pr": kinds.insert(.pulls)
            case "is:issue", "type:issue": kinds.insert(.issues)
            default: break
            }
        }
        return kinds.count == 1 ? kinds.first : nil
    }

    /// Whether it names either kind at all.
    private var namesKind: Bool {
        asked.contains { ["is:pr", "is:pull-request", "type:pr", "is:issue", "type:issue"].contains($0.text.lowercased()) }
    }

    private static let joiners: Set<String> = ["OR", "AND", "NOT"]

    /// Whether it uses `OR`, `AND`, `NOT` or parentheses.
    private var isJoined: Bool {
        let (words, isGrouped) = Self.words(of: text)
        return isGrouped || words.contains { Self.joiners.contains($0.text) }
    }

    /// Whether an `OR` parts the whole of it, so that nothing beside it holds for all it finds.
    private var isParted: Bool { words.contains { !$0.isNested && $0.text == "OR" } }

    /// The one repository all of it is about; nil where it names none, several, or one for a part of it.
    private var repo: RepoName? {
        let named = asked.filter { $0.text.lowercased().hasPrefix("repo:") }
        guard named.count == 1, !named[0].isNested, !isParted else { return nil }
        return RepoName(String(named[0].text.dropFirst("repo:".count)))
    }

    /// The same with `words` true of all it finds.
    private func adding(_ words: [String]) -> SearchText? {
        words.isEmpty ? self : SearchText((words + [isParted ? "(\(text))" : text]).joined(separator: " "))
    }
}

// MARK: Its page

extension SearchText {
    /// Where github.com shows what it finds. Its search page takes no `OR` and lists one kind at a time, so it's asked only what it answers;
    /// a repository's own lists, and the person's, take the whole syntax.
    public var url: URL {
        let list = kind == .pulls ? "pulls" : "issues"
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "github.com"
        var query = ["q": text]
        if let repo {
            parts.path = "/\(repo.text)/\(list)"
        } else if !isJoined, let kind {
            parts.path = "/search"
            query["type"] = kind == .pulls ? "pullrequests" : "issues"
        } else {
            parts.path = "/\(list)"
        }
        // A "+" means a space there, and "&" and "=" part it: all but letters, digits and these is written as its number.
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        parts.percentEncodedQuery = query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: plain) ?? "")" }
            .joined(separator: "&")
        return parts.url!
    }

    /// The search a page of github.com shows, from its path and what's after its `?`: the search page for pull requests or issues, a repository's
    /// list with a search in its box, and the person's own lists with one. Nil for any other page, and one with nothing searched.
    init?(path: [String], query: Substring) {
        var asked: [String: String] = [:]
        for part in query.split(separator: "&") {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2, let value = pair[1].replacing("+", with: " ").removingPercentEncoding else { continue }
            asked[pair[0].lowercased()] = value
        }
        guard let search = asked["q"].flatMap({ SearchText($0) }) else { return nil }
        let first = path.first?.lowercased() ?? ""
        var words: [String] = []
        if path.count == 3, !GitHubLink.reserved.contains(first), let repo = RepoName("\(path[0])/\(path[1])"), let word = Self.lists[path[2].lowercased()] {
            if search.repo != repo { words.append("repo:\(repo.text)") }
            if !search.namesKind { words.append(word) }
        } else if path.count == 1, let word = Self.lists[first] {
            if !search.namesKind { words.append(word) }
        } else if path.count == 1, first == "search" {
            switch asked["type"]?.lowercased() {
            case "pullrequests": if !search.namesKind { words.append("is:pr") }
            case "issues": if !search.namesKind { words.append("is:issue") }
            case nil where search.namesKind: break
            default: return nil
            }
        } else {
            return nil
        }
        guard let whole = search.adding(words) else { return nil }
        self = whole
    }

    /// The lists of github.com that are searched, and what each is of.
    private static let lists = ["pulls": "is:pr", "issues": "is:issue"]
}

/// What a search finds: a pull request or an issue. GitHub numbers both alike, so either is called as a pull request is, `acme/shop#460`.
public struct FoundName: Hashable, Codable, Sendable {
    public let repo: RepoName
    public let number: Int
    public let isIssue: Bool

    public init(repo: RepoName, number: Int, isIssue: Bool = false) {
        self.repo = repo
        self.number = number
        self.isIssue = isIssue
    }

    public var text: String { "\(repo.text)#\(number)" }
    /// `shop#460`, as a row has room for: several owners seldom come up in one search.
    public var short: String { "\(repo.name)#\(number)" }
    public var url: URL { repo.url.appending(path: "\(isIssue ? "issues" : "pull")/\(number)") }
    /// The pull request it is, which can have a card; nil for an issue.
    public var pull: PullName? { isIssue ? nil : PullName(repo: repo, number: number) }
}
