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

    /// The search `text` is as GitHub's own syntax writes one: every word of it a qualifier GitHub has (`is:open label:incident`), with what joins
    /// them. Nil with any other word in it, as those may be a description of one thing.
    init?(qualifiers text: String) {
        guard let search = SearchText(text) else { return nil }
        let said = search.words.map(\.text).filter { !["OR", "AND", "NOT"].contains($0) }
        guard !said.isEmpty, said.allSatisfy(Self.isQualifier) else { return nil }
        self = search
    }

    private static func isQualifier(_ word: String) -> Bool {
        let parts = word.drop { $0 == "-" }.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[1].isEmpty && qualifiers.contains(parts[0].lowercased())
    }

    private static let qualifiers = Set("""
        archived assignee author base closed commenter comments created draft head in interactions involves is label language linked locked mentions merged
        milestone no org owner project reactions reason repo review review-requested reviewed-by sort state status team team-review-requested type updated user user-review-requested
        """.split(whereSeparator: \.isWhitespace).map(String.init))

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
        var last: Character?
        for character in text {
            // One after a backslash is a letter of what's quoted.
            if character == "\"", last != "\\" { isQuoted.toggle() }
            last = character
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

    /// Qualifiers the search page finds any of where one is said again, a set of them together: `repo:acme/shop org:beta` is both's.
    private static let foundByAny = [["repo", "org", "user", "owner"], ["author"], ["assignee"], ["commenter"], ["involves"], ["mentions"],
                                     ["language"], ["state"], ["status"]]

    /// What the search page finds for it, in the whole syntax, which wants all of what's said again to hold at once, as no pull request is in two
    /// repositories. Itself where it says nothing twice, or uses `OR`, `AND` or parentheses, which that page takes for words.
    private var fromSearchPage: SearchText? {
        let (words, isGrouped) = Self.words(of: text)
        guard !isGrouped, !words.contains(where: { $0.text == "OR" || $0.text == "AND" }) else { return self }
        var parts: [String?] = words.map(\.text)
        for names in Self.foundByAny {
            let said = words.indices.filter { index in
                !words[index].isLeftOut && names.contains { words[index].text.lowercased().hasPrefix("\($0):") }
            }
            guard said.count > 1 else { continue }
            parts[said[0]] = "(\(said.map { words[$0].text }.joined(separator: " OR ")))"
            for index in said.dropFirst() { parts[index] = nil }
        }
        return SearchText(parts.compactMap(\.self).joined(separator: " "))
    }
}

// MARK: Its days

extension SearchText {
    /// The words GitHub is asked: these, with the day each `@today` or `@today-7d` after a qualifier means at `now` in its place. github.com's lists
    /// take those, and its API finds nothing for them, with no error. One that isn't as the lists take it (no unit, another case) stays, and so
    /// does what's in quotes.
    func asked(at now: Date, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return text.replacing(Self.quotedOrDay) { found in
            guard let before = found.output.1 else { return String(found.output.0) }
            let count = found.output.2.flatMap { Int($0) } ?? 0
            let unit: Calendar.Component = switch found.output.3 {
            case "w": .weekOfYear
            case "m": .month
            case "y": .year
            default: .day
            }
            guard let day = calendar.date(byAdding: unit, value: count, to: now) else { return String(found.output.0) }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            return "\(before)\(String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0))"
        }
    }

    /// A quoted run whole, so that nothing in it is a day; or what's before a day (a qualifier's `:` and how it compares, or the other end of a
    /// range), and how far from today it is.
    private static var quotedOrDay: Regex<(Substring, Substring?, Substring?, Substring?)> { #/"(?:\\.|[^"\\])*(?:"|$)|(:[<>]?=?|\.\.)@today(?:([+-]\d{1,4})([dwmy]))?(?=\s|\)|\.\.|$)/# }
}

// MARK: Its page

extension SearchText {
    /// Where github.com shows what it finds: a repository's own list, or the person's, which take the whole syntax. Its search page takes no `OR`
    /// and no `@today`, and `/pulls` alone shows the person's own in place of what's asked. A list of issues has pull requests too.
    public var url: URL {
        let list = kind == .pulls ? "pulls" : "issues"
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "github.com"
        parts.path = repo.map { "/\($0.text)/\(list)" } ?? "/\(list)/search"
        // A "+" means a space there, and "&" and "=" part it: all but letters, digits and these is written as its number.
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        parts.percentEncodedQuery = "q=\(text.addingPercentEncoding(withAllowedCharacters: plain) ?? "")"
        return parts.url!
    }

    /// The search a page of github.com shows, from its path and what's after its `?`: the search page for pull requests or issues, a repository's
    /// list with a search in its box, and the person's own lists with one, or that are one (`/pulls/authored`). Nil for any other page, and one with
    /// nothing searched.
    init?(path: [String], query: Substring) {
        var asked: [String: String] = [:]
        for part in query.split(separator: "&") {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2, let value = pair[1].replacing("+", with: " ").removingPercentEncoding else { continue }
            asked[pair[0].lowercased()] = value
        }
        let first = path.first?.lowercased() ?? ""
        if asked["q"] == nil, path.count == 2, first == Self.pulls { asked["q"] = Self.views[path[1].lowercased()] }
        guard var search = asked["q"].flatMap({ SearchText($0) }) else { return nil }
        var words: [String] = []
        let owned = path.count == 3 && !GitHubLink.reserved.contains(first) ? RepoName("\(path[0])/\(path[1])") : nil
        let list = owned == nil ? first : path[2].lowercased()
        if list == Self.pulls || list == Self.issues {
            // Of the person's own, whichever it is: what's in its box is all of it.
            if let owned, search.repo != owned { words.append("repo:\(owned.text)") }
            // A list of pull requests has nothing else in it; one of issues has both, unless the search says which.
            if list == Self.pulls, !search.namesKind { words.append("is:pr") }
        } else if path.count == 1, first == "search" {
            guard let whole = search.fromSearchPage else { return nil }
            search = whole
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

    private static let pulls = "pulls", issues = "issues"

    /// What's in the box of each of the person's own lists of pull requests as it's opened, when its link says nothing of it.
    private static let views = ["authored": "author:@me", "assigned": "assignee:@me", "involves": "involves:@me", "reviews": "review-requested:@me"]
        .mapValues { "is:pr \($0) state:open archived:false sort:updated-desc" }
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
