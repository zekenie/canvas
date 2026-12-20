import AppKit
import Canvas
import CoreText
import LineRows
import Palette

// How a mark is drawn, the same on every card of the kit: a row's paper turns the mark's color, edge to edge, with its sign in the
// margin, where nothing else is, so nothing a row says moves; a removed row is faint with a line through what it's called, and a
// modified one says what it was on a line under it. A card marked whole is drawn on the mark's paper. Zoomed out, the papers stay,
// deeper. The sign and the words say it as well as the color.

/// A mark's look. World units.
@MainActor
enum DiffStyle {
    /// The sign's, and what says the mark in words beside it: its color as text on the mark's paper.
    static func ink(_ diff: Diff) -> RGB {
        switch diff {
        case .added: RGB(hex: 0x167431)
        case .removed: RGB(hex: 0xC4232B)
        case .modified: RGB(hex: 0x8A5C00)
        }
    }

    /// The paper of a marked row, and of a card marked whole: as light as the kit's, so every ink on it reads as it does there.
    static func paper(_ diff: Diff) -> RGB {
        switch diff {
        case .added: RGB(hex: 0xCFF5D5)
        case .removed: RGB(hex: 0xFFE5E3)
        case .modified: RGB(hex: 0xFCEBB6)
        }
    }

    /// The same zoomed out, where a row is a few points tall: deep enough to find among the others.
    static func skeletonPaper(_ diff: Diff) -> RGB {
        switch diff {
        case .added: RGB(hex: 0x9ED9A8)
        case .removed: RGB(hex: 0xEBA9A5)
        case .modified: RGB(hex: 0xE9CC6B)
        }
    }

    static let signFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .heavy)
    /// Where a sign is centered, from the paper's left edge, and where it starts: between a selected row's outline and its words.
    static let signMiddle: CGFloat = 6.5
    static let signInset = signMiddle - ("+" as NSString).size(withAttributes: [.font: signFont]).width / 2

    /// The line under a modified row: what it said, after this word.
    static let wasWord = "was"
    static let wasWordFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    static let wasFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    static let wasGap: CGFloat = 7
    /// The room it takes under the row's own line, and its middle, down from that line's bottom.
    static let wasRoom: CGFloat = 20
    static let wasDrop: CGFloat = 6

    /// How strong a removed row's words are, and how thick the line through them.
    static let removedAlpha: CGFloat = 0.55
    static let strikeWidth: CGFloat = 1.25

    /// The room a row takes under its own line: for what it was, where it says.
    static func roomUnder(_ row: some Diffed) -> CGFloat { row.diff == .modified && row.was != nil ? wasRoom : 0 }

    /// How wide what a row was is, its word before it: what a card made as wide as its rows read whole has room for.
    static func wasWidth(_ row: some Diffed) -> CGFloat {
        guard row.diff == .modified, let was = row.was else { return 0 }
        return RowText.line(wasWord, .wasWord).width + wasGap + RowText.line(was, .was).width
    }

    /// Draws what a row was under its own line, `own`, from where its words start: cut short where the card ends. Nothing for one that
    /// doesn't say.
    static func drawWas(of row: some Diffed, under own: CGRect, from start: CGFloat, _ cg: CGContext) {
        guard roomUnder(row) > 0, let was = row.was else { return }
        let word = RowText.line(wasWord, .wasWord), middle = own.maxY + wasDrop, x = start + word.width + wasGap
        RowText.draw(word, at: start, middle: middle, in: cg)
        RowText.draw(RowText.line(was, .was), at: x, middle: middle, room: own.maxX - KitStyle.trailingInset - x, in: cg)
    }

    /// What VoiceOver says of a mark, after what it's on: "removed", "modified, was create(order)".
    static func spoken(_ row: some Diffed) -> String? {
        guard let diff = row.diff else { return nil }
        return [diff.rawValue, row.was.map { "\(wasWord) \($0)" }].compactMap(\.self).joined(separator: ", ")
    }

    /// The step a mark is set in, or taken off.
    static func step(_ diff: Diff?) -> String { diff.map { "\(menu) \($0.schemaTitle)" } ?? "Clear Mark" }
    /// The menu the marks are in, and its item that takes one off.
    static let menu = "Mark as", unmarkedItem = "No Change"
    /// The line of a row's card its mark is on, and what that says for none.
    static let markLine = "diff", unmarkedOption = "no change"
}

extension LineStyle {
    /// The same with a sign where a row draws it at rest.
    var signed: LineStyle {
        var style = self
        style.signFont = DiffStyle.signFont
        style.signInset = DiffStyle.signInset
        return style
    }
}

/// A run of a removed row's words that a line goes through: where it starts, how far it goes and how far down.
struct RowStrike {
    let x: CGFloat
    let width: CGFloat
    let middle: CGFloat
}

/// Where a card's rows are while some are taller than a line: those that say what they were. World units, on the paper its rows are on
/// (`KitStyle.rowRect`); a table, whose rules go over onto more lines too, has its own (`TableRows`).
@MainActor
struct KitLines {
    let rows: KitRows
    let count: Int
    let tall: TallLines

    init(_ diffed: [some Diffed], _ rows: KitRows) {
        self.rows = rows
        count = rows.lines(diffed.count)
        tall = TallLines(under: rows.roomUnder(diffed))
    }

