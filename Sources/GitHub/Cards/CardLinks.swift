import Canvas
import Clipboard
import CoreGraphics
import Draw
import Foundation
import Titles

// Links to GitHub made into cards: pasted, or typed in the GitHub field or after its command. One that has a card on the board already is
// that card: a person asked for it to be there, and it is.

extension GitHubLink {
    /// The kind of card it's of, and the title that says so on a board.
    @MainActor
    var card: (kind: ShapeKind, title: String) {
        switch self {
        case .pull(let name): (PullRequestCard.kind, name.text)
        case .stack(let name): (StackCard.kind, name.text)
        case .repository(let name): (RepositoryCard.kind, name.text)
        case .search(let search): (SearchCard.kind, search.text)
        // By its whole link: some of its short names say nothing by themselves ("priya").
        case .item(let item): (ItemCard.kind, item.url.absoluteString)
        }
    }

    /// Whether `record` is its card: a stack's, by any pull request in it.
    @MainActor
    func isCard(_ record: AnyShapeRecord, in editor: CanvasEditor) -> Bool {
        switch self {
        case .pull(let name): return record.typed(as: PullRequestCard.self)?.props.pull == name
        case .stack(let name):
            guard let of = record.typed(as: StackCard.self)?.props.of else { return false }
            // Known by either: a card just made knows its rows a moment after the pull request it was made from does.
            return of.pull == name.pull || editor.pulls(in: of).contains(name.pull) || editor.pulls(in: name).contains(of.pull)
        case .repository(let name): return record.typed(as: RepositoryCard.self)?.props.repo == name
        case .search(let search): return record.typed(as: SearchCard.self)?.props.query == search
        case .item(let item): return record.typed(as: ItemCard.self)?.props.link == item
        }
    }
}

extension CanvasEditor {
    /// The card of `link` on the board shown, the frontmost where a copy was made of one; none of `other`'s. A stack has one in the whole file,
    /// so failing that, the one on another board.
    func card(of link: GitHubLink, besides other: ShapeID? = nil) -> ShapeID? {
        if let here = card(of: link, on: board, besides: other) { return here }
        guard case .stack(let name) = link, let gitHub else { return nil }
        return ([name.pull] + pulls(in: name)).lazy.compactMap { gitHub.stackCard(holding: $0) }.first { $0 != other }
    }

    /// The card of `link` on `board`, the frontmost; none of `other`'s.
    func card(of link: GitHubLink, on board: BoardID, besides other: ShapeID?) -> ShapeID? {
        (board == self.board ? document : file[board]).shapes.last { $0.id != other && link.isCard($0, in: self) }?.id
    }

    /// The pull requests known to be in a stack, the lowest first; none where that isn't known.
    func pulls(in stack: StackName) -> [PullName] { gitHub?.hub.known(stack).facts?.rows.map(\.name) ?? [] }

    /// `link` as a new card is given it: a stack by its lowest pull request, whichever of them it was asked for by.
    func naming(_ link: GitHubLink) -> GitHubLink {
        guard case .stack(let name) = link, let lowest = pulls(in: name).first else { return link }
        return .stack(StackName(lowest))
    }

    /// The size a new card of `link` is made at, asked of the link as it was given: a stack's is for the pull requests it's known to have, and by
    /// another of them it may not be known yet.
    func size(of link: GitHubLink) -> CGSize {
        switch link {
        case .pull: return CardForm.pull.size
        case .repository: return CardForm.repository.size
        case .search: return CardForm.search.size
        case .item: return CardForm.item.size
        case .stack(let name):
            let count = pulls(in: name).count
            return StackForm.size(rows: count > 0 ? count : nil)
        }
    }
}

/// ⌘V of links to GitHub ("Paste GitHub Links"): a text whose every line is one, each a card.
@MainActor
enum CardPaste {
    static let name = "GitHub Links"
    /// Up to this many go in one column; more, in rows of `across`.
    static let mostInColumn = 4
    static let across = 3
    /// More lines than this is a log or an export, not links someone picked.
    static let mostLinks = 100

    /// The links of `text`, each once, in order; nil when any line of it is something else, or there's none.
    static func links(in text: String) -> [GitHubLink]? {
        guard text.utf8.count < mostLinks * 400 else { return nil }
        var links: [GitHubLink] = [], seen: Set<GitHubLink> = []
        for line in text.split(whereSeparator: \.isNewline) where !line.allSatisfy(\.isWhitespace) {
            guard let link = GitHubLink(link: String(line)) else { return nil }
            if seen.insert(link).inserted { links.append(link) }
        }
        return links.isEmpty || links.count > mostLinks ? nil : links
    }

    /// Cards for `links`: each the one of its name on the board shown, or a new one. Nil while a link is of a kind nothing here draws.
    static func cards(for links: [GitHubLink], in editor: CanvasEditor) -> DrawPut? {
        guard links.allSatisfy({ editor.registry.placement(for: $0.card.kind) != nil }) else { return nil }
        // Two pull requests of one stack are one card, and no other.
        var stacks: [GitHubLink] = []
        let shapes = links.map(editor.pasted).filter { link in
            guard case .stack(let name) = link else { return true }
            let isNew = !stacks.contains { if case .stack(let other) = $0 { editor.pulls(in: other).contains(name.pull) } else { false } }
            if isNew { stacks.append(link) }
            return isNew
        }.map { link in
            // By the title the card has: a link in other letters is of the same thing.
            let title = editor.card(of: link).flatMap { editor.document[$0] }.flatMap { editor.registry.title(of: $0) } ?? link.card.title
            // One on another board is no obstacle: this board gets its own.
            return DrawPut.Shape(kind: link.card.kind.rawValue, title: title, admits: { [weak editor] in editor?.document[$0.id] != nil })
        }
        let across = shapes.count > mostInColumn ? Self.across : 1
        return DrawPut(grid: stride(from: 0, to: shapes.count, by: across).map { Array(shapes[$0..<min($0 + across, shapes.count)]) })
    }
}

extension CanvasEditor {
    /// What a link pasted is put down as: a pull request known to be in a stack as its stack, unless the board has its card.
    fileprivate func pasted(_ link: GitHubLink) -> GitHubLink {
        guard case .pull(let name) = link, pulls(in: StackName(name)).count > 1, document.shapes.last(where: { link.isCard($0, in: self) }) == nil else { return link }
        return naming(.stack(StackName(name)))
    }
}

extension PluginRegistrar {
    /// Links to GitHub, pasted.
    mutating func linkPaste() {
        service { CardLandings(editor: $0) }
        service { PastedLinks(editor: $0) }
        pasteReader(CardPaste.name, sniff: { $0.text.flatMap(CardPaste.links) != nil }, read: { content, editor in
            guard let links = content.text.flatMap(CardPaste.links), let cards = CardPaste.cards(for: links, in: editor) else { return nil }
            editor.service(PastedLinks.self)?.expect(links)
            return cards
        })
    }
}
