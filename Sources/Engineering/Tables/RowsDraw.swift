import Canvas
import CanvasRPC
import Connections
import Draw
import Foundation

// `canvas draw`'s words for a table's columns: text, a column a line in the grammar (`columns: "id uuid pk\ncustomer_id
// uuid"`), marked as its sign says, or the columns as JSON, joined onto what the table holds by name, so a statement names only what it changes, the
// columns it leaves out stay, and a script run again is `unchanged`. A line's key, `→ customers.id`, is an edge the value
// implies (`implies`), drawn as `edge "orders".customer_id -> "customers".id channel: foreign-key` on the statement's line, so
// the column keeps none of its words; a line without one leaves a key alone. A table's rules are a line each too (`rules:
// "unique (job_id, number)"`), joined by what they say, and as SQL writes them among the columns: a line of `columns:` that
// says one is `rules:`' (`elsewhere`).

/// What the writers say the text takes, which `canvas kinds` shows.
enum RowsDraw {
    static let columnLines = "lines ([+ | - | ~] name type [null] [unique] [default …] [pk] [→ table.column])"
    static let ruleLines = "lines ([+ | - | ~] unique (a, b), check (…), exclude …)"
    static let reason = "invalid_value"
    /// What a name two shapes answer to is refused as (draw's own, for every name).
    static let ambiguousReason = "ambiguous_title"

    /// The columns a script wrote, each as the object a column is coded as: its lines read (every member a line says, a
    /// `default` it doesn't give written null, and a mark with no sign, so a restated column loses it), or its JSON items as they were given
    /// (an id given to each that has none, only the members it names).
    static func columns(written value: JSONValue) throws(DrawError) -> JSONValue {
        let items: [[String: JSONValue]]
        switch value {
        case .string(let text):
            items = written(in: text).map { line in
                var members = (try? JSONValue(encoding: line.column))?.objectValue ?? [:]
                if members["default"] == nil { members["default"] = .null }
                return members.merging(DiffLines.members(of: line)) { $1 }
            }
        case .array(let given):
            items = try given.map { item throws(DrawError) in try decoded(DiffLines.unsigned(item, "name"), as: Column.self).members }
        default: return value
        }
        return .array(items.map(JSONValue.object))
    }

    /// A line of a block: its words, and the mark its sign says.
    private typealias Line = (diff: Diff?, words: String)

