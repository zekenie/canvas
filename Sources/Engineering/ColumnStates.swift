import Canvas
import ContextMenus
import CoreGraphics
import LineRows
import Selection
import SlashCommands
import Titles

// Create States: a column whose rule lists its values (`check (status in ('pending', 'paid'))`) drawn as states, one a value, in the
// plain region the app puts round shapes (`registry.enclosesByDefault`: a frame), called what it is the life of, beside its table. The
// arrows between them are the person's to draw, since a list says no order; its default, where it's one of them, is the start. It's done
// once: nothing holds the states to the column after, and asked again it goes to the region it made, while that is still called so.

extension CanvasCommand {
    /// Create States: a state for each value the selected column's rule lists.
    public static let createStates: CanvasCommand = "createStates"
}

extension StateStyle {
    static let createStep = "Create States"
    static let createCommand = "create-states"
    /// Round the states in their region: past a start's dot and under its title.
    static let padding: CGFloat = 56
    /// The most in a row while they fit in one; more go in rows, as near square as reads.
    static let mostInRow = 5

    static func life(of column: String, in table: String?) -> String { "Life of " + (table.map { "\($0).\(column)" } ?? column) }
}

/// A column's values, as its rule lists them.
@MainActor
struct ColumnStates {
    let table: ShapeID
    let column: String
    let values: [String]
    /// The one a new row has, where the column's default is one of them.
    let start: String?

    /// The column `shapes` is about: of the one table, the column selected in it or the rule selected that lists one's values; or, with none
    /// selected, the only one listed. Nil for any other, and for one listed as nothing.
    init?(of shapes: [ShapeID], in editor: CanvasEditor) {
        guard shapes.count == 1, let table = editor.document[shapes[0]]?.typed(as: DatabaseTable.self) else { return nil }
        let listed = table.props.rules.filter { $0.diff != .removed }.compactMap { rule in RuleGrammar.listed(in: rule.text).map { (rule: rule.id, column: $0.column, values: $0.values) } }
        var found = listed
        if let selection = editor.selectedItems, selection.shape == table.id {
            guard selection.acting.count == 1, let row = selection.acting[0].base as? PartID else { return nil }
            let name = table.props.columns.first { $0.id == row }?.name.lowercased()
            found = listed.filter { $0.rule == row || $0.column == name }
        }
        guard found.count == 1, let only = found.first, !only.values.isEmpty else { return nil }
        let column = table.props.columns.first { $0.name.lowercased() == only.column }
        self.table = table.id
        self.column = column?.name ?? only.column
        values = only.values
        start = column?.default.map(RuleGrammar.value(in:)).flatMap { only.values.contains($0) ? $0 : nil }
    }

    /// The states, from (0, 0): in a row, or in rows of as many, each under the one above it.
    func laidOut() -> (states: [ShapeRecord<MachineState>], size: CGSize) {
        let perRow = values.count <= StateStyle.mostInRow ? values.count : max(3, Int((Double(values.count) * 1.5).squareRoot().rounded(.up)))
        let sizes = values.map { StateWords.cardSize(named: TitleProperty.folded($0)) }
        let widths = (0..<perRow).map { column in stride(from: column, to: values.count, by: perRow).map { sizes[$0].width }.max() ?? 0 }
        let height = sizes.map(\.height).max() ?? 0
        let states = values.indices.map { index -> ShapeRecord<MachineState> in
            let column = index % perRow, row = index / perRow
            let x = widths[..<column].reduce(0) { $0 + $1 + StateStyle.besideGap }
            var state = ShapeRecord(MachineState(frame: CGRect(origin: CGPoint(x: x, y: CGFloat(row) * (height + StateStyle.belowGap)), size: sizes[index]),
                                                 start: values[index] == start))
            state[TitleProperty.self] = TitleProperty.folded(values[index])
            return state
        }
        let rows = (values.count - 1) / perRow + 1
        return (states, CGSize(width: widths.reduce(0, +) + CGFloat(perRow - 1) * StateStyle.besideGap, height: CGFloat(rows) * height + CGFloat(rows - 1) * StateStyle.belowGap))
    }
}

