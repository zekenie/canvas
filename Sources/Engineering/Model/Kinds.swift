import Canvas
import CanvasRPC
import CoreGraphics
import Foundation

// The engineering kit's kinds as they're kept: a table and a database. A database is complete at version 0; a table is at
// version 2, since it keeps its rules (`TableRule`) beside its columns and each column's type is its words. A table stores its
// width (the frame's) and lays its height out from its rows, so a fold is a layout input and writes nothing; a database is a
// region, as a frame is.

/// A database table: its columns, in order, and its rules, which are of the table as a whole. Its name is Titles' (`title`).
/// Only its frame's width is its own: its height is laid out from its rows (`TableDefinition`, a `LaidOutBox`), and kept in
/// step where a script makes one.
public struct DatabaseTable: BoxShapeProps {
    public static let kind: ShapeKind = "table"
    /// Append only. The count is the version boards record.
    public static let migrations = [
        // It keeps its rules: a member that's new, so a table saved before it has none, as it showed none.
        PropsMigration("rules"),
        // A column's type was its words and the enum they named, when the kit had enums: it is its words.
        PropsMigration("a column's type is its words") { props in
            guard case .array(let columns) = props["columns"] else { return }
            props["columns"] = .array(columns.map { column in
                guard case .object(var members) = column, let words = members["type"]?.objectValue?["words"] else { return column }
                members["type"] = words
                return .object(members)
            })
        },
    ]
    public static let properties = Properties<DatabaseTable>(title: "Table") {
        Property("frame", \.frame).required()
        Property("columns", \.columns).description("Its columns, in order.")
        Property("rules", \.rules).description("Its rules: unique over several columns, check, exclude.")
    }
    public var frame: CGRect
    public var columns: [Column]
    /// What its rows as a whole must be, under its columns: `unique (job_id, number)`, `check (total >= 0)`.
    public var rules: [TableRule]

    public init(frame: CGRect = .zero, columns: [Column] = [], rules: [TableRule] = []) {
        self.frame = frame
        self.columns = columns
        self.rules = rules
    }

    public init() { self.init(frame: .zero) }

    /// What a new table holds: one column, `id uuid pk`.
    public static func starter() -> DatabaseTable {
        DatabaseTable(columns: [Column(name: "id", type: "uuid", primaryKey: true)])
    }
}

/// One column of a table: a row, with an id of the table's own that a copy keeps.
public struct Column: SchemaDefined, Hashable, Sendable {
    public static let properties = Properties<Column>(definition: "column", readsAs: "name") {
        Property("id", \.id).required()
        Property("name", \.name).description("What it's called.")
        Property("type", \.type).description("Its type, as written.")
        Property("nullable", \.nullable).description("It may hold null (`null`, a `?` after its type).")
        Property("unique", \.unique).description("No two rows hold one value (`unique`).")
        Property("primaryKey", \.primaryKey).description("Part of the table's primary key (`pk`).")
        Property("default", \.default).description("What a row holds when none is given (`default now()`), as written.")
        Property("onDelete", \.onDelete).description("What a key from it does when the row it names is deleted, as written (cascade, restrict, set null).")
        Property("onUpdate", \.onUpdate).description("What a key from it does when the row it names changes its key, as written.")
        Property("unread", \.unread).description("Words its line held that no part of a column reads, kept as written.")
    }
    public var id: PartID
    public var name: String
    public var type: String
    public var nullable: Bool
    public var unique: Bool
    public var primaryKey: Bool
    public var `default`: String?
    public var onDelete: String?
    public var onUpdate: String?
    public var unread: String

    public init(id: PartID = PartID(), name: String, type: String, nullable: Bool = false, unique: Bool = false, primaryKey: Bool = false,
                default: String? = nil, onDelete: String? = nil, onUpdate: String? = nil, unread: String = "") {
        self.id = id
        self.name = name
        self.type = type
        self.nullable = nullable
        self.unique = unique
        self.primaryKey = primaryKey
        self.default = `default`
        self.onDelete = onDelete
        self.onUpdate = onUpdate
        self.unread = unread
    }

    public init() { self.init(name: "", type: "") }
}

/// One rule of a table: a row under its columns, with an id of the table's own that a copy keeps. Its words are SQL's, as the
/// rule grammar writes them (`RuleGrammar`), and name columns by their names: a column renamed or taken out is followed in
/// them as the change is made.
public struct TableRule: SchemaDefined, Hashable, Sendable {
    public static let properties = Properties<TableRule>(definition: "table-rule", readsAs: "text") {
        Property("id", \.id).required()
        Property("text", \.text).description("The rule as SQL writes it: unique (a, b), check (…), exclude …")
    }
    public var id: PartID
    public var text: String

    public init(id: PartID = PartID(), text: String) {
        self.id = id
        self.text = text
    }

    public init() { self.init(text: "") }
}

/// A type as its words say it, and the shape those words name once one matches (the type note a body, a response, an argument or
/// a return is): a name, not a binding, so it may be on any board, outlives its shape (its words stay) and a copy renames it, as a
/// reference's target is. Coded as `{"words": "Refund", "shape": "<uuid>"}`, the shape left out while it names none.
public struct TypeRef: Codable, Hashable, Sendable {
    /// As written: "Refund", "Order", "string".
    public var words: String
    /// The type note its words name, nil for a type nothing matches.
    public var shape: ShapeID?

    public init(_ words: String, shape: ShapeID? = nil) {
        self.words = words
        self.shape = shape
    }
}

extension TypeRef: SchemaDescribed {
    public static func schema(in definitions: inout SchemaDefinitions) -> JSONObject {
        definitions.reference("type-ref", of: Self.self) { _ in
            ["type": "object",
             "properties": ["words": ["type": "string"], "shape": ["type": "string", "format": "uuid"]],
             "required": ["words"],
             "additionalProperties": false,
             KindSchema.readsAsKeyword: "words",
             KindSchema.namedByKeyword: "shape",
             "description": "A type as written, and the type note its words name, if one matches."]
        }
    }
}

extension TypeRef: ShapeNaming {
    public func forEachNamedShape(_ body: (ShapeID) -> Void) { shape.map(body) }

    public func renamingShapes(_ rename: (ShapeID) -> ShapeID?) -> TypeRef {
        TypeRef(words, shape: shape.map { rename($0) ?? $0 })
    }
}

/// A database: a region of its board that holds tables, as a frame does (the core's containment). Its
/// props are only its frame; its name is Titles'.
public struct Database: BoxShapeProps {
    public static let kind: ShapeKind = "database"
    public static let properties = Properties<Database>(title: "Database") {
        Property("frame", \.frame).required()
    }
    public var frame: CGRect

    public init(frame: CGRect) { self.frame = frame }
    public init() { self.init(frame: .zero) }
}
