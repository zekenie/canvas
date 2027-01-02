import Canvas
import CanvasRPC
import Foundation

// Everything else github.com has a page of: an issue `acme/shop#460`, a commit `acme/shop@9c1d2ef`, a branch `acme/shop:refunds-v2`, a file
// `acme/shop/orders/refund.py`, a release `acme/shop v4.12.0`, a workflow run `acme/shop run 921`, a person or an organization `priya`, and any
// other page by its path. Said that way on a board, and kept as its link, which says all of it.

/// One thing on github.com with a page of its own, that is no pull request, stack, repository or search.
public struct ItemName: Sendable {
    public enum Thing: Hashable, Sendable {
        case issue(Int)
        /// By its hash, as much of it as the link has.
        case commit(String)
        /// What's after `tree/`: a branch, or one and a folder in it, which GitHub writes alike.
        case tree(String)
        /// What's after `blob/`: a branch, a tag or a commit, and a file's path in it.
        case file(String)
        case release(String)
        case run(Int)
        /// A person or an organization.
        case account(String)
        /// Any other page, by its path.
        case page(String)
    }

    /// Nil for what isn't in one: an account, and a page of GitHub's own.
    public let repo: RepoName?
    public let thing: Thing
    /// Where on the page a link goes (a file's lines, a comment), and for a page what it shows of itself: opened, and no part of which one it is.
    let suffix: String

    init(_ thing: Thing, in repo: RepoName? = nil, suffix: String = "") {
        self.thing = thing
        self.repo = repo
        self.suffix = suffix
    }

    /// The most letters of a link kept.
    static let most = 1000
}

// MARK: Said

extension ItemName {
    /// What its card is called.
    public var text: String {
        let name = repo?.text ?? ""
        return switch thing {
        case .issue(let number): "\(name)#\(number)"
        case .commit(let hash): "\(name)@\(Self.short(hash))"
        case .tree(let rest): "\(name):\(rest)"
        case .file:
            if let file = filed { Self.plain.contains(file.ref) ? "\(name)/\(file.path)" : "\(name)/\(file.path)\(Self.at)\(Self.short(file.ref))" } else { name }
        case .release(let tag): "\(name) \(tag)"
        case .run(let id): "\(name)\(Self.run)\(id)"
        case .account(let login): login
        case .page(let path): path
        }
    }

    /// Which one it is: what two links to one thing share. A repository's name is the same in any case, and a path or a branch isn't.
    public var key: String {
        let name = repo?.text ?? ""
        return if case .account(let login) = thing { login.lowercased() } else { name.lowercased() + text.dropFirst(name.count) }
    }

    /// A file's branch, tag or commit, taken to be what's before the first slash, and its path in it. A branch with a slash in its name has more, which only
    /// GitHub knows (`splits`).
    var filed: (ref: String, path: String)? { if case .file(let rest) = thing { Self.splits(of: rest).first } else { nil } }

    /// Each way `rest` may be a branch's name and a path in it, the shortest branch first, a few of them.
    static func splits(of rest: String) -> [(ref: String, path: String)] {
        let parts = rest.split(separator: "/").map(String.init)
        return (1..<max(1, min(parts.count, 5))).map { (parts[..<$0].joined(separator: "/"), parts[$0...].joined(separator: "/")) }
    }

    /// What it's called before GitHub has said, where its name says it: a branch, a file, a person, a page.
    var ownTitle: String? {
        switch thing {
        case .issue, .commit, .release, .run: nil
        case .tree(let rest): rest
        case .file: filed?.path.split(separator: "/").last.map(String.init)
        case .account(let login): login
        case .page: pageTitle
        }
    }

    private var pageTitle: String {
        guard case .page(let path) = thing else { return "" }
        let parts = path.split(separator: "/"), last = parts.last ?? ""
        // A number says nothing alone: "discussions 12".
        return last.allSatisfy(\.isNumber) && parts.count > 1 ? "\(parts[parts.count - 2]) \(last)" : String(last)
    }