extension CanvasEditor {
    /// Draws the life of a table's column as states (`ColumnStates`), in one step, "Create States": the region selected, and brought into
    /// view with the table. Beside the table, or the database it's in, which holds tables. Where the board has that region already, goes to
    /// it, with no step. The states; none where it's no such column, or the board takes none.
    @discardableResult
    public func createStates(of shapes: [ShapeID]) -> [ShapeID] {
        guard let life = ColumnStates(of: shapes, in: self) else { return [] }
        let title = StateStyle.life(of: life.column, in: document[life.table].flatMap(registry.title(of:)))
        if let there = region(ofStatesCalled: title, among: life.values) {
            selectedShapeIDs = [there.id]
            revealIfOffscreen([there.id], keeping: [life.table])
            return there.states
        }
        var beside = life.table
        while let holder = shapeContext.container(of: beside), document[holder]?.kind == Database.kind { beside = holder }
        var (states, size) = life.laidOut()
        let region = registry.enclosesByDefault.flatMap(registry.placement(forTool:))
        let padding = region == nil ? 0 : StateStyle.padding
        guard let spot = insertionFrame(of: CGSize(width: size.width + 2 * padding, height: size.height + 2 * padding), beside: [beside]) else { return [] }
        for index in states.indices { states[index].props.frame = states[index].props.frame.offsetBy(dx: spot.minX + padding, dy: spot.minY + padding) }
        let ids = states.map(\.id)
        var made = false
        undoHistory.group(StateStyle.createStep) {
            let put: Bool? = transactWhole(StateStyle.createStep, shaking: [life.table]) { transaction in
                for state in states { transaction.insert(state) }
                if case .refused(let refused) = transaction.settle(ids) { throw Transaction.Refused(refused) }
                return true
            }
            guard put == true else { return }
            made = true
            guard let region else { return selectedShapeIDs = ids }
            var record = region.shape(at: .zero)
            record[TitleProperty.self] = title
            place(record, around: ids, padding: padding, minimumSize: region.minimumSize)
        }
        guard made else { return [] }
        revealIfOffscreen(selectedShapeIDs, keeping: [life.table])
        if !isSayingStep { announce(StateStyle.createStep) }
        return ids
    }

    /// The region of this board called `title` that holds a state called one of `values`, and its states: a table with no name says no
    /// more than its column, which another's may be called too.
    private func region(ofStatesCalled title: String, among values: [String]) -> (id: ShapeID, states: [ShapeID])? {
        let names = Set(values.compactMap(TitleProperty.folded))
        for state in document.shapes where state.kind == MachineState.kind && state[TitleProperty.self].map(names.contains) == true {
            guard let holder = shapeContext.container(of: state.id), document[holder].flatMap(registry.title(of:)) == title else { continue }
            return (holder, document.shapes.filter { $0.kind == MachineState.kind && shapeContext.container(of: $0.id) == holder }.map(\.id))
        }
        return nil
    }
}

extension PluginRegistrar {
    /// Create States, the command and its item in the menu of a table, or of the column or rule selected in it, and `/create-states`.
    mutating func createStatesCommand() {
        command(.createStates, title: StateStyle.createStep, runs: .whenIdle, isEnabled: { ColumnStates(of: $0.shapes, in: $0.editor) != nil }) {
            $0.editor.createStates(of: $0.shapes)
        }
        func isRow(_ subject: MenuSubject) -> Bool { subject.shapes.count == 1 && subject.editor.selectedItems?.shape == subject.shapes.first }
        contextMenuForCanvas {
            MenuItem(command: .createStates, in: RowsMenuGroup.self, when: isRow)
            MenuItem(command: .createStates, in: DatabaseMenuGroup.self, when: { !isRow($0) })
        }
        func shapes(_ target: SlashTarget) -> [ShapeID] {
            guard case .selection(let ids) = target else { return [] }
            return ids
        }
        selectionSlashCommand(.atOnce(StateStyle.createCommand, step: StateStyle.createStep, when: { target, editor in
            !editor.isBoardReadOnly && ColumnStates(of: shapes(target), in: editor) != nil
        }) { target, _, editor in
            editor.createStates(of: shapes(target))
        })
    }
}
