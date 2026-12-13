import AppKit
import Canvas
import LineRows

/// Where a table's rows are drawn: its columns a line each, then its rules, a gap further down with a thin line in it; what a fold,
/// a line being typed and a drag make of them is `KitRows`'. Its rows are counted through both, a rule's index past the columns'.
@MainActor
struct TableRows {
    let rows: KitRows
    let columns: Int
    let rules: Int
    /// The line the gap is before, the first that shows a rule; nil where none does, or no line is above it.
    let gapLine: Int?

    init(_ shape: ShapeRecord<DatabaseTable>, in context: ShapeContext) {
        rows = KitRows(shape, in: context)
        columns = shape.props.columns.count
        rules = shape.props.rules.count
        gapLine = LineBlocks.gapLine(before: rules == 0 ? nil : columns, shown: rows.shown, waiting: rows.waiting)
    }

    private var gap: CGFloat { gapLine == nil ? 0 : TableStyle.rulesGap }

    /// How tall a table of so many is at rest.
    static func height(columns: Int, rules: Int) -> CGFloat {
        KitStyle.height(rows: columns + rules) + (columns > 0 && rules > 0 ? TableStyle.rulesGap : 0)
    }

    /// How tall it is as it's drawn now.
    var height: CGFloat { KitStyle.height(rows: lines) + gap }

    /// How many lines it draws, a fold's "+N ›" and the waiting line among them.
    private var lines: Int { rows.lines(columns + rules) }

    /// The lines the context's drawing reaches, and those of them a skeleton draws bars for.
    func inView(in frame: CGRect, _ context: RenderContext) -> Range<Int> { KitPaper.rowsInView(lines, in: frame, gap: gap, context) }
    func skeletonInView(in frame: CGRect, _ context: RenderContext) -> Range<Int> { KitPaper.skeletonRowsInView(lines, in: frame, gap: gap, context) }

    /// Line `line` of the table laid out at `frame`.
    func rect(ofLine line: Int, in frame: CGRect) -> CGRect {
        let rect = KitStyle.rowRect(line, in: frame)
        guard let gapLine, line >= gapLine else { return rect }
        return rect.offsetBy(dx: 0, dy: TableStyle.rulesGap)
    }

    /// The line row `index` is drawn on, or stands at, folded.
    func rect(ofRow index: Int, in frame: CGRect) -> CGRect { rect(ofLine: rows.line(of: index), in: frame) }

    /// The rule row `index` is, as an index into the table's rules; nil for a column.
    func rule(_ index: Int) -> Int? { index < columns ? nil : index - columns }

    /// Where a rule's row, at `row`, puts its text: from the names' inset, cut short at the trailing one. What the render draws and
    /// what Find marks.
    static func text(of rule: TableRule, in row: CGRect) -> ColumnRow.Text {
        let start = row.minX + KitStyle.nameInset
        return ColumnRow.Text(line: RowText.line(rule.text, .rule), x: start, width: row.maxX - KitStyle.trailingInset - start)
    }

    /// Draws the thin line in the gap.
    func drawHairline(in frame: CGRect, _ context: RenderContext) {
        guard let gapLine else { return }
        context.cg.setFillColor(KitStyle.hairline.cgColor)
        context.cg.fill(CGRect(x: frame.minX + TableStyle.hairlineInset, y: rect(ofLine: gapLine, in: frame).minY - TableStyle.rulesGap / 2,
                               width: max(0, frame.width - TableStyle.hairlineInset - KitStyle.trailingInset), height: 1 / max(context.zoom, 1)))
    }
}