    /// Line `line` on the rows' paper at `frame`, with what is under it, and without.
    func rect(ofLine line: Int, in frame: CGRect) -> CGRect { tall.rect(KitStyle.rowRect(line, in: frame), ofLine: line) }
    func own(ofLine line: Int, in frame: CGRect) -> CGRect { tall.own(KitStyle.rowRect(line, in: frame), ofLine: line) }

    /// The part row `index` is: on its line, or at the line standing for it.
    func part(_ index: Int, id: PartID, in frame: CGRect, isConnectable: Bool = true) -> PartFrame {
        let line = rows.line(of: index)
        return PartFrame(id: id, rect: own(ofLine: line, in: frame), under: tall.under(line), isShown: rows.isShown(index), isConnectable: isConnectable)
    }

    /// The lines the context's drawing reaches, and those of them a skeleton draws bars for.
    func inView(in frame: CGRect, _ context: RenderContext) -> Range<Int> { KitPaper.rowsInView(count, in: frame, gap: tall.total, context) }
    func skeletonInView(in frame: CGRect, _ context: RenderContext) -> Range<Int> { KitPaper.skeletonRowsInView(count, in: frame, gap: tall.total, context) }
}

extension KitRows {
    /// The room the lines of `diffed` take under their rows' own, where a row says what it was.
    func roomUnder(_ diffed: [some Diffed]) -> [(line: Int, room: CGFloat)] {
        var rooms: [(line: Int, room: CGFloat)] = []
        for index in diffed.indices where diffed[index].was != nil && isShown(index) { rooms.append((line(of: index), DiffStyle.roomUnder(diffed[index]))) }
        return rooms
    }

    /// Draws row `row` on its line, `rect`, its own `own`: its paper, its sign and what it was, as its mark says, and its words by
    /// `words`, which says where a line through them goes. The row with the caret is the field's to draw: its paper as its sign says
    /// now (`typed`), what it was under it, and what `words` keeps of it beside the field (`isTyped`: a header's chevron and count).
    func draw<Row: Diffed>(_ row: Row, _ id: PartID, in rect: CGRect, own: CGRect, from start: CGFloat, _ cg: CGContext, words: (_ isTyped: Bool) -> [RowStrike]) {
        let isTyped = id == focused, diff = isTyped ? typed : row.diff
        guard diff != nil || row.was != nil else {
            _ = words(isTyped)
            return
        }
        drawPaper(diff, in: rect, cg)
        if let diff, !isTyped {
            let sign = RowText.line(diff.sign, .sign(diff))
            RowText.draw(sign, at: rect.minX + DiffStyle.signMiddle - sign.width / 2, middle: own.midY, in: cg)
        }
        if diff == .removed, !isTyped {
            cg.saveGState()
            cg.setAlpha(DiffStyle.removedAlpha)
            cg.beginTransparencyLayer(in: own, auxiliaryInfo: nil)
            let strikes = words(false)
            cg.endTransparencyLayer()
            cg.restoreGState()
            cg.setFillColor(DiffStyle.ink(.removed).cgColor)
            cg.fill(strikes.map { CGRect(x: $0.x, y: $0.middle, width: $0.width, height: DiffStyle.strikeWidth) })
        } else {
            _ = words(isTyped)
        }
        DiffStyle.drawWas(of: row, under: own, from: start, cg)
    }

    /// The waiting line's paper, as the sign typed on it says.
    func drawWaiting(in rect: CGRect, _ cg: CGContext) { drawPaper(typed, in: rect, cg) }

    private func drawPaper(_ diff: Diff?, in rect: CGRect, _ cg: CGContext) {
        guard let diff else { return }
        cg.setFillColor(DiffStyle.paper(diff).cgColor)
        cg.fill(rect)
    }
}

/// Zoomed out, the papers of a card's marked rows: gathered as its lines are, one fill a mark, under its bars.
@MainActor
struct DiffPapers {
    private var rects: [Diff: [CGRect]] = [:]

    mutating func add(_ diff: Diff?, _ rect: CGRect) {
        if let diff { rects[diff, default: []].append(rect) }
    }

    /// Those of a card's rows, where `rect` puts each line: what is left to draw of them so far out that no row has bars, each a view point
    /// tall at least, so what changes on a board is seen from anywhere. A row a closed header hides is at the header's line.
    init(_ diffed: [some Diffed] = [], _ rows: KitRows, _ context: RenderContext, rect: (Int) -> CGRect) {
        add(diffed, rows, context, rect: rect)
    }

    mutating func add(_ diffed: [some Diffed], from first: Int = 0, _ rows: KitRows, _ context: RenderContext, rect: (Int) -> CGRect) {
        let least = 1 / context.zoom
        for index in diffed.indices where diffed[index].diff != nil {
            let row = rect(rows.line(of: first + index))
            add(diffed[index].diff, row.insetBy(dx: 0, dy: min(0, (row.height - least) / 2)))
        }
    }

    init() {}

    func fill(in cg: CGContext) {
        for diff in Diff.allCases {
            guard let rects = rects[diff] else { continue }
            cg.setFillColor(DiffStyle.skeletonPaper(diff).cgColor)
            cg.fill(rects)
        }
    }
}