    /// Where a page is, without what it's called: `acme/shop/wiki`.
    var pagePlace: String {
        guard case .page(let path) = thing else { return "" }
        let parts = path.split(separator: "/"), isNumber = parts.last?.allSatisfy(\.isNumber) == true && parts.count > 1
        return parts.count > 1 ? parts.dropLast(isNumber ? 2 : 1).joined(separator: "/") : "github.com"
    }

    public var url: URL {
        let base = repo?.url ?? URL(string: "https://github.com")!
        let page: URL = switch thing {
        case .issue(let number): base.appending(path: "issues/\(number)")
        case .commit(let hash): base.appending(path: "commit/\(hash)")
        case .tree(let rest): base.appending(path: "tree/\(rest)")
        case .file(let rest): base.appending(path: "blob/\(rest)")
        case .release(let tag): base.appending(path: "releases/tag/\(tag)")
        case .run(let id): base.appending(path: "actions/runs/\(id)")
        case .account(let login): base.appending(path: login)
        case .page(let path): URL(string: "https://github.com")!.appending(path: path)
        }
        return suffix.isEmpty ? page : URL(string: page.absoluteString + suffix) ?? page
    }

    /// Whether GitHub is asked anything of it: a page is only its link.
    public var isAsked: Bool { if case .page = thing { false } else { true } }

    /// As much of a commit's hash as anybody reads; another name whole.
    static func short(_ ref: String) -> String { isHash(ref) && ref.count > 7 ? String(ref.prefix(7)) : ref }

    private static func isHash(_ text: String) -> Bool { (7...40).contains(text.count) && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0 | 32) } }

    private static let run = " run ", at = " at "
    /// The branches a file is so often linked on that they go without saying.
    private static let plain: Set<String> = ["HEAD", "main", "master"]
}

// MARK: Read

