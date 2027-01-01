import AppKit
import Adornments
import Canvas
import CanvasRPC
import Mentions
import TextEditing

// The form's drawing and its presses. The lines are the document view of a scroll view and draw only the
// ones in the dirty rect, with string drawing; what stays put above them (the line back, the chip, the
// branch names, a table's names) is the header's. Nothing here decides anything: a press is handed to
// the form as a stop.

/// The lines of the form: its scroll view's document view.
@MainActor
final class FieldGridView: NSView {
    unowned var form: FieldFormView!

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }

    override func draw(_ dirty: NSRect) {
        form?.drawLines(in: dirty)
    }

    override func mouseDown(with event: NSEvent) {
        form.pressed(atGrid: convert(event.locationInWindow, from: nil))
    }

    override func rightMouseDown(with event: NSEvent) {
        form.rightPressed(atGrid: convert(event.locationInWindow, from: nil))
    }

    func lineRect(_ line: Int) -> CGRect {
        CGRect(x: 0, y: form.top(ofLine: line), width: max(bounds.width, form.metrics.gridWidth), height: form.height(ofLine: line))
    }

    /// Where a line's content starts: past its panel indent and the column the triangles hang in.
    private func contentX(_ held: FieldLine) -> CGFloat {
        TypesStyle.formPadX + CGFloat(held.depth) * TypesStyle.formIndent + (form.presentation == .panel ? TypesStyle.formTriangleWidth : 0)
    }

    private var rightEdge: CGFloat { max(bounds.width, form.metrics.gridWidth) - TypesStyle.formPadX }

    /// A cell's place: after the name in rows, its share of the line in a table or pairs, past the check's place
    /// in a list of choices, else the line's width.
    func cellRect(line: Int, column: Int) -> CGRect {
        let row = TypesStyle.formRowHeight, held = form.sheet.lines[line], y = form.top(ofLine: line)
        var x = contentX(held)
        // A JSON box is the whole width, under its name's row.
        if let box = form.jsonCell(of: held) {
            let top = y + (held.name == nil ? 0 : row)
            return CGRect(x: x, y: top, width: max(rightEdge - x, 0), height: form.boxHeight(for: form.jsonText(of: box)))
        }
        if held.cells.count > 1 {
            let share = (rightEdge - x) / CGFloat(held.cells.count)
            let equals = held.cells[column].control.isFormula ? form.equalsWidth : 0
            return CGRect(x: x + CGFloat(column) * share + equals, y: y, width: share - equals - (column == held.cells.count - 1 ? 0 : TypesStyle.formGap - 2), height: row)
        }
        if held.name != nil {
            x += form.metrics.nameWidth + TypesStyle.formGap
        } else if let cell = held.cells.first, cell.control.isCheckLine {
            x += TypesStyle.formCheckWidth
        } else if let cell = held.cells.first, cell.control.isFormula || cell.control.isProblem && form.sheet.lines[line - 1].cells.first?.control.isFormula == true {
            // What is wrong with a formula starts where the formula does.
            x += form.equalsWidth
        }
        return CGRect(x: x, y: y, width: max(rightEdge - x, 0), height: row)
    }

    func nameRect(_ line: Int) -> CGRect {
        let held = form.sheet.lines[line]
        let width = form.jsonCell(of: held) == nil ? form.metrics.nameWidth : max(rightEdge - contentX(held), 0)
        return CGRect(x: contentX(held), y: form.top(ofLine: line), width: width, height: TypesStyle.formRowHeight)
    }
}

/// What stays put above the lines.
@MainActor
final class FieldHeaderView: NSView {
    unowned var form: FieldFormView!

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func draw(_ dirty: NSRect) {
        form?.drawHeader(in: dirty)
    }

    override func mouseDown(with event: NSEvent) {
        form.pressed(atHeader: convert(event.locationInWindow, from: nil))
    }

    /// A branch name, in the header's coordinates: each as wide as its text and a padding, from the left.
    func branchRect(_ branch: Int) -> CGRect {
        guard let row = form.metrics.branches, form.sheet.branches.indices.contains(branch) else { return .zero }
        var x = row.minX
        for place in 0..<branch { x += form.branchWidth(place) + 6 }
        return CGRect(x: x, y: row.minY + 2, width: form.branchWidth(branch), height: row.height - 4)
    }
}

