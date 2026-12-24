import AppKit
import Canvas
import Connections
import LineRows
import Palette
import TextEditing
import Types

// A type's fields written as lines (LineRows): `copies? number ≤ 5 = 3`, one line a field, as `FieldGrammar` reads them. As a line
// reads: the name in ink, its type grey, a type of the file in the ink type names are in and a value in values'. What fits at the caret,
// where a type goes: the types every language has, the file's, and "New type X" for a name that looks like one of the person's own. A
// field of a field is typed by its own name, where it stands (`city`); a new one is where a line is opened among them, or after a dot
// (`.city`). A commit joins the line onto the field, so its summary, which only the card shows, stays.

/// A field as a line reads.
struct FieldLineGrammar: LineGrammar {
    typealias Row = TypeField

    func read(_ line: LineText, id: PartID, in context: LineContext) -> LineReading<TypeField> {
        let editor = context.editor, scan = FieldGrammar.scan(line.string, id: id)
        guard var field = scan.field else { return LineReading(row: nil) }
        var spans: [LineSpan] = []
        for word in scan.words {
            switch word.role {
            case .name: spans.append(LineSpan(word.range, field.isValue ? Self.literal : .code))
            case .modifier, .optional, .mark, .limits, .summary, .note: spans.append(LineSpan(word.range, .keyword))
            case .default: spans.append(LineSpan(word.range, .code))
            case .type:
                spans.append(LineSpan(word.range, .keyword))
                for range in TypeExpression.literals(in: word.text) { spans.append(LineSpan(range.moved(by: word.range.location), Self.literal)) }
                field.names = names(in: word, of: line, context)
                for ref in named(field.names, in: word.text) {
                    guard let types = editor.types else { continue }
                    spans.append(LineSpan(ref.range.moved(by: word.range.location), .tinted(NSColor(RowTypes.typeLook(of: ref.shape, in: types).swatch.ink.light))))
                }
            }
        }
        // By its whole name, where it is a field of a field.
        if let parent = parent(of: context) { field = FieldGrammar.under(parent, field) }
        return LineReading(row: field, spans: spans)
    }

    private static let literal = LineLook.tinted(NSColor(RGB(hex: TypeCardStyle.literalInk)))

    /// A type's declaration copied from code is the fields in it.
    func lines(fromPasted text: String) -> [String] { FieldGrammar.lines(ofBlock: text) }

    /// The types of the file a type's words name: what each run stands for, where the line carries one; else the one called so nearest.
    private func names(in word: FieldGrammar.Word, of line: LineText, _ context: LineContext) -> [TypeRef] {
        guard let types = context.editor.types else { return [] }
        let text = word.text as NSString
        // A name of several words is found where the line carries it, or the file has it.
        let carried = line.references.filter { $0.range.location >= word.range.location && NSMaxRange($0.range) <= NSMaxRange(word.range) }
            .map { text.substring(with: $0.range.moved(by: -word.range.location)) }
        let spaced = text.range(of: " ").location == NSNotFound ? [] : types.types.compactMap { types.name(of: $0) }.filter { $0.contains(" ") && word.text.contains($0) }
        var found: [TypeRef] = []
        for range in TypeExpression.names(in: word.text, known: carried + spaced) {
            let said = text.substring(with: range)
            guard let shape = RowTypes.bound(said, at: range.moved(by: word.range.location), in: line, near: context.shape, context.editor) else { continue }
            if !found.contains(where: { $0.words == said }) { found.append(TypeRef(said, shape: shape)) }
        }
        return found
    }

    private func named(_ names: [TypeRef], in words: String) -> [(range: NSRange, shape: ShapeID)] {
        TypeExpression.names(in: words, known: names.map(\.words)).compactMap { range in
            let said = (words as NSString).substring(with: range)
            return names.first { $0.words == said }?.shape.map { (range, $0) }
        }
    }

