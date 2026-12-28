import Canvas
import CoreGraphics
import FullPage

// The kinds written as lines, as the rest of the module reads them whatever their props are: what their rows are called,
// each row's id and whether it heads a group, the rows a fold keeps (the kind's marks), and where line n is drawn. A kind
// says it once, with `lineRows(_:)` (the module's own source makes the contribution from the kind's `LineModel`).

/// What a kind's rows are called, for VoiceOver and the steps: "column", "columns".
public struct LineNoun: Hashable, Sendable {
    public var singular: String
    public var plural: String

    public init(_ singular: String, plural: String? = nil) {
        self.singular = singular
        self.plural = plural ?? singular + "s"
    }

    /// "Column", "Columns".
    public var title: String { Self.titled(singular) }
    public var pluralTitle: String { Self.titled(plural) }

    /// Each word's first letter capital: "Path Prefix".
    private static func titled(_ words: String) -> String {
        words.split(separator: " ", omittingEmptySubsequences: false).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// "1 column", "37 columns".
    public func counted(_ count: Int) -> String { "\(count) \(count == 1 ? singular : plural)" }

    /// What rows are called together: the kind's noun; `header`, where the kind has a name for its headers, for headers alone (a path
    /// prefix moved or deleted with nothing under it is no endpoint); the second block's where all are in it, and "rows" where
    /// they're of both.
    static func naming(_ rows: some Sequence<FoldRow>, _ noun: LineNoun, header: LineNoun?, second: LineSecondBlock?) -> LineNoun {
        guard header != nil || second != nil else { return noun }
        let rows = Array(rows)
        if let header, !rows.isEmpty, rows.allSatisfy(\.isHeader) { return header }
        guard let second, rows.contains(where: \.isSecond) else { return noun }
        return rows.allSatisfy(\.isSecond) ? second.noun : LineNoun("row")
    }
}

/// A second block of a kind's rows, for one whose rows are of two sorts: drawn under the others after a gap (a table's rules, under
/// its columns).
public struct LineSecondBlock: Hashable, Sendable {
    /// What its rows are called.
    public var noun: LineNoun
    /// The room before it, world units: its lines are that much further down than the kind's `lineRect` says, and the kind draws
    /// them so (`LineBlocks.gapLine`).
    public var gap: CGFloat

    public init(noun: LineNoun, gap: CGFloat) {
        self.noun = noun
        self.gap = gap
    }
}

/// A row as a fold reads it: its id, whether it heads the rows after it (a path prefix's header), whether it's of the kind's
/// second block, its words where they go over onto more lines, the room the kind draws in under its own line, and whether it shows
/// through every fold.
public struct FoldRow: Hashable, Sendable {
    public let id: PartID
    public let isHeader: Bool
    public let isSecond: Bool
    public let wrapped: WrappedWords?
    public let roomUnder: CGFloat
    public let staysShown: Bool

    public init(id: PartID, isHeader: Bool = false, isSecond: Bool = false, wrapped: WrappedWords? = nil, roomUnder: CGFloat = 0, staysShown: Bool = false) {
        self.id = id
        self.isHeader = isHeader
        self.isSecond = isSecond
        self.wrapped = wrapped
        self.roomUnder = roomUnder
        self.staysShown = staysShown
    }
}

/// Where a shape's lines are, laid out at a frame, world units: each as its kind draws it, the second block's a gap further down, and
/// those whose words go over, or that have something drawn under them, as tall as that, with the ones under them further down for it.
@MainActor
struct LinePlaces {
    let even: @MainActor (Int, CGRect) -> CGRect
    let frame: CGRect
    /// The second block's first line, and the gap before it.
    let gap: (line: Int, height: CGFloat)?
    var tall = TallLines()

    func rect(_ line: Int) -> CGRect { gapped(tall.rect(even(line, frame), ofLine: line), line) }

    /// A line without what is drawn under its row's own (`LineModel.roomUnder`): where its words are typed, and a connection comes in.
    func own(_ line: Int) -> CGRect { gapped(tall.own(even(line, frame), ofLine: line), line) }

    private func gapped(_ rect: CGRect, _ line: Int) -> CGRect {
        guard let gap, line >= gap.line else { return rect }
        return rect.offsetBy(dx: 0, dy: gap.height)
    }
}

/// The kinds written as lines: one contribution a kind (`lineRows(_:)`). Owner LineRows.
public enum LineRowsKinds {}

extension LineRowsKinds: KeyedExtensionPoint {
    public typealias Contribution = LineRowsContribution
    public static var owner: PluginID { .lineRows }
    public static func uniqueKeys(of _: LineRowsContribution, for target: ShapeTarget) -> [AnyHashable] { [target] }
    public static func summary(of contribution: LineRowsContribution, for target: ShapeTarget) -> String {
        "line rows (\([contribution.noun, contribution.second?.noun].compactMap { $0?.plural }.joined(separator: ", "))) → \(target)"
    }
}

/// One kind's rows as lines, erased: what they're called, each row's id in order, the rows its kind marks (what a fold
/// keeps) and where a line is drawn. Only the sugar makes one.
@MainActor
public struct LineRowsContribution {
    public let noun: LineNoun
    /// What headers alone are called (`LineModel.headerNoun`); nil for the noun.
    public let header: LineNoun?
    /// The kind's second block of rows; nil for rows of one sort.
    public let second: LineSecondBlock?
    /// Whether every shape of the kind has a line of its own over its rows (`LineModel.fixedLine`: an API's server), where a
    /// connection to the shape as a whole comes in (the core's `ShapeGeometry.line`), never at a row.
    let hasOwnLine: Bool
    /// The shape's rows, in order; nil for a record of another kind.
    let rows: @MainActor (AnyShapeRecord) -> [FoldRow]?
    /// The rows the kind marks (a table's keys and unique columns), as a layout reads the file.
    let marked: @MainActor (AnyShapeRecord, LayoutReading) -> Set<PartID>
    /// Line n of a shape laid out at a frame, world units, before any gap: `places(of:shown:in:)` says where it is.
    let lineRect: @MainActor (Int, CGRect) -> CGRect
    /// A row's card, printed (`CanvasEditor.lineRowCard(of:)`); nil for a row with none.
    let card: @MainActor (CanvasEditor, AnyShapeRecord, PartID) -> LineRowCard?
    /// Whether a row folded away shows while Find is open for hits at these ranges of its text (`LineModel.peeks`).
    let peeks: @MainActor (AnyShapeRecord, PartID, [Range<Int>]) -> Bool
    /// Where a header's opener is on its line (its chevron: the line before its words start), world units, from the header's
    /// index among the shape's rows and its line's rect: a click there opens or closes it, a click on its words selects it.
    let opener: @MainActor (AnyShapeRecord, Int, CGRect) -> CGRect
    /// The full page made of the kind's rows (`fullPage()`).
    let page: @MainActor () -> AnyDetailPage?