extension FieldCell.Control {
    /// A line of several choices, ticked or not, and their `None`.
    var isCheckLine: Bool {
        switch self {
        case .check, .clear: true
        default: false
        }
    }

    /// A formula's line, whose words come after its `=`.
    var isFormula: Bool {
        if case .formula = self { true } else { false }
    }

    var isProblem: Bool {
        if case .problem = self { true } else { false }
    }
}

// MARK: Presses

extension FieldFormView {
    /// A press at a point of the form, as the grid hands it: what a click does (the form's coordinates). For tests, which can't reach the grid.
    public func press(at point: CGPoint) {
        pressed(atGrid: grid.convert(point, from: self))
    }

    func pressed(atGrid point: CGPoint) {
        // A press while a note cell's list is open closes it with nothing stored; one on a live pill goes to the note, whatever the form is.
        endNotePicking()
        if let target = pillTarget(atGrid: point) {
            editor.mentions?.follow(target)
            return
        }
        if let covered = coveredCell(atGrid: point) { return useFormula(at: covered) }
        guard let stop = stop(atGrid: point) else {
            window?.makeFirstResponder(self)
            return
        }
        if let cell = cell(at: stop), isTypedControl(cell.control), cell.isEditable, !isReadOnly {
            focus(stop)
            let held = grid.cellRect(line: stop.line, column: stop.column)
            cellEditor.placeSelection(at: CGPoint(x: point.x - held.minX + cellClip.documentVisibleRect.minX, y: cellEditor.textContainerInset.height + 2))
            return
        }
        if let cell = cell(at: stop), cell.control == .json, cell.isEditable, !isReadOnly {
            focus(stop)
            let held = grid.cellRect(line: stop.line, column: stop.column)
            jsonEditor.placeSelection(at: CGPoint(x: point.x - held.minX, y: point.y - held.minY + jsonClip.documentVisibleRect.minY))
            return
        }
        activate(stop)
    }

    func rightPressed(atGrid point: CGPoint) {
        guard let stop = stop(atGrid: point), let menu = contextMenu(for: stop) else { return }
        present(menu, at: point, in: grid)
    }

    func pressed(atHeader point: CGPoint) {
        if let back = metrics.back, back.contains(point), sheet.back != nil {
            goBack()
            return
        }
        for branch in sheet.branches.indices where header.branchRect(branch).contains(point) {
            pickBranch(branch)
            return
        }
    }

    func present(_ menu: NSMenu, at point: CGPoint, in view: NSView) {
        let point = view.convert(point, to: self)
        if let menuPresenter {
            menuPresenter(menu, point)
        } else {
            menu.popUp(positioning: nil, at: point, in: self)
        }
    }
}

// MARK: Drawing

extension FieldFormView {
    private var ink: NSColor { TypesStyle.formValueInk }

    /// A type's chip says what every chip of it says (`TypeChips`, the rows' and the panel's): its title; `Untitled`
    /// while it has none; the last title it was known by once it is gone, else `Deleted`.
    public func chipName(_ type: ShapeID) -> (text: String, isGone: Bool) {
        guard let index = editor.types else { return (TypesStyle.deletedType, true) }
        let name = index.name(of: TypeLink(type))
        if case .missing = name { return (TypesStyle.menuName(name), true) }
        return (TypesStyle.menuName(name), false)
    }

    func branchWidth(_ branch: Int) -> CGFloat {
        textWidth(sheet.branches[branch], in: font) + 16
    }

