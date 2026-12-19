import Canvas
import CanvasRPC
import Formulas
import Foundation
import Topology

// The values a shape has of its own: those no type of it names. A note of no type has only these (`cost 1480`), one whose type is
// taken away keeps what was typed on it, and a formula can fill one on the shape alone. Each is read as a field
// (`FieldBook.own(of:)`), so what shows the fields of a shape shows these as it does any: its rows, a frame's tab, the foot of a
// card, an arrow's pill, the panel.

/// The order a shape's own values stand in (`fieldOrder`): `fieldValues` is a JSON object, which has none. Written as a value is added,
/// renamed or taken away by hand; a name a type gives is passed over where it stands, so taking the type away puts its value back there.
/// The app's own: no language lists or writes it.
public enum FieldOrderProperty {}

extension FieldOrderProperty: ShapeProperty {
    public static let key: PropertyKey = "fieldOrder"
    public static var defaultValue: [String]? { nil }
    public static func isNone(_ order: [String]) -> Bool { order.isEmpty }
    public static var keywords: PropertyKeywords<[String]> {
        PropertyKeywords().description("The order of the values no type of the shape names, by name. One it leaves out comes after these, by name.").unlisted()
    }
}

extension Resolved.Field {
    /// What stands for the type of a value that is the shape's own: no shape of any file.
    static let itself = ShapeID(UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)))

    /// Whether no type gives it: the shape has it of its own.
    public var isOwn: Bool { source == Self.itself }
}

enum OwnValues {
    /// The names of a shape's own values in the order they stand: as `fieldOrder` has them, then the ones it leaves out, by name, and last
    /// what has no name yet (`""`, a draft). `given` is what its types name, asked of a shape that has anything alone. None for a type's
    /// own note.
    static func keys(of record: AnyShapeRecord, given: @autoclosure () -> Resolved) -> [String] {
        guard record[TypeSchemaProperty.self] == nil else { return [] }
        var keys = Set(record[FieldValuesProperty.self]?.values.keys.map { $0 } ?? [])
        for slot in record[FormulasProperty.self]?.bySlot.keys.map({ $0 }) ?? [] where !slot.hasPrefix("$") { keys.insert(slot) }
        guard !keys.isEmpty else { return [] }
        keys.subtract(given().names)
        return ordered(keys, by: record[FieldOrderProperty.self])
    }

    /// The names something is typed under on a shape, in the order its rows have where its types name none of them.
    static func typedKeys(of record: AnyShapeRecord) -> [String] {
        guard let values = record[FieldValuesProperty.self], !values.isEmpty else { return [] }
        return ordered(values.values.keys, by: record[FieldOrderProperty.self])
    }

    /// The names shapes of the file give values of their own: what is typed on a shape of no type (on one that has types, a name none of
    /// them has is more likely a slip), and what a shape's own formulas fill. One walk of the file's shapes.
    @MainActor
    static func names(in editor: CanvasEditor) -> Set<String> {
        var names: Set<String> = []
        editor.topology?.snapshot(.resolved).forEachShape(inFileOrder: { record, _ in
            guard record[TypeSchemaProperty.self] == nil else { return }
            if record[IsAProperty.self]?.isEmpty ?? true, let values = record[FieldValuesProperty.self] { names.formUnion(values.values.keys) }
            if let formulas = record[FormulasProperty.self] { names.formUnion(formulas.bySlot.keys.filter { !$0.hasPrefix("$") }) }
        })
        return names
    }

    private static func ordered(_ keys: some Collection<String>, by order: [String]?) -> [String] {
        guard keys.count > 1 else { return Array(keys) }
        let byName = keys.sorted { ($0.isEmpty ? 1 : 0, $0) < ($1.isEmpty ? 1 : 0, $1) }
        guard let order, !order.isEmpty else { return byName }
        let places = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return byName.filter { places[$0] != nil }.sorted { places[$0]! < places[$1]! } + byName.filter { places[$0] == nil }
    }

