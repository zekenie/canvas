import AppKit
import Canvas
import TextEditing

// What a kind's rows are written in: a grammar a role (a table's column, a class's method), which reads a line into a
// row, prints a row back into its line, says what its words are (spans the field draws, a mark in the gutter) and what
// fits at the caret (offers, the one caret list's). A row is kept as the kind's value and printed as a line only while
// it has the caret, so a rename that names it follows on its own; the same `read` serves a pasted block and `canvas
// draw`'s words. A word that stands for a shape (a type note's name) is a reference: printed or picked, the line carries
// what it stands for, so a line left as it was keeps naming the same shape when two share a name.

/// What kind of row a line is, in the kind's words: "column", "value", "endpoint", "prefix".
public struct LineRole: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public var description: String { rawValue }
}

/// A run of a line that stands for a shape or a part of one, by id: a type note's name in an endpoint's line. UTF-16, as
/// `NSRange` is.
public struct LineReference: Hashable, Sendable {
    public var range: NSRange
    public var target: PartAddress

    public init(range: NSRange, target: PartAddress) {
        self.range = range
        self.target = target
    }
}

/// A line as the field holds it: its text, and the runs of it that stand for something by id.
public struct LineText: Equatable, Sendable {
    public var string: String
    public var references: [LineReference]

    public init(_ string: String, references: [LineReference] = []) {
        self.string = string
        self.references = references
    }

    /// What the run at exactly `range` stands for; nil where no reference is that run (typed over, or never one).
    public func reference(at range: NSRange) -> PartAddress? {
        references.first { NSEqualRanges($0.range, range) }?.target
    }

    /// The line from `length` in (UTF-16), the runs past it where they are then: its words without the sign it starts with.
    public func dropping(_ length: Int) -> LineText {
        LineText((string as NSString).substring(from: length), references: references.filter { $0.range.location >= length }.map { $0.moved(by: -length) })
    }

    /// The line with `lead` before it: a sign, and its space.
    public func after(_ lead: String) -> LineText {
        LineText(lead + string, references: references.map { $0.moved(by: (lead as NSString).length) })
    }
}

extension LineReference {
    func moved(by offset: Int) -> LineReference { LineReference(range: NSRange(location: range.location + offset, length: range.length), target: target) }
}

/// How a span of a line looks while it's typed: the kind says what each is drawn in (`LineStyle`). Recognized words stay
/// characters, so the caret goes into them; a pill or a chip is drawn under them (a highlight), never an attachment.
public enum LineLook: Equatable {
    /// A row's name, in the line's own font.
    case name
    /// Code: a type, a path. Monospaced.
    case code
    /// A word of the grammar's own (`null`, `default`): monospaced, in the secondary ink.
    case keyword
    /// Words the grammar can't place: as typed, never marked.
    case plain
    /// A name that stands for a shape, in a pill of its color (a type note's), its text in `ink`, monospaced.
    case pill(NSColor, ink: NSColor)
    /// A name that stands for nothing yet, in a dashed pill's line of the color it would be.
    case dashedPill(NSColor, ink: NSColor)
    /// A word in a chip of its color, its text in `ink` (a method, white).
    case chip(NSColor, ink: NSColor)
    /// Text in a color of its own.
    case tinted(NSColor)
    /// Text with a line through it, over the look it has: a row that's going.
    case struck(NSColor)
    /// Room after its characters, over the text's own: a kern (view points) that lays what follows out as the kind draws it at
    /// rest (a method's chip, wider than its glyphs, and the path after it). Draws nothing.
    case spacing(CGFloat)
}

/// A span of a line and how it looks.
public struct LineSpan: Equatable {
    public var range: NSRange
    public var look: LineLook

    public init(_ range: NSRange, _ look: LineLook) {
        self.range = range
        self.look = look
    }

    /// The same span of the line with `offset` more characters before it.
    public func moved(by offset: Int) -> LineSpan { LineSpan(NSRange(location: range.location + offset, length: range.length), look) }
}

