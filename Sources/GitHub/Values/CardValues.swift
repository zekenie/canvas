import Canvas
import CanvasRPC
import Foundation
import Queries

// The other cards' values: a stack's, its pull requests among them with everything a card of their own says, a repository's, and what a search finds.

extension StackFacts {
    /// What a pull request of a stack is called among its values, and its title.
    static let rowValues = [LiveValue("pull", .text, "which one"), LiveValue("headline", .text, "its title")] + PullFacts.values

    static let values: [LiveValue] = [
        LiveValue("repository", .text, "owner/name"),
        LiveValue("state", .choice(["open", "merged", "closed"]), "open while any of it is, merged once all of it is"),
        LiveValue("turn", .choice(["yours", "theirs", "done"]), "whose turn it is: the person's where any of its open pull requests is"),
        LiveValue("base", .text, "the branch it goes into"),
        LiveValue("open", .number, "how many of its pull requests are open"), LiveValue("merged", .number, "how many are merged"),
        LiveValue("pulls", .records(rowValues), "its pull requests, the lowest first, each with what a card of its own says"),
        LiveValue("asOf", .date, "when this was so, where GitHub hasn't said since"),
    ]
}

extension RepoFacts {
    static let values: [LiveValue] = [
        LiveValue("turn", .choice(["yours", "theirs"]), "yours while a check fails on its main branch"),
    ] + Checks.values + [
        LiveValue("branch", .text, "its main branch, which its checks are of"), LiveValue("open", .number, "how many pull requests are open"),
        LiveValue("release", .text, "its latest release"), LiveValue("releasedAt", .date, "when that was"), LiveValue("pushedAt", .date, "when its last commit came"),
        LiveValue("asOf", .date, "when this was so, where GitHub hasn't said since"),
    ]
}

extension SearchFacts {
    /// What one found says: no more than the search does, as what's found isn't asked about by itself.
    static let foundValues = [
        LiveValue("pull", .text, "which one, for a pull request"), LiveValue("issue", .text, "which one, for an issue"),
        LiveValue("headline", .text, "its title"), LiveValue("repository", .text, "owner/name"),
        LiveValue("state", .choice(["open", "merged", "closed"]), "how it stands"), LiveValue("draft", .yesNo, "whether a pull request is a draft"),
        LiveValue("updatedAt", .date, "when it last changed"),
    ]

    static let values: [LiveValue] = [
        LiveValue("count", .number, "how many GitHub finds"),
        LiveValue("found", .records(foundValues), "the first \(most) of them, in GitHub's order"),
        LiveValue("asOf", .date, "when this was so, where GitHub hasn't said since"),
    ]
}

extension ItemFacts {
    static let values: [LiveValue] = [
        LiveValue("thing", .choice(["issue", "commit", "branch", "folder", "file", "release", "run", "account", "page"]), "what it is"),
        LiveValue("headline", .text, "what GitHub calls it", isKept: true), LiveValue("repository", .text, "owner/name"),
        LiveValue("state", .choice(["open", "closed", "merged", "passed", "failed", "running", "cancelled"]), "how an issue stands, or a run, or a commit's or a branch's checks"),
        LiveValue("author", .text, "who wrote it, made its last commit or published it"), LiveValue("at", .date, "when that was, or an issue closed"),
        LiveValue("asOf", .date, "when this was so, where GitHub hasn't said since"),
    ]

    /// How it stands, in a word; nil where nothing says.
    fileprivate var standing: String? {
        if let state { return state.word }
        switch run {
        case .passed: return "passed"
        case .failed: return "failed"
        case .running, .waiting: return "running"
        case .cancelled: return "cancelled"
        case .skipped: return nil
        case nil: break
        }
        guard let checks else { return nil }
        return !checks.failed.isEmpty ? "failed" : checks.running > 0 || checks.waitsSince != nil ? "running" : checks.passed > 0 && !checks.isCut ? "passed" : nil
    }
}

extension SearchFacts.Found.State {
    /// How one stands in a card's words for it: a draft is open, and an issue is closed however it was.
    var word: String {
        switch self {
        case .open, .draft: "open"
        case .merged: "merged"
        case .closed, .done, .notPlanned: "closed"
        }
    }
}

extension GitHubKnowledge {
    func said(of name: StackName) -> LiveReading {
        let known = answer(name)
        var said = Said()
        said.text("repository", name.pull.repo.text)
        guard let stack = known.said else { return LiveReading(said.values, missing: known.unsaid) }
        let merged = stack.rows.count { $0.state == .merged }
        said.text("state", stack.next != nil ? "open" : merged == stack.rows.count ? "merged" : "closed")
        said.text("base", stack.base)
        said["open"] = .number(Double(stack.rows.count { $0.state == .open }))
        said["merged"] = .number(Double(merged))

        // One of its pull requests that GitHub hasn't said anything of leaves the whole said in part.
        var pulls: [JSONValue] = []
        for row in stack.rows {
            let reading = self.said(of: row.name, in: stack)
            pulls.append(.object(reading.values.merging(["pull": .string(row.name.text), "state": .string(row.state.rawValue)]) { said, _ in said }))
            if let why = reading.missing ?? reading.partly.sorted(by: { $0.key < $1.key }).first?.value { said.doubt("pulls", "\(row.name.short): \(why)") }
        }
        said["pulls"] = .array(pulls)
        let whose = whose(stack)
        said.text("turn", whose?.rawValue)
        if viewer == nil {
            said.doubt("turn", "Whose GitHub account this is isn’t known")
        } else if whose != .yours, !knowsEveryRow(of: stack) {
            said.doubt("turn", "GitHub hasn’t said how all its pull requests are")
        }
        said.date("asOf", known.asOf)
        return said.reading
    }