    /// The order after a change: a name that came goes last, several as `names` says them (by name or by key), one that went leaves it, and
    /// the ones no order had keep the places they were shown in (`before`). One value alone stands in none.
    static func keepOrder(in record: inout AnyShapeRecord, was before: [String], given: Resolved, coming names: [String] = []) {
        let after = keys(of: record, given: given), gone = Set(before).subtracting(after)
        func place(_ key: String) -> Int { names.firstIndex { $0 == key || SchemaFields.key(forName: $0) == key } ?? names.count }
        let came = after.filter { !before.contains($0) }.enumerated().map { (place($1), $0, $1) }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
        guard !came.isEmpty || !gone.isEmpty else { return }
        var order = (record[FieldOrderProperty.self] ?? []).filter { !gone.contains($0) && !came.contains($0) }
        order += (before.filter { !gone.contains($0) && !order.contains($0) } + came).filter { !$0.isEmpty }
        record[FieldOrderProperty.self] = order.count > 1 ? order : nil
    }

    /// The order once the types of a shape give fewer names (`given`, then `then`): a value typed under one is the shape's own now, back
    /// where it stood among its others, or after them, as its types' rows had it.
    static func keepOrder(in record: inout AnyShapeRecord, given: Resolved, then now: Resolved) {
        let held = Set(keys(of: record, given: now).filter { !$0.isEmpty })
        guard held.count > 1 else { return }
        let was = keys(of: record, given: given), order = record[FieldOrderProperty.self] ?? []
        let shown = order + was.filter { !order.contains($0) && !$0.isEmpty }
        let after = shown + given.fields.map(\.field.name).filter { held.contains($0) && !shown.contains($0) }
        if after.count > shown.count || !order.isEmpty { record[FieldOrderProperty.self] = after }
    }

    /// The order once a value has another name: where the old one stood, its names where none said (`shown`: what stood there) among them.
    static func renaming(_ key: String, to new: String, in shown: [String], kept order: [String]?) -> [String] {
        ((order ?? []) + shown.filter { order?.contains($0) != true && !$0.isEmpty }).map { $0 == key ? new : $0 }
    }

    /// A name by its letters and digits alone, as names are told apart in a formula.
    static func plain(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// The value a text with nothing to say what it should be is by its looks: a number, however it is set out, or a day. Nil for any other,
    /// which is words.
    static func looked(at text: String) -> JSONValue? {
        switch FieldText.value(from: text) {
        case .number(let number)?: .number(number)
        case .string(let day)? where day != text || FormulaDay(iso: day) != nil: .string(day)
        default: nil
        }
    }

    /// The schema a value of the shape's own is read by: nothing says what it should be, so it is what its value is. One with no
    /// value is text.
    static func schema(of value: JSONValue?) -> SchemaValue { OwnShape(of: value).schema }
}

/// What a value of a shape's own is, as far as how it is read: shapes whose own values are alike share the rows made for them.
enum OwnShape: Hashable, Sendable {
    enum Plain: Hashable, Sendable { case text, number, yesNo, day }
    case plain(Plain)
    /// A list whose items are all one plain kind.
    case list(Plain)
    /// What no control suits: a group, or a list of more than one kind.
    case other

    init(of value: JSONValue?) {
        switch value {
        case nil, .null?: self = .plain(.text)
        case .number?: self = .plain(.number)
        case .bool?: self = .plain(.yesNo)
        case .string(let text)?: self = .plain(FormulaDay(iso: text) == nil ? .text : .day)
        case .array(let items)?:
            guard let first = items.first, first.arrayValue == nil, first.objectValue == nil, case .plain(let one) = OwnShape(of: first),
                  items.allSatisfy({ OwnShape(of: $0) == .plain(one) }) else {
                self = .other
                return
            }
            self = .list(one)
        case .object?: self = .other
        }
    }

