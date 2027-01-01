import Canvas
import CanvasRPC
import Foundation
import Mentions

// What is typed on a shape, under its types' fields and under names of its own: the values themselves, an added
// property of the kinds that can be instances (`typeable()`), written by people and agents and read by both.

/// A shape's values: one JSON object, a member for each name it has a value for. A value that
/// is empty is not kept, at any depth: null, text with no characters, a list with no items once its own
/// empties are dropped, a group with no members after the same. `false`, `0` and text of spaces are
/// values. Numbers are Doubles, as every JSON number in a board is, so an integer past 2^53 belongs in
/// a text field of its type. Text anywhere in them is mention text in its stored form (`FieldMentions.swift`), and nothing in a schema
/// says which of it may mention shapes.
public struct FieldValues: Codable, Hashable, Sendable {
    /// Never holds an empty: every way in prunes.
    public private(set) var values: JSONObject

    public init(_ values: JSONObject = [:]) {
        self.values = Self.pruned(.object(values))?.objectValue ?? [:]
    }

    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode(JSONObject.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }

    public var isEmpty: Bool { values.isEmpty }

    /// A field's value. Setting nil, null or something empty removes it.
    public subscript(field: String) -> JSONValue? {
        get { values[field] }
        set { values[field] = newValue.flatMap(Self.pruned) }
    }

    /// `value` with its empties dropped, nil when nothing is left. The one rule, used by every way in.
    public static func pruned(_ value: JSONValue) -> JSONValue? {
        // `JSONValue` is `ExpressibleByNilLiteral`, so a bare `nil` beside a value in a ternary would be `.null`: each case says `Optional.none`.
        switch value {
        case .null:
            return Optional.none
        case .string(let text):
            guard !text.isEmpty else { return Optional.none }
            return value
        case .array(let items):
            let kept = items.compactMap(pruned)
            guard !kept.isEmpty else { return Optional.none }
            return .array(kept)
        case .object(let members):
            let kept = members.compactMapValues(pruned)
            guard !kept.isEmpty else { return Optional.none }
            return .object(kept)
        case .bool, .number:
            return value
        }
    }
}

extension FieldValues {
    /// The most characters a note's name by its values keeps.
    public static let nameLength = 60

    /// What a note with no title and no words is called: its filled top-level plain values (text and numbers as they
    /// read, a ticked box as its field's name) in key order, joined by ` · `, cut to `nameLength` characters. Where it is of no type
    /// its values are its own and each is said as its row says it, the name and then the value, in the order they stand in:
    /// `cost 1480 · booked · leaves Nov 3, 2026`. Nil
    /// for a type's own note and for a note with none. It reads the record alone (a naming closure sees nothing
    /// else), so the order is the keys', not the rows'.
    public static func name<P: ShapeProps>(of record: ShapeRecord<P>) -> String? {
        guard record[TypeSchemaProperty.self] == nil, let values = record[FieldValuesProperty.self] else { return nil }
        guard record[IsAProperty.self]?.isEmpty != false else { return values.name }
        return values.name(named: OwnValues.typedKeys(of: AnyShapeRecord(record)))
    }

    /// The same for values alone.
    public var name: String? { name(named: nil) }

    /// With the names of the values before them, in the order given.
    private func name(named order: [String]?) -> String? {
        var parts: [String] = []
        for key in order ?? values.keys.sorted() {
            let said = order == nil ? "" : FieldName.words(ofKey: key) + " "
            switch values[key] {
            case .string(let text)? where order != nil && OwnShape(of: .string(text)) == .plain(.day):
                parts.append(said + FieldText.shown(.string(text), as: .date))
            case .string(let text)?:
                // A mention is `@…` in it, as in a note's first line: no other shape's name is in a name.
                let first = MentionText.mayMention(stored: text) ? MentionText(stored: text).firstLine.map { $0[...] } : text.split(whereSeparator: \.isNewline).first
                let line = first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
                if !line.isEmpty { parts.append(said + line) }
            case .number(let number)?:
                parts.append(said + (number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(number)))
            case .bool(true)?:
                parts.append(order == nil ? key : FieldName.words(ofKey: key))
            default:
                break
            }
        }
        guard !parts.isEmpty else { return nil }
        let joined = parts.joined(separator: " · ")
        return joined.count > Self.nameLength ? String(joined.prefix(Self.nameLength - 1)) + "…" : joined
    }
}

extension FieldValues: SchemaDescribed {
    public static func schema(in definitions: inout SchemaDefinitions) -> JSONObject {
        definitions.reference("field-values", of: Self.self) { definitions in
            ["type": "object", "description": "The shape's values, by name.", "additionalProperties": .object(FieldValue.schema(in: &definitions))]
        }
    }
}

/// One value, for its schema: any JSON, the text in it, at any depth, mention text. So a script's `@[Title]` in a value is written, and a query
/// reads one, as in any text that mentions shapes.
private enum FieldValue {
    static func schema(in definitions: inout SchemaDefinitions) -> JSONObject {
        definitions.reference("field-value", of: Self.self) { definitions in
            let inside = JSONValue.object(schema(in: &definitions))
            return ["description": "A value: any JSON. Text in it may mention shapes, as a note's text does.",
                    "contentMediaType": .string(MentionTextFormat.mediaType), "items": inside, "additionalProperties": inside]
        }
    }
}

/// What is typed on a shape (`fieldValues`), on the kinds that opt in (`typeable()`): a value for a field its types give it, or one under
/// a name of the shape's own (`OwnValues`). Not `readOnly`: people and agents write it, never the app by itself.
public enum FieldValuesProperty {}

extension FieldValuesProperty: ShapeProperty {
    public static let key: PropertyKey = RelationshipKeys.fieldValues
    public static var defaultValue: FieldValues? { nil }
    public static func isNone(_ value: FieldValues) -> Bool { value.isEmpty }
    public static var keywords: PropertyKeywords<FieldValues> {
        PropertyKeywords()
            .description("The shape's values, by name, as JSON: its types' fields' by the field's name, and any others. One that is empty is not kept.")
    }
}

extension ShapeRegistrar {
    /// This kind's shapes can be instances of types: each may hold `is`, the types it is, and
    /// `fieldValues`, what is typed for their fields and under names of its own, with the order of those
    /// (`fieldOrder`); and, unless `fillsFromWords` is false,
    /// `autofill`, whether it fills them from its words (on a type of a kind that can be one, whether
    /// its shapes do), which needs `typeWords` (`TypeWords.check`). A kind with no words (a frame)
    /// passes false: its values are set in the panel and by agents, and nothing fills them.
    ///
    ///     note.typeable()
    ///     frame.typeable(fillsFromWords: false)
    public mutating func typeable(fillsFromWords: Bool = true) {
        optIn(to: IsAProperty.self)
        optIn(to: FieldValuesProperty.self)
        optIn(to: FieldOrderProperty.self)
        if fillsFromWords { optIn(to: AutofillProperty.self) }
    }
}
