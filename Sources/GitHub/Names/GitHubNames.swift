import Canvas
import CanvasRPC
import Foundation

// What GitHub's things are called on a board: a repository `acme/shop`, a pull request `acme/shop#431`, a stack `acme/shop#447 stack`
// (by one pull request in it, the lowest when it was made). A name is which one it is: a card's title says it, a script writes it, and
// `in "acme/shop#431"` finds it. github.com's alone; anything else doesn't parse. Kept as written, in GitHub's own letters, and the same
// name whatever its case, as GitHub has it.

/// A repository on github.com, `acme/shop`.
public struct RepoName: Sendable {
    public let owner: String
    public let name: String

    /// Nil where `text` isn't one: an owner and a name, each in the letters GitHub allows, with a slash between.
    public init?(_ text: String) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, Self.isOwner(parts[0]), Self.isName(parts[1]) else { return nil }
        owner = String(parts[0])
        name = String(parts[1])
    }

    public var text: String { "\(owner)/\(name)" }
    public var url: URL { URL(string: "https://github.com/\(owner)/\(name)")! }
    /// What two spellings of one name share.
    public var key: String { text.lowercased() }

    static let ownerPattern = "[A-Za-z0-9][A-Za-z0-9_-]{0,99}"
    static let namePattern = "[A-Za-z0-9._-]{1,100}"

    private static func isLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
            || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }
    private static func isOwner(_ text: Substring) -> Bool {
        guard let first = text.utf8.first, isLetter(first), text.utf8.count <= 100 else { return false }
        return text.utf8.allSatisfy { isLetter($0) || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_") }
    }
    private static func isName(_ text: Substring) -> Bool {
        guard !text.isEmpty, text.utf8.count <= 100, text != ".", text != ".." else { return false }
        return text.utf8.allSatisfy { isLetter($0) || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: ".") }
    }
}

/// A pull request on github.com, `acme/shop#431`.
public struct PullName: Sendable {
    public let repo: RepoName
    public let number: Int

    public init(repo: RepoName, number: Int) {
        self.repo = repo
        self.number = number
    }

    /// Nil where `text` isn't one: a repository's name, `#` and a number with no zero before it.
    public init?(_ text: String) {
        let parts = text.split(separator: "#", omittingEmptySubsequences: false)
        guard parts.count == 2, let repo = RepoName(String(parts[0])), let number = Self.number(parts[1]) else { return nil }
        self.init(repo: repo, number: number)
    }

    public var text: String { "\(repo.text)#\(number)" }
    public var url: URL { repo.url.appending(path: "pull/\(number)") }
    /// `#431`, as a card's last line and a stack's row say it.
    public var short: String { "#\(number)" }
    public var key: String { text.lowercased() }

    static let pattern = "\(RepoName.ownerPattern)/\(RepoName.namePattern)#[1-9][0-9]{0,8}"

    static func number(_ text: Substring) -> Int? {
        guard (1...9).contains(text.utf8.count), text.utf8.first != UInt8(ascii: "0"), text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(text)
    }
}

/// Which stack a card is: one pull request in it, `acme/shop#447`. Said and written with ` stack` after it, since the pull request has a
/// card of its own; kept without.
public struct StackName: Sendable {
    public let pull: PullName

    public init(_ pull: PullName) { self.pull = pull }

    /// With ` stack` after the name or without.
    public init?(_ text: String) {
        guard let pull = PullName(text.hasSuffix(Self.suffix) ? String(text.dropLast(Self.suffix.count)) : text) else { return nil }
        self.init(pull)
    }

    public static let suffix = " stack"
    public var text: String { pull.text + Self.suffix }
    public var key: String { text.lowercased() }
}

extension RepoName: Hashable, CustomStringConvertible {
    public static func == (a: Self, b: Self) -> Bool { a.key == b.key }
    public func hash(into hasher: inout Hasher) { hasher.combine(key) }
    public var description: String { text }
}

extension PullName: Hashable, Comparable, CustomStringConvertible {
    public static func == (a: Self, b: Self) -> Bool { a.number == b.number && a.repo == b.repo }
    public static func < (a: Self, b: Self) -> Bool { (a.repo.key, a.number) < (b.repo.key, b.number) }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(repo)
        hasher.combine(number)
    }
    public var description: String { text }
}

extension StackName: Hashable, CustomStringConvertible {
    public var description: String { text }
}

// Each is one string on the board and in what's kept on this Mac, and anything that isn't one is refused where it's written.

private func decoded<Name>(_ decoder: any Decoder, _ what: String, _ read: (String) -> Name?) throws -> Name {
    let container = try decoder.singleValueContainer()
    guard let name = read(try container.decode(String.self)) else { throw DecodingError.dataCorruptedError(in: container, debugDescription: what) }
    return name
}

