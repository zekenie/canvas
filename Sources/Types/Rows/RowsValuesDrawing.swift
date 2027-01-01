import Adornments
import AppKit
import Canvas
import CoreGraphics
import CoreText
import Formulas
import Mentions

// The values of a note that is one, drawn in its rows: each field's name muted at the left and its value in
// the column after it, left-aligned, as board 5 draws them. The look of a value is its content's and the
// check's mark (`RowLook`), read at each draw: the render has no way to observe, so whatever changes the
// answer, or `typing`, redraws.

extension RowLook {
    var style: FieldLines.Style {
        switch self {
        case .plain: .value
        case .empty: .empty
        case .needed: .needed
        case .neededInside: .neededInside
        case .wrong: .wrong
        }
    }
}

extension ShownRow {
    /// What an empty value says (`add purpose`), a choice's too; nil for a row that holds a value.
    var emptyWords: String? {
        switch content {
        case .empty(let words): words
        case .choice(nil): FieldWords.add(name)
        default: nil
        }
    }
}

/// How a row's pills look: Mentions' pill, outlined (white, a hairline, the live name, no
/// symbol: board 5's panel 2), in the rows' font; a wrong one in the wrong red.
@MainActor
enum RelationPills {
    /// A pill's line is this tall: the room its pill sits in.
    static let lineHeight: CGFloat = 20
    static let style = MentionTextStyle(font: NSFont.systemFont(ofSize: TypesStyle.rowFontSize), color: TypesStyle.rowInk,
                                        lineHeight: lineHeight, surface: .outlined)
    static let wrongStyle = MentionTextStyle(font: NSFont.systemFont(ofSize: TypesStyle.rowFontSize), color: TypesStyle.wrongInk,
                                             lineHeight: lineHeight, surface: .outlined)
}