    public init(noun: LineNoun, header: LineNoun? = nil, second: LineSecondBlock? = nil, hasOwnLine: Bool = false, rows: @escaping @MainActor (AnyShapeRecord) -> [FoldRow]?,
                marked: @escaping @MainActor (AnyShapeRecord, LayoutReading) -> Set<PartID>,
                lineRect: @escaping @MainActor (Int, CGRect) -> CGRect,
                card: @escaping @MainActor (CanvasEditor, AnyShapeRecord, PartID) -> LineRowCard? = { _, _, _ in nil },
                peeks: @escaping @MainActor (AnyShapeRecord, PartID, [Range<Int>]) -> Bool = { _, _, _ in true },
                opener: @escaping @MainActor (AnyShapeRecord, Int, CGRect) -> CGRect = { _, _, line in line },
                page: @escaping @MainActor () -> AnyDetailPage? = { nil }) {
        self.noun = noun
        self.header = header
        self.second = second
        self.hasOwnLine = hasOwnLine
        self.rows = rows
        self.marked = marked
        self.lineRect = lineRect
        self.card = card
        self.peeks = peeks
        self.opener = opener
        self.page = page
    }

    /// What some of a shape's rows are called.
    func noun(of rows: some Sequence<FoldRow>) -> LineNoun { LineNoun.naming(rows, noun, header: header, second: second) }

    /// What the rows a fold's line stands for and hides are called ("+2 ›" over rules: "2 more rules").
    func noun(hiddenAt line: Int, of shown: RowsShown, _ rows: [FoldRow]) -> LineNoun {
        noun(of: shown.hidden(at: line).filter(rows.indices.contains).map { rows[$0] })
    }

    /// Where the lines of a shape at rest are, its rows `rows`, laid out at `frame`: every row a line, or a fold's (`shown`).
    func places(of rows: [FoldRow], shown: RowsShown?, in frame: CGRect) -> LinePlaces {
        var gap: (line: Int, height: CGFloat)?
        if let second, let line = LineBlocks.gapLine(before: rows.firstIndex(where: \.isSecond), shown: shown, waiting: nil) { gap = (line, second.gap) }
        // A row a fold hides is on no line of its own.
        var tall: [(line: Int, extra: CGFloat)] = [], under: [(line: Int, room: CGFloat)] = []
        for index in rows.indices where (rows[index].wrapped != nil || rows[index].roomUnder > 0) && shown?.isShown(index) ?? true {
            let line = shown?.line(standingFor: index) ?? index
            tall.append((line, rows[index].wrapped?.extra(in: frame.width) ?? 0))
            under.append((line, rows[index].roomUnder))
        }
        return LinePlaces(even: lineRect, frame: frame, gap: gap, tall: TallLines(tall, under: under))
    }
}

/// A row's card as text, for what shows what a row holds away from its card (a row's tab in the panel): its header's name, and
/// each line's label and what it says, as the card prints it ("type" "uuid"; "deprecated" "no"; a list's lines one under another).
public struct LineRowCard: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var label: String
        /// What the line says; empty for a line that holds nothing (an empty field, a list with no lines).
        public var value: String

        public init(label: String, value: String) {
            self.label = label
            self.value = value
        }
    }

    public var name: String
    public var lines: [Line]

    public init(name: String, lines: [Line]) {
        self.name = name
        self.lines = lines
    }
}

extension CanvasEditor {
    /// What a row's card says, printed: its name and each line's label and value, as the card would show them now; nil for a row
    /// of a kind not written as lines, a row its shape doesn't have, or one with no card (a table's rule). The shape on any board
    /// the editor can show.
    public func lineRowCard(of address: PartAddress) -> LineRowCard? {
        guard let part = address.part, let record = document[address.shape] ?? shape(inFile: address.shape),
              let lines = registry.lineRows(of: record.kind) else { return nil }
        return lines.card(self, record, part)
    }
}

extension ShapeCapability {
    /// The kinds whose rows are written as lines (`lineRows(_:)`).
    public static let lineRows = ShapeCapability("written as lines") { kind in
        !kind.registry.contributions(to: LineRowsKinds.self, for: kind.kind).isEmpty
    }
}

extension Registry {
    /// What a kind's rows are called, when they're written as lines; nil for a kind whose aren't.
    public func lineRows(of kind: ShapeKind) -> LineRowsContribution? {
        contributions(to: LineRowsKinds.self, for: kind).first
    }
}