/// What the gutter shows for a line: an SF Symbol in a color (a primary key's key, a unique column's "1").
public struct LineMark: Equatable {
    public var symbol: String
    public var color: NSColor

    public init(symbol: String, color: NSColor) {
        self.symbol = symbol
        self.color = color
    }
}

/// A sign a line starts with (`+ create(order)`), and the space after it: characters of the line as the rest are, laid out in the
/// row's margin, so the words after it start where they do with none. The kind draws the row's paper as the sign says while it's typed
/// (`LineRowsLayout.sign`).
public struct LineMargin: Equatable {
    /// How much of the line it is, from its start (UTF-16).
    public var length: Int
    /// What the sign is drawn in.
    public var ink: NSColor

    public init(length: Int, ink: NSColor) {
        self.length = length
        self.ink = ink
    }
}

/// What a line says: its row (nil for a line with nothing on it), the spans of its words, its gutter's mark, and the sign in its
/// margin, if it starts with one.
public struct LineReading<Row> {
    public var row: Row?
    public var spans: [LineSpan]
    public var mark: LineMark?
    public var margin: LineMargin?

    public init(row: Row?, spans: [LineSpan] = [], mark: LineMark? = nil, margin: LineMargin? = nil) {
        self.row = row
        self.spans = spans
        self.mark = mark
        self.margin = margin
    }
}

/// One thing that fits at the caret: what the list shows and a pick puts in, and the shape or row it stands for, which
/// is lit on the board while it's highlighted (an enum offered by name). Or an action ("New type Problem"), done by Return
/// or a click (and Tab, which picks either) (`action(_:_:)`).
public struct LineOffer: Equatable {
    public var completion: CaretCompletion
    public var light: PartAddress?
    /// What the row does, for an action row; nil for words a pick puts in.
    public var action: LineAction?

    public init(_ completion: CaretCompletion, light: PartAddress? = nil) {
        self.completion = completion
        self.light = light
    }

    /// An action row, listed last by the grammar that offers it: `label` what it says ("New type Problem"), `action` what it does.
    /// Done, the words it was offered for (the offers' range) stand for what it made, and the line is written with them in the
    /// action's step, the caret staying where it is. `isDefault`: highlighted all the same, so Return does it (nothing else listed
    /// is called what was typed).
    public static func action(_ label: String, _ action: LineAction, isDefault: Bool = false) -> LineOffer {
        var offer = LineOffer(CaretCompletion(label: label, insert: "", isRelevant: false, isAction: true, isDefault: isDefault))
        offer.action = action
        return offer
    }
}

/// What an action row does: makes a shape (a type note named by the words typed), whose address the words then stand for, in
/// a step of its own name that the line's commit joins ("New Type"). Nil from `perform`: nothing made, nothing written.
public struct LineAction: Equatable, Sendable {
    private let id = UUID()
    /// The step it and the line's commit are, together.
    public let stepName: String
    let perform: @MainActor @Sendable (LineContext) -> PartAddress?

    public init(step: String, perform: @escaping @MainActor @Sendable (LineContext) -> PartAddress?) {
        stepName = step
        self.perform = perform
    }

    public static func == (a: LineAction, b: LineAction) -> Bool { a.id == b.id }
}

/// What fits at the caret: the range a pick replaces (UTF-16, holding the caret), what's typed of it, and the offers in
/// the order the grammar gives them, unranked (the list ranks them by what's typed).
public struct LineOffers: Equatable {
    public var range: NSRange
    public var query: String
    public var items: [LineOffer]
    /// Where the list is anchored where that isn't the caret less the query's length (the query leaves out a quote the range
    /// has): a place in the line, the start of what's typed.
    public var anchor: Int?

    public init(range: NSRange, query: String, items: [LineOffer], anchor: Int? = nil) {
        self.range = range
        self.query = query
        self.items = items
        self.anchor = anchor
    }

    /// The same for the line with `offset` more characters before it.
    public func moved(by offset: Int) -> LineOffers {
        LineOffers(range: NSRange(location: range.location + offset, length: range.length), query: query, items: items, anchor: anchor.map { $0 + offset })
    }

