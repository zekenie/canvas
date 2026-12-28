import AppKit
import Canvas

// A row's card, as its kind gives it: what more a row holds than its line says (a column's on delete, an endpoint's
// responses), a line each, under a header that names the row. ⌘↓ in a row shows it, hung from the row (the Card part's view
// in a core card). The kind says what each line is: words typed in a grammar of its own (`field`), on or off (`toggle`), one
// of several (`choice`), or a list of lines (`list`, Return opening one below); each reads the row and writes it back, and a
// line left commits the row as a row's line does, one step the kind names by what changed. The card holds no step.

/// What heads a row's card: the row's name and its gutter's mark.
public struct LineCardHeader: Equatable {
    public var name: String
    public var mark: LineMark?

    public init(name: String, mark: LineMark? = nil) {
        self.name = name
        self.mark = mark
    }
}

/// A row's card: its header and its lines, in order.
@MainActor
public struct LineCard<Row> {
    public var header: LineCardHeader
    public var lines: [LineCardLine<Row>]
    /// How wide it is (view points), where the kind's values are longer than the usual card's (an endpoint's summary); nil for
    /// the usual.
    public var width: CGFloat?

    public init(header: LineCardHeader, lines: [LineCardLine<Row>], width: CGFloat? = nil) {
        self.header = header
        self.lines = lines
        self.width = width
    }
}

/// One line of a row's card: its label and what it holds of the row.
@MainActor
public struct LineCardLine<Row> {
    /// What it's called: "type", "on delete".
    public let label: String
    let kind: Kind
    /// Whether the card has it for a row (`shown(when:)`): by default for every one.
    private(set) var isShown: @MainActor (Row) -> Bool = { _ in true }

    /// The same, there only while the row asks for it (what a row was, while it's marked modified): the card gains and loses it as the
    /// row is written.
    public func shown(when isShown: @escaping @MainActor (Row) -> Bool) -> LineCardLine {
        var line = self
        line.isShown = isShown
        return line
    }

    /// Whether the row's own line says it already (an endpoint's method, before its path): a full page, whose heading is that line, has
    /// no line of its own for it (`inHeading()`).
    private(set) var isInHeading = false
    /// The line is the row itself, as its shape writes it: a full page's heading of the row (`LineForm`).
    var isLead = false

    /// The same, left out where the row's own line heads the form: a full page's, never the card's on the board.
    public func inHeading() -> LineCardLine {
        var line = self
        line.isInHeading = true
        return line
    }

    /// The line as the row itself (`isLead`).
    func leading() -> LineCardLine {
        var line = self
        line.isLead = true
        return line
    }

    /// The same, a full page's list saying what `listed` gives, where the group it's listed under says the rest (an endpoint's path
    /// after its header's prefix). For the line that heads a row (`LineModel.pageHeading(of:in:)`).
    public func listed(_ listed: @escaping @MainActor (Row, LineContext) -> LineText) -> LineCardLine {
        guard case .text(var text) = kind else { return self }
        text.listed = listed
        return with(.text(text))
    }

    /// The same, `placeholder` faint in it while nothing is typed there.
    public func placeholder(_ placeholder: String?) -> LineCardLine {
        guard case .text(var text) = kind else { return self }
        text.placeholder = placeholder
        return with(.text(text))
    }

    private func with(_ kind: Kind) -> LineCardLine {
        var line = LineCardLine(label: label, kind: kind)
        (line.isShown, line.isInHeading, line.isLead) = (isShown, isInHeading, isLead)
        return line
    }

    /// Whether it holds nothing of `row`: no words, off, or none picked.
    func isEmpty(_ row: Row, in context: LineContext) -> Bool {
        switch kind {
        case .text(let text): text.lines(row, context).allSatisfy { $0.string.isEmpty }
        case .toggle(let get, _): !get(row)
        case .choice(_, let get, _): get(row) == nil
        }
    }

