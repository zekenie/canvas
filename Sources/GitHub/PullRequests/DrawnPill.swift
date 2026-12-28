import Adornments
import Boards
import Canvas
import Draw
import Drawings
import Selection

/// The pill at the card's top right that opens what's drawn inside it: "What it changes", or, once the pull request has moved on from the commit
/// that was drawn, "Before the last push", which is its symbol alone where there's no room.
enum DrawnPill {}

extension DrawnPill: Adornment {
    static var placement: AdornmentPlacement { .aboveTopRight }
}

extension DrawnPill: ClickableAdornment {
    /// A turn later: the press the click ends is still under way, and no board is shown in one.
    static func click(_ click: AdornmentClick, in editor: CanvasEditor) {
        _ = editor.scheduler.schedule(after: .zero) { [weak editor] in editor?.openBoard(of: click.shape) }
    }
}

@MainActor
enum DrawnPillStyle {
    static let symbol = "square.stack"
    static let current = "What it changes"
    static let behind = "Before the last push"

    static func label(isBehind: Bool) -> AdornmentLabel {
        AdornmentLabel(isBehind ? behind : current, systemImage: symbol).compact(AdornmentLabel(systemImage: symbol))
    }
}

/// Which cards have what they change drawn inside them, and by a program: a board someone made notes on is theirs, and says nothing of what the
/// pull request changes. Kept until a drawing or a card's board changes.
@MainActor
final class DrawnCards {
    private weak var editor: CanvasEditor?
    private var known: [ShapeID: Bool] = [:]

    init(editor: CanvasEditor) { self.editor = editor }

    /// Whether a drawing the file keeps made what's on the card's board.
    func isDrawn(_ id: ShapeID) -> Bool {
        if let answer = known[id] { return answer }
        let answer = editor.map { Self.isDrawn(id, in: $0.file) } ?? false
        known[id] = answer
        return answer
    }

    /// Whether the commit a card was drawn at is `head`: it may be written short.
    static func isSame(_ drawn: String, _ head: String?) -> Bool { head.map { $0.hasPrefix(drawn) || drawn.hasPrefix($0) } ?? false }

    private static func isDrawn(_ id: ShapeID, in file: CanvasFile) -> Bool {
        let board = BoardID(owner: id), shapes = file[board].shapes
        guard !shapes.isEmpty else { return false }
        return file[DrawingsProperty.self].drawings.values.contains { drawing in
            drawing.board == board.description || shapes.contains { drawing.shapes[$0.id.description] != nil }
        }
    }

    private func forget(_ ids: some Sequence<ShapeID>) {
        let stale = Set(ids).filter { known.removeValue(forKey: $0) != nil }
        if !stale.isEmpty { editor?.adornmentsDidChange(for: stale) }
    }
}

extension DrawnCards: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        if changes.fileValues.contains(DrawingsProperty.key) || changes.replacedDocument { return forget(Array(known.keys)) }
        forget((changes.boardsReached.union([editor.board])).compactMap(\.owner))
    }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        if change.isFileReplaced { forget(Array(known.keys)) }
    }
}

extension CanvasEditor {
    /// Opens a pull request listed on another's card: what it changes, where that's drawn, else its page.
    func openPull(_ name: PullName) {
        if let card = drawn(name) { goInto(card) } else { service(CardOpener.self)?.open(name.url) }
    }

    /// The card of `name` with something on its board: drawn at the commit the pull request stands at now, else drawn at any, else the first with
    /// anything there.
    private func drawn(_ name: PullName) -> ShapeID? {
        guard let board = gitHub else { return nil }
        func commit(of card: ShapeID) -> String? { file.record(card)?.typed(as: PullRequestCard.self)?.props.drawn }
        let cards = board.cards(of: name).filter { !isBoardEmpty(of: $0) }
        let drawn = cards.filter { drawnCards?.isDrawn($0) == true && commit(of: $0) != nil }
        let head = board.hub.known(name).facts?.head
        return drawn.first { card in commit(of: card).map { DrawnCards.isSame($0, head) } == true } ?? drawn.first ?? cards.first
    }

    /// Nil where the kit's pull requests aren't.
    var drawnCards: DrawnCards? { service(DrawnCards.self) }
}

extension PluginRegistrar {
    mutating func drawnPills(saying faces: CardFaces) {
        service { DrawnCards(editor: $0) }
        forShapes(adopting: ShapeCapability("of kind \(PullRequestCard.kind)") { $0.kind == PullRequestCard.kind }) { cards in
            cards.adornment(DrawnPill.self) { record, context in
                guard let drawn = record.typed(as: PullRequestCard.self)?.props.drawn, context.service(DrawnCards.self)?.isDrawn(record.id) == true else { return nil }
                let head = faces.face(of: record, context.service(GitHubBoard.self)).head
                return DrawnPillStyle.label(isBehind: head != nil && !DrawnCards.isSame(drawn, head))
            }
        }
    }
}
