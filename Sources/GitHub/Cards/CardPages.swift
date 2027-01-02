import Boards
import Canvas
import ContextMenus
import Foundation
import Keyboard
import Selection

// A card's page on GitHub, and what opens it: Return and a double-click on one nothing is drawn in, Open on GitHub, and the panel's button.
// What opens a page is handed in by the plugin, so nothing here opens one by itself.

extension CanvasCommand {
    /// Go ▸ Open on GitHub (⇧⌘O): the page of the card selected, or, with nothing selected on a card's own board, that card's.
    public static let openOnGitHub: CanvasCommand = "openOnGitHub"
}

/// Opens a web page: the browser's, in the app.
public typealias PageOpener = @MainActor @Sendable (URL) -> Void

@MainActor
enum CardPages {
    static let title = "Open on GitHub"

    /// The page of a card of the kit's: a stack's is the next to merge's, where GitHub draws the stack; a repository's is that of the first
    /// check of GitHub Actions' that failed on its main branch, else its own; a search's lists what it finds. Nil for one that's named nothing yet, and for any other shape.
    static func page(of record: AnyShapeRecord, in editor: CanvasEditor) -> URL? {
        if let card = record.typed(as: PullRequestCard.self) { return card.props.pull?.url }
        if let of = record.typed(as: StackCard.self)?.props.of { return (editor.gitHub?.hub.known(of).facts?.next?.name ?? of.pull).url }
        if let query = record.typed(as: SearchCard.self)?.props.query { return query.url }
        if let item = record.typed(as: ItemCard.self)?.props.link { return item.url }
        if let repo = record.typed(as: RepositoryCard.self)?.props.repo {
            let failed = editor.gitHub?.hub.known(repo).facts?.main.checks.failed ?? []
            // Another service's check has neither a run nor a job, so no page here.
            return failed.lazy.compactMap { check in check.run.flatMap { run in check.job.map { repo.url.appending(path: "actions/runs/\(run)/job/\($0)") } } }.first
                ?? repo.url
        }
        return nil
    }

    /// The page Open on GitHub is about: the one shape's it's given, or that of the one pull request or issue selected in it; or, given none, the board's
    /// shown.
    static func page(for shapes: [ShapeID], in editor: CanvasEditor) -> URL? {
        guard shapes.count <= 1, let id = shapes.first ?? editor.board.owner, let record = editor.file.record(id) else { return nil }
        if let items = editor.selectedItems, items.shape == id {
            let pages = items.ids.compactMap { ($0.base as? PullName)?.url ?? ($0.base as? FoundName)?.url }
            if !pages.isEmpty { return pages.count == 1 ? pages[0] : nil }
        }
        return page(of: record, in: editor)
    }

    /// Opens a card's page; one that's named nothing yet, its name to type.
    static func opens(_ record: AnyShapeRecord, in editor: CanvasEditor, with open: PageOpener) {
        if let page = page(of: record, in: editor) { open(page) } else if !editor.isReadOnly(record.id) { editor.beginEditing(record.id) }
    }
}

/// Opens web pages for the kit's own faces: a stack's rows and what a search found, on the card and in its panel.
@MainActor
final class CardOpener {
    let open: PageOpener
    init(_ open: @escaping PageOpener) { self.open = open }
}

extension CardOpener: EditorService {}

extension PluginRegistrar {
    /// Open on GitHub, for every card of the kit's.
    mutating func openingPages(with open: @escaping PageOpener) {
        service { _ in CardOpener(open) }
        command(.openOnGitHub, title: CardPages.title, in: NavigationSection.self, placed: .after(.openSelection), shortcut: KeyChord("o", [.command, .shift]),
                runs: .whenIdle, isEnabled: { CardPages.page(for: $0.shapes, in: $0.editor) != nil }) { subject in
            if let page = CardPages.page(for: subject.shapes, in: subject.editor) { open(page) }
        }
    }

    /// How a card that owns a board opens: what's drawn inside it, or, with nothing drawn, its page; one that's named nothing yet, its name to
    /// type. Its menu has both.
    mutating func cardOpens<P: ShapeProps & BoxShapeProps>(_: P.Type, placeholder: String, systemImage: String, with open: @escaping PageOpener) {
        contextMenu(P.self) { MenuItem(command: .openOnGitHub, in: BoardsMenuGroup.self) }
        opensBoard(P.self, placeholder: placeholder, systemImage: systemImage) { id, editor in
            if let record = editor.document[id] { CardPages.opens(record, in: editor, with: open) }
        }
    }

    /// How a card with no board of its own opens: its page; one that's named nothing yet, its name to type.
    mutating func cardOpens<P: BoxShapeProps>(_: P.Type, with open: @escaping PageOpener) {
        contextMenu(P.self) { MenuItem(command: .openOnGitHub, in: BoardsMenuGroup.self) }
        opens(P.self, CardPages.title) { shape, editor in CardPages.opens(AnyShapeRecord(shape), in: editor, with: open) }
    }
}
