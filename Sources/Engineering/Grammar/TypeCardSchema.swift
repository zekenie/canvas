import Canvas
import Foundation
import Titles
import Types

// A type card's rows as the JSON Schema its shape holds, and a schema as rows. The two are kept saying one thing by a rule of the kind's
// (`keep`, Canvas's `keepsPropsInStep`), whoever writes either: a line typed, a script's `fields:`, the Schema tab's text, an OpenAPI
// document's. What a schema says and no row does (a pattern, an example, a formula) stays where it is while its field does; what a row
// says and no schema can (a line of words among the fields) stays in its place among them. Pure.

public enum TypeCardSchema {
    // MARK: Rows to a schema

    /// `held` saying what `rows` do. `before` are the rows it said, so a field renamed keeps what only the schema says of it.
    public static func written(_ rows: [TypeField], before: [TypeField] = [], onto held: SchemaValue?) -> SchemaValue {
        var root = held?.isObject == true ? held! : .object([])
        switch Said(rows) {
        case .fields(let fields):
            if reading(of: root) != .fields { root = replacing(in: root, with: []) }
            let olds = Dictionary(before.lazy.filter(\.isField).map { ($0.id, FieldNames.path(of: $0.name)) }, uniquingKeysWith: { first, _ in first })
            root = object(nodes(of: fields), onto: root, Held(root: root, olds: olds))
        // What says the same already is left as it is written (`enum` of one, a `type` beside it).
        case .values(let values) where reading(of: root) == .values && root["enum"]?.elements?.map(TypeExpression.literal) == values.map(\.name): break
        case .alias(let row) where reading(of: root) == .alias && agrees(row, root): break
        case .values(let values):
            // Its default, which no row of values says, stays.
            root = saying(TypeExpression.members(of: values.map(\.name).joined(separator: " | "), names: [])
                + (root.members ?? []).filter { $0.key == "default" && reading(of: root) == .values }, in: root)
        case .alias(let row):
            root = saying(statement(of: row), in: root)
        }
        return saying("description", rows.first?.note.flatMap { $0.isEmpty ? nil : $0 }, in: root)
    }

    /// What the rows of a type make it.
    private enum Said {
        case fields([TypeField]), values([TypeField]), alias(TypeField)

        init(_ rows: [TypeField]) {
            let fields = rows.filter(\.isField)
            if !fields.isEmpty { self = .fields(fields); return }
            let values = rows.filter(\.isValue)
            if !values.isEmpty { self = .values(values); return }
            if let alias = rows.first(where: { $0.isAlias && !$0.type.isEmpty }) { self = .alias(alias); return }
            self = .fields([])
        }
    }

    /// A key of an object, the row that says it, and its own fields.
    private final class Node {
        let key: String
        var row: TypeField?
        var fields: [Node] = []
        init(_ key: String) { self.key = key }
    }

    /// Rows as the fields of fields they are, by their names, wherever each is. A name said twice is its first row's.
    private static func nodes(of rows: [TypeField]) -> [Node] {
        let root = Node("")
        for row in rows {
            var node = root
            for key in FieldNames.path(of: row.name) {
                if let next = node.fields.first(where: { $0.key == key }) { node = next; continue }
                let next = Node(key)
                node.fields.append(next)
                node = next
            }
            if node !== root, node.row == nil { node.row = row }
        }
        return root.fields.filter { SchemaDirectives.isField($0.key) }
    }

    /// What a field's schema was, found by where its row's name was before.
    private struct Held {
        let root: SchemaValue
        let olds: [PartID: [String]]

        func schema(of node: Node, at path: [String]) -> SchemaValue? {
            if let row = node.row, let old = olds[row.id] { return TypeCardSchema.property(old, of: root) }
            return TypeCardSchema.property(path, of: root)
        }
    }

    private static func property(_ path: [String], of root: SchemaValue) -> SchemaValue? {
        var at = root
        for key in path {
            guard let next = holder(at)["properties"]?[key] else { return nil }
            at = next
        }
        return at
    }

