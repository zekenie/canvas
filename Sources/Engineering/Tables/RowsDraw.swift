import Canvas
import CanvasRPC
import Connections
import Draw
import Foundation

// `canvas draw`'s words for a table's columns and an enum's values: each takes text, a row a line in its grammar
// (`columns: "id uuid pk\ncustomer_id uuid"`, `values: "pending\npaid"`), or the rows as JSON, and joins them onto what the
// shape holds by name (a column) or text (a value), so a statement names only what it changes, the rows it leaves out
// stay, and a script run again is `unchanged`. A column's type that names an enum of the file is bound to it. A line's key,
// `→ customers.id`, is an edge the value implies (`implies`), drawn as `edge "orders".customer_id -> "customers".id channel:
// foreign-key` on the statement's line, so the column keeps none of its words; a line without one leaves a key alone. A table's
// rules are a line each too (`rules: "unique (job_id, number)"`), joined by what they say, and as SQL writes them among the columns:
// a line of `columns:` that says one is `rules:`' (`elsewhere`).

/// What the writers say the text takes, which `canvas kinds` shows.
enum RowsDraw {
    static let columnLines = "lines (name type [null] [unique] [default …] [pk] [→ table.column])"
    static let ruleLines = "lines (unique (a, b), check (…), exclude …)"
    static let valueLines = "lines (a value each)"
    static let reason = "invalid_value"
    /// What a name two shapes answer to is refused as (draw's own, for every name).
    static let ambiguousReason = "ambiguous_title"

    /// The columns a script wrote, each as the object a column is coded as: its lines read (every member a line says, a
    /// `default` it doesn't give written null, so a restated column loses it), or its JSON items as they were given (an
    /// id given to each that has none, only the members it names, a `type` written as a string its words), each type that
    /// names an enum bound to it. A name
    /// two enums answer to is refused, not left unbound without a word.
    @MainActor
    static func columns(written value: JSONValue, _ context: DrawTextContext) throws(DrawError) -> JSONValue {
        var items: [[String: JSONValue]]
        switch value {
        case .string(let text):
            items = columnLines(in: text).compactMap { ColumnGrammar.read($0) }.map { column in
                var column = column
                // A key is its arrow, the edge the line implies: its words are no column's.
                if let key = ColumnGrammar.key(in: column.unread) { column.unread = key.rest }
                var members = (try? JSONValue(encoding: column))?.objectValue ?? [:]
                if members["default"] == nil { members["default"] = .null }
                return members
            }
        case .array(let given):
            items = try given.map { item throws(DrawError) in try decoded(item, as: Column.self).members }
        default: return value
        }
        // A type given as words alone is the file's enum of that name, when there is one.
        for index in items.indices {
            guard let type = items[index]["type"]?.objectValue, type["shape"] == nil, let words = type["words"]?.stringValue, !words.isEmpty,
                  let found = try enumNamed(words, context) else { continue }
            var bound = type
            bound["shape"] = (try? JSONValue(encoding: found)) ?? .null
            items[index]["type"] = .object(bound)
        }
        return .array(items.map(JSONValue.object))
    }

    /// The enum a column's type names, if it names one: a type of SQL's own and a name that isn't an enum's are none,
    /// but two enums of one name are refused, as any ambiguous name is.
    @MainActor
    private static func enumNamed(_ words: String, _ context: DrawTextContext) throws(DrawError) -> ShapeID? {
        do throws(DrawError) {
            return try context.shape(called: words, admitting: { $0.kind == DatabaseEnum.kind ? nil : "which isn't an enum" }).id
        } catch {
            guard error.reason == ambiguousReason else { return nil }
            throw error
        }
    }

