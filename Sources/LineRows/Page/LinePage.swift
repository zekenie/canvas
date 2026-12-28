import AppKit
import Canvas
import FullPage
import Selection

// A full page made of a shape's rows: the list has a row for each, under its header's words, and the contents have each row's form, the
// one its card is on the board, under the row's own line (`LinePageBody`). A kind says nothing for it but `fullPage()`: its rows, their
// grammars, their cards and its steps are what `lineRows(_:)` gave.

struct LinePage<Model: LineModel>: DetailPage {
    typealias Props = Model.Props
    let model: Model

    func parts(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> [PagePart] {
        var group: String?
        return model.rows(of: shape.props).compactMap { row in
            let id = model.id(of: row), context = LineContext(editor: editor, shape: shape.id, row: id)
            if model.isHeader(row) {
                group = printed(row, in: context)
                return nil
            }
            return PagePart(id: AnyHashable(id), label: label(of: row, in: context), group: group, searchText: said(by: row, in: context))
        }
    }

    func makeBody(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> any PageBody { LinePageBody(model: model, shape: shape.id, editor: editor) }

    func apply(_ edit: PageListEdit, to shape: ShapeID, in editor: CanvasEditor) -> Bool {
        guard let record = editor.document[shape]?.typed(as: Props.self) else { return false }
        let rows = model.rows(of: record.props)
        func row(_ part: AnyHashable) -> Row? { rows.first { AnyHashable(model.id(of: $0)) == part } }
        switch edit {
        case .delete(let part):
            guard let row = row(part) else { return false }
            return model.write([.delete([row])], to: shape, in: editor)
        case .move(let part, let down):
            guard let row = row(part) else { return false }
            return model.step(row, by: down ? 1 : -1, in: shape, editor)
        case .add(let part):
            // Nothing is written until it's typed, as on the board: a line waits under the part, with the keyboard.
            guard let body = editor.pages?.contents as? LinePageBody<Model> else { return false }
            return body.openLine(after: part)
        }
    }

    func summary(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> String? {
        model.noun.counted(model.rows(of: shape.props).count { !model.isHeader($0) })
    }

    /// The row the caret is on, or the one selected.
    func startingPart(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> AnyHashable? {
        if editor.editingShapeID == shape.id, case .row(let row) = editor.service(LineRowsService.self)?.session?.focus { return AnyHashable(row) }
        guard let items = editor.selectedItems, items.shape == shape.id, items.ids.count == 1 else { return nil }
        return items.ids.first
    }

    typealias Row = Model.Row

    /// A row's words as the list has them: its heading's, less what its group says.
    private func heading(of row: Row, in context: LineContext) -> (text: LineText, spans: [LineSpan]) {
        guard case .text(let text) = model.pageHeading(of: row, in: context).kind, let line = text.listed?(row, context) ?? text.lines(row, context).first else { return (LineText(""), []) }
        return (line, text.look(line, context).spans)
    }

    private func printed(_ row: Row, in context: LineContext) -> String { heading(of: row, in: context).text.string }

    /// The heading's chip, if it has one, and its other words in the colors they have there.
    private func label(of row: Row, in context: LineContext) -> PageLabel {
        let (line, spans) = heading(of: row, in: context)
        let words = NSMutableAttributedString(string: line.string, attributes: [.font: LinePageStyle.listFont, .foregroundColor: NSColor.labelColor])
        var chip: PageLabel.Chip?
        for span in spans where NSMaxRange(span.range) <= words.length {
            switch span.look {
            case .chip(let fill, let ink) where chip == nil && span.range.location == 0: chip = PageLabel.Chip((line.string as NSString).substring(with: span.range), fill: fill, ink: ink)
            case .tinted(let ink), .pill(_, let ink): words.addAttribute(.foregroundColor, value: ink, range: span.range)
            case .keyword: words.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: span.range)
            default: break
            }
        }
        if let chip {
            var end = (chip.text as NSString).length
            while end < words.length, (line.string as NSString).character(at: end) == 0x20 { end += 1 }
            words.deleteCharacters(in: NSRange(location: 0, length: end))
        }
        // Under its group's heading a row is short ("GET /"); said on its own, it's whole.
        let name = model.card(of: row, in: context)?.header.name ?? ""
        return PageLabel(chip: chip, words: words, spoken: name.isEmpty ? nil : name)
    }

    /// Every line of its form that says something, its label before it.
    private func said(by row: Row, in context: LineContext) -> [String] {
        guard let card = model.card(of: row, in: context) else { return [] }
        return [card.header.name] + card.lines.flatMap { line -> [String] in
            guard line.isShown(row), !line.isInHeading, !line.isEmpty(row, in: context) else { return [] }
            return line.said(row, in: context).map { "\(line.label) \($0)" }
        }
    }
}

extension LineCardLine {
    /// What it says of `row`, a list's lines each on its own.
    func said(_ row: Row, in context: LineContext) -> [String] {
        switch kind {
        case .text(let text): text.lines(row, context).map(\.string)
        case .toggle(let get, _): get(row) ? [LineCardStyle.yes] : []
        case .choice(_, let get, _): get(row).map { [$0] } ?? []
        }
    }
}

extension LineModel {
    /// A row one place up or down, as ⌥↑ and ⌥↓ move one while it's typed in; false at the end, where there's nowhere to go.
    func step(_ row: Row, by delta: Int, in shape: ShapeID, _ editor: CanvasEditor) -> Bool {
        guard let props = editor.document[shape]?.typed(as: Props.self)?.props else { return false }
        let rows = rows(of: props)
        guard let at = rows.firstIndex(where: { id(of: $0) == id(of: row) }), rows.indices.contains(at + delta) else { return false }
        var moved = rows
        guard !applying(.move(rows[at], to: at + delta), to: &moved) || moved != rows else { return false }
        return write([.move(rows[at], to: at + delta)], to: shape, in: editor, coalescing: LineMoveRun(shape: shape, row: id(of: row)))
    }
}

/// A page of rows' measures and inks, view points: what isn't a card's (`LineCardStyle`) or every page's (`PageStyle`).
@MainActor
enum LinePageStyle {
    static let listFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let headingFont = NSFont.monospacedSystemFont(ofSize: 17, weight: .semibold)
    static let groupFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    static let chipFont = NSFont.systemFont(ofSize: 11.5, weight: .bold)
    static let chipHeight: CGFloat = 20
    static let chipRadius: CGFloat = 3.5
    static let chipPadding: CGFloat = 7
    static let labelWidth: CGFloat = 104
    /// How far the band behind the line with the keyboard reaches past the column at each side.
    static let bleed: CGFloat = 10
    static let headingHeight: CGFloat = 26
    /// Under a row's heading, before its lines.
    static let headingGap: CGFloat = 9
    /// Under the shape's own lines, a row's form (past its own padding), and the last of them.
    static let shapeGap: CGFloat = 2
    static let rowGap: CGFloat = 10
    static let bottom: CGFloat = 40
    /// From a hairline to a row's heading, and to a header's.
    static let rowTop: CGFloat = 22
    static let headerTop: CGFloat = 19
    /// What's kept in view round the line with the keyboard.
    static let focusMargin: CGFloat = 24
    /// How long a line an agent changed stays lit.
    static let litTime: Duration = .seconds(2)
    /// A block this near the top as the contents scroll is the one they're at.
    static let topSlack: CGFloat = 36
    /// How far past the window, in windows, forms are made ahead and kept.
    static let ahead: CGFloat = 0.75
    static let kept: CGFloat = 2

    /// The shape's own lines: labels and values, all of them.
    static let shapeLook = LineFormLook(padding: bleed, top: 0, showsHeader: false, lineHeight: LineCardStyle.lineHeight, labelWidth: labelWidth, folds: false, bandInset: 0, lead: nil)

    /// A row's: its own line large, then its lines, those that hold nothing in one.
    static func rowLook(_ style: LineStyle) -> LineFormLook {
        LineFormLook(padding: bleed, top: 0, showsHeader: false, lineHeight: LineCardStyle.lineHeight, labelWidth: labelWidth, folds: true, bandInset: 0,
                     lead: (heading(from: style, font: headingFont, ink: .labelColor), headingHeight, headingGap))
    }

    /// A header's: its words alone, quiet.
    static var headerLook: LineFormLook {
        LineFormLook(padding: bleed, top: 0, showsHeader: false, lineHeight: LineCardStyle.lineHeight, labelWidth: labelWidth, folds: true, bandInset: 0,
                     lead: (heading(from: nil, font: groupFont, ink: .secondaryLabelColor), headingHeight, headingGap))
    }

    private static func heading(from kind: LineStyle?, font: NSFont, ink: NSColor) -> LineStyle {
        var style = LineStyle(font: font, codeFont: font, ink: ink, secondaryInk: .secondaryLabelColor, textInset: 0, trailingInset: 0, gutterMiddle: 0,
                              markSize: LineCardStyle.markSize, band: LineCardStyle.band, bandInset: 0)
        guard kind?.chipFont != nil else { return style }
        style.chipFont = chipFont
        style.chipHeight = chipHeight
        style.chipRadius = chipRadius
        style.chipPadding = chipPadding
        return style
    }

    static func changed(_ names: [String], _ noun: LineNoun) -> String {
        names.count == 1 ? "\(names[0]) changed" : "\(noun.counted(names.count)) changed"
    }
}