    /// A line of text in a rect, vertically centered, cut with an ellipsis. The width it took.
    @discardableResult
    private func drawText(_ text: String, in rect: CGRect, ink: NSColor, font: NSFont? = nil, italic: Bool = false, align: NSTextAlignment = .left,
                          wave: Bool = false, strikes: Bool = false) -> CGFloat {
        guard !text.isEmpty, rect.width > 0 else { return 0 }
        var face = font ?? self.font
        if italic { face = NSFontManager.shared.convert(face, toHaveTrait: .italicFontMask) }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = align
        var attributes: [NSAttributedString.Key: Any] = [.font: face, .foregroundColor: ink, .paragraphStyle: style]
        if strikes { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        let line = String(text.prefix { $0 != "\n" })
        let height = ceil(face.ascender - face.descender + face.leading)
        let box = CGRect(x: rect.minX, y: rect.minY + (rect.height - height) / 2, width: rect.width, height: height)
        NSAttributedString(string: line, attributes: attributes).draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        let took = min(ceil(NSAttributedString(string: line, attributes: [.font: face]).size().width), rect.width)
        if wave {
            let start = align == .right ? rect.maxX - took : rect.minX
            FormMarks.wave(from: start, to: start + took, at: box.maxY - 1)
        }
        return took
    }

    /// Text that mentions shapes as a cell shows it: a pill for each, tinted as in the panel's boxes, a list's texts one after another with
    /// those there is no room for counted. How far it goes.
    @discardableResult
    private func drawMentions(_ texts: [MentionText], in rect: CGRect, ink: NSColor, wave: Bool) -> CGFloat {
        guard rect.width > 0 else { return 0 }
        let (fit, line) = fitted(texts, width: rect.width, ink: ink)
        let height = ceil(font.ascender - font.descender + font.leading)
        let box = CGRect(x: rect.minX, y: rect.minY + (rect.height - height) / 2, width: line.width + 1, height: height)
        fit.string(line).draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        if wave { FormMarks.wave(from: rect.minX, to: rect.minX + line.width, at: box.maxY - 1) }
        return line.width
    }

    private func fitted(_ texts: [MentionText], width: CGFloat, ink: NSColor) -> (fit: MentionFit, line: FittedMentions) {
        let fit = MentionFit(style: MentionTextStyle(font: font, color: ink, surface: .neutral), mentions: editor.mentions)
        return (fit, texts.count == 1 ? fit.fit(texts[0], width: width) : fit.fit(texts, width: width))
    }

    // MARK: What formulas say

    /// The width of a formula's `=` and the space after it.
    var equalsWidth: CGFloat { FormMarks.equalsWidth(in: font) }

    /// The quiet `=` at the start of a value's place.
    private func drawEquals(in rect: CGRect) {
        drawText("=", in: CGRect(x: rect.minX, y: rect.minY, width: equalsWidth, height: rect.height), ink: TypesStyle.formFaintInk)
    }

    /// What a formula came to where nothing is typed: a quiet `=` and the answer in the value's ink, what is nothing in the quiet one,
    /// and a trouble in a few words in the wrong red, with no `=`. The width it took.
    @discardableResult
    private func drawAnswer(_ say: FormulaSay, in rect: CGRect, align: NSTextAlignment) -> CGFloat {
        guard let answer = say.answer, let words = say.answerWords else { return 0 }
        var room = rect
        if align == .right {
            let took = textWidth(words, in: font) + (say.isWorkedOut ? equalsWidth : 0)
            room.origin.x = max(rect.maxX - took, rect.minX)
        }
        if say.isWorkedOut {
            drawEquals(in: room)
            room.origin.x += equalsWidth
            room.size.width = max(room.width - equalsWidth, 0)
        }
        let ink: NSColor
        switch answer {
        case .nothing: ink = TypesStyle.formFaintInk
        case .trouble: ink = TypesStyle.wrongInk
        default: ink = self.ink
        }
        return drawText(words, in: room, ink: ink) + (say.isWorkedOut ? equalsWidth : 0)
    }

    /// Where what is struck out stands: 8 points after a value typed over a type's formula, before one that is at the right. Cut where there
    /// is no room, as the value never is for it.
    func coveredRect(of cell: FieldCell, in rect: CGRect) -> CGRect? {
        guard let covered = cell.say?.covered else { return nil }
        let value: CGFloat
        switch cell.control {
        case .yesNo: value = TypesStyle.formBoxSize
        case .text where !cell.mentions.isEmpty, .oneOf where !cell.mentions.isEmpty: value = fitted(cell.mentions, width: rect.width, ink: ink).line.width
        case .text, .oneOf, .choice: value = textWidth(String(cell.shown.prefix { $0 != "\n" }), in: font)
        case .more: value = drawnWidth(ofMore: cell, in: rect)
        default: return nil
        }
        let took = min(textWidth(covered, in: font), rect.width - value - TypesStyle.formCoveredGap)
        guard took > 0 else { return nil }
        let x = cell.alignsRight ? rect.maxX - value - TypesStyle.formCoveredGap - took : rect.minX + value + TypesStyle.formCoveredGap
        return CGRect(x: x, y: rect.minY, width: took, height: rect.height)
    }

    /// What is struck out beside a value, in a quiet ink.
    private func drawCovered(of cell: FieldCell, in rect: CGRect) {
        guard let covered = cell.say?.covered, let place = coveredRect(of: cell, in: rect) else { return }
        drawText(covered, in: place, ink: TypesStyle.formNameInk, strikes: true)
    }

    /// The part of a cell its words are drawn in: a menu's chevron is after them.
    private func wordsRect(of cell: FieldCell, in rect: CGRect) -> CGRect {
        guard case .choice = cell.control else { return rect }
        return CGRect(x: rect.minX, y: rect.minY, width: max(rect.width - Self.chevronWidth, 0), height: rect.height)
    }

    private static let chevronWidth: CGFloat = 12

    /// The cell whose struck-out answer a press at the point is on, if one is.
    func coveredCell(atGrid point: CGPoint) -> FieldCell? {
        let place = line(atY: point.y)
        guard point.y >= 0, sheet.lines.indices.contains(place) else { return nil }
        for (column, cell) in sheet.lines[place].cells.enumerated() where cell.value != nil {
            let rect = wordsRect(of: cell, in: grid.cellRect(line: place, column: column))
            if coveredRect(of: cell, in: rect)?.insetBy(dx: -2, dy: 0).contains(point) == true { return cell }
        }
        return nil
    }

    /// A formula on its line under the value it fills: the `=` before it, its words in full ink where it is the shape's own and quiet
    /// where it is the type's, a draft in the quiet ink with its `=` marked, what is wrong with it underlined as a wrong value is.
    /// The words are the editor's while the keyboard is in them.
    private func drawFormula(_ line: FormulaSay.Line, in rect: CGRect, isEditing: Bool) {
        drawEquals(in: CGRect(x: rect.minX - equalsWidth, y: rect.minY, width: equalsWidth, height: rect.height))
        if line.text.isEmpty {
            if !isEditing { drawText(FieldWords.formula, in: rect, ink: TypesStyle.formFaintInk, italic: true) }
            return
        }
        if !isEditing { drawText(line.text, in: rect, ink: line.isOwn && !line.isDraft ? ink : TypesStyle.formNameInk) }
        guard let wrong = line.wrong else { return }
        FormMarks.wave(under: wrong, of: line.text, in: rect, font: font, scrolled: isEditing ? cellClip.documentVisibleRect.minX : 0)
    }

    // MARK: Lines

    func drawLines(in dirty: NSRect) {
        let row = TypesStyle.formRowHeight
        if sheet.lines.isEmpty {
            if presentation == .card {
                drawText(FieldWords.noFields, in: CGRect(x: TypesStyle.formPadX, y: 0, width: grid.bounds.width - 2 * TypesStyle.formPadX, height: row),
                         ink: TypesStyle.formFaintInk, italic: true)
            }
            return
        }
        let first = max(line(atY: dirty.minY), 0), last = min(line(atY: dirty.maxY), sheet.lines.count - 1)
        guard first <= last else { return }
        for place in first...last { drawLine(place) }
        if let stop = focus, stop.line >= 0, stop.line <= last, stop.line >= first { drawFocus(stop) }
    }

    private func drawLine(_ place: Int) {
        let held = sheet.lines[place]
        let row = grid.lineRect(place)
        let nameRow = CGRect(x: row.minX, y: row.minY, width: row.width, height: TypesStyle.formRowHeight)
        if let isOpen = held.disclosure { drawTriangle(isOpen, at: CGPoint(x: TypesStyle.formPadX + CGFloat(held.depth) * TypesStyle.formIndent + 3, y: nameRow.midY)) }
        if let name = held.name {
            let rect = grid.nameRect(place)
            var space = rect
            let tail = (held.isNeeded ? TypesStyle.formDot + 6 : 0) + (held.chip == nil ? 0 : chipWidth(held.chip!) + 6)
            space.size.width = max(rect.width - tail, 0)
            let took = drawText(name, in: space, ink: TypesStyle.formNameInk)
            var x = rect.minX + took + 6
            if held.isNeeded {
                TypesStyle.neededInk.setFill()
                NSBezierPath(ovalIn: CGRect(x: x, y: nameRow.midY - TypesStyle.formDot / 2, width: TypesStyle.formDot, height: TypesStyle.formDot)).fill()
                x += TypesStyle.formDot + 6
            }
            if let chip = held.chip { drawChip(chip, at: CGPoint(x: x, y: nameRow.midY - TypesStyle.formChipHeight / 2)) }
        }
        for column in held.cells.indices { drawCell(held.cells[column], line: place, column: column, held: held) }
    }

    private func drawCell(_ cell: FieldCell, line: Int, column: Int, held: FieldLine) {
        var rect = grid.cellRect(line: line, column: column)
        let isEditing = editorStop == FieldStop(line: line, column: column) && !cellClip.isHidden
        let dim: CGFloat = cell.isEditable || isReadOnly == false ? 1 : TypesStyle.formDimmed
        let wrong = cell.mark == .wrong, needed = cell.mark == .needed
        let atRight = mode == .kinds
        switch cell.control {
        case .json:
            drawJSON(cell, in: rect, line: line)
        case .text, .oneOf:
            let align: NSTextAlignment = cell.alignsRight ? .right : .left
            if cell.shown.isEmpty, let say = cell.say, say.answer != nil {
                // Nothing is typed where a formula fills the value: its answer stands in the place, as the board says it.
                if !isEditing || cellEditor.string.isEmpty { drawAnswer(say, in: rect, align: align) }
                return
            }
            guard !isEditing else { return }
            if cell.shown.isEmpty {
                drawText(cell.placeholder, in: rect, ink: needed ? TypesStyle.neededInk : TypesStyle.formFaintInk, italic: true, align: align)
            } else if cell.mentions.contains(where: \.mentionsAny) {
                drawMentions(cell.mentions, in: rect, ink: wrong ? TypesStyle.wrongInk : ink, wave: wrong)
                drawCovered(of: cell, in: rect)
            } else {
                drawText(cell.shown, in: rect, ink: wrong ? TypesStyle.wrongInk : ink, align: align, wave: wrong)
                drawCovered(of: cell, in: rect)
            }
        case .yesNo:
            if cell.value == nil, let say = cell.say, let on = say.box {
                drawEquals(in: rect)
                drawBox(on, at: CGPoint(x: rect.minX + equalsWidth, y: rect.midY), dim: isReadOnly ? TypesStyle.formDimmed : 1)
            } else {
                drawBox(cell.value == .bool(true), at: CGPoint(x: rect.minX, y: rect.midY), dim: isReadOnly ? TypesStyle.formDimmed : 1)
                drawCovered(of: cell, in: rect)
            }
        case .choice:
            rect = wordsRect(of: cell, in: rect)
            if cell.shown.isEmpty, let say = cell.say, say.answer != nil {
                drawAnswer(say, in: rect, align: .left)
            } else if cell.shown.isEmpty {
                drawText(cell.placeholder, in: rect, ink: needed ? TypesStyle.neededInk : TypesStyle.formFaintInk, italic: true)
            } else {
                drawText(cell.shown, in: rect, ink: wrong ? TypesStyle.wrongInk : ink.withAlphaComponent(dim), wave: wrong)
                drawCovered(of: cell, in: rect)
            }
            if !isReadOnly { drawGlyph("⌄", at: CGPoint(x: rect.maxX + 2, y: rect.minY - 2), in: rect.height) }
        case .formula(let line):
            drawFormula(line, in: rect, isEditing: isEditing)
        case .newValue:
            if !isEditing || cellEditor.string.isEmpty { drawText(cell.placeholder, in: rect, ink: TypesStyle.formFaintInk, italic: true) }
        case .problem(let said):
            drawText(said, in: rect, ink: TypesStyle.wrongInk)
        case .more(let summary):
            if cell.value == nil, let say = cell.say, say.answer != nil {
                let took = drawAnswer(say, in: CGRect(x: rect.minX, y: rect.minY, width: max(rect.width - Self.chevronWidth, 0), height: rect.height), align: .left)
                drawGlyph("›", at: CGPoint(x: rect.minX + took + 5, y: rect.minY), in: rect.height)
            } else {
                drawMore(summary, of: cell, in: rect, right: atRight)
                drawCovered(of: cell, in: rect)
            }
        case .check(let on):
            let gutter = CGPoint(x: rect.minX - TypesStyle.formCheckWidth + TypesStyle.formBoxSize / 2, y: rect.midY)
            if on { drawCheckMark(at: gutter, dim: cell.isEditable ? 1 : TypesStyle.formDimmed) }
            drawText(cell.shown, in: rect, ink: ink.withAlphaComponent(cell.isEditable || !isReadOnly ? 1 : 0.7))
        case .clear:
            drawText(cell.shown, in: rect, ink: TypesStyle.formNameInk)
        case .note:
            drawNote(cell, in: rect, isEditing: picking?.stop == FieldStop(line: line, column: column))
        case .label(let text):
            drawText(text, in: rect, ink: text == FieldWords.none ? TypesStyle.formFaintInk : TypesStyle.formNameInk, italic: text == FieldWords.none,
                     align: atRight ? .right : .left)
        }
    }

    /// A note: its pill (the live name; dashed while the note is gone; red with the wave when the cell is marked wrong), its words
    /// when it names no note, and the placeholder for none.
    private func drawNote(_ cell: FieldCell, in rect: CGRect, isEditing: Bool) {
        guard !isEditing else { return }
        let wrong = cell.mark == .wrong
        if let pill = notePill(of: cell, width: rect.width), let box = notePillRect(of: cell, in: rect) {
            let drawn = noteStyle(wrong: wrong).pill(pill.attachment)
            drawn.draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            if wrong { FormMarks.wave(from: box.minX + TypesStyle.pillWaveInset, to: box.maxX - TypesStyle.pillWaveInset, at: box.maxY - 3) }
        } else if cell.shown.isEmpty {
            drawText(cell.placeholder, in: rect, ink: cell.mark == .needed ? TypesStyle.neededInk : TypesStyle.formFaintInk, italic: true)
        } else {
            drawText(cell.shown, in: rect, ink: wrong ? TypesStyle.wrongInk : ink, wave: wrong)
        }
    }

    /// The panel's box: a rounded outline (red when the value is wrong, accent while it has the keyboard) around the JSON, in
    /// the monospaced face, the first twelve lines; under it `Not JSON` while what was typed does not parse. The editor
    /// is over it while it has the keyboard.
    private func drawJSON(_ cell: FieldCell, in box: CGRect, line: Int) {
        let isEditing = jsonStop == FieldStop(line: line, column: 0) && !jsonClip.isHidden
        let text = jsonText(of: cell)
        let outline = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: TypesStyle.formJSONRadius, yRadius: TypesStyle.formJSONRadius)
        NSColor.textBackgroundColor.withAlphaComponent(0.5).setFill()
        outline.fill()
        (cell.mark == .wrong ? TypesStyle.wrongInk : isEditing ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        outline.lineWidth = 1
        outline.stroke()
        if !isEditing {
            let inner = box.insetBy(dx: TypesStyle.formJSONPad, dy: TypesStyle.formJSONPad)
            if text.isEmpty {
                drawText(cell.placeholder, in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: TypesStyle.formJSONLineHeight), ink: TypesStyle.formFaintInk,
                         font: TypesStyle.formJSONFont, italic: true)
            } else {
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byClipping
                let attributes: [NSAttributedString.Key: Any] = [.font: TypesStyle.formJSONFont, .foregroundColor: cell.isEditable || !isReadOnly ? ink : ink.withAlphaComponent(0.7), .paragraphStyle: style]
                NSAttributedString(string: text, attributes: attributes).draw(with: inner, options: [.usesLineFragmentOrigin])
            }
        }
        if jsonErrors.contains(cell.path) {
            drawText(FieldWords.notJSON, in: CGRect(x: box.minX, y: box.maxY, width: box.width, height: TypesStyle.formRowHeight), ink: TypesStyle.wrongInk)
        }
    }