    /// The field the line's row is a field of, by its name.
    private func parent(of context: LineContext) -> String? {
        guard let row = context.row, let fields = context.editor.document[context.shape]?.typed(as: TypeCard.self)?.props.fields,
              let at = fields.firstIndex(where: { $0.id == row }) else { return nil }
        return FieldGrammar.places(of: fields)[at].parent.map { fields[$0].name }
    }

    /// The line a field is printed as: by its own name where it stands under what it is a field of, a type its type names as it's called
    /// now, standing for it.
    func print(_ field: TypeField, in context: LineContext) -> LineText {
        var field = field
        let printed = FieldTypes.printed(field, types: context.editor.types)
        field.type = printed.words
        var name = field.name
        if field.isField, let parent = parent(of: context).map(FieldNames.path), case let path = FieldNames.path(of: name), FieldNames.isUnder(path, parent) {
            name = FieldNames.written(Array(path.dropFirst(parent.count)))
        }
        let string = FieldGrammar.print(field, name: name)
        guard !printed.names.isEmpty, let type = FieldGrammar.scan(string).words.first(where: { $0.role == .type }), type.text == printed.words else { return LineText(string) }
        return LineText(string, references: printed.names.map { LineReference(range: $0.range.moved(by: type.range.location), target: PartAddress($0.shape)) })
    }

    /// Where a type goes, what one may be: the types every language has, then the file's. In one being typed, the run the caret is in (`Ref`
    /// in `Array<Ref`); after a name and a space, all of them.
    func offers(at caret: Int, in line: LineText, reading: LineReading<TypeField>, context: LineContext) -> LineOffers? {
        let words = FieldGrammar.scan(line.string).words, text = line.string as NSString
        guard !words.contains(where: { $0.role == .note }), caret <= text.length else { return nil }
        if let word = words.first(where: { $0.role == .type && caret >= $0.range.location && caret <= NSMaxRange($0.range) }) {
            let run = TypeWords.run(at: caret - word.range.location, in: word.text)
            // Inside quotes a value is being written.
            guard !TypeExpression.literals(in: word.text).contains(where: { NSIntersectionRange($0, run).length > 0 || $0.location < caret - word.range.location && NSMaxRange($0) > caret - word.range.location })
            else { return nil }
            let range = run.moved(by: word.range.location)
            return offers(text.substring(with: NSRange(location: range.location, length: max(0, caret - range.location))), range: range, context)
        }
        guard caret > 0, caret == text.length, text.character(at: caret - 1) == 0x20, !words.contains(where: { [.type, .limits, .default, .summary].contains($0.role) }),
              let last = words.last, [.name, .optional, .mark].contains(last.role), reading.row?.isValue != true, reading.row?.default == nil else { return nil }
        return offers("", range: NSRange(location: caret, length: 0), context)
    }

    private func offers(_ typed: String, range: NSRange, _ context: LineContext) -> LineOffers {
        let words = Self.plain.map { LineOffer(CaretCompletion(label: $0, insert: $0)) }
        let types = RowTypes.offers(typed, range: range, making: .whenAsked, context)
        return LineOffers(range: range, query: typed, items: words + (types?.items ?? []))
    }

    /// The types offered by name.
    private static let plain = ["string", "number", "boolean", "integer", "object", "datetime", "date", "uuid", "unknown"]

