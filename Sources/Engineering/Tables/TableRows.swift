import AppKit
import Canvas
import LineRows

/// Where a table's rows are drawn: its columns a line each, then its rules, a gap further down with a thin line in it, each as tall as
/// the lines its words go over (`TableStyle.ruleWrapping`), and either taller where it says what it was (`DiffStyle.roomUnder`); what a
/// fold, a line being typed and a drag make of them is `KitRows`'. Its rows are counted through both, a rule's index past the columns'.
@MainActor
struct TableRows {
    let rows: KitRows
    let columns: Int
    let rules: Int
    /// The line the gap is before, the first that shows a rule; nil where none does, or no line is above it.
    let gapLine: Int?
    /// The lines taller than one: the rules whose words go over, the line with the caret while what's typed on it does, and the rows that
    /// say what they were.
    let tall: TallLines

    init(_ shape: ShapeRecord<DatabaseTable>, in context: ShapeContext) {
        rows = KitRows(shape, in: context)
        columns = shape.props.columns.count
        rules = shape.props.rules.count
        gapLine = LineBlocks.gapLine(before: rules == 0 ? nil : columns, shown: rows.shown, waiting: rows.waiting)
        tall = Self.tall(shape.props, rows, typed: context.layoutInput(LineRowsLayout.extra, of: shape))
    }

    private static func tall(_ table: DatabaseTable, _ rows: KitRows, typed: CGFloat?) -> TallLines {
        let columns = table.columns.count, width = rows.width(stored: table.frame.width)
        var under = rows.roomUnder(table.columns)
        for (index, rule) in table.rules.enumerated() where rule.was != nil && rows.isShown(columns + index) {
            under.append((rows.line(of: columns + index), DiffStyle.roomUnder(rule)))
        }
        guard typed != nil || !table.rules.isEmpty else { return TallLines(under: under) }
        var extras = table.rules.enumerated().compactMap { index, rule -> (line: Int, extra: CGFloat)? in
            guard rule.id != rows.focused, rows.isShown(columns + index) else { return nil }
            return (rows.line(of: columns + index), TableStyle.ruleWrapping.extra(for: rule.text, in: width))
        }
        // The field's line, by what's typed on it, whatever its row says in the file.
        if let typed {
            let focused = rows.focused.flatMap { id in
                table.columns.firstIndex { $0.id == id } ?? table.rules.firstIndex { $0.id == id }.map { columns + $0 }
            }
            if let line = focused.map(rows.line(of:)) ?? rows.waiting { extras.append((line, typed)) }
        }
        return TallLines(extras, under: under)
    }

    private var gap: CGFloat { gapLine == nil ? 0 : TableStyle.rulesGap }

    /// How tall a table is at rest, as wide as it is.
    static func height(of table: DatabaseTable) -> CGFloat {
        KitStyle.height(rows: table.columns.count + table.rules.count) + (!table.columns.isEmpty && !table.rules.isEmpty ? TableStyle.rulesGap : 0)
            + table.rules.reduce(0) { $0 + TableStyle.ruleWrapping.extra(for: $1.text, in: table.frame.width) + DiffStyle.roomUnder($1) }
            + table.columns.reduce(0) { $0 + DiffStyle.roomUnder($1) }
    }

    /// How tall it is as it's drawn now.
    var height: CGFloat { KitStyle.height(rows: lines) + gap + tall.total }

    /// How many lines it draws, a fold's "+N ›" and the waiting line among them.
    private var lines: Int { rows.lines(columns + rules) }

    /// The lines the context's drawing reaches, and those of them a skeleton draws bars for.
    func inView(in frame: CGRect, _ context: RenderContext) -> Range<Int> { KitPaper.rowsInView(lines, in: frame, gap: gap + tall.total, context) }
    func skeletonInView(in frame: CGRect, _ context: RenderContext) -> Range<Int> { KitPaper.skeletonRowsInView(lines, in: frame, gap: gap + tall.total, context) }

    /// Line `line` of the table laid out at `frame`, with what its row was under it, and without.
    func rect(ofLine line: Int, in frame: CGRect) -> CGRect { gapped(tall.rect(KitStyle.rowRect(line, in: frame), ofLine: line), line) }
    func own(ofLine line: Int, in frame: CGRect) -> CGRect { gapped(tall.own(KitStyle.rowRect(line, in: frame), ofLine: line), line) }

    private func gapped(_ rect: CGRect, _ line: Int) -> CGRect {
        guard let gapLine, line >= gapLine else { return rect }
        return rect.offsetBy(dx: 0, dy: TableStyle.rulesGap)
    }

    /// The line row `index` is drawn on, or stands at, folded: its own words'.
    func own(ofRow index: Int, in frame: CGRect) -> CGRect { own(ofLine: rows.line(of: index), in: frame) }

    /// The part row `index` is; nothing is bound to a rule, so it shows no port's dots.
    func part(_ index: Int, id: PartID, in frame: CGRect) -> PartFrame {
        PartFrame(id: id, rect: own(ofRow: index, in: frame), under: tall.under(rows.line(of: index)), isShown: rows.isShown(index), isConnectable: rule(index) == nil)
    }

    /// The rule row `index` is, as an index into the table's rules; nil for a column.
    func rule(_ index: Int) -> Int? { index < columns ? nil : index - columns }

    /// A line a rule's words are on: which of them, and where they're drawn.
    struct RuleLine {
        /// The words, the space they're broken at left off, and where they are in the rule's text (UTF-16), it with them.
        let text: String
        let range: Range<Int>
        let line: RowText.Line
        let x: CGFloat
        /// The line's own place in the rule's row: its first as tall as any row, then one for each it goes over.
        let row: CGRect

        @MainActor var middle: CGFloat { row.midY }
    }

    /// Where a rule's row, at `row`, puts its words: from the names' inset, and where they're wider than the row has room for, on as
    /// many lines as they take (`TableStyle.ruleWrapping`). What the render draws and what Find marks.
    static func lines(of rule: TableRule, in row: CGRect) -> [RuleLine] {
        let wrapping = TableStyle.ruleWrapping, words = rule.text as NSString
        return wrapping.lines(of: rule.text, in: row.width).enumerated().map { index, range in
            var text = words.substring(with: NSRange(range))
            while text.last == " " { text.removeLast() }
            let own = index == 0 ? CGRect(x: row.minX, y: row.minY, width: row.width, height: KitStyle.rowHeight)
                : CGRect(x: row.minX, y: row.minY + (KitStyle.rowHeight - wrapping.pitch) / 2 + CGFloat(index) * wrapping.pitch, width: row.width, height: wrapping.pitch)
            return RuleLine(text: text, range: range, line: RowText.line(text, .rule), x: row.minX + KitStyle.nameInset + (index == 0 ? 0 : wrapping.indent), row: own)
        }
    }

    /// Draws the thin line in the gap.
    func drawHairline(in frame: CGRect, _ context: RenderContext) {
        guard let gapLine else { return }
        context.cg.setFillColor(KitStyle.hairline.cgColor)
        context.cg.fill(CGRect(x: frame.minX + TableStyle.hairlineInset, y: rect(ofLine: gapLine, in: frame).minY - TableStyle.rulesGap / 2,
                               width: max(0, frame.width - TableStyle.hairlineInset - KitStyle.trailingInset), height: 1 / max(context.zoom, 1)))
    }
}
