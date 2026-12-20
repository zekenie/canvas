import AppKit
import Canvas
import Connections
import ContextMenus
import LineRows
import Selection
import Topology

// A proposal made the board, or taken off it. Apply Changes makes what's marked so: what's removed goes, the arrows at it with it, and
// every mark, and what a modified row was, comes off what stays. Discard Changes takes it back: what's added goes, a modified row says
// what it said before, and what was to go stays. Both are of what's selected (rows, cards and arrows, what's inside a frame or a
// database with it, and an arrow between two of them), or of the whole board shown with nothing selected, in one Undo step; a read-only
// shape stays as it is and shakes. They're commands, so the menu bar, a right-click and a right-click on the board all run one thing.

extension CanvasCommand {
    public static let applyChanges: CanvasCommand = "apply-changes"
    public static let discardChanges: CanvasCommand = "discard-changes"
}

/// Apply Changes and Discard Changes in the Edit menu, after Cut, Copy and Paste.
enum ChangesSection {}
extension ChangesSection: MenuBarSection {
    static var menu: MenuBarMenu { "Edit" }
    static var order: Order<Self> { .after(EditMenu.CutCopyPaste.self) }
}

/// What becomes of what's marked.
public enum DiffOutcome: Sendable {
    /// It's made so.
    case applied
    /// It's taken back.
    case discarded

    /// Whether what's marked `diff` goes.
    func takes(_ diff: Diff?) -> Bool { diff == (self == .applied ? .removed : .added) }
}

/// What Apply Changes and Discard Changes are about.
@MainActor
struct MarkedScope {
    /// The marked cards and arrows, in the board's order.
    let shapes: [ShapeID]
    /// Only these rows of the one card, where rows are what's selected.
    let rows: Set<PartID>?

    var isEmpty: Bool { shapes.isEmpty }

    private init(shapes: [ShapeID], rows: Set<PartID>?) { (self.shapes, self.rows) = (shapes, rows) }

    /// What of a command's subject is marked: the rows selected in its one card; else its shapes', or, for none, the board's.
    init(_ subject: CommandSubject) {
        let editor = subject.editor
        if let id = subject.shapes.first, subject.shapes.count == 1, let selection = editor.selectedItems, selection.shape == id, editor.document[id]?.kind != StandaloneEndpoint.kind {
            let chosen = Set(selection.acting.compactMap { $0.base as? PartID })
            let isMarked = editor.document[id].map { card in chosen.contains { card.diff(ofRow: $0) != nil } } ?? false
            self.init(shapes: isMarked ? [id] : [], rows: chosen)
            return
        }
        self.init(subject.shapes.isEmpty ? nil : Set(subject.shapes), in: editor)
    }

    /// What's marked on the board shown of `chosen`, shapes of any board: of each, of what's inside it at any depth, and the arrows with both
    /// ends among those, an end at a pill being at what it stands for too. All of it for nil.
    init(_ chosen: Set<ShapeID>?, in editor: CanvasEditor) {
        let marked = editor.service(MarkedShapes.self)?.ids ?? []
        rows = nil
        func inOrder(_ ids: some Sequence<ShapeID>) -> [ShapeID] {
            ids.compactMap { id in editor.document.index(of: id).map { (at: $0, id: id) } }.sorted { $0.at < $1.at }.map(\.id)
        }
        guard !marked.isEmpty, let chosen else {
            shapes = inOrder(marked)
            return
        }
        let topology = editor.topology
        func isChosen(_ id: ShapeID) -> Bool { chosen.contains(id) || topology?.ancestors(of: id).contains(where: chosen.contains) == true }
        shapes = inOrder(marked.filter { id in
            if isChosen(id) { return true }
            let ends = editor.document[id]?.ends(in: editor.registry).map(\.shape) ?? []
            return !ends.isEmpty && ends.allSatisfy { isChosen($0) || topology?.directTarget(of: $0).map(isChosen) == true }
        })
    }
}