    /// "copies, optional, number at most 5, 3 by default".
    func spoken(_ field: TypeField, in context: LineContext) -> String {
        if let note = field.note { return note }
        let type = FieldTypes.printed(field, types: context.editor.types).words
        if field.isAlias { return type }
        let limits = field.limits.replacingOccurrences(of: "≥", with: "at least").replacingOccurrences(of: "≤", with: "at most")
            .replacingOccurrences(of: ">", with: "over").replacingOccurrences(of: "<", with: "under")
        return [field.name, field.optional ? TypeCardStyle.optionalWord : "", [type, limits].filter { !$0.isEmpty }.joined(separator: " "),
                field.default.map { "\($0) by default" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension NSRange {
    fileprivate func moved(by offset: Int) -> NSRange { NSRange(location: location + offset, length: length) }
}

/// A type written as lines: its fields, their grammar, its steps, and a field's card.
struct TypeCardLines: DiffedLines {
    typealias Props = TypeCard
    typealias Row = TypeField

    var noun: LineNoun { LineNoun("field") }
    var style: LineStyle { FieldLooks.line }
    func rows(of props: TypeCard) -> [TypeField] { props.fields }
    func setRows(_ rows: [TypeField], in props: inout TypeCard) { props.fields = rows }
    func id(of row: TypeField) -> PartID { row.id }
    func role(of row: TypeField) -> LineRole { FieldLooks.field }
    func roleOfNewRow(at index: Int, in props: TypeCard) -> LineRole { FieldLooks.field }
    func grammar(for role: LineRole) -> any LineGrammar<TypeField> { DiffGrammar(FieldLineGrammar()) }
    func names(of rows: [TypeField]) -> [String] { FieldGrammar.names(of: rows) }
    func lineRect(_ line: Int, in frame: CGRect) -> CGRect { TypeCardRows.rowRect(line, in: frame) }
    var firstRowPlaceholder: String? { TypeCardStyle.firstField }
    var showsCardChevron: Bool { true }

    func renaming(_ row: TypeField, to id: PartID) -> TypeField {
        var row = row
        row.id = id
        return row
    }

    /// A field of a field is in under it, and a new line among those as far.
    func indent(at index: Int, of rows: [TypeField], isNew: Bool) -> CGFloat {
        guard rows.indices.contains(index) else { return 0 }
        let place = FieldGrammar.places(of: rows)[index]
        return CGFloat(place.depth) * TypeCardStyle.nestedInset
    }

    /// What its line doesn't say stays: its summary, and what it was.
    func merged(_ read: TypeField, onto held: TypeField) -> TypeField {
        var read = read
        read.id = held.id
        if read.summary.isEmpty { read.summary = held.summary }
        read.was = read.was ?? held.was
        return read.marked(read.diff)
    }

    /// One change made to the rows, each field of a field still under it: a field renamed takes its own along, one taken out takes them
    /// with it, one moved goes past another's; and one put in among them, or after a dot, is one of them.
    func applying(_ change: LineChange<TypeField>, to rows: inout [TypeField]) -> Bool {
        switch keepingWas(change, in: rows) {
        case .add(let added, let index):
            let at = min(max(0, index), rows.count), parent = FieldGrammar.parent(ofNewRowAt: at, in: rows)
            var placed = FieldGrammar.placed(added, after: at > 0 ? rows[..<at].last { $0.isField } : nil)
            if let parent { placed = zip(added, placed).map { $0.name.hasPrefix(".") ? $1 : FieldGrammar.under(parent, $1) } }
            rows.insert(contentsOf: placed, at: at)
        case .change(let from, var to):
            guard let at = rows.firstIndex(where: { $0.id == from.id }) else { return false }
            if to.name.hasPrefix(".") { to = FieldGrammar.placed([to], after: rows[..<at].last { $0.isField })[0] }
            if rows[at].isField, to.isField { rows = FieldGrammar.renamed(rows[at].name, to: to.name, in: rows) }
            rows[at] = to
        case .delete(let gone):
            rows = FieldGrammar.without(Set(gone.map(\.id)), of: rows)
        case .move(let row, let index):
            guard let at = rows.firstIndex(where: { $0.id == row.id }) else { return false }
            rows = FieldGrammar.moved(from: at, to: index, in: rows)
        }
        rows = FieldGrammar.grouped(rows)
        return true
    }

    /// Rows moved as wholes bring their own fields along, and a field of a field stays with the others.
    func reordering(_ moved: Set<PartID>, to index: Int, in rows: [TypeField]) -> [TypeField] {
        var rest = rows.filter { !moved.contains($0.id) }
        rest.insert(contentsOf: rows.filter { moved.contains($0.id) }, at: min(max(0, index), rest.count))
        return FieldGrammar.grouped(rest)
    }

    /// A field taken along takes its own.
    func carrying(_ wanted: Set<PartID>, from rows: [TypeField]) -> [TypeField] {
        let places = FieldGrammar.places(of: rows)
        var along: Set<Int> = []
        for index in rows.indices where wanted.contains(rows[index].id) || places[index].parent.map(along.contains) == true { along.insert(index) }
        return along.sorted().map { rows[$0] }
    }

    /// The fields of a field, taken out without it, are a type of their own: by their own names there.
    func takeOut(_ rows: [TypeField], from shape: ShapeRecord<TypeCard>) -> TypeCard {
        var props = shape.props
        let paths = rows.filter(\.isField).map { FieldNames.path(of: $0.name) }
        let shared = paths.first.map { first in first.dropLast().indices.prefix { at in paths.allSatisfy { $0.count > at + 1 && $0[at] == first[at] } }.count } ?? 0
        props.fields = shared == 0 ? rows : rows.map { row in
            guard row.isField else { return row }
            var row = row
            row.name = FieldNames.written(Array(FieldNames.path(of: row.name).dropFirst(shared)))
            return row
        }
        return props
    }

    var takeOutEditsTitle: Bool { true }

    /// What a fold keeps (⌃⌘↑): what must be there, as a table's keys are.
    func marked(_ shape: ShapeRecord<TypeCard>, in reading: LayoutReading) -> Set<PartID> { [] }

    func stepName(of change: LineChange<TypeField>) -> String {
        switch change {
        case .add(let rows, _): rows.count == 1 ? TypeCardStyle.addFieldStep : TypeCardStyle.pasteFieldsStep
        case .change(let from, let to): markStep(from, to) ?? (Self.onlyName(from, to) ? TypeCardStyle.renameFieldStep : TypeCardStyle.changeFieldStep)
        case .delete(let rows): rows.count == 1 ? TypeCardStyle.deleteFieldStep : TypeCardStyle.deleteFieldsStep
        case .move: TypeCardStyle.moveFieldStep
        }
    }

    private static func onlyName(_ was: TypeField, _ now: TypeField) -> Bool {
        var changed = was
        changed.name = now.name
        return was.name != now.name && FieldGrammar.written(changed) == FieldGrammar.written(now)
    }

    /// A field's card (⌘↓, or the "›" on its row): what it's for, in a line, and what is to become of it.
    func card(of row: TypeField, in context: LineContext) -> LineCard<TypeField>? {
        guard row.isField else { return nil }
        return LineCard(header: LineCardHeader(name: row.name), lines: [
            .field(RowStyle.summaryLine, grammar: WordsGrammar(), get: { row, _ in row.summary.isEmpty ? nil : row.summary }, set: { row, value, _ in row.summary = value ?? "" }),
        ] + markLines, width: RowStyle.cardWidth)
    }
}

/// How a type's lines look while typed: code, as at rest, so nothing moves as editing starts.
@MainActor
enum FieldLooks {
    static let field: LineRole = "field"
    static let line = LineStyle(font: KitStyle.codeFont, codeFont: KitStyle.codeFont, ink: NSColor(KitStyle.ink), secondaryInk: NSColor(KitStyle.secondaryInk),
                                textInset: TypeCardStyle.inset, trailingInset: KitStyle.trailingInset, gutterMiddle: TypeCardStyle.inset / 2, markSize: KitStyle.markSize)
        .signed
}

/// The kit's field grammar, for what reads a line as typing does (a test's corpus).
@MainActor
public enum EngineeringTypeLines {
    public static var fields: any LineGrammar<TypeField> { DiffGrammar(FieldLineGrammar()) }
}