    var schema: SchemaValue {
        func type(_ name: String, _ more: [SchemaMember] = []) -> SchemaValue { .object([SchemaMember(key: "type", value: .string(name))] + more) }
        func plain(_ kind: Plain) -> SchemaValue {
            switch kind {
            case .text: type("string")
            case .number: type("number")
            case .yesNo: type("boolean")
            case .day: type("string", [SchemaMember(key: "format", value: .string("date"))])
            }
        }
        switch self {
        case .plain(let kind): return plain(kind)
        case .list(let kind): return type("array", [SchemaMember(key: "items", value: plain(kind))])
        case .other: return .object([])
        }
    }
}

/// One of a shape's own values as its rows are made: its name and what it is.
struct OwnRow: Hashable, Sendable {
    let key: String
    let shape: OwnShape
}

extension FieldBook {
    /// Whether the line that gives a shape its next value stands after those it has, for whoever points at them, is typing in the shape or
    /// walks its parts: on a type, whose next field it makes, and on a shape of no type that has a value already. Any other says
    /// nothing of it: most shapes never hold a value, and a line offered on each would be on all of them. The first one is given by `=`,
    /// Add Value and `/value`. One of a type says what its type has, and is given others by those and in the panel; so is a shape with no
    /// box (an arrow), where the line would lie over what the shape is drawn as and over its handles.
    public func offersNewValue(on record: AnyShapeRecord) -> Bool {
        guard record.box != nil else { return false }
        return record[TypeSchemaProperty.self] != nil || (record[IsAProperty.self]?.isEmpty != false && !ownRows(of: record).isEmpty)
    }

    /// The values a shape has that no type of it names, in their order, and what each is: what is typed under a name of its own, what a
    /// formula of its own fills, and a draft of one. A type that is gone names nothing, so what was typed for it is the shape's own until
    /// the type is back. None for a type's own note. `given` is what its types give it, where the file as it
    /// was committed doesn't say (a transaction under way).
    func ownRows(of record: AnyShapeRecord, given: Resolved? = nil) -> [OwnRow] {
        let typed = record[FieldValuesProperty.self], formulas = record[FormulasProperty.self]
        guard typed != nil || formulas != nil else { return [] }
        let given = given ?? fields(of: record)
        // Asked of every shape in view at each frame: one whose types name all it holds, which is most, makes nothing to find that out.
        guard typed?.values.keys.allSatisfy(given.names.contains) != true || formulas?.bySlot.keys.allSatisfy({ given.names.contains($0) || $0.hasPrefix("$") }) == false
        else { return [] }
        let keys = OwnValues.keys(of: record, given: given)
        guard !keys.isEmpty else { return [] }
        let answers = isReading || formulas == nil ? nil : editor?.formulas
        return keys.map { key in
            let value = typed?[key] ?? answers?.answer(of: record.id, key).flatMap { answer -> JSONValue? in
                if case .value(let value) = answer.outcome { value.json } else { nil }
            }
            return OwnRow(key: key, shape: OwnShape(of: value))
        }
    }

    /// The values a shape has that no type of it names, each as a field, in its order. A field's kind is that of the value it shows.
    /// None for a type's own note.
    public func own(of record: AnyShapeRecord) -> [Resolved.Field] {
        let formulas = record[FormulasProperty.self]
        return ownRows(of: record).map { row in
            let kept = formulas?[row.key]
            return Resolved.Field(field: ChainField(name: row.key, schema: row.shape.schema, formula: kept?.formula, draft: kept?.draft),
                                  source: Resolved.Field.itself, introducedBy: Resolved.Field.itself)
        }
    }

    /// Every value of a shape as a field: those its types give it, as its rows have them, then its own. A type's own note has those
    /// it gives.
    public func all(of record: AnyShapeRecord) -> [Resolved.Field] {
        record[TypeSchemaProperty.self] == nil ? fields(of: record).fields + own(of: record) : fields(types: [record.id]).fields
    }
}