    private static func object(_ nodes: [Node], onto held: SchemaValue, _ helds: Held, at path: [String] = []) -> SchemaValue {
        let was = held["properties"]?.members ?? []
        var properties: [SchemaMember] = nodes.map { node in
            SchemaMember(key: node.key, value: property(node, onto: helds.schema(of: node, at: path + [node.key]), helds, at: path + [node.key]))
        }
        // What is no field (`$title`, `$color`) stays before the field it was before.
        for (index, member) in was.enumerated() where !SchemaDirectives.isField(member.key) {
            let next = was[(index + 1)...].lazy.compactMap { after in properties.firstIndex { $0.key == after.key } }.first
            properties.insert(member, at: next ?? properties.count)
        }
        let needed = nodes.filter { $0.row.map { !$0.optional } ?? false }.map(\.key), listed = held["required"]?.elements?.compactMap(\.string) ?? []
        let required = listed.filter(needed.contains) + needed.filter { !listed.contains($0) }
        var members = held.members ?? []
        if held["$ref"] == nil, held["type"] == nil, held["allOf"] == nil { members.insert(SchemaMember(key: "type", value: .string("object")), at: 0) }
        let object = setting("properties", to: .object(properties), in: .object(members))
        return setting("required", to: required.isEmpty ? nil : .array(required.map(SchemaValue.string)), in: object)
    }

    /// The schema of one field: what it was, where that says what its row does; else that with what says a type said again.
    private static func property(_ node: Node, onto held: SchemaValue?, _ helds: Held, at path: [String]) -> SchemaValue {
        let row = node.row ?? TypeField(name: node.key, type: "object")
        let held = held?.isObject == true ? held! : .object([])
        var schema: SchemaValue
        if node.fields.isEmpty {
            schema = agrees(row, held) ? held : replacing(in: held, with: statement(of: row))
        } else {
            let bare = withoutFields(held)
            schema = agrees(row, bare) ? held : replacing(in: held, with: statement(of: row))
            // Its fields go in what holds them, over what that said of each.
            let inner = object(node.fields, onto: setting("required", to: holder(held)["required"], in: setting("properties", to: holder(held)["properties"], in: holder(schema))),
                               helds, at: path)
            schema = schema["type"]?.string == "array" ? setting("items", to: inner, in: schema) : inner
        }
        guard node.row != nil else { return schema }
        if summary(of: schema) != row.summary { schema = saying("description", row.summary.isEmpty ? nil : row.summary, in: schema) }
        return schema
    }

    /// What holds an object's fields: the object, or what each of a list is.
    private static func holder(_ schema: SchemaValue) -> SchemaValue {
        schema["type"]?.string == "array" || schema["type"] == nil && schema["items"] != nil ? schema["items"] ?? .object([]) : schema
    }

    private static func hasFields(_ schema: SchemaValue) -> Bool {
        holder(schema)["properties"]?.members?.contains { SchemaDirectives.isField($0.key) } == true
    }

    /// `schema` as its own row says it, its fields left to theirs.
    private static func withoutFields(_ schema: SchemaValue) -> SchemaValue {
        guard hasFields(schema) else { return schema }
        var inner = setting("required", to: nil, in: setting("properties", to: nil, in: holder(schema)))
        if inner["type"] == nil, inner["$ref"] == nil, inner["allOf"] == nil { inner = .object([SchemaMember(key: "type", value: .string("object"))] + (inner.members ?? [])) }
        return holder(schema) == schema ? inner : setting("items", to: inner, in: schema)
    }

    // MARK: What a row says of a type

    /// The members a row's type, limits and default are.
    static func statement(of row: TypeField) -> [SchemaMember] {
        var members = TypeExpression.members(of: row.type, names: row.names)
        let type = members.first { $0.key == "type" }.flatMap { $0.value.string ?? $0.value.elements?.first?.string }
        for (key, number) in limits(row.limits, of: type) { members.append(SchemaMember(key: key, value: .number(number))) }
        if let words = row.default, let value = value(words, of: type ?? (members.contains { $0.key == "enum" || $0.key == "const" } ? "string" : nil)) {
            members.append(SchemaMember(key: "default", value: value))
        }
        if row.modifiers.split(separator: " ").contains("readonly") { members.append(SchemaMember(key: "readOnly", value: .bool(true))) }
        return members
    }

