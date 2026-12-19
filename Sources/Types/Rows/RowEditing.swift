import AppKit
import Canvas
import CanvasRPC
import CoreGraphics
import Formulas

// What the rows of a note that is one do when they are used: what each row is to the keyboard and the
// mouse, how a typed value is written (through the one writer: each keystroke is a commit, one undo step a
// field), how the check is told which field is typed in, the choice's menu and the card a row with more in it
// opens. The view that takes the keys and presses is `RowsView`; this is the book's side of it.

/// What a row is to the keyboard and the pointer.
enum RowClass: Equatable {
    /// Typed in the row: text, a number, a date, either of two such kinds.
    case typed([PlainKind])
    /// A yes or no: a box.
    case box
    /// One of a few: a menu.
    case choice([FieldOption])
    /// A row with more in it: a card.
    case more
    /// What no control suits: the panel's JSON.
    case json
    /// A row that names notes: typing in the row, Space or a click off its pills opens the list of the notes it may name.
    case relation
    /// A row that takes the focus and does nothing (a type that is gone).
    case still
    /// A value a formula works out: it takes the focus; Return and Space press it or open the field over it, and what the focus is on
    /// lights what it read.
    case answer
    /// The fold: a card of the rows it holds.
    case fold

    /// Whether Return or Space on the row asks for a card.
    var opensCard: Bool {
        switch self {
        case .more, .json, .fold: true
        default: false
        }
    }
}

/// Something of a note that the keyboard stops at and that is written where it stands, besides its rows: the line that adds a value, and
/// on a type's note each formula and how many shapes say something over it.
struct FormulaStop {
    let cell: FormulaCell
    /// From the block's top-left, like the rows.
    let rect: CGRect
    /// What it is called.
    let title: String
}

/// A note's rows as they are now, for the view over them and the faces: its record, the template, the rows as
/// shown (rects from the block's top-left) and the block. A type's rows are read and never typed in: it has none here, only its stops.
struct EditedRows {
    let record: AnyShapeRecord
    let template: RowTemplate
    let shown: ShownRows
    let block: CGRect
    let classes: [RowClass]
    /// The stops after the rows, top to bottom. The line that adds a value is the last, where the shape has one (`FieldBook.offersNewValue`:
    /// a note with no value yet and a note of a type have none) and can change.
    let stops: [FormulaStop]

    var count: Int { shown.rows.count }

    /// The line that adds a value.
    var adding: CGRect? { stops.last.flatMap { $0.cell.content == .new ? $0.rect : nil } }

    func index(ofField key: String) -> Int? { shown.rows.firstIndex { $0.path?.field == key } }

    /// A fold's place: `+N more` by `isMore`, a `from` fold the other.
    func index(ofFold isMore: Bool) -> Int? {
        template.items.firstIndex { if case .fold(let fold) = $0 { fold.isMore == isMore } else { false } }
    }

    /// A relation row's place, by the key that finds it again when the rows change.
    func index(ofRelation key: RelationshipRowKey) -> Int? { shown.rows.firstIndex { $0.relation == key } }

    /// A relation row's template.
    func relation(_ row: Int) -> RelationRowTemplate? {
        if case .relation(let relation) = template.items[row] { relation } else { nil }
    }

    /// Whether Return on the row asks for a card: a row with more in it, and a relation row that holds a relationship (it ends in `›`).
    func opensCard(_ row: Int) -> Bool {
        if classes[row].opensCard { return true }
        if case .relation = classes[row] { return !shown.rows[row].pills.isEmpty }
        return false
    }

    func field(_ row: Int) -> FieldRowTemplate? {
        if case .field(let field) = template.items[row] { field } else { nil }
    }

    func fold(_ row: Int) -> FoldTemplate? {
        if case .fold(let fold) = template.items[row] { fold } else { nil }
    }

