import AppKit
import Canvas
import LineRows
import Palette
import TextEditing

// The signs as a card's lines are typed (`DiffLines` reads them): any grammar of the kit's with the sign its lines may start with, and
// what every card written as lines does with its rows' marks, in one place each, so a method's, an endpoint's, a column's and a rule's
// are one thing.

/// A grammar whose lines may start with a sign: the sign in the row's margin, in its mark's ink, the words after it as `words` reads
/// them, a line through a removed one's.
struct DiffGrammar<Words: LineGrammar>: LineGrammar where Words.Row: Diffed {
    let words: Words

    init(_ words: Words) { self.words = words }

    func read(_ line: LineText, id: PartID, in context: LineContext) -> LineReading<Words.Row> {
        guard let sign = DiffLines.sign(of: line.string) else { return words.read(line, id: id, in: context) }
        var reading = words.read(line.dropping(sign.length), id: id, in: context)
        reading.row?.diff = sign.diff
        reading.spans = reading.spans.map { $0.moved(by: sign.length) }
        if sign.diff == .removed, let struck = Self.struck(reading.spans) { reading.spans.append(LineSpan(struck, .struck(NSColor(DiffStyle.ink(.removed))))) }
        reading.margin = LineMargin(length: sign.length, ink: NSColor(DiffStyle.ink(sign.diff)))
        return reading
    }

    /// What of a removed line has a line through it: its words, past the chip it may start with.
    private static func struck(_ spans: [LineSpan]) -> NSRange? {
        let words = spans.filter { span in
            switch span.look {
            case .chip, .spacing: false
            default: span.range.length > 0
            }
        }.map(\.range)
        return words.first.map { words.reduce($0, NSUnionRange) }
    }

    func print(_ row: Words.Row, in context: LineContext) -> LineText {
        let line = words.print(row, in: context)
        return row.diff.map { line.after($0.sign + " ") } ?? line
    }

    func offers(at caret: Int, in line: LineText, reading: LineReading<Words.Row>, context: LineContext) -> LineOffers? {
        guard let sign = DiffLines.sign(of: line.string) else { return words.offers(at: caret, in: line, reading: reading, context: context) }
        // A sign just put before words that are there says only what is to become of them: nothing is being written to offer for.
        guard caret > sign.length || caret == sign.length && (line.string as NSString).length == sign.length else { return nil }
        let said = LineReading(row: reading.row, spans: reading.spans.map { $0.moved(by: -sign.length) }, mark: reading.mark)
        return words.offers(at: caret - sign.length, in: line.dropping(sign.length), reading: said, context: context)?.moved(by: sign.length)
    }

    func lines(fromPasted text: String) -> [String] {
        DiffLines.runs(of: text).flatMap { run in words.lines(fromPasted: run.text).map { DiffLines.written($0, run.diff) } }
    }

    /// A sign typed where a line's words start takes the place of the one before it.
    var substitutions: [LineSubstitution] {
        words.substitutions + Diff.allCases.flatMap { was in Diff.allCases.map { LineSubstitution("\(was.sign) \($0.sign) ", becomes: "\($0.sign) ", atStart: true) } }
    }

    func substitutes(in line: String) -> Bool { words.substitutes(in: DiffLines.apart(line).words) }

    /// "create, takes order, reason, modified, was create(order)".
    func spoken(_ row: Words.Row, in context: LineContext) -> String {
        [words.spoken(row, in: context), DiffStyle.spoken(row)].compactMap(\.self).joined(separator: ", ")
    }
}

/// A card of the kit's written as lines, whose rows say what is to become of them: what each such kind's `LineModel` does of it.
@MainActor
protocol DiffedLines: LineModel where Row: Diffed {
    /// What tells each of `rows` from the others of its card: its name. A line of a diff is about the row with its name.
    func names(of rows: [Row]) -> [String]
    /// The rows of a pasted diff its card hasn't, those of `read` at `indices`, as rows pasted alone would say themselves.
    func standing(_ indices: [Int], of read: [Row]) -> [Row]
    /// A row of a pasted diff joined onto the one of its name, as a typed line is onto its row (`merged`).
    func joined(_ read: Row, onto held: Row) -> Row
    /// A modified row as it was before, its mark off (Discard Changes). By default its old line, read and joined onto it.
    func asItWas(_ row: Row, in context: LineContext) -> Row
}

