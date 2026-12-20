import AppKit
import Canvas
import LineRows
import TextEditing

// A table's lines as they're written: its columns' and, under them, its rules' (`unique (job_id, number)`, `check (total >= 0)`).
// A line is a rule's where its words say one (`RuleGrammar.kind(of:)`), wherever it is typed, so a rule is written as SQL writes
// it among the columns, and the model puts it with the rules.

/// A row of a table being written: a column's, or a rule's.
public enum TableLine: Equatable, Sendable {
    case column(ColumnLine)
    case rule(TableRule)

    /// Its id, the table's own.
    public var id: PartID {
        switch self {
        case .column(let line): line.column.id
        case .rule(let rule): rule.id
        }
    }

    /// The column its line says, nil for a rule's; set, the line is that column's.
    public var column: ColumnLine? {
        get { if case .column(let line) = self { line } else { nil } }
        set { if let newValue { self = .column(newValue) } }
    }

    public var rule: TableRule? { if case .rule(let rule) = self { rule } else { nil } }
}

/// Its column's, or its rule's.
extension TableLine: Diffed {
    public var diff: Diff? {
        get {
            switch self {
            case .column(let line): line.column.diff
            case .rule(let rule): rule.diff
            }
        }
        set {
            switch self {
            case .column(var line):
                line.column.diff = newValue
                self = .column(line)
            case .rule(var rule):
                rule.diff = newValue
                self = .rule(rule)
            }
        }
    }

    public var was: String? {
        get {
            switch self {
            case .column(let line): line.column.was
            case .rule(let rule): rule.was
            }
        }
        set {
            switch self {
            case .column(var line):
                line.column.was = newValue
                self = .column(line)
            case .rule(var rule):
                rule.was = newValue
                self = .rule(rule)
            }
        }
    }

    public var said: String {
        switch self {
        case .column(let line): line.column.said
        case .rule(let rule): rule.said
        }
    }

    /// Its key too, which its column doesn't say.
    public func saysTheSame(as other: TableLine) -> Bool { said == other.said && column?.key == other.column?.key }
}

/// A table's line as it reads: a column's line as `ColumnLineGrammar` reads it, or a rule's, which is all grey code, as it is at
/// rest. In a rule's brackets it offers the table's columns, and while a line has only a rule's first word (`unique `, `check `)
/// it offers no type.
struct TableLineGrammar: LineGrammar {
    typealias Row = TableLine

    private let columns = ColumnLineGrammar()

    func read(_ line: LineText, id: PartID, in context: LineContext) -> LineReading<TableLine> {
        if let text = RuleGrammar.written(line.string) {
            let whole = NSRange(location: 0, length: (line.string as NSString).length)
            return LineReading(row: .rule(TableRule(id: id, text: text)), spans: [LineSpan(whole, .keyword)])
        }
        let reading = columns.read(line, id: id, in: context)
        return LineReading(row: reading.row.map(TableLine.column), spans: reading.spans, mark: reading.mark)
    }

    func print(_ row: TableLine, in context: LineContext) -> LineText {
        switch row {
        case .column(let line): columns.print(line, in: context)
        case .rule(let rule): LineText(rule.text)
        }
    }

    func offers(at caret: Int, in line: LineText, reading: LineReading<TableLine>, context: LineContext) -> LineOffers? {
        if RuleGrammar.kind(of: line.string) != nil { return columnOffers(at: caret, in: line.string, context) }
        guard !RuleGrammar.isBegun((line.string as NSString).substring(to: caret)) else { return nil }
        return columns.offers(at: caret, in: line, reading: LineReading(row: reading.row?.column, spans: reading.spans, mark: reading.mark), context: context)
    }

    /// Where a column's name goes in a rule, the table's columns, each with its type; in a unique or a key, those it doesn't name yet.
    private func columnOffers(at caret: Int, in line: String, _ context: LineContext) -> LineOffers? {
        guard let slot = RuleGrammar.slot(in: line, at: caret),
              let table = context.editor.shape(inFile: context.shape)?.typed(as: DatabaseTable.self)?.props else { return nil }
        let text = line as NSString
        var typed = text.substring(with: NSRange(location: slot.location, length: caret - slot.location)), anchor: Int?
        // The quote a name opens with is none of what's typed of it.
        if let quote = typed.first, quote == "\"" || quote == "`" {
            typed.removeFirst()
            anchor = slot.location
        }
        var said: [String] = []
        if let kind = RuleGrammar.kind(of: line), kind == .unique || kind == .primaryKey {
            said = RuleGrammar.columns(in: text.replacingCharacters(in: slot, with: ""), among: table.columns.map(\.name))
        }
        let items = table.columns.filter { !$0.name.isEmpty && !said.contains($0.name) }.map { column in
            LineOffer(CaretCompletion(label: column.name, detail: column.type, insert: RuleGrammar.written(column: column.name)))
        }
        return items.isEmpty ? nil : LineOffers(range: slot, query: typed, items: items, anchor: anchor)
    }

    /// A rule pasted over several lines is one.
    func lines(fromPasted text: String) -> [String] { RuleGrammar.joined(columns.lines(fromPasted: text)) }

    var substitutions: [LineSubstitution] { columns.substitutions }

    /// A rule's `->` is SQL's own operator.
    func substitutes(in line: String) -> Bool { RuleGrammar.kind(of: line) == nil }

    func spoken(_ row: TableLine, in context: LineContext) -> String {
        switch row {
        case .column(let line): columns.spoken(line, in: context)
        case .rule(let rule): rule.text
        }
    }
}
