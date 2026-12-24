import Canvas
import CanvasRPC
import Draw
import Foundation
import Types

// `canvas draw`'s `fields:` for a type: lines in the field grammar, each marked as its sign says, or JSON items, joined onto what the type
// holds by name, so a statement names only what it changes, the fields it leaves out stay, and a run again is `unchanged`. A name in a
// field's type that is a type's of the file is bound to it. `schema:`, Types', says the same as JSON Schema: the type's fields are read
// from it (`TypeCardSchema`).

extension PluginRegistrar {
    /// The writer of a type's `fields:`.
    mutating func typeCardDraw() {
        drawValueWriter(for: "fields", describes: FieldWords.fieldLines, write: { value, context throws(DrawError) in
            try FieldWords.fields(written: value, context)
        }, notes: { FieldWords.marks(in: $0, held: $1) }, merge: { written, held in
            FieldWords.merged(written, onto: held)
        })
    }
}

/// What `canvas draw` says of a type.
enum FieldWords {
    static let fieldLines = "lines ([+ | - | ~] name[?] [Type] [≥ n] [≤ n] [= default] [// summary] | \"value\" | = Type | // words)"

    /// The fields a script wrote, each as the members it says of a field: a line's (what it doesn't say null, so a field written again without
    /// a default loses it; its summary left as it is unless the line says one), or a JSON item's as given, a name written as a whole line
    /// read as one. An id is given to each with none, and the types each names are bound.
    @MainActor
    static func fields(written value: JSONValue, _ context: DrawTextContext) throws(DrawError) -> JSONValue {
        var items: [[String: JSONValue]] = []
        switch value {
        case .string(let text): items = FieldGrammar.read(lines: text).map(said)
        case .array(let given):
            // Strings are lines, one after another, so `.city` is of the one above.
            if case let lines = given.compactMap(\.stringValue), lines.count == given.count {
                items = FieldGrammar.read(lines: lines.joined(separator: "\n")).map(said)
            } else {
                for item in given { items.append(try members(of: item)) }
            }
        default: return value
        }
        for index in items.indices where items[index]["names"] == nil || items[index]["names"] == .null {
            guard let type = items[index]["type"]?.stringValue else { continue }
            var names: [JSONValue] = []
            for name in Set(TypeExpression.names(in: type, known: try called(in: type, context)).map { (type as NSString).substring(with: $0) }).sorted() {
                guard let shape = try RowTypes.drawn(name, context) else { continue }
                names.append(.object(["words": .string(name), "shape": .string(shape.description)]))
            }
            items[index]["names"] = .array(names)
        }
        return .array(items.map(JSONValue.object))
    }

    /// The types of the file `type` names by a title no language's word is (`Order Line`, `order-line`), the longest where two start alike.
    @MainActor
    private static func called(in type: String, _ context: DrawTextContext) throws(DrawError) -> [String] {
        var found: [String] = []
        for run in type.split(whereSeparator: { !($0.isLetter || $0.isNumber || " _$-".contains($0)) }) {
            let words = run.split(separator: " ").map(String.init)
            var at = 0
            while at < words.count {
                var length = words.count - at
                while length > 0 {
                    let title = words[at..<(at + length)].joined(separator: " ")
                    if length > 1 || title.contains("-"), RowTypes.name(of: title) == title, try RowTypes.drawn(title, context) != nil {
                        found.append(title)
                        break
                    }
                    length -= 1
                }
                at += max(1, length)
            }
        }
        return found
    }

    /// What its signs say that likely isn't meant (`DiffLines.notes`).
    static func marks(in value: JSONValue, held: JSONValue?) -> [String] {
        let had = held.flatMap { try? $0.decode([TypeField].self) }.map(FieldGrammar.names(of:))
        guard case .string(let text) = value else { return [] }
        let rows = FieldGrammar.read(lines: text)
        return DiffLines.notes(DiffLines.lines(of: text), zip(FieldGrammar.names(of: rows), rows).map { WrittenRow($0, $1) }, had: had)
    }

    /// The members a line says of its field.
    private static func said(_ field: TypeField) -> [String: JSONValue] {
        var members = (try? JSONValue(encoding: field))?.objectValue ?? [:]
        if field.summary.isEmpty { members["summary"] = nil }
        members["names"] = nil
        for part in ["default", "note"] where members[part] == nil { members[part] = .null }
        return members.merging(DiffLines.members(of: field)) { $1 }
    }