    /// A summary and `›`: faint italic for none, red and wavy for wrong, amber for needed; items cut to what fits, ended `+N`.
    private func drawMore(_ summary: FieldSummary, of cell: FieldCell, in rect: CGRect, right: Bool) {
        let mark = cell.mark
        let chevron = Self.chevronWidth
        var room = rect
        room.size.width = max(rect.width - chevron, 0)
        var text = summary.text, italic = false, color = ink
        switch summary {
        case .empty: italic = true; color = mark == .needed ? TypesStyle.neededInk : TypesStyle.formFaintInk
        case .items(let items): text = cut(items, toFit: room.width)
        case .json: color = TypesStyle.formNameInk
        default: break
        }
        if mark == .wrong { color = TypesStyle.wrongInk } else if mark == .needed, !italic { color = TypesStyle.neededInk }
        let took: CGFloat
        if !cell.mentions.isEmpty {
            took = drawMentions(cell.mentions, in: room, ink: color, wave: mark == .wrong)
            drawGlyph("›", at: CGPoint(x: rect.minX + took + 5, y: rect.minY), in: rect.height)
        } else if right {
            took = drawText(text, in: room, ink: color, italic: italic, align: .right, wave: mark == .wrong)
            drawGlyph("›", at: CGPoint(x: rect.maxX - chevron + 4, y: rect.minY), in: rect.height)
        } else {
            took = drawText(text, in: room, ink: color, italic: italic, wave: mark == .wrong)
            drawGlyph("›", at: CGPoint(x: rect.minX + took + 5, y: rect.minY), in: rect.height)
        }
    }