    enum Kind {
        case text(LineCardText<Row>)
        case toggle(get: @MainActor (Row) -> Bool, set: @MainActor (inout Row, Bool) -> Void)
        case choice(options: [String], get: @MainActor (Row) -> String?, set: @MainActor (inout Row, String) -> Void)
    }

    /// Words typed in `grammar` (a type, a default), one line: `get` the value the row holds (nil: none, an empty line),
    /// `set` the row holding the line's value (nil for an empty line).
    public static func field<Grammar: LineGrammar>(_ label: String, grammar: Grammar,
                                                   get: @escaping @MainActor (Row, LineContext) -> Grammar.Row?,
                                                   set: @escaping @MainActor (inout Row, Grammar.Row?, LineContext) -> Void) -> LineCardLine {
        LineCardLine(label: label, kind: .text(LineCardText(grammar: grammar, isList: false,
                                                            get: { row, context in get(row, context).map { [$0] } ?? [] },
                                                            set: { row, values, context in set(&row, values.first, context) })))
    }

    /// On or off ("null"), said yes or no; Space toggles it.
    public static func toggle(_ label: String, get: @escaping @MainActor (Row) -> Bool, set: @escaping @MainActor (inout Row, Bool) -> Void) -> LineCardLine {
        LineCardLine(label: label, kind: .toggle(get: get, set: set))
    }

    /// One of `options` ("on delete": restrict, cascade…); Space opens them, the current checked. With none held (`get` nil), the
    /// first is shown, faint.
    public static func choice(_ label: String, options: [String], get: @escaping @MainActor (Row) -> String?,
                              set: @escaping @MainActor (inout Row, String) -> Void) -> LineCardLine {
        LineCardLine(label: label, kind: .choice(options: options, get: get, set: set))
    }

    /// Lines of what a row is joined to but doesn't hold (an endpoint's connections, each its arrow), each typed in `grammar`, as a
    /// list's are: `get` reads them, and `write` writes the lines' values itself, in a step of its own it names (the row isn't
    /// written), when a line of them is left changed; false refuses, and what was typed stays, as a row's refused line does. Along with
    /// the values the lines read, `write` is told how many lines had words and read to none (a name mistyped), so it can refuse to take
    /// a value out for words that merely don't read.
    public static func list<Grammar: LineGrammar>(_ label: String, grammar: Grammar,
                                                  get: @escaping @MainActor (Row, LineContext) -> [Grammar.Row],
                                                  writing write: @escaping @MainActor ([Grammar.Row], _ unreadLines: Int, Row, LineContext) -> Bool) -> LineCardLine {
        var text = LineCardText<Row>(grammar: grammar, isList: true, get: get, set: { _, _, _ in })
        text.writesApart = { lines, row, context in
            let readings = lines.map { grammar.read($0, id: context.row ?? PartID(), in: context).row }
            let unread = zip(lines, readings).filter { $0.1 == nil && !$0.0.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
            return write(readings.compactMap { $0 }, unread, row, context)
        }
        return LineCardLine(label: label, kind: .text(text))
    }

    /// Lines, each typed in `grammar` (an endpoint's responses): Return after one opens another below it, a line left empty
    /// goes. `get` the values the row holds, in order; `set` the row holding the lines' values.
    public static func list<Grammar: LineGrammar>(_ label: String, grammar: Grammar,
                                                  get: @escaping @MainActor (Row, LineContext) -> [Grammar.Row],
                                                  set: @escaping @MainActor (inout Row, [Grammar.Row], LineContext) -> Void) -> LineCardLine {
        LineCardLine(label: label, kind: .text(LineCardText(grammar: grammar, isList: true, get: get, set: set)))
    }
}

/// A card's line of words, erased from its grammar: the lines the row holds printed, how a line reads (its looks and mark),
/// what fits at the caret, and the row written back from its lines.
@MainActor
struct LineCardText<Row> {
    /// Several lines (a list), or one.
    let isList: Bool
    /// The lines the row holds, printed.
    let lines: @MainActor (Row, LineContext) -> [LineText]
    /// How a line reads: its spans and mark.
    let look: @MainActor (LineText, LineContext) -> (spans: [LineSpan], mark: LineMark?)
    /// What fits at the caret in a line.
    let offers: @MainActor (Int, LineText, LineContext) -> LineOffers?
    /// Whether a line holds nothing the grammar reads as a value (a blank one): a write takes it out.
    let isEmpty: @MainActor (LineText, LineContext) -> Bool
    /// The row holding what `lines` say: empty lines are none.
    let write: @MainActor ([LineText], Row, LineContext) -> Row
    let substitutions: [LineSubstitution]
    /// For lines of what a row doesn't hold (`list(_:grammar:get:writing:)`): writes them in a step of its own; nil for lines the row
    /// holds, written as the row is.
    var writesApart: (@MainActor ([LineText], Row, LineContext) -> Bool)?
    /// What a full page's list says of the row, where that is less than its heading; nil for the same.
    var listed: (@MainActor (Row, LineContext) -> LineText)?
    /// What it says, faint, while nothing is typed in it.
    var placeholder: String?

