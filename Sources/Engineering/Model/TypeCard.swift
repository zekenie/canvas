import Canvas
import CoreGraphics
import Foundation

// A type as code writes one, as it's kept: a name and its fields, a row each, with an id the type keeps. It stands for whatever says
// the shape of data: an interface, a struct, a DTO, an options object, an event's payload, an enum, a JSON Schema; the board doesn't say
// which. A field's line is read by the field grammar (`FieldGrammar`). Its schema (Types' `schema`) says the same as JSON Schema, kept so
// by a plain rule (`TypeCardSchema`), so whatever reads a type of the file reads one of these.

/// A type: its fields, in order. Its name is Titles' (`title`); only its frame's width is its own, its height laid out from its rows, as
/// a table's is from its columns.
public struct TypeCard: BoxShapeProps {
    public static let kind: ShapeKind = "data-type"
    public static let properties = Properties<TypeCard>(title: "Type") {
        Property("frame", \.frame).required()
        Property("fields", \.fields).description("Its fields, in order.")
    }
    public var frame: CGRect
    public var fields: [TypeField]

    public init(frame: CGRect = .zero, fields: [TypeField] = []) {
        self.frame = frame
        self.fields = fields
    }

    public init() { self.init(frame: .zero) }
}

/// One row of a type, its id the type's own: a field; or a value it may be (`"open"`), what it is another name for (`= Cat | Dog`), or a
/// line of words (`// An order as placed`).
public struct TypeField: SchemaDefined, Hashable, Sendable {
    public static let properties = Properties<TypeField>(definition: "type-field", readsAs: "name") {
        Property("id", \.id).required()
        Property("name", \.name).description("What it's called, a field of a field by its whole name: total, address.city. A value the type may be, as written: \"open\".")
        Property("optional", \.optional).description("It may be left out (`total?`).")
        Property("type", \.type).description("Its type, as written: string, Money[], \"open\" | \"paid\", Record<string, number>.")
        Property("names", \.names).description("The types of the file its type names, each by the words that say it.")
        Property("limits", \.limits).description("The least and the most it may be, or be long, as written: ≥ 1 ≤ 100.")
        Property("default", \.default).description("What it is where it's left out, as written: 1000.")
        Property("summary", \.summary).description("What it's for, in a line.")
        Property("modifiers", \.modifiers).description("Words written before its name: readonly.")
        Property("note", \.note).description("A line of words among the fields, and no field: the first says what the type is.")
        Property("diff", \.diff).description("What is to become of it: added, removed or modified; none for one that stays as it is.")
        Property("was", \.was).description("What its line said before it was modified, as written.")
    }
    public var id: PartID
    public var name: String
    public var optional: Bool
    public var type: String
    public var names: [TypeRef]
    public var limits: String
    public var `default`: String?
    public var summary: String
    public var modifiers: String
    public var note: String?
    /// What is to become of it, and what its line said before.
    public var diff: Diff?
    public var was: String?

    public init(id: PartID = PartID(), name: String, optional: Bool = false, type: String = "", names: [TypeRef] = [], limits: String = "",
                default: String? = nil, summary: String = "", modifiers: String = "", note: String? = nil, diff: Diff? = nil, was: String? = nil) {
        self.id = id
        self.name = name
        self.optional = optional
        self.type = type
        self.names = names
        self.limits = limits
        self.default = `default`
        self.summary = summary
        self.modifiers = modifiers
        self.note = note
        self.diff = diff
        self.was = was
    }

    public init() { self.init(name: "") }
}

/// The types its type names, which a copy renames.
extension TypeField: ShapeNaming {}

extension TypeField {
    /// Whether it's a line of words, and no field.
    public var isNote: Bool { note != nil }
    /// Whether it says what the type is another name for: `= Cat | Dog`.
    public var isAlias: Bool { note == nil && name.isEmpty }
    /// Whether it's a value the type may be: `"open"`, `404`.
    public var isValue: Bool {
        guard note == nil, type.isEmpty, !optional, limits.isEmpty, `default` == nil, modifiers.isEmpty, let first = name.first else { return false }
        return first == "\"" ? name.count > 1 && name.last == "\"" && !name.contains("\".") : (first.isNumber || first == "-") && Double(name) != nil
    }
    /// Whether it's a field: named, and none of the others.
    public var isField: Bool { !isNote && !isAlias && !isValue }
}