extension RowBook {
    /// Draws a note's rows: tick, name and value of each, then the outline of the row whose card is open.
    func drawValues(of record: AnyShapeRecord, template: RowTemplate, subject: RowSubject, in block: CGRect, isEditing: Bool,
                    to context: RenderContext) {
        let cg = context.cg
        let kept = shownRows(of: record, subject: subject, template: template, block: block)
        let check = self.check(of: record)
        // The row being typed in draws its own text: a caret in its field, which is a path of one step. A caret deeper (a cell
        // of the card the row opened) leaves the row's summary to be drawn, behind the card.
        let typed = editor?.fieldChecks?.typing.flatMap { $0.shape == record.id && $0.path.steps.count == 1 ? $0.path.field : nil }
        // While the words are being read for its values, an empty field's words are a bar (`FieldFill`).
        let filling = editor?.fieldFill?.isFilling(record.id) == true
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: block.minX, y: block.minY)
        if let y = kept.ruleY { drawRule(at: y, from: 0, to: kept.width, in: cg) }
        // What is lit, and what is being written over: nothing at rest, so a row asks no more than a dictionary that is empty.
        let marks = editor?.formulaLight?.marks ?? [:]
        let written = editor?.formulaLight?.writing.flatMap { $0.cell.shape == record.id ? $0.cell : nil }
        for (index, row) in kept.rows.enumerated() {
            // A relation row is marked by what the note's check says of that row (amber while a Needed row is empty, red while an
            // Only one row holds more than one), a field's by the paths under it.
            let mark = check.problems.isEmpty ? nil : row.relation.map { check.mark(at: $0) } ?? kept.marks[index].compactMap { check.mark(at: $0) }.max()
            let rect = row.rect, midY = rect.midY
            if let tick = row.tick { drawTick(editor?.types?.look(of: tick).tick ?? TypesStyle.manyTick, in: rect, to: cg) }
            if row.isFold {
                drawFold(row, mark: mark, midY: midY, to: cg)
                continue
            }
            let content = written.flatMap { $0.slot == row.slot ? $0.content : nil }
            if content != .name {
                if !marks.isEmpty, let slot = row.slot, let mark = marks[FormulaCell(record.id, slot, .name)] {
                    FormulaMarkLook(mark).draw(around: namePlace(of: row), in: cg)
                }
                drawName(of: row, midY: midY, to: cg)
            }
            // The row being typed in draws its own text, and so does one being picked in.
            if let typed, row.path?.field == typed {
                drawCovered(of: row, lit: marks[FormulaCell(record.id, typed, .covered)], midY: midY, to: cg)
                continue
            }
            // What is written over is the field's, all of the value's column.
            if content == .value { continue }
            if let picking, picking.shape == record.id, row.isRow(picking.row) { continue }
            if filling, row.relation == nil, let words = row.emptyWords {
                drawFilling(words, in: row.valueRect, midY: midY, to: cg)
                continue
            }
            let lit = marks.isEmpty ? nil : row.slot.flatMap { marks[FormulaCell(record.id, $0)] }
            drawValue(row, look: RowLook.of(content: row.content, mark: mark), lit: lit, context: context)
            if row.covered != nil { drawCovered(of: row, lit: row.slot.flatMap { marks[FormulaCell(record.id, $0, .covered)] }, midY: midY, to: cg) }
        }
        if !isEditing { drawOpenOutline(of: record, rows: kept.rows, template: template, to: cg) }
    }

    /// A row's name, muted; a value that has none says `name` in amber, underlined with dots, since nothing counts it until it has one.
    private func drawName(of row: ShownRow, midY: CGFloat, to cg: CGContext) {
        guard row.isUnnamed else {
            FieldLines.draw(FieldLines.line(row.name, .muted, cutTo: row.nameRect.width), at: row.nameRect.minX, midY: midY, in: cg)
            return
        }
        let line = FieldLines.line(row.name, .needed, cutTo: row.nameRect.width)
        FieldLines.draw(line, at: row.nameRect.minX, midY: midY, in: cg)
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.setStrokeColor(TypesStyle.neededTextInk.cgColor)
        cg.setLineWidth(TypesStyle.neededUnderline)
        cg.setLineCap(.round)
        cg.setLineDash(phase: 0, lengths: [0, 2 * TypesStyle.neededUnderline])
        let y = midY + TypesStyle.neededUnderlineDrop
        cg.move(to: CGPoint(x: row.nameRect.minX, y: y))
        cg.addLine(to: CGPoint(x: row.nameRect.minX + line.width, y: y))
        cg.strokePath()
    }

    private func drawFold(_ row: ShownRow, mark: FieldClass?, midY: CGFloat, to cg: CGContext) {
        let look = RowLook.of(content: row.content, mark: mark)
        let style: FieldLines.Style = look == .wrong ? .wrong : look == .neededInside ? .neededInside : .kind
        guard case .fold(let value) = row.content else { return }
        if value.isEmpty {
            FieldLines.draw(FieldLines.line(row.name + " ›", style), at: row.rect.minX, midY: midY, in: cg)
        } else {
            FieldLines.draw(FieldLines.line(row.name, .faint, cutTo: row.nameRect.width), at: row.nameRect.minX, midY: midY, in: cg)
            let words = FieldLines.line(value + " ›", style, cutTo: row.valueRect.width)
            FieldLines.draw(words, at: row.valueRect.maxX - words.width, midY: midY, in: cg)
        }
    }

    /// An empty value being filled: a bar where its words would be, as long as they are (in the value's column), in
    /// the reading bars' gray.
    private func drawFilling(_ words: String, in value: CGRect, midY: CGFloat, to cg: CGContext) {
        let width = min(value.width, FieldLines.width(of: words, .empty))
        guard width > 0 else { return }
        let bar = CGRect(x: value.minX, y: midY - TypesStyle.spotBarHeight / 2, width: width, height: TypesStyle.spotBarHeight)
        cg.setFillColor(TypesStyle.spotBar)
        cg.addPath(CGPath(roundedRect: bar, cornerWidth: TypesStyle.spotBarHeight / 2, cornerHeight: TypesStyle.spotBarHeight / 2, transform: nil))
        cg.fillPath()
    }

    /// A value, left-aligned in its column.
    private func drawValue(_ row: ShownRow, look: RowLook, lit mark: FormulaMark?, context: RenderContext) {
        let cg = context.cg
        let value = row.valueRect, midY = row.rect.midY
        // What an answer looked at read, and the answer, are drawn in a box of their own look; a note's paper is never dark.
        var lit: FormulaMarkLook?
        if let mark {
            var isBlank = false
            if case .worked(.nothing) = row.content { isBlank = true }
            let look = FormulaMarkLook(mark, isBlank: isBlank, onDark: false)
            if let place = place(of: row) { look.draw(around: place, in: cg) }
            lit = look
        }
        switch row.content {
        case .text(let text):
            drawText(text, look: look, ink: lit?.ink, in: value, midY: midY, to: cg)
        case .worked(let worked):
            drawWorked(worked, in: value, midY: midY, lit: lit, to: cg)
        case .draft(let text, let equals, let wrong):
            drawDraft(text, equals: equals, wrong: wrong, in: value, midY: midY, lit: lit, to: cg)
        case .formula:
            break
        case .empty(let words):
            FieldLines.draw(FieldLines.line(words, look.style, cutTo: value.width), at: value.minX, midY: midY, in: cg)
        case .choice(let label):
            if let label {
                drawText(label, look: look, ink: lit?.ink, in: value, midY: midY, to: cg)
            } else {
                FieldLines.draw(FieldLines.line(FieldWords.add(row.name), look.style, cutTo: value.width), at: value.minX, midY: midY, in: cg)
            }
        case .box(let ticked):
            drawBox(ticked, look: look, at: CGPoint(x: value.minX, y: midY), to: cg)
        case .summary(let text):
            let line = FieldLines.line(text, look.style, cutTo: max(0, value.width - Self.chevronRoom), ink: lit?.ink)
            FieldLines.draw(line, at: value.minX, midY: midY, in: cg)
            if look == .wrong { drawWave(from: value.minX, to: value.minX + line.width, midY: midY, to: cg) }
            FieldLines.draw(FieldLines.line("›", .kind), at: value.minX + line.width + TypesStyle.partGap, midY: midY, in: cg)
        case .mentioning(let mentions):
            context.drawMentionText(placement(of: mentions, in: row, style: RowMentionStyle.of(look)))
            if look == .wrong { drawWave(from: value.minX, to: value.minX + mentions.width, midY: midY, to: cg) }
            if mentions.hasMore { FieldLines.draw(FieldLines.line("›", .kind), at: value.minX + mentions.width + TypesStyle.partGap, midY: midY, in: cg) }
        case .gone(let target):
            guard let types = editor?.types else { return }
            let label = TypeChips.label(for: TypeLink(target), in: types)
            label.draw(at: CGPoint(x: value.minX, y: midY - label.contentSize.height / 2), in: cg)
        case .related(let pills, let more):
            for shown in pills {
                let box = CGRect(x: value.minX + shown.x, y: midY - RelationPills.lineHeight / 2, width: shown.width + 1, height: RelationPills.lineHeight)
                // A row that breaks Only one is red all through: each of its pills.
                let wrong = shown.isWrong || look == .wrong
                context.drawMentionText(MentionTextPlacement(shown.text, in: box, style: wrong ? RelationPills.wrongStyle : RelationPills.style, lines: 1))
                // Under the name, inside the pill.
                if wrong { drawWave(from: box.minX + TypesStyle.pillWaveInset, to: box.minX + shown.width - TypesStyle.pillWaveInset, midY: midY - 0.75, to: cg) }
            }
            if more > 0, let last = pills.last {
                FieldLines.draw(FieldLines.line("+\(more)", .kind), at: value.minX + last.x + last.width + TypesStyle.pillGap, midY: midY, in: cg)
            }
            if let chevron = chevronRect(of: row) { FieldLines.draw(FieldLines.line("›", .kind), at: chevron.minX, midY: midY, in: cg) }
        case .kind, .fold, .relationType:
            break
        }
    }

    /// What the type's formula comes to, where what the shape says stands over it: struck out, after the value, in half the ink. The value
    /// is never cut for it: it takes what is left, and goes when there is too little. One that is lit has its box, as a value has.
    private func drawCovered(of row: ShownRow, lit mark: FormulaMark?, midY: CGFloat, to cg: CGContext) {
        guard let text = row.covered, let place = coveredPlace(of: row) else { return }
        let look = mark.map { FormulaMarkLook($0) }
        look?.draw(around: place.box, in: cg)
        let line = FieldLines.line(text, .covered, cutTo: place.words.width, ink: look?.quietInk)
        FieldLines.draw(line, at: place.words.minX, midY: midY, in: cg)
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.setStrokeColor(look?.quietInk ?? TypesStyle.rowInk.withAlphaComponent(TypesStyle.coveredStrength).cgColor)
        cg.setLineWidth(1)
        let y = (midY + TypesStyle.strikeDrop).rounded() + 0.5
        cg.move(to: CGPoint(x: place.words.minX, y: y))
        cg.addLine(to: CGPoint(x: place.words.minX + line.width, y: y))
        cg.strokePath()
    }

    /// A formula left half written: `=` marked as a draft's is on a type's row, then its words, quiet; with no name yet, the words as
    /// a value's.
    private func drawDraft(_ text: String, equals: Bool, wrong: Range<Int>?, in value: CGRect, midY: CGFloat, lit: FormulaMarkLook?, to cg: CGContext) {
        guard equals else {
            FieldLines.draw(FieldLines.line(text, .value, cutTo: value.width, ink: lit?.ink), at: value.minX, midY: midY, in: cg)
            return
        }
        let face = FormulaRows.face(of: text, wrong: wrong, isDraft: true)
        let line = face.line, shown = face.line(cutTo: value.width)
        FieldLines.draw(shown, at: value.minX, midY: midY, in: cg)
        cg.saveGState()
        cg.clip(to: CGRect(x: value.minX, y: value.minY, width: shown.width, height: value.height))
        for range in face.wrong {
            let from = CTLineGetOffsetForStringIndex(line.line, range.location, nil), to = CTLineGetOffsetForStringIndex(line.line, range.location + range.length, nil)
            FormulaRows.wave(from: value.minX + from, to: value.minX + max(to, from + 1), midY: midY, to: cg)
        }
        cg.restoreGState()
    }

    /// A worked-out value: a quiet `=`, then the value in the note's ink; trouble, in words of its own, with no `=`.
    private func drawWorked(_ worked: Worked, in value: CGRect, midY: CGFloat, lit: FormulaMarkLook?, to cg: CGContext) {
        let quiet = lit?.quietInk ?? TypesStyle.quietInk
        func drawEquals() -> CGFloat {
            let equals = FieldLines.line("=", .kind, ink: quiet)
            FieldLines.draw(equals, at: value.minX, midY: midY, in: cg)
            return value.minX + equals.width + TypesStyle.answerGap
        }
        switch worked {
        case .value(let text):
            let x = drawEquals()
            FieldLines.draw(FieldLines.line(text, .value, cutTo: max(0, value.maxX - x), ink: lit?.ink), at: x, midY: midY, in: cg)
        case .box(let ticked):
            let x = drawEquals()
            drawBox(ticked, look: .plain, at: CGPoint(x: x, y: midY), border: lit?.ink, to: cg)
        case .nothing(let words):
            let x = drawEquals()
            FieldLines.draw(FieldLines.line(words, .kind, cutTo: max(0, value.maxX - x), ink: lit?.quietInk), at: x, midY: midY, in: cg)
        case .trouble(let short, _, let waits):
            FieldLines.draw(FieldLines.line(short, waits ? .faint : .wrong, cutTo: value.width, ink: lit?.ink), at: value.minX, midY: midY, in: cg)
        case .coming:
            break
        }
    }

    private func drawText(_ text: String, look: RowLook, ink: CGColor? = nil, in value: CGRect, midY: CGFloat, to cg: CGContext) {
        let line = FieldLines.line(text, look.style, cutTo: value.width, ink: ink)
        FieldLines.draw(line, at: value.minX, midY: midY, in: cg)
        if look == .wrong { drawWave(from: value.minX, to: value.minX + line.width, midY: midY, to: cg) }
    }

    /// A wrong value's wavy line, under its text.
    private func drawWave(from start: CGFloat, to end: CGFloat, midY: CGFloat, to cg: CGContext) {
        FormulaRows.wave(from: start, to: end, midY: midY, to: cg)
    }

    /// A yes or no's box: outlined, and ticked in the accent blue with a white check.
    private func drawBox(_ ticked: Bool, look: RowLook, at left: CGPoint, border: CGColor? = nil, to cg: CGContext) {
        let size = TypesStyle.boxSize
        let box = CGRect(x: left.x, y: left.y - size / 2, width: size, height: size).insetBy(dx: 0.5, dy: 0.5)
        let path = CGPath(roundedRect: box, cornerWidth: TypesStyle.boxCorner, cornerHeight: TypesStyle.boxCorner, transform: nil)
        cg.saveGState()
        defer { cg.restoreGState() }
        let ink = look == .wrong ? TypesStyle.wrongInk : TypesStyle.linkInk
        if ticked {
            cg.addPath(path)
            cg.setFillColor(ink.cgColor)
            cg.fillPath()
            let check = CGMutablePath()
            check.move(to: CGPoint(x: box.minX + box.width * 0.24, y: box.midY))
            check.addLine(to: CGPoint(x: box.minX + box.width * 0.44, y: box.midY + box.height * 0.2))
            check.addLine(to: CGPoint(x: box.minX + box.width * 0.78, y: box.midY - box.height * 0.2))
            cg.addPath(check)
            cg.setStrokeColor(CGColor(gray: 1, alpha: 1))
            cg.setLineWidth(1.5)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.strokePath()
        } else {
            cg.addPath(path)
            cg.setStrokeColor(look == .wrong ? TypesStyle.wrongInk.cgColor : border ?? TypesStyle.rowInk.withAlphaComponent(TypesStyle.mutedStrength).cgColor)
            cg.setLineWidth(1)
            cg.strokePath()
        }
    }

    // MARK: The line that adds a value

    /// The line that adds a value, as the rows view of a shape being edited draws it, from the block's top-left: its faint words, unless it
    /// is being written over, and under a note's words the hairline that opens its first row, which the render draws once there are rows.
    func drawAdding(of edited: EditedRows, to cg: CGContext) {
        guard let stop = edited.stops.last, stop.cell.content == .new else { return }
        if rowsRect(of: edited.record) == nil, let rule = newLine(of: edited.record, rows: nil)?.rule {
            cg.setFillColor(TypesStyle.rowsRule)
            cg.fill(rule.offsetBy(dx: -edited.block.minX, dy: -edited.block.minY))
        }
        guard editor?.formulaLight?.writing?.cell != stop.cell else { return }
        FieldLines.draw(FieldLines.line(stop.title, .empty), at: stop.rect.minX, midY: stop.rect.midY, in: cg)
    }

    /// What the outline of a stop that has the keyboard goes round: the words of the line that adds a value, else its box.
    func outline(of stop: FormulaStop) -> CGRect {
        guard stop.cell.content == .new else { return stop.rect }
        let outset = TypesStyle.fieldFocusOutset, width = FieldLines.width(of: stop.title, .empty)
        return CGRect(x: stop.rect.minX - outset, y: stop.rect.minY + 1, width: max(width + 2 * outset, TypesStyle.fieldFocusMinimum), height: stop.rect.height - 2)
    }

    // MARK: The outline

    /// The rect that hugs a row's value, from the block's top-left like the shown rows: what the outline of a
    /// focused row and of the row whose card is open goes round. At least `fieldFocusMinimum` wide, at most the
    /// value column.
    func hug(_ row: ShownRow, focused: Bool = false) -> CGRect {
        let value = row.valueRect
        var width: CGFloat
        switch row.content {
        case .text(let text): width = FieldLines.width(of: text, .value)
        case .empty(let words): width = FieldLines.width(of: words, .empty)
        case .choice(let label):
            width = FieldLines.width(of: label ?? FieldWords.add(row.name), label == nil ? .empty : .value) + (focused ? Self.choiceMarkRoom : 0)
        case .box: width = TypesStyle.boxSize
        case .worked(let worked): width = self.width(of: worked) ?? 0
        case .draft(let text, let equals, _): width = draftWidth(text, equals: equals)
        case .summary(let text): width = FieldLines.width(of: text, .value) + Self.chevronRoom
        case .mentioning(let mentions): width = mentions.width + (mentions.hasMore ? Self.chevronRoom : 0)
        case .gone(let target):
            width = editor?.types.map { TypeChips.label(for: TypeLink(target), in: $0).contentSize.width } ?? 0
        case .related(let pills, let more):
            if let last = pills.last {
                let counted = more > 0 ? TypesStyle.pillGap + FieldLines.width(of: "+\(more)", .kind) : 0
                width = last.x + last.width + counted + Self.chevronRoom
            } else {
                width = 0
            }
        case .kind, .fold, .relationType, .formula: width = value.width
        }
        width = min(value.width, max(width, 0))
        let outset = TypesStyle.fieldFocusOutset
        return CGRect(x: value.minX - outset, y: row.rect.minY + 1, width: max(width + 2 * outset, TypesStyle.fieldFocusMinimum), height: row.rect.height - 2)
    }

    /// The `›` that ends a relation row that holds a relationship, from the block's top-left like the rows; nil for a row that
    /// holds none. It follows the last pill, and the `+N` after it.
    public func chevronRect(of row: ShownRow) -> CGRect? {
        guard case .related(let pills, let more) = row.content, let last = pills.last else { return nil }
        let counted = more > 0 ? TypesStyle.pillGap + FieldLines.width(of: "+\(more)", .kind) : 0
        let x = row.valueRect.minX + last.x + last.width + counted + TypesStyle.partGap
        return CGRect(x: x, y: row.rect.minY, width: FieldLines.width(of: "›", .kind) + TypesStyle.partGap, height: row.rect.height)
    }

    /// Whether a point of the block (a press) is on the `›` of a relation row: it opens the card, where the rest of the value
    /// lists the notes the row may name.
    func isChevron(_ point: CGPoint, row: Int, in edited: EditedRows) -> Bool {
        guard edited.shown.rows.indices.contains(row), case .relation = edited.classes[row] else { return false }
        return chevronRect(of: edited.shown.rows[row])?.contains(point) == true
    }

    /// The outline of a pill of a relation row, from the block's top-left like the rows.
    func pillRect(_ pill: ShownPill, in row: ShownRow) -> CGRect {
        CGRect(x: row.valueRect.minX + pill.x - 1, y: row.rect.midY - RelationPills.lineHeight / 2, width: pill.width + 2, height: RelationPills.lineHeight)
    }

    private func drawOpenOutline(of record: AnyShapeRecord, rows: [ShownRow], template: RowTemplate, to cg: CGContext) {
        guard let open = editor?.fieldCards?.openTarget, open.shape == record.id else { return }
        let folded = editor?.fieldCards?.openFolded
        for (index, row) in rows.enumerated() {
            let isOpen: Bool
            switch (open.target, template.items[index]) {
            case (.field(let path), .field):
                isOpen = row.path == path
            case (.fold, .fold(let fold)):
                isOpen = fold.folded.first?.field.name == folded
            case (.relations(let key), .relation(let relation)):
                isOpen = relation.row.key == key
            default:
                isOpen = false
            }
            guard isOpen else { continue }
            outline(focusRect(of: row, class: nil), to: cg)
        }
    }

    /// What the `▾` after a focused choice takes.
    static var choiceMarkRoom: CGFloat { FieldLines.width(of: "▾", .kind) + TypesStyle.partGap }

    /// What the outline of a focused row or of the row whose card is open goes round: a value as it hugs it, a
    /// fold's words (`+12 more ›` at the left, `4 fields ›` at the right).
    func focusRect(of row: ShownRow, class kind: RowClass?) -> CGRect {
        guard row.isFold else { return hug(row, focused: { if case .choice = kind { true } else { false } }()) }
        let outset = TypesStyle.fieldFocusOutset
        if row.valueRect == .zero {
            let width = FieldLines.width(of: row.name + " ›", .kind)
            return CGRect(x: row.rect.minX - 2, y: row.rect.minY + 1, width: width + 4, height: row.rect.height - 2)
        }
        guard case .fold(let value) = row.content else { return row.rect }
        let width = FieldLines.width(of: value + " ›", .kind)
        return CGRect(x: row.valueRect.maxX - width - outset, y: row.rect.minY + 1, width: width + 2 * outset, height: row.rect.height - 2)
    }

    /// A focused row's outline, and the `▾` of a focused choice inside it.
    func drawFocus(_ rect: CGRect, of row: ShownRow, class kind: RowClass, to cg: CGContext) {
        outline(rect, to: cg)
        if case .choice = kind {
            let mark = FieldLines.line("▾", .kind)
            FieldLines.draw(mark, at: rect.maxX - TypesStyle.fieldFocusOutset - mark.width, midY: row.rect.midY, in: cg)
        }
    }

    /// The focus outline: a thin accent line with rounded corners.
    func outline(_ rect: CGRect, to cg: CGContext) {
        cg.saveGState()
        cg.addPath(CGPath(roundedRect: rect.insetBy(dx: TypesStyle.fieldFocusWidth / 2, dy: TypesStyle.fieldFocusWidth / 2),
                          cornerWidth: TypesStyle.fieldFocusCorner, cornerHeight: TypesStyle.fieldFocusCorner, transform: nil))
        cg.setStrokeColor(TypesStyle.linkInk.cgColor)
        cg.setLineWidth(TypesStyle.fieldFocusWidth)
        cg.strokePath()
        cg.restoreGState()
    }
}