extension DiffedLines {
    func standing(_ indices: [Int], of read: [Row]) -> [Row] { indices.map { read[$0] } }
    func joined(_ read: Row, onto held: Row) -> Row { merged(read, onto: held) }
    func asItWas(_ row: Row, in context: LineContext) -> Row { readAsItWas(row, in: context) }

    func roomUnder(_ row: Row) -> CGFloat { DiffStyle.roomUnder(row) }

    /// A fold hides what stays as it is.
    func staysShown(_ row: Row) -> Bool { row.diff != nil }

    /// A typed line that says what its row did changes its mark alone, whatever the types it names were called when it was written; one
    /// that says otherwise keeps what it said as it was shown.
    func merged(_ read: Row, onto held: Row, in context: LineContext) -> Row {
        let grammar = grammar(for: role(of: held)), context = LineContext(editor: context.editor, shape: context.shape, row: id(of: held))
        func words(_ row: Row) -> String { grammar.print(row.marked(nil), in: context).string }
        let was = words(held)
        guard words(read) != was else { return held.diff == read.diff ? held : held.marked(read.diff) }
        var row = merged(read, onto: held)
        if row.diff == .modified { row.was = held.was ?? was }
        return row
    }

    /// `row` saying what it said before it was modified, its mark off: what's under its line, read as the line it was, and joined onto it as a
    /// typed line is. As it is, its mark off, where nothing is there or it reads as no row.
    func readAsItWas(_ row: Row, in context: LineContext) -> Row {
        guard row.diff == .modified, let was = row.was, let read = grammar(for: role(of: row)).read(LineText(was), id: id(of: row), in: context).row else { return row.marked(nil) }
        return merged(read.marked(nil), onto: row).marked(nil)
    }

    /// `change` as it's made: a row modified keeps what its line said, whichever way it's written over (its line, its card, its
    /// method's menu).
    func keepingWas(_ change: LineChange<Row>, in rows: [Row]) -> LineChange<Row> {
        guard case .change(let from, let to) = change, let held = rows.first(where: { id(of: $0) == id(of: from) }) else { return change }
        return .change(from: from, to: to.written(over: held))
    }

    /// A pasted diff is about the rows its lines name: one the card has takes its line's mark (and, changed or new, what it says), one
    /// it hasn't is put in marked, and a line the diff leaves as it was, whose row is there, is nothing to do. A block without a sign is
    /// rows pasted.
    func placing(read made: [Row], at index: Int, among rows: [Row]) -> [LineChange<Row>] {
        guard made.contains(where: { $0.diff != nil }) else { return placing(pasted: made, at: index, among: rows) }
        let read = DiffLines.paired(made, names: names(of: made)), held = names(of: rows)
        var changes: [LineChange<Row>] = [], new: [Int] = [], taken: Set<Int> = []
        for (offset, name) in names(of: read).enumerated() {
            guard let at = rows.indices.first(where: { held[$0] == name && !taken.contains($0) }) else { new.append(offset); continue }
            taken.insert(at)
            let row = read[offset]
            switch row.diff {
            case nil: continue
            // What's removed is what is there, whatever its line says besides its name.
            case .removed: changes.append(.change(from: rows[at], to: rows[at].marked(.removed)))
            case .added, .modified: changes.append(.change(from: rows[at], to: joined(row, onto: rows[at])))
            }
        }
        return new.isEmpty ? changes : changes + placing(pasted: standing(new, of: read), at: index, among: rows)
    }

    /// The lines of a row's card that say what is to become of it: its mark, one of the three or none, and, while it's modified, what it
    /// said before.
    var markLines: [LineCardLine<Row>] {
        [.choice(DiffStyle.markLine, options: [DiffStyle.unmarkedOption] + Diff.allCases.map(\.rawValue), get: \.diff?.rawValue,
                 set: { row, option in row = row.marked(Diff(rawValue: option)) }),
         .field(DiffStyle.wasWord, grammar: WordsGrammar(code: true), get: { row, _ in row.was }, set: { row, was, _ in row.was = was }).shown { $0.diff == .modified }]
    }

    /// The step of a row whose mark alone changed ("Mark as Added", "Clear Mark"); nil for any other change.
    func markStep(_ from: Row, _ to: Row) -> String? {
        guard from.diff != to.diff, from.marked(to.diff) == to else { return nil }
        return DiffStyle.step(to.diff)
    }
}