    /// As the caret list takes them.
    public var completions: CaretCompletions { CaretCompletions(range: range, query: query, items: items.map(\.completion)) }
}

/// Characters typed that become others as they're typed: `->` becomes `→`.
public struct LineSubstitution: Equatable, Sendable {
    public var typed: String
    public var becomes: String
    /// Only where the line starts: a second sign typed after the first takes its place.
    public var isAtStart: Bool

    public init(_ typed: String, becomes: String, atStart isAtStart: Bool = false) {
        self.typed = typed
        self.becomes = becomes
        self.isAtStart = isAtStart
    }
}

/// What a grammar reads a line in: the editor (its services, the file, for names that stand for shapes), the shape the
/// row is of and the row itself (nil for a line not yet a row).
@MainActor
public struct LineContext {
    public let editor: CanvasEditor
    public let shape: ShapeID
    public let row: PartID?

    public init(editor: CanvasEditor, shape: ShapeID, row: PartID? = nil) {
        self.editor = editor
        self.shape = shape
        self.row = row
    }
}

/// How rows of one role are written as lines: the reader and printer every way a row comes from text shares (typing, a
/// pasted block, `canvas draw`), and what fits at the caret. Printing what was read loses no word: a word it can't place
/// stays in the row as written, shown plain.
@MainActor
public protocol LineGrammar<Row> {
    associatedtype Row
    /// The row a line says, its id `id` (nil for a line with nothing on it), the spans of its words and its gutter mark.
    /// A run the line carries a reference for, whose words are a name, stands for that reference's shape, whatever else
    /// is called the same; a name typed afresh is found by name.
    func read(_ line: LineText, id: PartID, in context: LineContext) -> LineReading<Row>
    /// The line a row is printed as while it has the caret, a name of a shape as that shape is called now, carrying a
    /// reference to it.
    func print(_ row: Row, in context: LineContext) -> LineText
    /// What fits at the caret (UTF-16) in `line`, which reads as `reading`: nil where nothing does.
    func offers(at caret: Int, in line: LineText, reading: LineReading<Row>, context: LineContext) -> LineOffers?
    /// The lines of a pasted block, a row each: by default split at line breaks, blank ones dropped.
    func lines(fromPasted text: String) -> [String]
    /// What's typed that becomes something else as it's typed (`->` as `→`).
    var substitutions: [LineSubstitution] { get }
    /// Whether `line`, as it's typed so far, has its substitutions made: by default every line. A table's rule holds SQL, where `->` is
    /// an operator.
    func substitutes(in line: String) -> Bool
    /// What VoiceOver says of a row: "customer_id, uuid, unique".
    func spoken(_ row: Row, in context: LineContext) -> String
}

extension LineGrammar {
    public func offers(at caret: Int, in line: LineText, reading: LineReading<Row>, context: LineContext) -> LineOffers? { nil }

    public func lines(fromPasted text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { String($0) }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    public var substitutions: [LineSubstitution] { [] }

    public func substitutes(in line: String) -> Bool { true }
}

extension LineGrammar where Row: Equatable {
    /// The law every grammar keeps, for its tests to hold over a corpus of lines: printing what was read loses nothing. The
    /// printed line reads back as the same row, and the words nothing read (`unread`: the words the row keeps as written)
    /// come out as they went in, in order. Each line that breaks it, and how; empty where every line keeps it.
    public func losses(in lines: [String], unread: (Row) -> [String], in context: LineContext) -> [(line: String, lost: String)] {
        lines.compactMap { line in
            let id = PartID()
            guard let row = read(LineText(line), id: id, in: context).row else { return nil }
            let printed = print(row, in: context)
            guard read(printed, id: id, in: context).row == row else { return (line, "\(printed.string) reads back otherwise") }
            let words = printed.string.split(whereSeparator: \.isWhitespace).map(String.init)
            var from = words.startIndex
            for word in unread(row) {
                guard let at = words[from...].firstIndex(of: word) else { return (line, "\(word), unread, isn't in \(printed.string) in order") }
                from = words.index(after: at)
            }
            return nil
        }
    }
}
