import Canvas
import CanvasRPC
import Titles

// The one writer of a shape's values, what is typed and the formulas of its own (`OwnValueWriting.swift`): every surface that
// changes one (a row, a card, the fold, the panel) goes through it, so a value is changed one way and its undo step is named
// one way. It is a door and no more: it asks whether the shape can change, names the step, and makes one `update`.

/// The run of commits one top-level field of one shape makes while it is typed in: one undo step.
public struct FieldRunKey: Hashable, Sendable {
    public var shape: ShapeID
    public var field: String

    public init(shape: ShapeID, field: String) {
        self.shape = shape
        self.field = field
    }
}

// `@unchecked`: the key is a hashable value that stands for a card (`AnyHashable` is not `Sendable` in this SDK).
public enum FieldWriteStep: @unchecked Sendable {
    /// Rows, the panel and the fold's card. Named `FieldName.stepName`; one step a top-level field:
    /// each keystroke is a commit and typing in one field is one step. A different field, a pause that
    /// seals the run, or a commit from elsewhere ends it.
    case ownRun
    /// Inside an open card: joined to the card's held step, named and held by the core. The key is the
    /// card's `id`.
    case card(key: AnyHashable)
}

/// Called from a key or mouse handler, never inside a transaction or while an undo is applied (`transact`
/// refuses both).
@MainActor
public final class FieldWriter {
    /// Internal: the panel builds a form's context and asks `isReadOnly` through it.
    weak var editor: CanvasEditor?

    init(editor: CanvasEditor) {
        self.editor = editor
    }

    /// What the shape holds, on whichever board it is; nothing for a shape that is on none.
    public func values(of shape: ShapeID) -> FieldValues {
        editor?.shape(inFile: shape)?[FieldValuesProperty.self] ?? FieldValues()
    }

    /// True once the value stands: written, or already there (a write that changes nothing makes no commit
    /// and no step). False, and nothing changed, for a shape that can't change (the core shakes it), a shape
    /// on no board of the file, a kind that holds no values, and a path that starts with no key (the root
    /// included). A shape on another board than the one shown is written there, in the same step as any other
    /// write of the card it comes from (a far arrow's values, edited in a row's card). `order` is where the shape's own values stand, for
    /// one that is typed again where it was emptied; nil puts one that comes after the others.
    @discardableResult
    public func set(_ value: JSONValue?, at path: FieldPath, of shape: ShapeID, step: FieldWriteStep = .ownRun, order: [String]? = nil) -> Bool {
        guard let field = path.field else { return false }
        return apply(shape, field: field, step: step, order: value == nil ? nil : order) { $0 = $0.setting(value, at: path) }
    }

    /// `set(FieldText.value(from: typed, as: kind), …)`.
    @discardableResult
    public func setTyped(_ typed: String, as kind: PlainKind, at path: FieldPath, of shape: ShapeID, step: FieldWriteStep = .ownRun) -> Bool {
        set(FieldText.value(from: typed, as: kind), at: path, of: shape, step: step)
    }

    /// Takes the element at an index out (the rest shift up), or the member at a key.
    @discardableResult
    public func remove(at path: FieldPath, of shape: ShapeID, step: FieldWriteStep = .ownRun) -> Bool {
        set(nil, at: path, of: shape, step: step)
    }

    /// A pair's name: moves the value to the new key in the same commit. False when there is no pair of
    /// that name, when `new` is empty, equal to `key` or taken, and for the root (a field's own key is
    /// never renamed); nothing changed then.
    @discardableResult
    public func rename(_ key: String, to new: String, under parent: FieldPath, of shape: ShapeID, step: FieldWriteStep = .ownRun) -> Bool {
        guard let field = parent.field, !new.isEmpty, new != key else { return false }
        let current = values(of: shape)
        guard let held = current.value(at: parent.key(key)), current.value(at: parent.key(new)) == nil else { return false }
        return apply(shape, field: field, step: step) { $0 = $0.setting(held, at: parent.key(new)).setting(nil, at: parent.key(key)) }
    }

    /// A fill's write (`FieldFill`): each top-level field to its value (nil takes it out), in one step named
    /// `name`, never joined to another, on the shape's board, shown or not (`transact(on:)`: undoing it shows
    /// that board). False, and nothing changed, for a shape on no board of the file or the editor can't show, a
    /// kind that holds no values, and a shape that can't change, which isn't shaken: nobody tried.
    @discardableResult
    public func fill(_ values: [(key: String, value: JSONValue?)], of shape: ShapeID, step name: String) -> Bool {
        guard let editor, let board = editor.file.board(containing: shape), let record = editor.shape(inFile: shape),
              editor.registry.holdsFieldValues(record.kind), !editor.isReadOnly(inFile: shape) else { return false }
        let written: Bool? = editor.transact(on: board, name) { transaction in
            transaction.update(shape) { record in
                let old = record[FieldValuesProperty.self] ?? FieldValues()
                var new = old
                for (key, value) in values { new = new.setting(value, at: FieldPath(field: key)) }
                record[FieldValuesProperty.self] = new.isEmpty ? nil : new
                if let title = titling(record, old: old, new: new) { record[TitleProperty.self] = title }
            }
            return true
        }
        return written == true
    }