    /// A line already erased from its grammar (a kind's fixed line, a row's own).
    init(lines: @escaping @MainActor (Row, LineContext) -> [LineText], look: @escaping @MainActor (LineText, LineContext) -> (spans: [LineSpan], mark: LineMark?),
         offers: @escaping @MainActor (Int, LineText, LineContext) -> LineOffers?, write: @escaping @MainActor (LineText, Row, LineContext) -> Row,
         substitutions: [LineSubstitution]) {
        isList = false
        self.lines = lines
        self.look = look
        self.offers = offers
        isEmpty = { line, _ in line.string.trimmingCharacters(in: .whitespaces).isEmpty }
        self.write = { lines, row, context in write(lines.first ?? LineText(""), row, context) }
        self.substitutions = substitutions
    }

    init<Grammar: LineGrammar>(grammar: Grammar, isList: Bool, get: @escaping @MainActor (Row, LineContext) -> [Grammar.Row],
                               set: @escaping @MainActor (inout Row, [Grammar.Row], LineContext) -> Void) {
        self.isList = isList
        lines = { row, context in get(row, context).map { grammar.print($0, in: context) } }
        look = { line, context in
            let reading = grammar.read(line, id: context.row ?? PartID(), in: context)
            return (reading.spans, reading.mark)
        }
        offers = { caret, line, context in
            grammar.offers(at: caret, in: line, reading: grammar.read(line, id: context.row ?? PartID(), in: context), context: context)
        }
        isEmpty = { line, context in grammar.read(line, id: context.row ?? PartID(), in: context).row == nil }
        write = { lines, row, context in
            var row = row
            set(&row, lines.compactMap { grammar.read($0, id: context.row ?? PartID(), in: context).row }, context)
            return row
        }
        substitutions = grammar.substitutions
    }
}

/// What shows a row's card: the Card part's, which the module's plugin gives the service.
@MainActor
protocol LineCardShowing: AnyObject {
    /// Shows `card` for `row` of the shape `session` edits, hung from the row; false where it can't show.
    func show<Model: LineModel>(_ card: LineCard<Model.Row>, of row: PartID, in session: LineSession<Model>) -> Bool
    /// The card follows its row (a commit settled, `changes`: also shows what the row holds now) or, with no changes, the layout
    /// moved it (a waiting line opened above it); closes where the row is gone.
    func follow(_ changes: ChangeSet?)
}

/// What a card's commit came to.
enum CardCommit {
    /// The row was written.
    case written
    /// The line was as the row holds it: nothing to write.
    case unchanged
    /// Nothing was written though the person changed something: the file can't take a commit now, the row is gone, or the
    /// shape refused. What they typed stays.
    case refused
}