    /// A row's rect on the board.
    func rect(_ row: Int) -> CGRect { shown.rows[row].rect.offsetBy(dx: block.minX, dy: block.minY) }
    func valueRect(_ row: Int) -> CGRect { shown.rows[row].valueRect.offsetBy(dx: block.minX, dy: block.minY) }
}

extension EditedRows {
    /// No rows to type in: the stops alone.
    fileprivate init(record: AnyShapeRecord, in block: CGRect, renames: Int, stops: [FormulaStop]) {
        self.init(record: record, template: RowTemplate(items: [], nameColumn: 0, usesNames: false, renames: renames),
                  shown: ShownRows(width: block.width, hasLead: true, renames: renames, rows: [], marks: []), block: block, classes: [], stops: stops)
    }
}

extension RowBook {
    /// The rows of the shape being used, as they are now, wherever it is (edited through a mirror, on another board); nil for
    /// a shape that has none and is not edited. A type's are its stops alone.
    func editedRows(of id: ShapeID) -> EditedRows? {
        editor?.shape(inFile: id).flatMap { editedRows(for: $0) }
    }

    func editedRows(for record: AnyShapeRecord) -> EditedRows? {
        guard kinds.contains(record.kind) else { return nil }
        guard let subject = subject(of: record) else { return bareRows(of: record) }
        if subject.isType {
            guard let block = rowsRect(of: record) else { return bareRows(of: record) }
            return EditedRows(record: record, in: block, renames: renames, stops: formulaStops(of: record, subject: subject, in: block) + addingStop(of: record, in: block, rows: block))
        }
        guard let block = rowsRect(of: record) else { return nil }
        let template = template(subject)
        guard !template.items.isEmpty else { return nil }
        let shown = shownRows(of: record, subject: subject, template: template, block: block)
        return EditedRows(record: record, template: template, shown: shown, block: block,
                          classes: zip(template.items, shown.rows).map { classOf($0, shown: $1) }, stops: addingStop(of: record, in: block, rows: block))
    }

    /// A type edited that has no fields yet: only the line that adds one, under its words.
    private func bareRows(of record: AnyShapeRecord) -> EditedRows? {
        guard isEdited(record), offersNewValue(on: record), let block = bareRect(of: record) else { return nil }
        return EditedRows(record: record, in: block, renames: renames, stops: addingStop(of: record, in: block, rows: nil))
    }

    /// Where the rows of an edited type that has no fields would start, as far as the line that adds the first, which a paper with little room
    /// left has higher up.
    func bareRect(of record: AnyShapeRecord) -> CGRect? {
        guard let editor, let bare = editor.registry.typeRows(of: record.kind)?.bare(record, editor.shapeContext, isEdited(record)) else { return nil }
        let room = CGRect(origin: bare.block.origin, size: CGSize(width: bare.block.width, height: TypesStyle.rowsLead + TypesStyle.rowHeight))
        guard let line = newLine(of: record, rows: nil)?.line else { return room }
        return CGRect(x: room.minX, y: min(room.minY, line.minY), width: room.width, height: line.maxY - min(room.minY, line.minY))
    }

    /// Where the rows view of a shape stands: over its rows, or, of a type with none yet, where they would start; and the line that adds a
    /// value, which is under them. Nil for a note with no rows: it has nothing under its words.
    public func viewRect(of id: ShapeID) -> CGRect? {
        guard let record = editor?.shape(inFile: id) else { return nil }
        guard let rows = rowsRect(of: record) else { return isEdited(record) && offersNewValue(on: record) ? bareRect(of: record) : nil }
        guard isEdited(record), offersNewValue(on: record), let line = newLine(of: record, rows: rows)?.line else { return rows }
        return rows.union(line)
    }

    private func offersNewValue(on record: AnyShapeRecord) -> Bool { editor?.fieldBook?.offersNewValue(on: record) == true }