    /// How far a summary and the `›` after it go.
    private func drawnWidth(ofMore cell: FieldCell, in rect: CGRect) -> CGFloat {
        guard case .more(let summary) = cell.control else { return 0 }
        let room = max(rect.width - Self.chevronWidth, 0)
        if !cell.mentions.isEmpty { return fitted(cell.mentions, width: room, ink: ink).line.width + Self.chevronWidth }
        var words = summary.text
        if case .items(let items) = summary { words = cut(items, toFit: room) }
        return min(textWidth(words, in: font), room) + Self.chevronWidth
    }

    /// `a, b, +3`: the items that fit the width, then how many are left.
    func cut(_ items: [String], toFit width: CGFloat) -> String {
        for count in stride(from: items.count, through: 1, by: -1) {
            let text = items.prefix(count).joined(separator: ", ") + (count < items.count ? ", +\(items.count - count)" : "")
            if textWidth(text, in: font) <= width { return text }
        }
        return items.count > 1 ? "\(items[0]), +\(items.count - 1)" : items.first ?? ""
    }

    private func drawGlyph(_ glyph: String, at point: CGPoint, in height: CGFloat) {
        drawText(glyph, in: CGRect(x: point.x, y: point.y, width: 12, height: height), ink: TypesStyle.formFaintInk)
    }