extension RepoName: Codable, SchemaDescribed {
    public init(from decoder: any Decoder) throws { self = try decoded(decoder, "isn't a repository's name (owner/name)") { RepoName($0) } }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "pattern": .string("^\(ownerPattern)/\(namePattern)$"), "examples": ["acme/shop"]]
    }
}

extension PullName: Codable, SchemaDescribed {
    public init(from decoder: any Decoder) throws { self = try decoded(decoder, "isn't a pull request's name (owner/name#number)") { PullName($0) } }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "pattern": .string("^\(pattern)$"), "examples": ["acme/shop#431"]]
    }
}

extension StackName: Codable, SchemaDescribed {
    public init(from decoder: any Decoder) throws {
        self = try decoded(decoder, "isn't a stack's name (a pull request in it, then \"stack\": owner/name#number stack)") { StackName($0) }
    }
    /// The pull request alone.
    public func encode(to encoder: any Encoder) throws { try pull.encode(to: encoder) }
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "pattern": .string("^\(PullName.pattern)( stack)?$"), "examples": ["acme/shop#447 stack"]]
    }
}

/// What a link to github.com, or a name, is of.
public enum GitHubLink: Hashable, Sendable {
    case pull(PullName)
    case stack(StackName)
    case repository(RepoName)
    case search(SearchText)
    /// Anything else with a page: an issue, a commit, a branch, a file, a release, a run, a person, and a page that is only a page.
    case item(ItemName)

    /// `https://github.com/acme/shop/pull/431`, with whatever page of it, query or fragment after; `https://github.com/acme/shop`; a page
    /// of github.com with a search on it (`SearchText`); any other page of it (`ItemName`); or a name as a card says it. Nil for anything else:
    /// another host, github.com's front page, words, a search's among them.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name = PullName(text) { self = .pull(name); return }
        if text.hasSuffix(StackName.suffix), let name = StackName(text) { self = .stack(name); return }
        if let name = RepoName(text) { self = .repository(name); return }
        self.init(link: text)
    }

    /// A link alone, never a bare name: what a paste reads, since `and/or` typed anywhere is no repository.
    public init?(link text: String) {
        guard let whole = Self.address(text) else { return nil }
        let address = whole.prefix { $0 != "#" }
        let query = address.drop { $0 != "?" }.dropFirst(), path = address.prefix { $0 != "?" }
        let parts = path.split(separator: "/").map(String.init)
        // A browser writes a space as a number: with one in it, words follow the link, and are no part of what's searched.
        let isWhole = !whole.contains(where: \.isWhitespace)
        if isWhole, let search = SearchText(path: parts, query: query) { self = .search(search); return }
        func item() -> ItemName? {
            isWhole ? ItemName(path: parts, query: query, fragment: whole.dropFirst(address.count).dropFirst()) : nil
        }
        guard parts.count >= 2, !Self.reserved.contains(parts[0].lowercased()),
              let repo = RepoName("\(parts[0])/\(parts[1].hasSuffix(".git") ? String(parts[1].dropLast(4)) : parts[1])") else {
            guard let item = item() else { return nil }
            self = .item(item)
            return
        }
        if parts.count == 2 { self = .repository(repo); return }
        if parts[2] == "pull", parts.count >= 4, let number = PullName.number(Substring(parts[3])) { self = .pull(PullName(repo: repo, number: number)); return }
        guard let item = item() else { return nil }
        self = .item(item)
    }

    /// Whether `text` is an address on github.com, of a page a card can be made of or not.
    public static func isAddress(_ text: String) -> Bool { address(text) != nil }

    /// What's after `github.com/` in one.
    private static func address(_ text: String) -> Substring? {
        var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        for scheme in ["https://", "http://"] where rest.lowercased().hasPrefix(scheme) { rest = rest.dropFirst(scheme.count) }
        if rest.lowercased().hasPrefix("www.") { rest = rest.dropFirst(4) }
        return rest.lowercased().hasPrefix("github.com/") ? rest.dropFirst("github.com/".count) : nil
    }

    /// First parts of github.com's own pages, which are nobody's name.
    static let reserved: Set<String> = [
        "about", "account", "apps", "codespaces", "collections", "contact", "customer-stories", "dashboard", "enterprise", "enterprises", "events",
        "explore", "features", "issues", "join", "login", "logout", "marketplace", "new", "notifications", "organizations", "orgs", "pricing", "pulls",
        "readme", "search", "security", "sessions", "settings", "site", "sponsors", "stars", "team", "topics", "trending", "users",
    ]
}