    /// The line that adds a value, as the last stop of a shape that has one (`offersNewValue`) and can change.
    private func addingStop(of record: AnyShapeRecord, in block: CGRect, rows: CGRect?) -> [FormulaStop] {
        guard offersNewValue(on: record), let line = newLine(of: record, rows: rows)?.line else { return [] }
        let title = record[TypeSchemaProperty.self] == nil ? FieldWords.addValue : FieldWords.addField
        return [FormulaStop(cell: FormulaCell(record.id, "", .new), rect: line.offsetBy(dx: -block.minX, dy: -block.minY), title: title)]
    }

    private func classOf(_ item: RowTemplateItem, shown: ShownRow) -> RowClass {
        // What a formula gave stands where the value would, and is never typed in; nor is one left half written.
        if case .worked(let worked) = shown.content { return worked == .coming ? .still : .answer }
        if case .draft = shown.content { return .answer }
        switch item {
        case .fold: return .fold
        case .relation: return .relation
        case .field(let field):
            switch field.kind {
            case .plain(.yesNo): return .box
            case .plain(.choice(let options)): return .choice(options)
            case .plain(let kind): return .typed([kind])
            case .either(.plain(let first), .plain(let second)): return .typed([first, second])
            case .other: return .json
            case .typeFields(let target), .listOfTypeFields(let target):
                return editor?.types?.isType(target) == true ? .more : .still
            default: return field.kind.hasMore ? .more : .still
            }
        }
    }

    /// The row under a point in the block's coordinates, and whether the point is on its value: the part of
    /// a row that answers a press (a box, a gone type's chip: only the thing itself; a fold: all of it).
    func target(at point: CGPoint, in edited: EditedRows) -> (row: Int, onValue: Bool)? {
        guard let row = edited.shown.rows.firstIndex(where: { $0.rect.contains(point) }) else { return nil }
        let shown = edited.shown.rows[row]
        switch edited.classes[row] {
        case .fold: return (row, true)
        case .box, .still, .answer, .relation:
            return (row, shown.valueRect.contains(point) && hug(shown).contains(point))
        default: return (row, shown.valueRect.contains(point))
        }
    }

    // MARK: Relating

    /// A pick in a relation row of `shape`: the relationship (`CanvasEditor.relate`, one step "Add Relationship"). The note
    /// shakes when nothing was written (a read-only note, a pick that was refused).
    @discardableResult
    func relate(_ picked: ShapeID, in row: RelationshipRow, of shape: ShapeID) -> Bool {
        guard let editor else { return false }
        // The editor shakes the note itself when it writes nothing: once.
        return editor.relate(shape, to: picked, in: row) != nil
    }

    /// A pill deleted in a row of `shape`: its relationship, its values and the pill it empties go (`CanvasEditor.unrelate`,
    /// one step "Remove Relationship"). A read-only note, or a relationship that cannot go, shakes the note, once.
    @discardableResult
    func unrelate(_ arrow: ShapeID, of shape: ShapeID) -> Bool {
        guard let editor else { return false }
        if editor.isReadOnly(shape) {
            editor.refuseChanges(to: [shape])
            return false
        }
        return editor.unrelate([arrow], shaking: shape)
    }

    // MARK: Writing

    /// A typed value, written through the one writer: what typed text is stored as is `FieldText`'s (one
    /// kind, or the first of two that reads it; none: what it looks like), each keystroke is a commit and typing in one field is one
    /// undo step named for it. A value of the shape's own emptied on the way goes back where it stood among the others.
    func write(_ text: String, key: String, of shape: ShapeID, kinds: [PlainKind]) {
        let order = typed.flatMap { $0.shape == shape && $0.key == key && $0.own.count > 1 ? $0.own.map(\.key) : nil }
        let isBack = order != nil && editor?.fieldWriter?.held(key, of: shape) == HeldValue()
        editor?.fieldWriter?.set(stored(text, kinds: kinds), at: FieldPath(field: key), of: shape, order: isBack ? order : nil)
    }