    /// Fields as the JSON that writes each whole: what one doesn't say null, so it is taken out of the field it is joined onto.
    @MainActor
    static func whole(_ fields: [TypeField]) -> String {
        JSONValue.array(fields.map { field in
            var members = (try? JSONValue(encoding: field))?.objectValue ?? [:]
            for part in ["default", "note"] where members[part] == nil { members[part] = .null }
            return .object(members)
        }).compactText
    }

    /// The members a JSON item says: a string is a line.
    private static func members(of item: JSONValue) throws(DrawError) -> [String: JSONValue] {
        if case .string(let line) = item, let field = DiffLines.read(line, { FieldGrammar.read($0) }) { return said(field) }
        guard var members = DiffLines.unsigned(item, "name").objectValue else { throw refused(item) }
        if let line = members["name"]?.stringValue, let field = FieldGrammar.read(line), !field.type.isEmpty || field.optional || field.default != nil {
            members.merge(said(field).filter { $0.value != .null && $0.key != "id" }) { given, read in given.stringValue == line ? read : given }
        }
        // A default as the value it is.
        if let value = members["default"], value != .null, value.stringValue == nil { members["default"] = .string(value.compactText) }
        if members["id"] == nil { members["id"] = .string(PartID().description) }
        guard (try? JSONValue.object(members.filter { $0.value != .null }).decode(TypeField.self)) != nil else { throw refused(item) }
        return members
    }

    private static func refused(_ item: JSONValue) -> DrawError {
        DrawError("\(item.compactText) isn't a field it takes", reason: "invalid_value", hint: "a line: total number ≥ 0 = 0")
    }

    /// The fields `written` says joined onto `held`, by id or by name: the members one gives read over the field held (a null takes one
    /// out), the rest as they were; a new one after the one written before it.
    static func merged(_ written: JSONValue, onto held: JSONValue?) -> JSONValue {
        guard case .array(let items) = written else { return written }
        let held = held.flatMap { try? $0.decode([TypeField].self) } ?? [], given = items.compactMap(\.objectValue)
        var read = given.map { (try? JSONValue.object($0.filter { $0.value != .null }).decode(TypeField.self)) ?? TypeField() }
        let names = FieldGrammar.names(of: read), heldNames = FieldGrammar.names(of: held)
        var taken: Set<PartID> = [], matches: [TypeField?] = []
        for (index, row) in read.enumerated() {
            // The words that say what the type is are what was said of it.
            let match = held.first { $0.id == row.id }
                ?? held.indices.first { heldNames[$0] == names[index] && !taken.contains(held[$0].id) }.map { held[$0] }
                ?? (row.isNote && index == 0 ? held.first.flatMap { $0.isNote ? $0 : nil } : nil)
            if let match { taken.insert(match.id) }
            matches.append(match)
        }
        for (index, given) in given.enumerated() {
            var members = matches[index].flatMap { try? JSONValue(encoding: $0).objectValue } ?? [:]
            for (key, member) in given where matches[index] == nil || key != "id" { members[key] = member == .null ? nil : member }
            guard let row = try? JSONValue.object(members).decode(TypeField.self) else { continue }
            read[index] = DiffLines.marked(FieldGrammar.normalized(row), over: matches[index], by: given)
        }
        return (try? JSONValue(encoding: FieldGrammar.grouped(placed(read, matches, onto: held)))) ?? written
    }

    private static func placed(_ rows: [TypeField], _ matches: [TypeField?], onto held: [TypeField]) -> [TypeField] {
        var fields = held, after: PartID?
        for (index, row) in rows.enumerated() {
            if let match = matches[index], let at = fields.firstIndex(where: { $0.id == match.id }) {
                fields[at] = row
            } else {
                let next = matches[(index + 1)...].lazy.compactMap { $0?.id }.first
                let at = after.flatMap { id in fields.firstIndex { $0.id == id }.map { $0 + 1 } } ?? next.flatMap { id in fields.firstIndex { $0.id == id } } ?? (row.isNote && index == 0 ? 0 : fields.count)
                fields.insert(row, at: at)
            }
            after = row.id
        }
        return fields
    }
}
