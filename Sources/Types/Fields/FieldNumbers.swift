import Canvas
import CanvasRPC
import Formulas
import Foundation
import Topology

// How the numbers of one field are written: once any shape of the type that gives the field shows 10,000 or more (or -10,000 or
// less) in it, typed or worked out, every number of the field has separators (`8,146` beside `28,649`); where none does there are
// none, so a year stays `2026`. So it is with the values shapes have of their own under one name (`OwnValues`), whichever shapes
// those are. Kept by field (the type that gives it, and the key) from what each commit changes and each landing of answers says
// moved, and taken up in slices as a file opens, so no frame walks the file. A field that turns one way or the other has its shapes
// drawn again. Every surface that writes a number of a field asks here (a row, an arrow's pill; Find reads both ways), so none
// disagrees.

/// A field: the type that gives it, and its key.
struct FieldNumbersKey: Hashable {
    let giver: ShapeID
    let key: String
}

@MainActor
public final class FieldNumbers {
    private weak var editor: CanvasEditor?
    /// For each key, the shapes that show a number of five figures under it, typed or worked out.
    private var big: [String: Set<ShapeID>] = [:]
    /// What each shape that has any holds in `big`.
    private var held: [ShapeID: Set<String>] = [:]
    /// The fields whose numbers are separated by what shapes of the board shown work out, where answers are worked out as they are asked
    /// for: no commit says that a number moved, so it is kept whole.
    private var byAnswers: Set<FieldNumbersKey> = []
    /// Whether the numbers of a field are written with separators, for each field asked about: what a drawing asks is one lookup, and
    /// what is asked about is what is drawn, so this is what turning a field redraws.
    private var asked: [FieldNumbersKey: Bool] = [:]
    /// What reads a file put in place.
    private var slices: ShapeSlices?
    /// Who draws the shapes whose fields turned, told which (`onTurn`).
    private var listeners: [@MainActor (Set<ShapeID>) -> Void] = []

    #if DEBUG
    /// How many shapes have been read (debug builds): a commit reads the shapes it changed and no more.
    public private(set) var shapesRead = 0
    #endif

    /// Numbers of this size and more, from either side of zero, are set apart.
    static let threshold: Double = 10_000
    /// The most shapes a field's answers are asked of, to set it apart in a picture.
    static let answersAsked = 64

    init(editor: CanvasEditor) {
        self.editor = editor
        slices = ShapeSlices(editor: editor) { [weak self] in self?.take($0) }
        editor.types?.onChange { [weak self] change in self?.typesChanged(change) }
        start()
    }

    // MARK: Asking

    /// Whether the numbers of this field are written with separators.
    public func isGrouped(_ field: Resolved.Field) -> Bool { isGrouped(giver: field.introducedBy, key: field.field.name) }

    func isGrouped(giver: ShapeID, key: String) -> Bool {
        let field = FieldNumbersKey(giver: giver, key: key)
        if let known = asked[field] { return known }
        var now = holds(field)
        // Where answers are worked out as they are asked for they are not asked of every shape as a file is taken in: a field no typed number
        // sets apart is asked of its shapes' answers once, here. Within a run of the engine there are none to ask, and nothing is kept.
        if !now, editor?.answersAtOnce == true {
            if editor?.formulas?.isRunning == true { return false }
            if holdsByAnswers(field) {
                byAnswers.insert(field)
                now = true
            }
        }
        asked[field] = now
        return now
    }

    /// Whether the answer of any shape of the type that gives the field, on the board shown, is a number of five figures under its key:
    /// the first so many shapes in the board's order.
    private func holdsByAnswers(_ field: FieldNumbersKey) -> Bool {
        guard let editor, let formulas = editor.formulas, let index = editor.types, let topology = editor.topology,
              field.giver != Resolved.Field.itself, !field.key.hasPrefix("$") else { return false }
        let of = index.allInstances(of: field.giver)
        var asking = Self.answersAsked
        for id in topology.snapshot().boardOrder(from: editor.board) where of.contains(id) {
            guard asking > 0 else { return false }
            asking -= 1
            if case .value(.number(let number))? = formulas.answer(of: id, field.key)?.outcome, abs(number) >= Self.threshold { return true }
        }
        return false
    }

    /// Whether any shape of the type that gives the field, near or far, shows a number of five figures under its key; of a value of shapes'
    /// own, any that has it as one.
    private func holds(_ field: FieldNumbersKey) -> Bool {
        guard let shapes = big[field.key], let index = editor?.types else { return false }
        if field.giver == Resolved.Field.itself {
            return shapes.contains { id in editor?.shape(inFile: id).map { editor?.fieldBook?.fields(of: $0).field(named: field.key) == nil } ?? false }
        }
        return shapes.contains { shape in
            index.links(of: shape).contains { $0.shape == field.giver } || index.lineage(of: shape).contains(field.giver)
        }
    }

    /// A number as a row writes it: its digits, or with separators from a thousand where the field's numbers are grouped.
    nonisolated public static func text(of number: Double, grouped: Bool) -> String {
        let plain = FieldText.shortest(number)
        return grouped ? separated(plain) : plain
    }

    /// A number worked out, as a formula's answer says it (two decimals at most).
    nonisolated public static func text(ofAnswer number: Double, grouped: Bool) -> String { FormulaValue.shown(number: number, grouped: grouped) }