    /// The keys a type's least and most are said by, by the type they are of.
    private static let limitKeys: [String: [String: String]] = [
        "number": ["≥": "minimum", "≤": "maximum", ">": "exclusiveMinimum", "<": "exclusiveMaximum"],
        "integer": ["≥": "minimum", "≤": "maximum", ">": "exclusiveMinimum", "<": "exclusiveMaximum"],
        "string": ["≥": "minLength", "≤": "maxLength"],
        "array": ["≥": "minItems", "≤": "maxItems"],
    ]

    private static func limits(_ words: String, of type: String?) -> [(key: String, number: Double)] {
        guard !words.isEmpty, let keys = type.flatMap({ limitKeys[$0] }) else { return [] }
        let words = words.split(separator: " ")
        return words.indices.dropLast().compactMap { at in
            guard let key = keys[String(words[at])], let number = Double(words[at + 1].replacingOccurrences(of: "_", with: "")) else { return nil }
            return (key, number)
        }
    }

    private static func limits(of schema: SchemaValue) -> String {
        let type = schema["type"]?.string ?? schema["type"]?.elements?.first?.string
        guard let keys = type.flatMap({ limitKeys[$0] }) else { return "" }
        return ["≥", ">", "<", "≤"].compactMap { mark in keys[mark].flatMap { schema[$0]?.number }.map { "\(mark) \(SchemaValue.number($0).pretty)" } }.joined(separator: " ")
    }

    /// A default's words as the value they say; nil for one no JSON is (`now()`).
    private static func value(_ words: String, of type: String?) -> SchemaValue? {
        let words = words.trimmingCharacters(in: .whitespaces)
        if words.count > 1, "'`".contains(words.first!), words.last == words.first { return .string(String(words.dropFirst().dropLast())) }
        if let node = try? JSONReader.read(words) { return SchemaValue(node) }
        switch words {
        case "True": return .bool(true)
        case "False": return .bool(false)
        case "None", "nil", "undefined": return .null
        default: return type == "string" && FieldNames.isPlain(words) ? .string(words) : nil
        }
    }

    private static let typeKeys: Set<String> = [
        "type", "format", "$ref", "enum", "const", "anyOf", "oneOf", "allOf", "items", "prefixItems", "uniqueItems", "additionalProperties", "properties", "required",
        "minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum", "minLength", "maxLength", "minItems", "maxItems", "default", "readOnly",
    ]

    /// The members of a schema that say its type: a comment too, where nothing else does (a type no schema knows).
    private static func said(_ schema: SchemaValue) -> [SchemaMember] {
        let members = schema.members ?? [], said = members.filter { typeKeys.contains($0.key) }
        return said.contains { $0.key != "default" && $0.key != "readOnly" } ? said : said + members.filter { $0.key == "$comment" }
    }

    /// Whether `schema` says what `row` does of its type, whatever else it says.
    private static func agrees(_ row: TypeField, _ schema: SchemaValue) -> Bool {
        let statement = SchemaValue.object(statement(of: row))
        if isSame(statement, .object(said(schema))) { return true }
        var read = TypeField(name: row.name)
        say(schema, in: &read) { _ in "Type" }
        return isSame(statement, .object(Self.statement(of: read)))
    }

    /// The same whatever order an object's members are in.
    private static func isSame(_ a: SchemaValue, _ b: SchemaValue) -> Bool {
        switch (a, b) {
        case (.object(let a), .object(let b)): a.count == b.count && a.allSatisfy { member in b.first { $0.key == member.key }.map { isSame(member.value, $0.value) } ?? false }
        case (.array(let a), .array(let b)): a.count == b.count && zip(a, b).allSatisfy(isSame)
        default: a == b
        }
    }

    /// `schema` with what says its type taken out, and `members` where that was.
    private static func replacing(in schema: SchemaValue, with members: [SchemaMember]) -> SchemaValue {
        let gone = Set(said(schema).map(\.key)), held = schema.members ?? []
        let at = held.firstIndex { gone.contains($0.key) } ?? 0
        var kept = held.filter { !gone.contains($0.key) }
        let place = held[..<min(at, held.count)].filter { !gone.contains($0.key) }.count
        kept.insert(contentsOf: members, at: place)
        return .object(kept)
    }