    /// What typed text is stored as in a field of these kinds (`FieldText`), or of none, a value of the shape's own: nil clears the field.
    func stored(_ text: String, kinds: [PlainKind]) -> JSONValue? {
        switch kinds.count {
        case 0: FieldText.value(from: text)
        case 1: FieldText.value(from: text, as: kinds[0])
        default: FieldText.value(from: text, asOneOf: kinds)
        }
    }

    /// A box's click or Space: the other of ticked and not. An unticked box that was ticked holds `false`,
    /// which is a value.
    func toggle(_ key: String, of shape: ShapeID) {
        let path = FieldPath(field: key)
        let ticked = editor?.fieldWriter?.values(of: shape).value(at: path) == .bool(true)
        editor?.fieldWriter?.set(.bool(!ticked), at: path, of: shape)
    }

    // MARK: Telling the check

    /// Tells the check which field has the caret: its value is left out of every read until the caret leaves.
    func setTyping(_ path: FieldPath, of shape: ShapeID) {
        editor?.fieldChecks?.typing = (shape, path)
    }

    /// The caret left the field: only whoever set `typing` clears it (the panel's boxes set it too).
    func clearTyping(_ path: FieldPath, of shape: ShapeID) {
        guard let checks = editor?.fieldChecks, let typing = checks.typing, typing.shape == shape, typing.path == path else { return }
        checks.typing = nil
    }

    // MARK: The choice's menu

    /// Pops the menu of a choice row under its value: a pick writes the option, None clears the field.
    func popChoiceMenu(row: Int, of edited: EditedRows, then done: @escaping @MainActor () -> Void = {}) {
        guard let editor, case .choice(let options) = edited.classes[row], let key = edited.shown.rows[row].path?.field else { return }
        let shape = edited.record.id
        let current = editor.fieldWriter?.values(of: shape).value(at: FieldPath(field: key))
        let menu = RowMenus.choice(options: options, current: current) { [weak self] picked in
            self?.editor?.fieldWriter?.set(picked, at: FieldPath(field: key), of: shape)
            done()
        }
        editor.popUpMenu(menu, below: edited.valueRect(row))
    }

    // MARK: The card

    /// The request for the card of a row with more in it on a note that is one: the row's field (a fold: the
    /// rows it holds), where the row is now, and what to do when it closes and when Tab leaves its last row.
    func valuesCardRequest(row: Int, of edited: EditedRows, closed: @escaping @MainActor () -> Void,
                           tabbedOut: @escaping @MainActor (Bool) -> Void) -> FieldCardRequest {
        let id = edited.record.id
        let target: FieldCardRequest.Target, folded: [Resolved.Field], path: FieldPath?, isMore: Bool
        var key: RelationshipRowKey?
        if let field = edited.field(row) {
            (target, folded, path, isMore) = (.field(field.path), [], field.path, false)
        } else if let relation = edited.relation(row) {
            // A relation row's card: a line for each relationship in it, found again by the row's key.
            key = relation.row.key
            (target, folded, path, isMore) = (.relations(relation.row.key), [], nil, false)
        } else if let fold = edited.fold(row) {
            (target, folded, path, isMore) = (.fold, fold.folded, nil, fold.isMore)
        } else {
            (target, folded, path, isMore) = (.fold, [], nil, false)
        }
        let now: @MainActor () -> CGRect? = { [weak self] in
            self?.rows(of: id).first { row in
                if let key { return row.relation == key }
                if let path { return row.path == path }
                return row.isFold && (row.content == .fold("")) == isMore
            }?.rect
        }
        var request = FieldCardRequest(shape: id, target: target, mode: .values, isReadOnly: editor?.isReadOnly(id) ?? true, rowRect: edited.rect(row),
                                       folded: folded, rowRectNow: now, closed: closed, tabbedOut: tabbedOut)
        request.makePicker = makePicker
        return request
    }
}