    /// Commas between the thousands of the whole part of a number written out.
    nonisolated static func separated(_ plain: String) -> String {
        let sign = plain.hasPrefix("-") ? "-" : "", rest = plain.dropFirst(sign.count)
        let whole = rest.prefix { $0 != "." }, fraction = rest.dropFirst(whole.count)
        guard whole.count > 3 else { return plain }
        var grouped = "", count = 0
        for digit in whole.reversed() {
            if count > 0, count % 3 == 0 { grouped.append(",") }
            grouped.append(digit)
            count += 1
        }
        return sign + String(grouped.reversed()) + fraction
    }

    /// Calls `body` with the shapes of a field whose numbers are written the other way now, which whoever shows them makes again.
    public func onTurn(_ body: @escaping @MainActor (Set<ShapeID>) -> Void) { listeners.append(body) }

    // MARK: Keeping up

    /// What a shape holds: the keys it shows a number of five figures under, typed or worked out. A type's own note shows none.
    private func keys(of record: AnyShapeRecord) -> Set<String> {
        guard let editor, record[TypeSchemaProperty.self] == nil else { return [] }
        // Where an answer is worked out as it is asked for (a picture, a rehearsal) it is not asked of every shape as a file is taken in:
        // a number typed is all that is known, and an answer's own figures are separated from five.
        let typed = record[FieldValuesProperty.self], answers = editor.answersAtOnce ? [:] : editor.formulas?.answers(of: record.id) ?? [:]
        var found: Set<String> = []
        for (key, value) in typed?.values ?? [:] {
            if case .number(let number) = value, abs(number) >= Self.threshold { found.insert(key) }
        }
        for (key, answer) in answers where !key.hasPrefix("$") && typed?[key] == nil {
            if case .value(.number(let number)) = answer.outcome, abs(number) >= Self.threshold { found.insert(key) }
        }
        return found
    }

    /// Reads these shapes again; the shapes of every field that turned one way or the other are drawn again.
    private func take(_ ids: some Sequence<ShapeID>) {
        guard let editor else { return }
        var touched: Set<String> = []
        for id in ids {
            #if DEBUG
            shapesRead += 1
            #endif
            let now = editor.shape(inFile: id).map(keys(of:)) ?? []
            let before = held[id] ?? []
            guard now != before else { continue }
            held[id] = now.isEmpty ? nil : now
            for key in before.subtracting(now) {
                big[key]?.remove(id)
                if big[key]?.isEmpty == true { big[key] = nil }
            }
            for key in now.subtracting(before) { big[key, default: []].insert(id) }
            touched.formUnion(before.symmetricDifference(now))
        }
        if !touched.isEmpty { refresh(keys: touched) }
    }

    /// Asks again of every field asked about under these keys (every one for nil): the shapes of those that turned are drawn again.
    private func refresh(keys: Set<String>?) {
        guard let editor, let index = editor.types else { return }
        var turned: Set<ShapeID> = [], shapes: Set<ShapeID> = []
        for (field, was) in asked where keys?.contains(field.key) ?? true {
            let now = holds(field) || byAnswers.contains(field)
            guard now != was else { continue }
            asked[field] = now
            if field.giver == Resolved.Field.itself { shapes.formUnion(editor.ownNames?.shapes(with: field.key) ?? []) } else { turned.insert(field.giver) }
        }
        if !turned.isEmpty { shapes.formUnion(index.affected(by: turned)) }
        guard !shapes.isEmpty else { return }
        for listener in listeners { listener(shapes) }
        // What reads their texts asks for this, which is taking a change in: it goes once every service has it.
        editor.onceSettled { [weak editor] in editor?.valuesWereWorded(of: shapes) }
    }

    /// Answers landed: the shapes whose numbers moved are read again.
    func answersDidLand(_ change: FormulaAnswersChange) {
        take(change.slots.filter { $0.value.contains { !$0.hasPrefix("$") } }.keys)
    }

    /// What the types give changed: every shape of the types that moved is read again, in slices, and what is asked is asked again. A shape given a
    /// type, or that lost one, shows the numbers it has in another field: the fields under the keys of its long ones are asked again.
    private func typesChanged(_ change: TypeChange) {
        guard let index = editor?.types else { return }
        if change.everything { return start() }
        guard change.types.isEmpty else {
            slices?.add(index.affected(by: change.types))
            return refresh(keys: nil)
        }
        let keys = change.lists.reduce(into: Set<String>()) { $0.formUnion(held[$1] ?? []) }
        if !keys.isEmpty { refresh(keys: keys) }
    }

    // MARK: A file taken up

    /// Reads the whole file, in slices.
    private func start() {
        big = [:]
        held = [:]
        asked = [:]
        byAnswers = []
        slices?.startOver()
    }
}

extension FieldNumbers: EditorService {
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        // A file put in place is read afresh by `boardDidChange`.
        guard !changes.replacedDocument else { return }
        var ids = changes.added.union(changes.changed.subtracting(changes.moved)).union(changes.elsewhere)
        ids.formUnion(changes.removed)
        guard !ids.isEmpty else { return }
        take(ids)
    }

    public func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        if change.isFileReplaced { start() }
    }
}

extension CanvasEditor {
    /// How the numbers of a field are written (`FieldNumbers`); nil without TypesPlugin.
    public var fieldNumbers: FieldNumbers? { service(FieldNumbers.self) }
}