    /// A block's lines, a rule written over several made one, without the comma each ends with where they come from SQL (`name text,`),
    /// which would be its type's.
    private static func lines(in text: String) -> [Line] {
        DiffLines.runs(of: text).flatMap { run in
            RuleGrammar.joined(run.text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
                .map { (run.diff, $0.hasSuffix(",") ? String($0.dropLast()) : $0) }
        }
    }

    /// A column as its line says it, with its key, which is no column's: the edge the line implies.
    private struct Written: Diffed {
        var column: Column
        var key: KeyWords?
        var diff: Diff? { get { column.diff } set { column.diff = newValue } }
        var was: String? { get { column.was } set { column.was = newValue } }
        var said: String { column.said }
        func saysTheSame(as other: Written) -> Bool { said == other.said && key?.written == other.key?.written }
    }

    /// The columns a block's lines say, marked as their signs say, one removed and one added of a name one column (`DiffLines.paired`): one
    /// SQL writes among them that isn't a column (`foreign key (a) references b`) is said by `unread`.
    private static func written(in text: String) -> [Written] {
        let columns = lines(in: text).filter { ColumnGrammar.rule($0.words) == nil }.compactMap { line -> Written? in
            guard var column = ColumnGrammar.read(line.words) else { return nil }
            let key = ColumnGrammar.key(in: column.unread)
            if let key { column.unread = key.rest }
            column.diff = line.diff
            return Written(column: column, key: key)
        }
        return DiffLines.paired(columns, names: columns.map(\.column.name))
    }

    /// The columns' lines apart from those that say a rule the table keeps, which are `rules:`' to write.
    static func rulesApart(in text: String) -> DrawTextApart? {
        let lines = lines(in: text), rules = lines.filter { RuleGrammar.kind(of: $0.words) != nil }
        guard !rules.isEmpty else { return nil }
        func joined(_ lines: [Line]) -> String { lines.map { DiffLines.written($0.words, $0.diff) }.joined(separator: "\n") }
        return DrawTextApart(left: joined(lines.filter { RuleGrammar.kind(of: $0.words) == nil }), others: ["rules": joined(rules)])
    }

    /// The rules a script wrote, its lines' or its JSON items', each the way a rule is written; what says no rule is refused. Each as the
    /// members it says of its rule: a line's, marked or not; an item's, the ones it gives.
    @MainActor
    static func rules(written value: JSONValue) throws(DrawError) -> JSONValue {
        func written(_ rule: TableRule) throws(DrawError) -> TableRule {
            if let text = RuleGrammar.written(rule.text) {
                var rule = rule
                rule.text = text
                return rule
            }
            let key = ColumnGrammar.rule(rule.text)?.first == "foreign"
            // `+unique (a, b)`, as a diff is written.
            let spaced = DiffLines.spaced(rule.text).flatMap { RuleGrammar.kind(of: DiffLines.apart($0).words) == nil ? nil : $0 }
            throw DrawError("\"\(rule.text)\" isn't a rule", reason: reason,
                            hint: spaced.map { "put a space after its sign: \($0)" } ?? (key ? "a key is \(ColumnGrammar.arrow) table.column on its column's line, in columns:"
                                : "a rule is unique (a, b), check (…) or exclude …; a column goes in columns:"))
        }
        func object(_ rule: TableRule) -> [String: JSONValue] { (try? JSONValue(encoding: rule))?.objectValue ?? [:] }
        switch value {
        case .string(let text):
            let rules = try lines(in: text).filter { !$0.words.isEmpty }.map { line throws(DrawError) in try written(TableRule(text: line.words, diff: line.diff)) }
            return .array(DiffLines.paired(rules, names: rules.map { RuleGrammar.name(of: $0.text) }).map { .object(object($0).merging(DiffLines.members(of: $0)) { $1 }) })
        case .array(let items):
            return .array(try items.map { item throws(DrawError) in
                let item = item.stringValue.map { .object(["text": .string($0)]) } ?? item
                let (members, rule) = try decoded(DiffLines.unsigned(item, "text"), as: TableRule.self)
                return .object(members.merging(object(try written(rule))) { given, now in now })
            })
        default: return value
        }
    }

    /// JSON rules as the writer reads them: each the object a rule is kept as, or its words alone.
    static func readingRules(_ value: JSONValue) -> JSONValue {
        guard case .array(let items) = value else { return value }
        return .array(items.map { item in item.stringValue.map { .object(["text": .string($0)]) } ?? item })
    }

    /// The rules `written` says joined onto `held` as the grammar joins (`RuleGrammar.merge`), a new one whose id another has given one
    /// of its own, each marked as its item says, where it does.
    static func mergedRules(_ written: JSONValue, onto held: JSONValue?) -> JSONValue {
        guard var rules = try? written.decode([TableRule].self) else { return written }
        let held = held.flatMap { try? $0.decode([TableRule].self) } ?? [], items = written.arrayValue?.compactMap(\.objectValue) ?? []
        var taken = Set(held.map(\.id))
        for index in rules.indices {
            if !taken.insert(rules[index].id).inserted { rules[index].id = PartID() }
            // One removed is what is there, whatever values it lists.
            let name = RuleGrammar.name(of: rules[index].text)
            if rules[index].diff == .removed, let one = held.first(where: { RuleGrammar.name(of: $0.text) == name }) { rules[index].text = one.text }
        }
        var merged = RuleGrammar.merge(rules, onto: held)
        for (rule, given) in zip(rules, items) where given["diff"] != nil || given["was"] != nil {
            guard let at = merged.firstIndex(where: { RuleGrammar.folded($0.text) == RuleGrammar.folded(rule.text) }) else { continue }
            let one = held.first { $0.id == merged[at].id }
            var now = merged[at]
            if given["diff"] != nil { now.diff = rule.diff }
            now.was = given["was"] != nil ? rule.was : one?.was
            merged[at] = DiffLines.marked(now, over: one, by: given)
        }
        return (try? JSONValue(encoding: merged)) ?? written
    }

    /// What the signs of a script's columns, and of its rules, say that likely isn't meant (`DiffLines.notes`).
    static func columnMarks(in value: JSONValue, held: JSONValue?) -> [String] {
        let had = held.flatMap { try? $0.decode([Column].self) }?.map(\.name)
        switch value {
        case .string(let text):
            return DiffLines.notes(DiffLines.lines(of: text), written(in: text).map { WrittenRow($0.column.name, $0) }, had: had)
        case .array(let items):
            let rows = items.map { DiffLines.unsigned($0, "name") }.map { WrittenRow($0.objectValue?["name"]?.stringValue ?? "", item: $0) }
            return DiffLines.notes(items.map { $0.objectValue?["name"]?.stringValue ?? "" }, rows, had: had)
        default: return []
        }
    }

    static func ruleMarks(in value: JSONValue, held: JSONValue?) -> [String] {
        let had = held.flatMap { try? $0.decode([TableRule].self) }?.map(\.text)
        let rules: [TableRule] = switch value {
        case .string(let text): lines(in: text).map { TableRule(text: $0.words, diff: $0.diff) }
        case .array(let items): items.compactMap { item in
            let item = DiffLines.unsigned(item.stringValue.map { .object(["text": .string($0)]) } ?? item, "text").objectValue ?? [:]
            return item["text"]?.stringValue.map { TableRule(text: $0, diff: item["diff"]?.stringValue.flatMap(Diff.init(rawValue:)), was: item["was"]?.stringValue) }
        }
        default: []
        }
        // Each by what tells it from the others of its table, but said as it's written; `unique (email)` is its column's own mark, which the
        // table's rules don't say.
        let known = Set((had ?? []).map(RuleGrammar.name(of:)))
        let paired = DiffLines.paired(rules, names: rules.map { RuleGrammar.name(of: $0.text) }).filter { !RuleGrammar.isMark($0.text) }
        return DiffLines.notes([], paired.filter { !known.contains(RuleGrammar.name(of: $0.text)) }.map { WrittenRow(RuleGrammar.written($0.text) ?? $0.text, $0) }, had: had)
    }

    /// What a block's lines leave unread, a sentence each, with what to write for it where there is something: what SQL writes among
    /// them that no column's line is, and the words of a column's line that nothing reads (a key's own aren't: it's an edge) and the
    /// column doesn't hold already, said when they were written.
    static func unread(in value: JSONValue, held: JSONValue?) -> [String] {
        guard case .string(let text) = value else { return [] }
        let held = held.flatMap { try? $0.decode([Column].self) } ?? []
        return lines(in: text).map(\.words).compactMap { line in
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
        for (column, key) in written(in: text).compactMap({ line in line.key.map { (line.column, $0) } }) {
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

    /// The columns `written` says joined onto `held`: each item is read over the held column of its name, so a member it leaves
    /// out stays (a null puts one back to its default), then joined as the grammar joins (`ColumnGrammar.merge`: a new one
    /// after the column written before it, else before the first held column it writes after it, else last), except that an
    /// `onDelete` or `onUpdate` it gives is the column's. A new column whose id another holds, or another written one has, is
    /// given one of its own.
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
            column = DiffLines.marked(column, over: old, by: given)
            if old == nil, merged.contains(where: { $0.id == column.id }) { column.id = PartID() }
            merged = ColumnGrammar.merge([column], onto: merged, after: previous, later: Array(names[(index + 1)...]))
            previous = column.name
            guard let at = merged.firstIndex(where: { $0.name == column.name }), column.diff != .removed || given["diff"] == nil else { continue }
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
    /// The writers of a table's `columns:` and `rules:`.
    mutating func rowsDraw() {
        drawValueWriter(for: "columns", describes: RowsDraw.columnLines, write: { value, _ throws(DrawError) in
            try RowsDraw.columns(written: value)
        }, implies: { value, context throws(DrawError) in
            try RowsDraw.keys(written: value, context)
        }, notes: { RowsDraw.unread(in: $0, held: $1) + RowsDraw.columnMarks(in: $0, held: $1) }, elsewhere: { RowsDraw.rulesApart(in: $0) }, merge: { written, held in
            RowsDraw.mergedColumns(written, onto: held)
        })
        drawValueWriter(for: "rules", describes: RowsDraw.ruleLines, reading: RowsDraw.readingRules, write: { value, _ throws(DrawError) in
            try RowsDraw.rules(written: value)
        }, notes: { RowsDraw.ruleMarks(in: $0, held: $1) }, merge: { written, held in
            RowsDraw.mergedRules(written, onto: held)
        })
    }
}