    /// A type that isn't its fields, saying `members`: as it was where it did, what is no field in it (`$color`) kept.
    private static func saying(_ members: [SchemaMember], in root: SchemaValue) -> SchemaValue {
        let directives = root["properties"]?.members?.filter { !SchemaDirectives.isField($0.key) } ?? []
        let bare = setting("properties", to: nil, in: root)
        let said = isSame(.object(members), .object(Self.said(bare))) ? bare : replacing(in: bare, with: members)
        return directives.isEmpty ? said : setting("properties", to: .object(directives), in: said)
    }

    /// `schema` with `key` saying `value`, in its place or last; without it for none.
    private static func setting(_ key: String, to value: SchemaValue?, in schema: SchemaValue) -> SchemaValue {
        var members = schema.members ?? []
        if let at = members.firstIndex(where: { $0.key == key }) {
            if let value { members[at].value = value } else { members.remove(at: at) }
        } else if let value {
            members.append(SchemaMember(key: key, value: value))
        }
        return .object(members)
    }

    private static func saying(_ key: String, _ words: String?, in schema: SchemaValue) -> SchemaValue {
        if let words, line(schema[key]?.string) == words { return schema }
        return setting(key, to: words.map(SchemaValue.string), in: schema)
    }

    /// Words as a line says them.
    private static func line(_ words: String?) -> String {
        guard let words else { return "" }
        return words.contains(where: \.isNewline) ? words.split(whereSeparator: \.isWhitespace).joined(separator: " ") : words.trimmingCharacters(in: .whitespaces)
    }

    private static func summary(of schema: SchemaValue) -> String { line(schema["description"]?.string) }

    // MARK: A schema to rows

    private enum Reading { case fields, values, alias }

    private static func reading(of root: SchemaValue) -> Reading {
        if hasFields(root), holder(root) == root { return .fields }
        // A row says a string or a number; with any other among them (`null`), they are one line.
        if let values = root["enum"]?.elements, !values.isEmpty, values.allSatisfy({ $0.string != nil || $0.number != nil }) { return .values }
        let said = said(root).filter { $0.key != "properties" && $0.key != "required" }
        if said.isEmpty || said.count == 1 && said[0].key == "type" && said[0].value.string == "object" { return .fields }
        // What an object may hold besides its fields is no other type's name.
        if root["type"]?.string == "object", root["additionalProperties"]?.isObject != true, root["allOf"] == nil, root["anyOf"] == nil, root["oneOf"] == nil { return .fields }
        return .alias
    }

    /// The rows `schema` says, each joined to the one of `held` it is: its id, its mark and, where they say the same, its words.
    /// `naming` says what a type is called.
    public static func rows(of schema: SchemaValue, held: [TypeField] = [], naming: (ShapeID) -> String?) -> [TypeField] {
        var rows: [TypeField] = []
        let words = summary(of: schema)
        if !words.isEmpty {
            var note = held.first(where: \.isNote).flatMap { $0 == held.first ? $0 : nil } ?? TypeField(name: "")
            note.note = words
            rows.append(note)
        }
        switch reading(of: schema) {
        case .fields:
            let fields = Dictionary(held.filter(\.isField).map { (FieldNames.path(of: $0.name), $0) }, uniquingKeysWith: { first, _ in first })
            read(schema, under: [], fields, naming, into: &rows)
        case .values:
            for value in schema["enum"]?.elements ?? [] {
                let name = TypeExpression.literal(value)
                rows.append(held.first { $0.isValue && $0.name == name } ?? TypeField(name: name))
            }
        case .alias:
            var row = held.first(where: \.isAlias) ?? TypeField(name: "")
            if !agrees(row, schema) { say(schema, in: &row, naming) }
            rows.append(row)
        }
        return keepingUnsaid(of: held, in: rows)
    }