    func said(of name: RepoName) -> LiveReading {
        let known = answer(name)
        guard let repository = known.said else { return LiveReading([:], missing: known.unsaid) }
        var said = Said()
        let main = repository.main
        said.text("turn", main.checks.failed.isEmpty ? "theirs" : "yours")
        main.checks.say(into: &said)
        if main.checks.isCut, main.checks.failed.isEmpty { said.doubt("turn", "GitHub listed only \(main.checks.all.count) of its checks") }
        said.text("branch", main.name)
        said["open"] = .number(Double(repository.open))
        said.text("release", repository.release?.tag)
        said.date("releasedAt", repository.release?.at)
        said.date("pushedAt", main.headAt)
        said.date("asOf", known.asOf)
        return said.reading
    }

    func said(of search: SearchText) -> LiveReading {
        let known = answer(search)
        guard let facts = known.said else { return LiveReading([:], missing: known.unsaid) }
        var said = Said()
        said["count"] = .number(Double(facts.count))
        said["found"] = .array(facts.found.map { found in
            var one = Said()
            one.text(found.name.isIssue ? "issue" : "pull", found.name.text)
            one.text("headline", found.title)
            one.text("repository", found.name.repo.text)
            one.text("state", found.state.word)
            if !found.name.isIssue { one["draft"] = .bool(found.state == .draft) }
            one.date("updatedAt", found.updatedAt)
            return .object(one.reading.values)
        })
        if facts.count > facts.found.count { said.doubt("found", "GitHub listed only \(facts.found.count) of the \(facts.count) it found") }
        said.date("asOf", known.asOf)
        return said.reading
    }

    func said(of name: ItemName) -> LiveReading {
        let known = answer(name)
        var said = Said()
        said.text("repository", name.repo?.text)
        said.text("thing", name.word(known.said))
        guard let item = known.said else { return LiveReading(said.values, missing: known.unsaid) }
        said.text("headline", item.title.isEmpty ? nil : item.title)
        said.text("state", item.standing)
        said.text("author", item.by)
        said.date("at", item.at)
        said.date("asOf", known.asOf)
        return said.reading
    }

    /// What's said of a card, by what its record names; nothing for one that hasn't been named.
    func said(of card: AnyShapeRecord) -> LiveReading {
        switch GitHubLink(saidBy: card) {
        case .pull(let name)?: said(of: name, in: stack(with: name))
        case .stack(let name)?: said(of: name)
        case .repository(let name)?: said(of: name)
        case .search(let text)?: said(of: text)
        case .item(let name)?: said(of: name)
        case nil: LiveReading([:])
        }
    }
}

extension PluginRegistrar {
    /// The cards' values, read off what the hub knows as a query takes up the file.
    mutating func gitHubValues() {
        let kinds: [(ShapeKind, [LiveValue])] = [
            (PullRequestCard.kind, [LiveValue("headline", .text, "its title", isKept: true)] + PullFacts.values),
            (StackCard.kind, StackFacts.values), (RepositoryCard.kind, RepoFacts.values), (SearchCard.kind, SearchFacts.values),
            (ItemCard.kind, ItemFacts.values),
        ]
        for (kind, values) in kinds {
            liveValues(of: kind, from: "GitHub", values, prepare: { $0.gitHub?.hub.reading }) { card, known in
                known?.said(of: card) ?? .missing("GitHub hasn’t answered")
            }
        }
        service { MovedValues(editor: $0) }
    }
}

/// Tells queries and formulas which cards' values have moved, as GitHub's answers change them: those that say something else than they
/// last did, and all of a card's that is of another thing now.
@MainActor
final class MovedValues {
    private let names: [ShapeKind: Set<String>]
    private var last: [ShapeID: (of: GitHubLink, said: LiveReading)] = [:]
    private weak var editor: CanvasEditor?

    init(editor: CanvasEditor) {
        self.editor = editor
        names = LiveValues.declared(in: editor.registry).mapValues { Set($0.map(\.name)) }
        editor.gitHub?.follow { [weak self] in self?.answered($0) }
    }

    private func answered(_ cards: Set<ShapeID>) {
        guard let editor, let queries = editor.queries, let known = editor.gitHub?.hub.reading, !cards.isEmpty else { return }
        let file = editor.withoutObservingDocument { editor.file }
        var moved: [ShapeID: Set<String>] = [:]
        for id in cards {
            guard let card = file.record(id), let link = GitHubLink(saidBy: card), let names = names[card.kind] else {
                last[id] = nil
                continue
            }
            let now = known.said(of: card), before = last[id].flatMap { $0.of == link ? $0.said : nil }
            last[id] = (link, now)
            let other = before.map { before in names.filter { before.values[$0] != now.values[$0] || before.why($0) != now.why($0) } } ?? names
            if !other.isEmpty { moved[id] = other }
        }
        queries.liveValuesMoved(moved)
    }
}

extension MovedValues: EditorService {}