    private func drawBox(_ on: Bool, at center: CGPoint, dim: CGFloat) {
        let size = TypesStyle.formBoxSize
        let rect = CGRect(x: center.x, y: center.y - size / 2, width: size, height: size)
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        if on {
            NSColor.controlAccentColor.withAlphaComponent(dim).setFill()
            path.fill()
            drawCheckMark(at: CGPoint(x: rect.midX, y: rect.midY), dim: dim, ink: .white)
        } else {
            TypesStyle.formFaintInk.withAlphaComponent(dim).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    private func drawCheckMark(at center: CGPoint, dim: CGFloat, ink: NSColor? = nil) {
        let path = NSBezierPath()
        path.lineWidth = 1.6
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to: CGPoint(x: center.x - 3.5, y: center.y))
        path.line(to: CGPoint(x: center.x - 1, y: center.y + 3))
        path.line(to: CGPoint(x: center.x + 3.5, y: center.y - 3))
        (ink ?? NSColor.controlAccentColor).withAlphaComponent(dim).setStroke()
        path.stroke()
    }

    private func drawTriangle(_ open: Bool, at center: CGPoint) {
        let path = NSBezierPath()
        if open {
            path.move(to: CGPoint(x: center.x - 4, y: center.y - 2))
            path.line(to: CGPoint(x: center.x + 4, y: center.y - 2))
            path.line(to: CGPoint(x: center.x, y: center.y + 3))
        } else {
            path.move(to: CGPoint(x: center.x - 2, y: center.y - 4))
            path.line(to: CGPoint(x: center.x - 2, y: center.y + 4))
            path.line(to: CGPoint(x: center.x + 3, y: center.y))
        }
        path.close()
        TypesStyle.formFaintInk.setFill()
        path.fill()
    }

    /// The type's chip: its color faint with a line of it and its title in the color's ink; a type that is gone,
    /// dashed and italic; no title, gray.
    @discardableResult
    func drawChip(_ type: ShapeID, at origin: CGPoint) -> CGFloat {
        let (text, isGone) = chipName(type)
        let font = TypesStyle.formChipFont
        let width = textWidth(text, in: font) + 2 * TypesStyle.formChipPad
        let rect = CGRect(x: origin.x, y: origin.y, width: width, height: TypesStyle.formChipHeight)
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: rect.height / 2, yRadius: rect.height / 2)
        let untitled = text == TypesStyle.untitledType
        if isGone {
            NSColor.labelColor.withAlphaComponent(0.35).setStroke()
            path.setLineDash([2, 2], count: 2, phase: 0)
            path.lineWidth = 1
            path.stroke()
            drawText(text, in: rect.insetBy(dx: TypesStyle.formChipPad, dy: 0), ink: NSColor.labelColor.withAlphaComponent(0.65), font: font, italic: true)
            return width
        }
        let tint = untitled ? TypeColors.gray : editor.types?.look(of: type).light ?? TypeColors.gray
        tint.color.withAlphaComponent(TypesStyle.formChipFill).setFill()
        path.fill()
        tint.color.withAlphaComponent(TypesStyle.formChipStroke).setStroke()
        path.lineWidth = 1
        path.stroke()
        drawText(text, in: rect.insetBy(dx: TypesStyle.formChipPad, dy: 0), ink: untitled ? NSColor.secondaryLabelColor : tint.ink, font: font)
        return width
    }

