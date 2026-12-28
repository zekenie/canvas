import Boards
import Canvas
import ContextMenus
import CoreGraphics
import DetailPanel
import Selection
import SwiftUI

// What a search found, one by one: on its card, as items a click or an arrow key selects; in its panel, as a list. A pull request opens as a
// stack's row does; an issue, which has no card, as its page. Those selected that are pull requests can be put on the board, each a card.

/// The line at a card's foot that stands for what there's no room for.
struct SearchMore: Hashable, Sendable {}

/// Per editor: opens what a search found, and has it listed again as GitHub finds something else.
@MainActor
final class SearchRowsWatch {
    private weak var editor: CanvasEditor?

    init(editor: CanvasEditor) {
        self.editor = editor
        editor.relistRows(of: SearchCard.kind)
    }

    func open(_ name: FoundName) {
        guard let editor else { return }
        if let pull = name.pull { editor.openPull(pull) } else { editor.service(CardOpener.self)?.open(name.url) }
    }
}

extension SearchRowsWatch: EditorService {}

extension CanvasEditor {
    /// What the search of `record` says and where, if it's one.
    fileprivate func search(_ record: AnyShapeRecord) -> (face: CardFace, form: SearchForm, frame: CGRect)? {
        guard let props = record.typed(as: SearchCard.self)?.props, let face = service(CardKeeper<SearchCard>.self)?.face(of: record.id) else { return nil }
        return (face, SearchForm(face, size: props.frame.size), props.frame)
    }
}

extension ShapeRegistrar where Definition == SearchDefinition {
    /// What it found as items, in the order they're drawn, and the line for those that aren't. None is moved or deleted: they're GitHub's.
    mutating func foundItems() {
        shapeItems(named: "found", { editor, record in
            guard let (face, form, frame) = editor.search(record) else { return [] }
            var items = face.found.prefix(form.shown).enumerated().map { index, found in
                ShapeItem(id: found.name, title: found.spoken, rect: form.row(index).offsetBy(dx: frame.minX, dy: frame.minY))
            }
            if form.hidden > 0 {
                items.append(ShapeItem(id: SearchMore(), title: SearchStyle.spokenMore(form.hidden), rect: form.foot.offsetBy(dx: frame.minX, dy: frame.minY), isRow: false))
            }
            return items
        }, at: { editor, record, point in
            guard let (face, form, frame) = editor.search(record) else { return nil }
            let point = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
            if let index = (0..<form.shown).first(where: { form.row($0).contains(point) }) { return AnyHashable(face.found[index].name) }
            return form.hidden > 0 && form.foot.contains(point) ? AnyHashable(SearchMore()) : nil
        }, actions: ShapeItemActions(delete: { _, _, _ in }, move: { _, _, _, _ in }, open: { editor, search, item, _ in
            if let name = item.base as? FoundName {
                editor.service(SearchRowsWatch.self)?.open(name)
            } else if let record = editor.document[search], let page = CardPages.page(of: record, in: editor) {
                editor.service(CardOpener.self)?.open(page)
            }
        }, opensByDoubleClick: true))
    }
}

/// What a search found, in its panel: each its title, which it is, and how it stands. A click, Return or Space opens one.
struct FoundList: View {
    let found: [CardFace.Found]
    let open: @MainActor (FoundName) -> Void

    var body: some View {
        let byName = Dictionary(found.map { ($0.name, $0) }) { first, _ in first }
        DetailRowList(found.map { found in DetailRowItem(id: found.name, height: DetailRowItem<FoundName>.height(captionLines: 1)) { open(found.name) } },
                      label: SearchStyle.rows) { item in
            if let found = byName[item.id] {
                DetailShapeRow(symbol: found.mark.symbol, tint: found.mark.ink == .merged ? .systemPurple : nil, name: found.title, detail: found.name.short,
                               lines: [found.words])
                    .detailRowAccessibility(label: found.spoken, activate: item.activate)
            }
        }
    }
}

extension CanvasCommand {
    /// Edit Search, on a search's card: what it searches for, typed again where its name is.
    static let editSearch: CanvasCommand = "editSearch"
    /// Add to Board, on the pull requests selected in a search's card.
    static let addFound: CanvasCommand = "addFound"
}

extension PluginRegistrar {
    mutating func editsSearches() {
        command(.editSearch, title: SearchStyle.edit, runs: .whenIdle, isEnabled: { subject in
            subject.shapes.count == 1 && subject.editor.document[subject.shapes[0]]?.kind == SearchCard.kind && !subject.editor.isReadOnly(subject.shapes[0])
        }) { subject in
            if let search = subject.shapes.first { subject.editor.beginEditing(search) }
        }
        contextMenu(SearchCard.self) { MenuItem(command: .editSearch, in: BoardsMenuGroup.self) }
    }

    /// Each pull request selected put beside the search, or gone to where it has a card: all of it one step.
    mutating func addsFound() {
        command(.addFound, title: SearchStyle.add, runs: .whenIdle, isEnabled: { !$0.editor.foundToAdd(from: $0.shapes).isEmpty }) { subject in
            let editor = subject.editor, pulls = editor.foundToAdd(from: subject.shapes)
            guard pulls.count > 1 else {
                if let pull = pulls.first { editor.putCard(of: .pull(pull), PullRequestCard.self, beside: subject.shapes, named: PullRequestCard.words.addStep) }
                return
            }
            editor.undoHistory.group(SearchStyle.addSeveral) {
                for pull in pulls where editor.card(of: .pull(pull)) == nil {
                    editor.putCard(of: .pull(pull), PullRequestCard.self, beside: subject.shapes, named: PullRequestCard.words.addStep)
                }
            }
            editor.goTo(pulls.compactMap { editor.card(of: .pull($0)) })
        }
        contextMenu(SearchCard.self) { MenuItem(command: .addFound, in: BoardsMenuGroup.self) }
    }
}

extension CanvasEditor {
    /// The pull requests selected in the one search of `shapes`: none where an issue is among them, as it has no card, or where the board takes
    /// none and one isn't there.
    fileprivate func foundToAdd(from shapes: [ShapeID]) -> [PullName] {
        guard shapes.count == 1, document[shapes[0]]?.kind == SearchCard.kind, let items = selectedItems, items.shape == shapes[0] else { return [] }
        let pulls = items.ids.compactMap { ($0.base as? FoundName)?.pull }
        guard pulls.count == items.ids.count, !isBoardReadOnly || pulls.allSatisfy({ card(of: .pull($0)) != nil }) else { return [] }
        return pulls
    }
}
