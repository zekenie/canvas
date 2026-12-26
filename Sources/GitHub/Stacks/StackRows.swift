import Boards
import Canvas
import ContextMenus
import CoreGraphics
import DetailPanel
import Selection
import SwiftUI

// A stack's pull requests one by one: on its card, as items a click or an arrow key selects; in its panel, as a list. Either way one opens as what it
// changes, where that is drawn in a card of its own somewhere in the file, else as its page.

/// The line at a card's foot that stands for the pull requests there's no room for.
struct StackMore: Hashable, Sendable {}

/// Per editor: opens a stack's rows, and has them listed again as what GitHub says of them changes.
@MainActor
final class StackRowsWatch {
    private weak var editor: CanvasEditor?

    init(editor: CanvasEditor) {
        self.editor = editor
        editor.gitHub?.follow { [weak editor] ids in
            guard let editor else { return }
            let stacks = ids.filter { editor.document[$0]?.kind == StackCard.kind }
            if !stacks.isEmpty { editor.shapesDidChangeLayout(stacks) }
        }
    }

    /// What `name` changes, where it's drawn, else its page.
    func open(_ name: PullName) {
        guard let editor else { return }
        if let card = drawn(name) { editor.goInto(card) } else { editor.service(CardOpener.self)?.open(name.url) }
    }

    /// The card of `name` with something on its board: drawn at the commit the pull request stands at now, else drawn at any, else the first with
    /// anything there.
    private func drawn(_ name: PullName) -> ShapeID? {
        guard let editor, let board = editor.gitHub else { return nil }
        let cards = board.cards(of: name).filter { !editor.isBoardEmpty(of: $0) }
        let drawn = cards.filter { editor.service(DrawnCards.self)?.isDrawn($0) == true && commit(of: $0) != nil }
        let head = board.hub.known(name).facts?.head
        return drawn.first { card in commit(of: card).map { DrawnCards.isSame($0, head) } == true } ?? drawn.first ?? cards.first
    }

    private func commit(of card: ShapeID) -> String? { editor?.file.record(card)?.typed(as: PullRequestCard.self)?.props.drawn }
}

extension StackRowsWatch: EditorService {}

extension CanvasEditor {
    /// What the stack of `record` says and where, if it's one.
    fileprivate func stack(_ record: AnyShapeRecord) -> (face: CardFace, form: StackForm, frame: CGRect)? {
        guard let props = record.typed(as: StackCard.self)?.props, let face = service(CardKeeper<StackCard>.self)?.face(of: record.id) else { return nil }
        return (face, StackForm(face, size: props.frame.size), props.frame)
    }
}

extension ShapeRegistrar where Definition == StackDefinition {
    /// Its pull requests as items, in the order they're drawn, and the line for those that aren't. None is moved or deleted: they're GitHub's.
    mutating func pullItems() {
        shapeItems(named: "pull requests", { editor, record in
            guard let (face, form, frame) = editor.stack(record), !face.rows.isEmpty else { return [] }
            var items = form.shown.map { index in
                let row = face.rows[index]
                return ShapeItem(id: row.name, title: row.spoken, rect: form.pull(index).offsetBy(dx: frame.minX, dy: frame.minY))
            }
            if form.hidden > 0 {
                items.append(ShapeItem(id: StackMore(), title: StackStyle.spokenMore(form.hidden), rect: form.foot.offsetBy(dx: frame.minX, dy: frame.minY), isRow: false))
            }
            return items
        }, at: { editor, record, point in
            guard let (face, form, frame) = editor.stack(record), !face.rows.isEmpty else { return nil }
            let point = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
            if let index = form.shown.first(where: { form.pull($0).contains(point) }) { return AnyHashable(face.rows[index].name) }
            return form.hidden > 0 && form.foot.contains(point) ? AnyHashable(StackMore()) : nil
        }, actions: ShapeItemActions(delete: { _, _, _ in }, move: { _, _, _, _ in }, open: { editor, stack, item, _ in
            if let name = item.base as? PullName {
                editor.service(StackRowsWatch.self)?.open(name)
            } else if let record = editor.document[stack], let page = CardPages.page(of: record, in: editor) {
                editor.service(CardOpener.self)?.open(page)
            }
        }, opensByDoubleClick: true))
    }
}

/// A stack's pull requests in its panel, the last to merge first: each its title, its number, where its review is and its checks. A click, Return or
/// Space opens one.
struct StackRowList: View {
    let rows: [CardFace.Row]
    let open: @MainActor (PullName) -> Void

    var body: some View {
        let byName = Dictionary(rows.map { ($0.name, $0) }) { first, _ in first }
        DetailRowList(rows.map { row in DetailRowItem(id: row.name, height: DetailRowItem<PullName>.height(captionLines: 1)) { open(row.name) } },
                      label: StackStyle.rows) { item in
            if let row = byName[item.id] {
                DetailShapeRow(symbol: row.place == .merged ? StackStyle.merged : StackStyle.open, tint: Self.tint(row.place), name: row.title, detail: row.name.short,
                               lines: [[row.words, row.checks?.words ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")])
                    .detailRowAccessibility(label: row.spoken, activate: item.activate)
            }
        }
    }

    private static func tint(_ place: CardFace.Row.Place) -> NSColor? {
        switch place {
        case .merged: .systemPurple
        case .next: .systemBlue
        case .open, .closed: nil
        }
    }
}

extension CanvasCommand {
    /// Show Its Stack, on a pull request's card that's in one.
    static let showItsStack: CanvasCommand = "showItsStack"
}

extension PluginRegistrar {
    /// Show Its Stack: the stack's card is selected where there is one, else put beside the pull request's, in one step.
    mutating func showsItsStack() {
        command(.showItsStack, title: StackStyle.show, runs: .whenIdle, isEnabled: { $0.editor.stackToShow(from: $0.shapes) != nil }) { subject in
            guard let stack = subject.editor.stackToShow(from: subject.shapes) else { return }
            subject.editor.putCard(of: .stack(stack), StackCard.self, beside: subject.shapes, named: StackCard.words.addStep)
        }
        contextMenu(PullRequestCard.self) { MenuItem(command: .showItsStack, in: BoardsMenuGroup.self) }
    }
}

extension CanvasEditor {
    /// The stack the pull request of the one card of `shapes` is in, where it has a card to go to or the board takes one.
    fileprivate func stackToShow(from shapes: [ShapeID]) -> StackName? {
        guard shapes.count == 1, let name = document[shapes[0]]?.typed(as: PullRequestCard.self)?.props.pull, pulls(in: StackName(name)).count > 1,
              !isBoardReadOnly || card(of: .stack(StackName(name))) != nil else { return nil }
        return StackName(name)
    }
}
