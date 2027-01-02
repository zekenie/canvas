import Foundation
import LanguageModels
import QueryTranslation

// Words made into the thing on GitHub they mean, by the editor's language model: what it's told, and how its answers are read. Pure: what it asks
// is run by `AskFinder`, and it's never given a description, a comment or code.

/// What one answer of the model's says.
enum AskReply: Equatable {
    /// More to look for, before it can say.
    case look([GitHubLookup])
    /// One of what it was shown, by its name.
    case card(String)
    /// A set of things: a search whose card stays current.
    case search(SearchText)
    /// It can't tell which: a question, in one line.
    case question(String)
    case nothing
    /// It declined to answer.
    case declined
    /// Cut off, or nothing of the kinds it was told of.
    case unusable

    /// The most looked for at once; what's past it isn't.
    static let most = 4

    /// Reads an answer a line at a time, each a word in capitals and what it's given. Its first such line says which: whether it looks for more, or
    /// has made up its mind.
    static func parse(_ response: ModelResponse) -> AskReply {
        switch response.stopReason {
        case .endTurn: break
        case .refusal: return .declined
        default: return .unusable
        }
        var lookups: [GitHubLookup] = []
        for line in ModelAnswer.unwrapped(response.text, tag: "answer").split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t`*-"))
            let word = String(line.prefix { $0.isLetter }), rest = line.dropFirst(word.count).trimmingCharacters(in: CharacterSet(charactersIn: " \t:"))
            if let lookup = lookup(word, rest) {
                if !lookups.contains(lookup) { lookups.append(lookup) }
            } else if lookups.isEmpty, let reply = decision(word, rest) {
                return reply
            }
        }
        return lookups.isEmpty ? .unusable : .look(Array(lookups.prefix(most)))
    }

    private static func lookup(_ word: String, _ rest: String) -> GitHubLookup? {
        guard !rest.isEmpty else { return nil }
        let first = String(rest.prefix { !$0.isWhitespace }), after = rest.dropFirst(first.count).trimmingCharacters(in: .whitespaces)
        switch word {
        case "FIND": return SearchText(rest).map { .things($0.text) }
        case "REPOS": return SearchText(rest).map { .repositories($0.text) }
        case "PEOPLE": return SearchText(rest).map { .people($0.text) }
        case "RELEASES": return RepoName(first).map { .releases($0) }
        case "BRANCHES": return RepoName(first).map { .branches($0, after) }
        case "FIXES": return PullName(first).map { .fixes($0) }
        default: return nil
        }
    }

    private static func decision(_ word: String, _ rest: String) -> AskReply? {
        switch word {
        case "CARD": return rest.isEmpty ? nil : .card(rest)
        case "SEARCH": return SearchText(rest).map { .search($0) }
        case "ASK": return rest.isEmpty ? nil : .question(rest)
        case "NONE": return .nothing
        default: return nil
        }
    }
}

/// What the model is told of some words, and of what its questions found. It can choose only what it was shown, by the name it was shown it by.
struct AskConversation {
    /// A shape the words mention.
    enum Mentioned: Equatable {
        /// Something on GitHub: that very thing.
        case thing(GitHubFind)
        /// Any other shape, by what it's called, what it is and what it says.
        case shape(name: String, kind: String, words: String)
    }

    private(set) var messages: [ModelMessage]
    /// All it was shown.
    private(set) var finds: [GitHubFind] = []

    /// The most letters of a mentioned shape's text, and of a title, it's told.
    static let mostWords = 2000
    static let mostTitle = 200

    /// The first message. `known`: what may well be meant, without asking GitHub anything.
    init(words: String, mentions: [Mentioned], login: String, repositories: [RepoName], known: [GitHubFind], today: String) {
        messages = []
        var said: [String] = []
        for mention in mentions {
            switch mention {
            case .thing(let find): said.append(show(find))
            case .shape(let name, let kind, let words):
                let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
                let says = text.isEmpty || text == name ? "" : ", which says:\n\(Self.clean(String(text.prefix(Self.mostWords))))"
                said.append("@\(Self.line(name)): a shape on the board (\(kind))\(says)")
            }
        }
        let listed = known.map { show($0) }
        let blocks = [
            Self.block("words", Self.clean(words)), Self.block("mentions", said.joined(separator: "\n")), Self.block("me", login),
            Self.block("today", today), Self.block("repositories", repositories.map(\.text).joined(separator: "\n")),
            Self.block("open", listed.joined(separator: "\n")),
        ]
        messages = [.user(blocks.compactMap { $0 }.joined(separator: "\n\n"))]
    }

    /// What it asked and what each question found, for its next answer. `isLast`: it has to make up its mind now.
    mutating func found(_ results: [(lookup: GitHubLookup, finds: [GitHubFind])], answering answer: String, isLast: Bool) {
        let lines = results.flatMap { result in
            [Self.said(result.lookup)] + (result.finds.isEmpty ? ["found nothing"] : result.finds.map { show($0) })
        }
        reply(to: answer, [Self.block("results", lines.joined(separator: "\n")), isLast ? Self.block("last", "No more looking: answer with CARD, SEARCH, ASK or NONE.") : nil])
    }

    /// An answer that can't be used, and why: it's asked for again.
    mutating func refuse(_ answer: String, _ why: String) { reply(to: answer, [Self.block("error", why)]) }

    private mutating func reply(to answer: String, _ blocks: [String?]) {
        let answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        messages += [.assistant(answer.isEmpty ? "NONE" : answer), .user(blocks.compactMap { $0 }.joined(separator: "\n\n"))]
    }

    func request(system: String, style: AskStyle) -> ModelRequest {
        ModelRequest(system: system, messages: messages, maxTokens: style.maxTokens, temperature: style.temperature, model: style.model, effort: style.effort)
    }

    /// What it was shown as `name`, whatever it wrote after it; a bare number (`431`, `#431`) is the one thing shown that has it.
    func find(_ name: String) -> GitHubFind? {
        let name = name.trimmingCharacters(in: CharacterSet(charactersIn: " \"`<>."))
        func isSame(_ one: String, _ other: String) -> Bool { one.caseInsensitiveCompare(other) == .orderedSame }
        if let exact = finds.first(where: { isSame($0.link.name, name) }) { return exact }
        // The longest first: a release's name begins with its repository's.
        let started = finds.filter { name.lowercased().hasPrefix($0.link.name.lowercased() + " ") }.max { $0.link.name.count < $1.link.name.count }
        if let started { return started }
        let number = name.drop { $0 == "#" }
        guard !number.isEmpty, number.allSatisfy(\.isNumber) else { return nil }
        let numbered = finds.filter { $0.link.name.hasSuffix("#\(number)") }
        return numbered.count == 1 ? numbered[0] : nil
    }

    /// `find` as it's told: `acme/shop#431 "Add refunds to orders" (pull request, open, by priya)`.
    private mutating func show(_ find: GitHubFind) -> String {
        if !finds.contains(where: { $0.link == find.link }) { finds.append(find) }
        let title = Self.line(find.title)
        return find.link.name + (title.isEmpty ? "" : " \"\(title)\"") + " (\(Self.line(find.detail)))"
    }

    /// A question as it was asked.
    private static func said(_ lookup: GitHubLookup) -> String {
        switch lookup {
        case .things(let text): "FIND \(text)"
        case .repositories(let text): "REPOS \(text)"
        case .people(let text): "PEOPLE \(text)"
        case .releases(let repo): "RELEASES \(repo.text)"
        case .branches(let repo, let text): "BRANCHES \(repo.text) \(text)".trimmingCharacters(in: .whitespaces)
        case .fixes(let issue): "FIXES \(issue.text)"
        }
    }

    private static func block(_ tag: String, _ text: String) -> String? { text.isEmpty ? nil : "<\(tag)>\n\(text)\n</\(tag)>" }

    /// Somebody's text with no tag of ours to close in it.
    private static func clean(_ text: String) -> String { text.replacingOccurrences(of: "</", with: "< /") }

    private static func line(_ text: String) -> String {
        clean(String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(mostTitle)))
    }
}

extension GitHubLink {
    /// What it's called among others.
    var name: String {
        switch self {
        case .pull(let name): name.text
        case .stack(let name): name.text
        case .repository(let name): name.text
        case .search(let search): search.text
        case .item(let item): item.text
        }
    }
}