    private static func read(_ object: SchemaValue, under path: [String], _ held: [[String]: TypeField], _ naming: (ShapeID) -> String?, into rows: inout [TypeField]) {
        let properties = object["properties"]?.members?.filter { SchemaDirectives.isField($0.key) } ?? []
        let required = Set(object["required"]?.elements?.compactMap(\.string) ?? [])
        // One name gone and one come, in its place, is the field renamed.
        let was = held.keys.filter { $0.count == path.count + 1 && $0.starts(with: path) }
        let new = properties.filter { held[path + [$0.key]] == nil }, gone = was.filter { key in !properties.contains { $0.key == key.last } }
        let renamed = new.count == 1 && gone.count == 1 && was.count == properties.count ? (key: new[0].key, row: held[gone[0]]!) : nil
        for member in properties {
            let at = path + [member.key], schema = member.value, known = held[at] ?? (renamed?.key == member.key ? renamed?.row : nil)
            var row = known ?? TypeField(name: "")
            row.name = FieldNames.written(at)
            row.optional = !required.contains(member.key)
            row.summary = summary(of: schema)
            // One whose fields its row says itself (`{ city: string }`) has none of their own.
            let isWhole = known != nil && !held.keys.contains { FieldNames.isUnder($0, at) } && agrees(row, schema)
            let isOpen = hasFields(schema) && !isWhole, own = isOpen ? withoutFields(schema) : schema
            if !agrees(row, own) { say(own, in: &row, naming) }
            // A name in quotes, or a number, with nothing after it is a value.
            if row.type.isEmpty, row.isValue { row.type = "unknown" }
            rows.append(row)
            if isOpen { read(holder(schema), under: at, held, naming, into: &rows) }
        }
    }

    /// Writes what `schema` says of its type in a row.
    private static func say(_ schema: SchemaValue, in row: inout TypeField, _ naming: (ShapeID) -> String?) {
        let said = said(schema).filter { $0.key != "default" && $0.key != "readOnly" }
        (row.type, row.names) = said.isEmpty ? ("", []) : TypeExpression.words(of: schema, naming: naming)
        row.limits = limits(of: schema)
        row.default = schema["default"].map(TypeExpression.literal)
        let others = row.modifiers.split(separator: " ").filter { $0 != "readonly" }.map(String.init)
        row.modifiers = ((schema["readOnly"]?.bool == true ? ["readonly"] : []) + others).joined(separator: " ")
    }

    /// `rows` with those of `held` that no schema says each back after the row it followed: words among the fields, a second field of a name,
    /// and a value or another name among fields, while there are any.
    private static func keepingUnsaid(of held: [TypeField], in rows: [TypeField]) -> [TypeField] {
        var rows = rows, seen: Set<[String]> = []
        let keepsOthers = held.contains(where: \.isField) && rows.contains(where: \.isField), saidAlready = Set(rows.map(\.id))
        for (index, row) in held.enumerated() {
            let isSaid = if row.isField {
                seen.insert(FieldNames.path(of: row.name)).inserted && SchemaDirectives.isField(row.name)
            } else if row.isNote {
                index == 0
            } else {
                !keepsOthers && !(row.isAlias && row.type.isEmpty)
            }
            guard !isSaid, !saidAlready.contains(row.id) else { continue }
            let above = held[..<index].reversed().lazy.compactMap { row in rows.firstIndex { $0.id == row.id } }.first
            rows.insert(row, at: above.map { $0 + 1 } ?? 0)
        }
        return rows
    }

    // MARK: Kept in step

    /// The kind's rule: whichever of the two a write changed says the other; both, the rows do. A shape put in with one alone has the
    /// other made from it, and a text that isn't JSON yet (the Schema tab, mid-word) leaves the rows as they are.
    @MainActor
    static func keep(_ before: AnyShapeRecord?, _ record: inout AnyShapeRecord, _ shape: (ShapeID) -> AnyShapeRecord?) {
        guard let fields = record.typed(as: TypeCard.self)?.props.fields else { return }
        let was = before?.typed(as: TypeCard.self)?.props.fields, text = record[TypeSchemaProperty.self]?.text, wasText = before?[TypeSchemaProperty.self]?.text
        let schema = { text.flatMap { try? JSONReader.read($0) }.map(SchemaValue.init) }
        if fields != was ?? [] || text == nil {
            let grouped = FieldGrammar.grouped(fields)
            if grouped != fields { record.modify(as: TypeCard.self) { $0.props.fields = grouped } }
            let held = schema(), said = written(grouped, before: was ?? [], onto: held)
            if said != held { record[TypeSchemaProperty.self] = SchemaText(said.pretty) }
        } else if text != wasText, let schema = schema(), schema.isObject {
            let rows = rows(of: schema, held: fields) { shape($0)?[TitleProperty.self] }
            if rows != fields { record.modify(as: TypeCard.self) { $0.props.fields = rows } }
        }
    }
}