    /// A block's lines, a rule written over several made one, without the comma each ends with where they come from SQL (`name text,`),
    /// which would be its type's.
    private static func lines(in text: String) -> [String] {
        RuleGrammar.joined(text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }).map { $0.hasSuffix(",") ? String($0.dropLast()) : $0 }
    }

    /// A block's lines that say a column: one SQL writes among them that isn't one (`foreign key (a) references b`) is said by `unread`.
    private static func columnLines(in text: String) -> [String] {
        lines(in: text).filter { ColumnGrammar.rule($0) == nil }
    }

    /// The columns' lines apart from those that say a rule the table keeps, which are `rules:`' to write.
    static func rulesApart(in text: String) -> DrawTextApart? {
        let lines = lines(in: text), rules = lines.filter { RuleGrammar.kind(of: $0) != nil }
        guard !rules.isEmpty else { return nil }
        return DrawTextApart(left: lines.filter { RuleGrammar.kind(of: $0) == nil }.joined(separator: "\n"), others: ["rules": rules.joined(separator: "\n")])
    }

    /// The rules a script wrote, its lines' or its JSON items', each the way a rule is written; what says no rule is refused.
    @MainActor
    static func rules(written value: JSONValue) throws(DrawError) -> JSONValue {
        func written(_ rule: TableRule) throws(DrawError) -> TableRule {
            if let text = RuleGrammar.written(rule.text) { return TableRule(id: rule.id, text: text) }
            let key = ColumnGrammar.rule(rule.text)?.first == "foreign"
            throw DrawError("\"\(rule.text)\" isn't a rule", reason: reason,
                            hint: key ? "a key is \(ColumnGrammar.arrow) table.column on its column's line, in columns:"
                                : "a rule is unique (a, b), check (…) or exclude …; a column goes in columns:")
        }
        let rules: [TableRule]
        switch value {
        case .string(let text): rules = try lines(in: text).filter { !$0.isEmpty }.map { line throws(DrawError) in try written(TableRule(text: line)) }
        case .array(let items): rules = try items.map { item throws(DrawError) in try written(decoded(item, as: TableRule.self).row) }
        default: return value
        }
        return (try? JSONValue(encoding: rules)) ?? value
    }

    /// JSON rules as the writer reads them: each the object a rule is kept as, or its words alone.
    static func readingRules(_ value: JSONValue) -> JSONValue {
        guard case .array(let items) = value else { return value }
        return .array(items.map { item in item.stringValue.map { .object(["text": .string($0)]) } ?? item })
    }

    /// The rules `written` says joined onto `held` by what each says, a new one whose id another has given one of its own.
    static func mergedRules(_ written: JSONValue, onto held: JSONValue?) -> JSONValue {
        guard var rules = try? written.decode([TableRule].self) else { return written }
        let held = held.flatMap { try? $0.decode([TableRule].self) } ?? []
        var taken = Set(held.map(\.id))
        for index in rules.indices where !taken.insert(rules[index].id).inserted { rules[index].id = PartID() }
        return (try? JSONValue(encoding: RuleGrammar.merge(rules, onto: held))) ?? written
    }

    /// What a block's lines leave unread, a sentence each, with what to write for it where there is something: what SQL writes among
    /// them that no column's line is, and the words of a column's line that nothing reads (a key's own aren't: it's an edge) and the
    /// column doesn't hold already, said when they were written.
    static func unread(in value: JSONValue, held: JSONValue?) -> [String] {
        guard case .string(let text) = value else { return [] }
        let held = held.flatMap { try? $0.decode([Column].self) } ?? []
        return lines(in: text).compactMap { line in
            if let rule = ColumnGrammar.rule(line) { return "\"\(line)\" isn't a column and isn't read\(hint(forRule: rule))" }
            guard var column = ColumnGrammar.read(line) else { return nil }
            let key = ColumnGrammar.key(in: column.unread)
            if let key { column.unread = key.rest }
            guard !column.unread.isEmpty, held.first(where: { $0.name == column.name })?.unread != column.unread else { return nil }
            let words = column.unread.lowercased().components(separatedBy: " ")
            let hint = if key == nil, words.contains(where: { ["references", "fk", ColumnGrammar.arrow].contains($0) }) {
                " (a key is \(ColumnGrammar.arrow) table.column)"
            } else if words.starts(with: ["on", "delete"]) || words.starts(with: ["on", "update"]) {
                " (a JSON item says it: onDelete, onUpdate)"
            } else if words.contains(where: { $0 == "check" || $0.hasPrefix("check(") }) {
                " (write check (…) on a line of its own)"
            } else {
                ""
            }
            return "\(column.name): \"\(column.unread)\" isn't read\(hint)"
        }
    }

    /// What says it instead: a key's line, or, for a rule left among the columns because `rules:` is written as JSON beside them, that.
    private static func hint(forRule words: [String]) -> String {
        switch words[0] {
        case "foreign": " (write \(ColumnGrammar.arrow) table.column on its column's line)"
        case "index", ColumnGrammar.key: ""
        default: " (write it in rules:, with the others)"
        }
    }

    /// The keys a script's lines say (`→ customers.id`), each the edge it implies from its column, on the `foreign-key` channel: to
    /// the column named, or, for a table alone (`→ customers`), its primary key's (a table the script can't find is the edge's to
    /// refuse). JSON items say none.
    @MainActor
    static func keys(written value: JSONValue, _ context: DrawTextContext) throws(DrawError) -> [DrawImpliedEdge] {
        guard case .string(let text) = value else { return [] }
        var edges: [DrawImpliedEdge] = []
        for column in columnLines(in: text).compactMap({ ColumnGrammar.read($0) }) {
            guard let key = ColumnGrammar.key(in: column.unread) else { continue }
            var row = key.column
            var held: DatabaseTable?
            if row == nil {
                do throws(DrawError) {
                    let found = try context.shape(called: key.table, admitting: { $0.kind == DatabaseTable.kind ? nil : "which isn't a table" })
                    held = context.service(KitNames.self)?.editor.shape(inFile: found.id)?.typed(as: DatabaseTable.self).map(\.props)
                } catch {
                    // Two tables of one name are refused, as any ambiguous name is; any other is a table the file doesn't have.
                    if error.reason == ambiguousReason { throw error }
                }
                row = held.flatMap { ColumnLineGrammar.primaryKey(of: $0)?.name }
            }
            guard let row else {
                let why = held == nil ? "and the file has no such table yet to take its primary key from" : "and it has no primary key"
                throw DrawError("\(column.name)'s \(key.written) names no column of \(key.table), \(why)", reason: reason,
                                hint: "write \(ColumnGrammar.arrow) \(ColumnGrammar.written(table: key.table, column: "id"))")
            }
            edges.append(DrawImpliedEdge(fromRow: column.name, to: key.table, toRow: row, attributes: [ChannelProperty.key.rawValue: ForeignKey.id.rawValue], replacesType: ForeignKey.id.rawValue))
        }
        return edges
    }

    /// JSON columns as the writer reads them, before their schema checks them: a `type` written as a string (`"type": "uuid"`),
    /// as an endpoint's body is, is the words of a type, `{"words": "uuid"}`.
    static func reading(_ value: JSONValue) -> JSONValue {
        guard case .array(let items) = value else { return value }
        return .array(items.map { item in
            guard case .object(var members) = item, let words = members["type"]?.stringValue else { return item }
            members["type"] = .object(["words": .string(words)])
            return .object(members)
        })
    }

    /// The values a script wrote: its lines read, or its JSON items.
    @MainActor
    static func values(written value: JSONValue) throws(DrawError) -> JSONValue {
        switch value {
        case .string(let text): return (try? JSONValue(encoding: EnumGrammar.read(lines: text))) ?? value
        case .array(let items): return (try? JSONValue(encoding: try items.map { item throws(DrawError) in try decoded(item, as: EnumValue.self).row })) ?? value
        default: return value
        }
    }

    /// The columns `written` says joined onto `held`: each item is read over the held column of its name, so a member it
    /// leaves out stays (a null puts one back to its default), then joined as the grammar joins (`ColumnGrammar.merge`: a new
    /// one after the column written before it, else before the first held column it writes after it, else last), except that an `onDelete` or `onUpdate` it gives is the column's. A
    /// new column whose id another holds, or another written one has, is given one of its own.
    static func mergedColumns(_ written: JSONValue, onto held: JSONValue?) -> JSONValue {
        guard case .array(let items) = written else { return written }
        var merged = held.flatMap { try? $0.decode([Column].self) } ?? []
        var previous: String?
        let names = items.map { $0.objectValue?["name"]?.stringValue ?? "" }
        for (index, item) in items.enumerated() {
            guard case .object(let given) = item else { continue }
            let old = merged.first { $0.name == given["name"]?.stringValue ?? "" }
            var members = old.flatMap { try? JSONValue(encoding: $0).objectValue } ?? [:]
            for (key, member) in given where key != "id" || member != .null { members[key] = member == .null ? nil : member }
            guard var column = try? JSONValue.object(members).decode(Column.self) else { continue }
            if old == nil, merged.contains(where: { $0.id == column.id }) { column.id = PartID() }
            merged = ColumnGrammar.merge([column], onto: merged, after: previous, later: Array(names[(index + 1)...]))
            previous = column.name
            guard let at = merged.firstIndex(where: { $0.name == column.name }) else { continue }
            if let onDelete = given["onDelete"] { merged[at].onDelete = onDelete.stringValue }
            if let onUpdate = given["onUpdate"] { merged[at].onUpdate = onUpdate.stringValue }
            // A column written with what its key does (Paste SQL's keyed column: its key is drawn with it) leaves no key's words
            // kept from a line before (`→ customers.id`, typed while customers wasn't there): the key says where it goes.
            if given["onDelete"] != nil || given["onUpdate"] != nil, given["unread"] == nil, let words = ColumnGrammar.key(in: merged[at].unread) {
                merged[at].unread = words.rest
            }
        }
        return (try? JSONValue(encoding: merged)) ?? written
    }

    /// The values `written` says joined onto `held` by text, a new value whose id another has given one of its own.
    static func mergedValues(_ written: JSONValue, onto held: JSONValue?) -> JSONValue {
        guard let values = try? written.decode([EnumValue].self) else { return written }
        var merged = held.flatMap { try? $0.decode([EnumValue].self) } ?? []
        var previous: String?
        for (index, var value) in values.enumerated() {
            if !merged.contains(where: { $0.text == value.text }), merged.contains(where: { $0.id == value.id }) { value.id = PartID() }
            merged = EnumGrammar.merge([value], onto: merged, after: previous, later: values[(index + 1)...].map(\.text))
            previous = value.text
        }
        return (try? JSONValue(encoding: merged)) ?? written
    }

    /// A row written as JSON: an id given where it has none, and the members as it gave them. It must read as a row.
    private static func decoded<Row: Decodable>(_ item: JSONValue, as _: Row.Type) throws(DrawError) -> (members: [String: JSONValue], row: Row) {
        var item = item
        if case .object(var members) = item, members["id"] == nil {
            members["id"] = .string(UUID().uuidString)
            item = .object(members)
        }
        do {
            return (item.objectValue ?? [:], try item.decode(Row.self))
        } catch {
            throw DrawError("\(item.compactText) isn't a row it takes", reason: reason)
        }
    }
}

extension PluginRegistrar {
    /// The writers of a table's `columns:` and `rules:` and an enum's `values:`.
    mutating func rowsDraw() {
        drawValueWriter(for: "columns", describes: RowsDraw.columnLines, reading: RowsDraw.reading, write: { value, context throws(DrawError) in
            try RowsDraw.columns(written: value, context)
        }, implies: { value, context throws(DrawError) in
            try RowsDraw.keys(written: value, context)
        }, notes: { RowsDraw.unread(in: $0, held: $1) }, elsewhere: { RowsDraw.rulesApart(in: $0) }, merge: { written, held in
            RowsDraw.mergedColumns(written, onto: held)
        })
        drawValueWriter(for: "rules", describes: RowsDraw.ruleLines, reading: RowsDraw.readingRules, write: { value, _ throws(DrawError) in
            try RowsDraw.rules(written: value)
        }, merge: { written, held in
            RowsDraw.mergedRules(written, onto: held)
        })
        drawValueWriter(for: "values", describes: RowsDraw.valueLines, write: { value, _ throws(DrawError) in
            try RowsDraw.values(written: value)
        }, merge: { written, held in
            RowsDraw.mergedValues(written, onto: held)
        })
    }
}
