import CoreGraphics

// Where a row's parts are: the one place that says, for the render, the faces and the rows view, from the
// block the rows are drawn in, whether it opens with a lead (the hairline and the gap under it), and how
// wide the name column is. A type's note and a note that is one share it, so a name is cut at the same
// place on both.

extension TypesStyle {
    /// One row: 22 points, its text 14.
    public static let rowHeight: CGFloat = 22
    public static let rowFontSize: CGFloat = 14
    /// Under the words, the hairline opens the rows and this much space follows it; none without words.
    public static let rowsLead: CGFloat = 8
    /// Between the name column and the value column.
    public static let nameGap: CGFloat = 12
    /// The name column is as wide as the longest name, at most this share of the rows' width.
    public static let nameShare: CGFloat = 0.45
    /// An inherited row's tick: this wide, this far left of the rows, in the padding.
    public static let tickWidth: CGFloat = 2
    public static let tickInset: CGFloat = 8
    /// Between a kind's label, its chip and the `›`.
    public static let partGap: CGFloat = 5
    /// The reading state's bars: this tall, as wide as these shares of the rows.
    public static let spotBarHeight: CGFloat = 6
    public static let spotBarShares: [CGFloat] = [0.56, 0.44, 0.52]
    /// Between a failure's reason and its action's words.
    public static let actionGap: CGFloat = 8
    /// Between a row's pills, and before the `+N` that counts the rest.
    public static let pillGap: CGFloat = 6
    /// The dashed line between a note's fields and its relation rows takes this much room, and is drawn with this
    /// dash (on, off) at this strength of black: fixed, since the paper is light in both appearances.
    public static let relationRuleHeight: CGFloat = 8
    static let relationRuleDash: [CGFloat] = [3, 3]
    static let relationRuleAlpha: CGFloat = 0.25
}

@MainActor
struct RowGeometry {
    let block: CGRect
    /// Where the first row starts.
    let top: CGFloat
    /// The name column's width: the longest shown name's, at most `nameShare` of the block, or all of it but the widest value
    /// where the template knows that (a type's kinds' words).
    let nameColumn: CGFloat
    /// Where each row is and how tall, when a row says a formula, which takes the lines its words need at the block's width; nil
    /// while every row is one line, which is every note but a type's that works something out.
    private let tall: Tall?
    /// The row the dashed line comes before: the first relation row, when a field or a fold is above it; nil with no line. Every row
    /// from it down is `relationRuleHeight` lower.
    private let ruleBefore: Int?

    private struct Tall {
        /// How far each row's top is under `top`, and how tall each is, the dashed line counted.
        var offsets: [CGFloat], heights: [CGFloat]
        /// Where the next row would start: the foot's.
        var end: CGFloat
    }

    /// The geometry of a template's rows in `block`: the template carries the dashed line's place and what each row says, so no
    /// site that places a row can forget either.
    init(block: CGRect, hasLead: Bool, template: RowTemplate) {
        self.block = block
        top = block.minY + (hasLead ? TypesStyle.rowsLead : 0)
        // Its share of the block, or, where every value's width is known, all the row but the widest value and the gap.
        let room = template.valueColumn.map { max(0, block.width - $0 - TypesStyle.nameGap) } ?? 0
        nameColumn = min(template.nameColumn, max(TypesStyle.nameShare * block.width, room))
        ruleBefore = template.hasRule ? template.relationStart : nil
        guard template.hasFormulas else {
            tall = nil
            return
        }
        var offsets: [CGFloat] = [], heights: [CGFloat] = [], down: CGFloat = 0
        for (row, item) in template.items.enumerated() {
            if row == ruleBefore { down += TypesStyle.relationRuleHeight }
            let height: CGFloat
            if case .field(let field) = item, let words = field.formula {
                height = FormulaRows.layout(of: words, at: block.width).height
            } else {
                height = TypesStyle.rowHeight
            }
            offsets.append(down)
            heights.append(height)
            down += height
        }
        tall = Tall(offsets: offsets, heights: heights, end: down)
    }

    /// Where a row's own line is: its name and its value stand on it.
    func rect(_ row: Int) -> CGRect {
        CGRect(x: block.minX, y: top + offset(of: row), width: block.width, height: TypesStyle.rowHeight)
    }

    /// How far a row's top is under `top`.
    private func offset(of row: Int) -> CGFloat {
        guard let tall else {
            if let ruleBefore, row >= ruleBefore { return CGFloat(row) * TypesStyle.rowHeight + TypesStyle.relationRuleHeight }
            return CGFloat(row) * TypesStyle.rowHeight
        }
        return row < tall.offsets.count ? tall.offsets[max(row, 0)] : tall.end + CGFloat(row - tall.offsets.count) * TypesStyle.rowHeight
    }

    /// The row at a height, its own line and the lines of the formula it says under it (an index that may be past the rows there are), nil above
    /// the first row and on the dashed line.
    func row(at y: CGFloat) -> Int? {
        let down = y - top
        guard down >= 0 else { return nil }
        if let tall {
            for row in tall.offsets.indices where down < tall.offsets[row] + tall.heights[row] {
                // Between the end of the row before and the start of this one: the dashed line.
                return down >= tall.offsets[row] ? row : nil
            }
            return tall.offsets.count + Int(((down - tall.end) / TypesStyle.rowHeight).rounded(.down))
        }
        guard let ruleBefore else { return Int((down / TypesStyle.rowHeight).rounded(.down)) }
        let ruleTop = CGFloat(ruleBefore) * TypesStyle.rowHeight
        if down < ruleTop { return Int((down / TypesStyle.rowHeight).rounded(.down)) }
        if down < ruleTop + TypesStyle.relationRuleHeight { return nil }
        return ruleBefore + Int(((down - ruleTop - TypesStyle.relationRuleHeight) / TypesStyle.rowHeight).rounded(.down))
    }

    /// Where the dashed line goes (its middle), when there is one.
    var ruleY: CGFloat? {
        ruleBefore.map { top + offset(of: $0) - TypesStyle.relationRuleHeight / 2 }
    }

    func nameRect(_ row: Int) -> CGRect {
        let rect = rect(row)
        return CGRect(x: rect.minX, y: rect.minY, width: nameColumn, height: rect.height)
    }

    func valueRect(_ row: Int) -> CGRect {
        let rect = rect(row)
        let start = rect.minX + nameColumn + TypesStyle.nameGap
        return CGRect(x: start, y: rect.minY, width: max(0, rect.maxX - start), height: rect.height)
    }
}
