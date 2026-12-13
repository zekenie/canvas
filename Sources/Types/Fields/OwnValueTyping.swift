import Canvas
import CanvasRPC
import Formulas

// A value of a shape's own while it is typed in. The file holds a value or it doesn't: one emptied on the way to another is none of the
// shape's, and would leave its row and come back as the last. Here it stands where it stood until the keyboard leaves it.

/// The value of a shape's own that is typed in, and where it stands among the others.
public struct OwnValueTyping: Equatable {
    public let shape: ShapeID
    public let key: String
    /// The names of the shape's own values in the order they stood when typing began.
    let order: [String]

    @MainActor
    public init(_ key: String, of record: AnyShapeRecord, in book: FieldBook) {
        shape = record.id
        self.key = key
        order = OwnValues.keys(of: record, given: book.fields(of: record))
    }

    /// The fields of the shape with the value among them where it stood, empty, if the shape has none under its name: not once a type
    /// names it, whose field it is then.
    func among(_ fields: [Resolved.Field]) -> [Resolved.Field] {
        guard !fields.contains(where: { $0.field.name == key }) else { return fields }
        let before = Set(order.prefix { $0 != key })
        let place = fields.lastIndex { $0.isOwn && before.contains($0.field.name) }.map { $0 + 1 } ?? fields.firstIndex(where: \.isOwn) ?? fields.endIndex
        var fields = fields
        fields.insert(Resolved.Field(field: ChainField(name: key, schema: OwnValues.schema(of: nil)), source: Resolved.Field.itself, introducedBy: Resolved.Field.itself), at: place)
        return fields
    }
}

extension FieldWriter {
    /// Writes what is typed in a value of a shape's own. One that was emptied on the way stands where it stood.
    @discardableResult
    public func set(_ value: JSONValue?, typedIn typing: OwnValueTyping, step: FieldWriteStep = .ownRun) -> Bool {
        let path = FieldPath(field: typing.key), shape = typing.shape
        guard value != nil, held(typing.key, of: shape) == HeldValue() else { return set(value, at: path, of: shape, step: step) }
        let name: String?, run: AnyHashable
        switch step {
        case .ownRun: (name, run) = (stepName(of: typing.key, on: shape), AnyHashable(FieldRunKey(shape: shape, field: typing.key)))
        case .card(let card): (name, run) = (nil, card)
        }
        return write([shape], name: name, key: run) { _, record in
            let others = OwnValues.keys(of: record, given: editor?.fieldBook?.fields(of: record) ?? Resolved())
            record[FieldValuesProperty.self] = (record[FieldValuesProperty.self] ?? FieldValues()).setting(value, at: path)
            record[FieldOrderProperty.self] = OwnValues.placing(typing.key, asIn: typing.order, among: others, kept: record[FieldOrderProperty.self])
        }
    }
}

extension OwnValues {
    /// The order with a name back where it stood (`order`) among the ones that are there (`shown`). One value alone stands in none.
    static func placing(_ key: String, asIn order: [String], among shown: [String], kept: [String]?) -> [String]? {
        var names = (kept ?? []).filter { $0 != key }
        names += shown.filter { !names.contains($0) && $0 != key && !$0.isEmpty }
        let before = Set(order.prefix { $0 != key })
        names.insert(key, at: names.lastIndex(where: before.contains).map { $0 + 1 } ?? 0)
        return names.count > 1 ? names : nil
    }
}