    private func drawFocus(_ stop: FieldStop) {
        let rect: CGRect
        if stop.column == -1, let held = line(at: stop), held.cells.count != 1 || held.disclosure != nil {
            rect = grid.lineRect(stop.line).insetBy(dx: TypesStyle.formPadX - 2, dy: 1)
        } else {
            rect = grid.cellRect(line: stop.line, column: max(stop.column, 0)).insetBy(dx: -3, dy: 1)
        }
        let path = NSBezierPath(roundedRect: rect, xRadius: TypesStyle.formFocusRadius, yRadius: TypesStyle.formFocusRadius)
        path.lineWidth = TypesStyle.formFocusWidth
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }

    // MARK: The header

    func drawHeader(in dirty: NSRect) {
        if let back = metrics.back, let words = sheet.back {
            drawText(words, in: back, ink: NSColor.controlAccentColor)
        }
        if let row = metrics.chip, let type = sheet.chip { drawChip(type, at: CGPoint(x: row.minX, y: row.midY - TypesStyle.formChipHeight / 2)) }
        if metrics.branches != nil {
            for branch in sheet.branches.indices {
                let rect = header.branchRect(branch)
                let picked = branch == sheet.branch
                if picked {
                    NSColor.controlAccentColor.withAlphaComponent(0.15).setFill()
                    NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
                }
                drawText(sheet.branches[branch], in: rect, ink: picked ? ink : TypesStyle.formNameInk, align: .center)
                if let stop = focus, stop.line == -1, stop.column == branch {
                    let path = NSBezierPath(roundedRect: rect.insetBy(dx: -1, dy: -1), xRadius: 5, yRadius: 5)
                    path.lineWidth = TypesStyle.formFocusWidth
                    NSColor.controlAccentColor.setStroke()
                    path.stroke()
                }
            }
        }
        if let band = metrics.names, case .table(let names) = sheet.layout {
            let offset = scroll.contentView.bounds.minX
            let share = (grid.bounds.width - 2 * TypesStyle.formPadX) / CGFloat(max(names.count, 1))
            let sample = sheet.lines.first?.cells ?? []
            for (column, name) in names.enumerated() {
                let rect = CGRect(x: TypesStyle.formPadX + CGFloat(column) * share - offset, y: band.minY, width: share - TypesStyle.formGap + 2, height: band.height)
                let right = sample.indices.contains(column) && sample[column].alignsRight
                drawText(name, in: rect, ink: TypesStyle.formFaintInk, font: TypesStyle.formNamesFont, align: right ? .right : .left)
            }
            NSColor.separatorColor.setFill()
            CGRect(x: TypesStyle.formPadX, y: band.maxY - 1, width: band.width, height: 1).fill()
        }
    }
}