extension CanvasEditor {
    /// Applies or discards what `scope` says is marked, in one step; a read-only shape stays as it is, and shakes: which did.
    @discardableResult
    func settle(_ scope: MarkedScope, _ outcome: DiffOutcome) -> Set<ShapeID> {
        guard !scope.isEmpty else { return [] }
        let step = DiffStyle.step(outcome), held = scope.shapes.map { document[$0] }
        var refused: Set<ShapeID> = []
        transact(step) { transaction in
            var gone: Set<ShapeID> = []
            // Arrows first: one that stays is at its row when that's read again, one that goes isn't there for it.
            let (cards, arrows) = (scope.shapes.filter { document[$0].flatMap { DiffCards.lines(of: $0, in: self) } != nil },
                                   scope.shapes.filter { document[$0].flatMap { DiffCards.lines(of: $0, in: self) } == nil })
            for id in arrows {
                guard let record = transaction.document[id] else { continue }
                // One that starts at a row of a card that can't be changed (a locked table's key) is as much the card's as the row is.
                if let start = record.ends(in: registry).first, start.part != nil, let card = transaction.document[start.shape], transaction.isReadOnly(card) {
                    refused.insert(card.id)
                    continue
                }
                if outcome.takes(record.diff) { transaction.delete([id]) } else { transaction.update(id) { $0.diff = nil } }
            }
            for id in cards {
                guard let record = transaction.document[id], let model = DiffCards.lines(of: record, in: self) else { continue }
                guard !transaction.isReadOnly(record) else { refused.insert(id); continue }
                // A card that goes takes its rows, whatever they say; one that stays does as each says.
                if scope.rows == nil, outcome.takes(record.diff) { gone.insert(id); continue }
                if !model.settle(id, scope.rows, outcome, in: &transaction, self) { refused.insert(id) }
                if scope.rows == nil, record.diff != nil { transaction.update(id) { $0.diff = nil } }
            }
            if !gone.isEmpty { transaction.delete(gone) }
        }
        if !refused.isEmpty { refuseChanges(to: refused) }
        if scope.shapes.map({ document[$0] }) != held { announce(step) }
        return refused
    }
}

extension DiffedLines {
    /// Leaves the rows of a card, or those of them `wanted`, as `outcome` says of their marks, in `transaction`. Whether they could be.
    fileprivate func settle(_ shape: ShapeID, _ wanted: Set<PartID>?, _ outcome: DiffOutcome, in transaction: inout Transaction, _ editor: CanvasEditor) -> Bool {
        var changes: [LineChange<Row>] = [], gone: [Row] = []
        for row in rows(of: transaction.document[shape]) where row.diff != nil && wanted?.contains(id(of: row)) ?? true {
            if outcome.takes(row.diff) {
                gone.append(row)
            } else {
                let context = LineContext(editor: editor, shape: shape, row: id(of: row))
                changes.append(.change(from: row, to: outcome == .discarded ? asItWas(row, in: context) : row.marked(nil)))
            }
        }
        if !gone.isEmpty { changes.append(.delete(gone)) }
        guard !changes.isEmpty else { return true }
        guard apply(changes, to: shape, in: &transaction) else { return false }
        let width = transaction.document[shape]?.box?.width ?? 0
        transaction.widenToReadWhole(shape) { _ in widestLine.map { max($0, width) } ?? .infinity }
        return true
    }
}

extension DiffStyle {
    /// What applying and discarding are called, their items and their steps.
    static func step(_ outcome: DiffOutcome) -> String { outcome == .applied ? "Apply Changes" : "Discard Changes" }
}

extension PluginRegistrar {
    /// Apply Changes and Discard Changes: in the menu bar, and in the menu of what's selected or of the board, after Mark as ▸, while
    /// there's something marked.
    mutating func applyingChanges() {
        service { MarkedShapes(editor: $0) }
        for (command, outcome) in [(CanvasCommand.applyChanges, DiffOutcome.applied), (.discardChanges, .discarded)] {
            self.command(command, title: DiffStyle.step(outcome), in: ChangesSection.self, runs: .whenIdle, isEnabled: { !MarkedScope($0).isEmpty }) { subject in
                subject.editor.settle(MarkedScope(subject), outcome)
            }
        }
        func areRows(_ subject: MenuSubject) -> Bool { subject.shapes.count == 1 && subject.editor.selectedItems?.shape == subject.shapes.first }
        contextMenuForCanvas {
            MenuItem(command: .applyChanges, in: RowsMenuGroup.self, when: areRows)
            MenuItem(command: .discardChanges, in: RowsMenuGroup.self, when: areRows)
            MenuItem(command: .applyChanges, in: StateMenuGroup.self, when: { !areRows($0) })
            MenuItem(command: .discardChanges, in: StateMenuGroup.self, when: { !areRows($0) })
        }
    }
}