extension ItemName {
    /// A link to it, or its name as its card says it. `priya` alone is a person.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if GitHubLink.isAddress(text) {
            guard case .item(let name)? = GitHubLink(link: text) else { return nil }
            self = name
        } else if let name = Self(short: text) {
            self = name
        } else {
            return nil
        }
    }

    private init?(short text: String) {
        guard text.utf8.count <= Self.most else { return nil }
        let parts = text.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 1 {
            guard RepoName("\(text)/x") != nil, !GitHubLink.reserved.contains(text.lowercased()) else { return nil }
            self.init(.account(text))
            return
        }
        guard parts.count > 1, !parts.contains("") else { return nil }
        if GitHubLink.reserved.contains(parts[0].lowercased()) { self.init(.page(text)); return }
        // The repository's name ends where a mark no name has begins.
        let end = parts[1].firstIndex { "#@: ".contains($0) } ?? parts[1].endIndex
        guard let repo = RepoName("\(parts[0])/\(parts[1][..<end])") else { return nil }
        guard let mark = parts[1][end...].first else {
            guard parts.count > 2 else { return nil }
            if Self.pages.contains(parts[2].lowercased()) { self.init(.page(text), in: nil); return }
            let path = parts[2...].joined(separator: "/")
            if let at = path.range(of: Self.at, options: .backwards), !path[at.upperBound...].contains(" ") {
                self.init(.file("\(path[at.upperBound...])/\(path[..<at.lowerBound])"), in: repo)
            } else {
                self.init(.file("HEAD/\(path)"), in: repo)
            }
            return
        }
        let rest = ([String(parts[1][end...].dropFirst())] + parts[2...]).joined(separator: "/")
        switch mark {
        case "#":
            guard let number = PullName.number(Substring(rest)) else { return nil }
            self.init(.issue(number), in: repo)
        case "@":
            guard Self.isHash(rest) else { return nil }
            self.init(.commit(rest), in: repo)
        case ":":
            guard !rest.isEmpty, !rest.contains(" ") else { return nil }
            self.init(.tree(rest), in: repo)
        default:
            if rest.hasPrefix(Self.run.dropFirst()), let id = Self.id(rest.dropFirst(Self.run.count - 1)) { self.init(.run(id), in: repo); return }
            guard !rest.isEmpty, !rest.contains(" ") else { return nil }
            self.init(.release(rest), in: repo)
        }
    }

    /// A page of github.com, by the parts of its path and what's after them. Nil for its front page, and for what other links name.
    init?(path parts: [String], query: Substring, fragment: Substring) {
        let parts = parts.map { $0.removingPercentEncoding ?? $0 }
        guard let first = parts.first, !parts.contains(where: { $0.contains(where: \.isNewline) }) else { return nil }
        // Where on it, as a browser writes it: nothing else is kept.
        let place = fragment.isEmpty || !fragment.allSatisfy(Self.isPlain) ? "" : "#\(fragment)"
        let asked = query.isEmpty || !query.allSatisfy(Self.isPlain) ? "" : "?\(query)"
        if parts.count == 1, !GitHubLink.reserved.contains(first.lowercased()), RepoName("\(first)/x") != nil { self.init(.account(first)); return }
        if parts.count == 2, first.lowercased() == "orgs", RepoName("\(parts[1])/x") != nil { self.init(.account(parts[1])); return }
        guard parts.count > 2, !GitHubLink.reserved.contains(first.lowercased()), let repo = RepoName("\(first)/\(parts[1])") else {
            self.init(.page(parts.joined(separator: "/")), suffix: asked + place)
            return
        }
        let rest = parts[3...].joined(separator: "/")
        let thing: Thing? = switch parts[2].lowercased() {
        case "issues": parts.count == 4 ? PullName.number(Substring(parts[3])).map(Thing.issue) : nil
        case "commit": parts.count > 3 && Self.isHash(parts[3]) ? .commit(parts[3].lowercased()) : nil
        case "tree": rest.isEmpty ? nil : .tree(rest)
        case "blob": parts.count > 4 ? .file(rest) : nil
        case "releases": parts.count > 4 && parts[3].lowercased() == "tag" ? .release(parts[4...].joined(separator: "/")) : nil
        case "actions": parts.count > 4 && parts[3].lowercased() == "runs" ? Self.id(parts[4][...]).map(Thing.run) : nil
        default: nil
        }
        if let thing { self.init(thing, in: repo, suffix: place) } else { self.init(.page(parts.joined(separator: "/")), suffix: asked + place) }
    }

    /// A run's id, which outgrows a pull request's number.
    private static func id(_ text: Substring) -> Int? {
        (1...18).contains(text.utf8.count) && text.utf8.allSatisfy { (48...57).contains($0) } ? Int(text) : nil
    }

    private static func isPlain(_ character: Character) -> Bool { character.isASCII && !character.isWhitespace && !"<>\"`{}|\\^#".contains(character) }

    /// What a repository's own pages are called, so that `acme/shop/wiki/Setup` typed is a page, and `acme/shop/docs/Setup` a file.
    private static let pages: Set<String> = [
        "actions", "activity", "blame", "branches", "commit", "commits", "compare", "contributors", "deployments", "discussions", "forks", "graphs",
        "issues", "labels", "milestone", "milestones", "network", "packages", "projects", "pull", "pulls", "pulse", "releases", "security", "settings",
        "stargazers", "tags", "tree", "blob", "watchers", "wiki",
    ]
}

extension ItemName: Hashable, CustomStringConvertible {
    public static func == (a: Self, b: Self) -> Bool { a.key == b.key }
    public func hash(into hasher: inout Hasher) { hasher.combine(key) }
    public var description: String { text }
}

extension ItemName: Codable, SchemaDescribed {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let name = Self(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "isn't a link to an issue, a commit, a branch, a file, a release, a run, "
                + "a person or a page on github.com (a pull request, a stack, a repository and a search have kinds of their own)")
        }
        self = name
    }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(url.absoluteString)
    }
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "pattern": "\\S", "maxLength": .number(Double(most)), "examples": ["https://github.com/acme/shop/issues/460"]]
    }
}