    private func apply(_ shape: ShapeID, field: String, step: FieldWriteStep, order: [String]? = nil, _ change: (inout FieldValues) -> Void) -> Bool {
        switch step {
        case .ownRun: apply(shape, name: stepName(of: field, on: shape), key: AnyHashable(FieldRunKey(shape: shape, field: field)), order: order, change)
        case .card(let card): apply(shape, name: nil, key: card, order: order, change)
        }
    }

    private func apply(_ shape: ShapeID, name: String?, key: AnyHashable?, order: [String]? = nil, _ change: (inout FieldValues) -> Void) -> Bool {
        write([shape], name: name, key: key) { _, record in
            var values = record[FieldValuesProperty.self] ?? FieldValues()
            change(&values)
            record[FieldValuesProperty.self] = values.isEmpty ? nil : values
            if let order { record[FieldOrderProperty.self] = order }
        }
    }

    /// The one door: shapes that can't change are refused before a transaction where they are all there are (the core shakes
    /// them, and there is no empty step), and by it where others change; else one `update` of each shape's record, which keeps
    /// it only if it differs. A value that comes or goes under a name of a shape's own takes its place in their order
    /// (`fieldOrder`, unless the change says the order itself), and the title, if a field titles the shape, is written in the same
    /// update, so one step holds it all.
    func write(_ shapes: [ShapeID], name: String?, key: AnyHashable?, slot: String? = nil, _ change: (ShapeID, inout AnyShapeRecord) -> Void) -> Bool {
        guard let editor else { return false }
        // A property's slot is written on whatever takes a formula there, values or none.
        let shapes = shapes.filter { id in
            editor.shape(inFile: id).map { record in
                editor.registry.holdsFieldValues(record.kind) || slot.map { editor.keepsFormula(in: $0, of: record.kind) } == true
            } ?? false
        }
        guard !shapes.isEmpty else { return false }
        if shapes.allSatisfy({ editor.isReadOnly(inFile: $0) }) {
            editor.refuseChanges(to: Set(shapes))
            return false
        }
        editor.transact(name, coalescing: key) { transaction in
            for shape in shapes {
                transaction.update(inFile: shape) { record in
                    let old = record[FieldValuesProperty.self] ?? FieldValues()
                    let given = editor.fieldBook?.fields(of: record) ?? Resolved(), own = OwnValues.keys(of: record, given: given)
                    let order = record[FieldOrderProperty.self]
                    change(shape, &record)
                    if record[FieldOrderProperty.self] == order { OwnValues.keepOrder(in: &record, was: own, given: given) }
                    if let title = titling(record, old: old, new: record[FieldValuesProperty.self] ?? FieldValues()) { record[TitleProperty.self] = title }
                }
            }
        }
        return true
    }

    /// What the title becomes when the values go from `old` to `new` (`FieldTitling.retitle`); nil leaves it.
    /// Only a kind that holds a title is asked (a set on another kind is dropped silently), and only a shape
    /// of a type with a `$title` that works (never a type's own note).
    private func titling(_ record: AnyShapeRecord, old: FieldValues, new: FieldValues) -> String?? {
        guard let editor, editor.registry.properties(for: record.kind).contains(TitleProperty.key),
              let source = editor.fieldBook?.titleSource(of: record) else { return nil }
        return FieldTitling.retitle(held: TitleProperty.folded(record[TitleProperty.self]), old: old, new: new, source)
    }

    /// `Change Shipping Address`: of the field the key names on this shape's types, else of the key as it is.
    func stepName(of key: String, on shape: ShapeID) -> String {
        let field = editor?.shape(inFile: shape).flatMap { editor?.fieldBook?.fields(of: $0).field(named: key)?.field }
        return field.map(FieldName.stepName(of:)) ?? FieldName.stepName("Change", FieldName.words(ofKey: key))
    }
}

extension FieldWriter: EditorService {}

extension CanvasEditor {
    /// The one writer of a shape's field values (`FieldWriter`); nil without TypesPlugin.
    public var fieldWriter: FieldWriter? { service(FieldWriter.self) }
}

extension TypesStyle {
    /// `Remove Nickname`: the step of taking a value no field names out, and its minus's label.
    static func removeValue(_ key: String) -> String {
        FieldName.stepName("Remove", FieldName.words(ofKey: key))
    }
}

extension Registry {
    /// Whether the kind's shapes hold values for their types' fields: every typeable one's do, but for a kind that is only built on
    /// types (`buildsOnTypes()`).
    fileprivate func holdsFieldValues(_ kind: ShapeKind) -> Bool { properties(for: kind).contains(FieldValuesProperty.key) }
}
