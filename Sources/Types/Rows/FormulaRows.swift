import AppKit
import Canvas
import CoreText
import Formulas
import Palette

// What a type's note says of a field that a formula fills: the formula, where its kind would stand. Beside the name, at the right,
// when both fit with room between; else on lines of its own under the name, from the names' left edge, wrapped at words. What it
// reads is in full ink, the `=` and what is between quiet, words in quotes a little less so; what is wrong with it is underlined
// as a wrong value is. The room it takes depends on the width, which is why a note's rows are asked for a height at a width.

/// The words of a formula row, for the room they take: the name of the row, the formula after its `=`, and how many shapes say
/// something of their own over it.
public struct FormulaRowWords: Hashable, Sendable {
    public var name: String
    public var text: String
    /// Where the words of a color are, which stands a dot of it before them: a formula that gives a color says which in each.
    public var dots: [FormulaDot]
    public var typedOver: Int
    /// How tall the field is that the formula is being written in, over the words: they are not drawn, and the row leaves it its room.
    /// Nil while it is not written.
    public var writtenIn: CGFloat?

    public init(name: String, text: String, dots: [FormulaDot] = [], typedOver: Int = 0, writtenIn: CGFloat? = nil) {
        self.name = name
        self.text = text
        self.dots = dots
        self.typedOver = typedOver
        self.writtenIn = writtenIn
    }
}

/// A dot of a color before the words that name it in a formula: where in the text those begin, in characters, and the color.
public struct FormulaDot: Hashable, Sendable {
    public var offset: Int
    public var color: RGB

    public init(offset: Int, color: RGB) {
        self.offset = offset
        self.color = color
    }
}

extension TypesStyle {
    /// Between a row's name and the formula beside it, at least.
    static let formulaGap: CGFloat = 26
    /// A struck-out answer's words stand this far after the value's: 8 between the boxes of the two. They are drawn in this share of the
    /// ink, and go when less than `coveredLeast` is left of the column for them.
    static let coveredGap: CGFloat = 8 + 2 * placeOutset
    static let coveredStrength: CGFloat = 0.5
    /// Its strike is this far under the middle of the words.
    static let strikeDrop: CGFloat = 1.4
    /// A value's name that is nothing yet is underlined with dots this thick, this far under the middle of the words.
    static let neededUnderline: CGFloat = 1.5
    static let neededUnderlineDrop: CGFloat = 8.5
    /// The middle of the line that adds a value stands at least this far from the paper's foot, and it is pressed this far to each side of
    /// it where the rows leave it less: up to the place of the value over it.
    static let newLineMargin: CGFloat = 9.5
    static let newLineReach: CGFloat = 8
    /// What `2 typed over` is set in, and the room it takes with the formula beside it: its own padding, to each side, and the gap
    /// between it and the formula.
    static let overFontSize: CGFloat = 12
    static let overPadding: CGFloat = 5
    static let overGap: CGFloat = 6
    static let overHeight: CGFloat = 18
    /// A field a formula is written in stands on the name's line while it is no taller than this: a row's height and a point each way.
    static let fieldOnALine = rowHeight + 2
    /// Between a row's name and the field on its line.
    static let fieldGap: CGFloat = 10
    /// A line of a formula under its name is this tall; the first starts a point under the name's row, and the last leaves two.
    static let formulaLineHeight: CGFloat = 19
    static let formulaTop: CGFloat = 1
    static let formulaBottom: CGFloat = 2
    /// What a formula's `=` and the words between what it reads are drawn at, and a quoted text.
    static let quietStrength: CGFloat = 0.6
    static let quotedStrength: CGFloat = 0.8
    /// The quiet ink: a `=`, and what lies between what a formula reads.
    static var quietInk: CGColor { rowInk.withAlphaComponent(quietStrength).cgColor }
    /// Between a worked-out value's `=` and the value.
    static let answerGap: CGFloat = 4
    /// What a value's place stands out from its words to each side, and how tall it is in a row.
    static let placeOutset: CGFloat = 4
    static let placeHeight: CGFloat = 19
}

@MainActor
enum FormulaRows {
    /// How one formula row sits in a block of one width.
    @MainActor
    struct Layout {
        /// The formula stands at the right of the name's row.
        var isBeside: Bool
        /// The formula's lines, as ranges of its text with the `= ` before it: one when it is beside.
        var lines: [NSRange]
        /// The width of the formula whole, on one line.
        var width: CGFloat
        /// The width of what says how many are typed over, none for none.
        var countWidth: CGFloat = 0
        /// How tall the field is that the formula is being written in, in the place of its lines.
        var writtenIn: CGFloat?

        /// How tall the row is.
        var height: CGFloat {
            guard !isBeside else { return TypesStyle.rowHeight }
            return TypesStyle.rowHeight + TypesStyle.formulaTop + (writtenIn ?? CGFloat(lines.count) * TypesStyle.formulaLineHeight) + TypesStyle.formulaBottom
        }

        /// What it takes past the one line a row is.
        var extra: CGFloat { height - TypesStyle.rowHeight }
    }

    private struct Key: Hashable {
        let words: FormulaRowWords
        let width: CGFloat
    }

    private static var layouts: [Key: Layout] = [:]
    private static let capacity = 2_048

    static let font = NSFont.systemFont(ofSize: TypesStyle.rowFontSize)

    /// What stands before the words of a color: a dot, then a thin space.
    static let dot = "\u{25CF}\u{2009}"

    /// The text of a row's formula with a dot where each of the words of a color begins.
    static func spelled(_ words: FormulaRowWords) -> String {
        guard !words.dots.isEmpty else { return words.text }
        let characters = Array(words.text), places = Set(words.dots.map(\.offset))
        var spelled = ""
        for (index, character) in characters.enumerated() {
            if places.contains(index) { spelled += dot }
            spelled.append(character)
        }
        return spelled
    }

    /// How `words` sit in a block `width` wide. Kept by what is asked: a note is laid out again at every frame it grows and shrinks in.
    static func layout(of words: FormulaRowWords, at width: CGFloat) -> Layout {
        let key = Key(words: words, width: width)
        if let kept = layouts[key] { return kept }
        if layouts.count >= capacity { layouts.removeAll(keepingCapacity: true) }
        let text = FormulaEntry.said(spelled(words))
        let plain = NSAttributedString(string: text, attributes: [.font: font])
        let whole = CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(plain), nil, nil, nil))
        let name = FieldLines.width(of: words.name, .name)
        let count = words.typedOver > 0 ? FieldLines.width(of: FieldWords.typedOver(words.typedOver), .count) : 0
        let counted = count > 0 ? count + 2 * TypesStyle.overPadding + TypesStyle.overGap : 0
        let isBeside = name + whole + TypesStyle.formulaGap + counted <= width
        let made: Layout
        if let field = words.writtenIn {
            // Beside the name the field is over what says how many are typed over; under it, that stays.
            let staysBeside = isBeside && field <= TypesStyle.fieldOnALine
            made = Layout(isBeside: staysBeside, lines: [], width: whole, countWidth: staysBeside ? 0 : count, writtenIn: field)
        } else if isBeside {
            made = Layout(isBeside: true, lines: [NSRange(location: 0, length: plain.length)], width: whole, countWidth: count)
        } else {
            made = Layout(isBeside: false, lines: lines(of: plain, at: width), width: whole, countWidth: count)
        }
        layouts[key] = made
        return made
    }

    /// The lines a text breaks into at words in `width`: never an empty list.
    private static func lines(of text: NSAttributedString, at width: CGFloat) -> [NSRange] {
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        var lines: [NSRange] = [], start = 0
        while start < text.length {
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(max(1, width))))
            lines.append(NSRange(location: start, length: min(count, text.length - start)))
            start += count
        }
        return lines.isEmpty ? [NSRange(location: 0, length: 0)] : lines
    }

    // MARK: How it is drawn

    /// A formula in its inks, with where it is wrong, and its lines at the widths asked for.
    @MainActor
    final class Face {
        let text: NSAttributedString
        /// What is wrong, in the text's own units (UTF-16, with the `= `).
        let wrong: [NSRange]
        private var drawn: [CGFloat: [FieldLines.Line]] = [:]
        private var whole: FieldLines.Line?
        private var cut: [CGFloat: FieldLines.Line] = [:]

        init(text: NSAttributedString, wrong: [NSRange]) {
            self.text = text
            self.wrong = wrong
        }

        /// The text on one line, all of it.
        var line: FieldLines.Line {
            if let whole { return whole }
            let made = FieldLines.line(of: text)
            whole = made
            return made
        }

        /// The text on one line, cut to a value's column with an ellipsis where it is longer.
        func line(cutTo width: CGFloat) -> FieldLines.Line {
            if let kept = cut[width] { return kept }
            let made = FieldLines.line(of: text, cutTo: width)
            cut[width] = made
            return made
        }

        /// The lines of a layout, as Core Text lines; none while a field stands in their place. Kept by the width alone, though whether the formula
        /// stands beside its name is the name's to say too: one that fits beside some name is one line under another as well.
        func lines(of layout: Layout, at width: CGFloat) -> [FieldLines.Line] {
            guard layout.writtenIn == nil else { return [] }
            if let kept = drawn[width] { return kept }
            let made = layout.lines.map { FieldLines.line(of: text.attributedSubstring(from: $0)) }
            drawn[width] = made
            return made
        }
    }

    private struct FaceKey: Hashable {
        let text: String
        let wrong: Range<Int>?
        let isDraft: Bool
        let dots: [FormulaDot]
    }

    private static var faces: [FaceKey: Face] = [:]

    /// The formula's face: `wrong` is the range of its characters that are wrong (nil for none), a draft's `=` is marked too.
    static func face(of text: String, wrong: Range<Int>?, isDraft: Bool, dots: [FormulaDot] = []) -> Face {
        let key = FaceKey(text: text, wrong: wrong, isDraft: isDraft, dots: dots)
        if let kept = faces[key] { return kept }
        if faces.count >= capacity { faces.removeAll(keepingCapacity: true) }
        let made = makeFace(of: text, wrong: wrong, isDraft: isDraft, dots: dots)
        faces[key] = made
        return made
    }

    private static func makeFace(of text: String, wrong: Range<Int>?, isDraft: Bool, dots: [FormulaDot]) -> Face {
        let ink = TypesStyle.rowInk
        func attributes(_ strength: CGFloat) -> [NSAttributedString.Key: Any] {
            [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink.withAlphaComponent(strength).cgColor]
        }
        let result = NSMutableAttributedString(string: "= ", attributes: attributes(TypesStyle.quietStrength))
        var marked: [NSRange] = isDraft ? [NSRange(location: 0, length: 1)] : []
        // Pieces are in characters; the text is in UTF-16 after the `= `.
        let characters = Array(text)
        var offsets = [0]
        for character in characters { offsets.append(offsets[offsets.count - 1] + String(character).utf16.count) }
        var shift = 0
        for piece in FormulaPiece.of(text) {
            let strength: CGFloat = switch piece.part {
            case .reference: 1
            case .words: TypesStyle.quotedStrength
            case .quiet: TypesStyle.quietStrength
            }
            if let dot = dots.first(where: { $0.offset == piece.range.lowerBound }) {
                var inked = attributes(1)
                inked[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = NSColor(dot.color).cgColor
                result.append(NSAttributedString(string: Self.dot, attributes: inked))
                shift += Self.dot.utf16.count
            }
            result.append(NSAttributedString(string: piece.text, attributes: attributes(strength)))
            if let wrong, !wrong.clamped(to: piece.range).isEmpty {
                let inside = wrong.clamped(to: piece.range)
                marked.append(NSRange(location: 2 + shift + offsets[inside.lowerBound], length: offsets[inside.upperBound] - offsets[inside.lowerBound]))
            }
        }
        return Face(text: result, wrong: marked)
    }

    /// Where the words that say how many are typed over end: at the row's right when the formula is under the name, else before the
    /// formula, `formula` wide.
    static func countRight(of layout: Layout, formula: CGFloat, value: CGRect) -> CGFloat {
        layout.isBeside ? value.maxX - formula - TypesStyle.overPadding - TypesStyle.overGap : value.maxX
    }

    /// Draws a formula row's formula: beside the name at the value column's right, or in lines under the name from `row`'s left; and how
    /// many are typed over, on the name's line.
    static func draw(_ face: Face, layout: Layout, typedOver: Int = 0, row: CGRect, value: CGRect, to cg: CGContext) {
        let lines = face.lines(of: layout, at: row.width)
        if typedOver > 0, layout.countWidth > 0 {
            let line = FieldLines.line(FieldWords.typedOver(typedOver), .count)
            let right = countRight(of: layout, formula: lines.first?.width ?? layout.width, value: value)
            FieldLines.draw(line, at: right - line.width, midY: row.minY + TypesStyle.rowHeight / 2, in: cg)
        }
        for (place, line) in lines.enumerated() {
            let midY = lineMidY(of: place, layout: layout, row: row)
            let x = layout.isBeside ? value.maxX - line.width : row.minX
            FieldLines.draw(line, at: x, midY: midY, in: cg)
            for range in face.wrong {
                let covered = range.intersection(layout.lines[place])
                guard let covered, covered.length > 0 else { continue }
                let from = CTLineGetOffsetForStringIndex(line.line, covered.location - layout.lines[place].location, nil)
                let to = CTLineGetOffsetForStringIndex(line.line, covered.location + covered.length - layout.lines[place].location, nil)
                wave(from: x + from, to: x + max(to, from + 1), midY: midY, to: cg)
            }
        }
    }

    /// Where a line of the formula is, its middle: the one beside the name in the row's middle, the others under it.
    static func lineMidY(of line: Int, layout: Layout, row: CGRect) -> CGFloat {
        if layout.isBeside { return row.minY + TypesStyle.rowHeight / 2 }
        return row.minY + TypesStyle.rowHeight + TypesStyle.formulaTop + CGFloat(line) * TypesStyle.formulaLineHeight + TypesStyle.formulaLineHeight / 2
    }

    /// The box round a formula's words, as a lit value's is: the words' own with the place's room to each side. Where a field stands in
    /// their place, the room it is given: what `name` leaves of its line, or all of the line under it.
    static func place(of layout: Layout, name: String, row: CGRect, value: CGRect, lines: [FieldLines.Line]) -> CGRect {
        let outset = TypesStyle.placeOutset
        if let field = layout.writtenIn {
            let left = layout.isBeside ? row.minX + FieldLines.width(of: name, .name) + TypesStyle.fieldGap : row.minX - outset
            let top = layout.isBeside ? row.minY + (TypesStyle.rowHeight - field) / 2 : row.minY + TypesStyle.rowHeight + TypesStyle.formulaTop
            return CGRect(x: left, y: top, width: value.maxX + outset - left, height: field)
        }
        if layout.isBeside {
            let width = lines.first?.width ?? layout.width
            return CGRect(x: value.maxX - width - outset, y: row.midY - TypesStyle.placeHeight / 2, width: width + 2 * outset, height: TypesStyle.placeHeight)
        }
        let width = lines.map(\.width).max() ?? 0
        let top = row.minY + TypesStyle.rowHeight + TypesStyle.formulaTop
        return CGRect(x: row.minX - outset, y: top, width: width + 2 * outset,
                      height: CGFloat(lines.count) * TypesStyle.formulaLineHeight)
    }

    /// The box round the words that say how many are typed over, as a lit value's is round its words.
    static func countPlace(of layout: Layout, lines: [FieldLines.Line], row: CGRect, value: CGRect) -> CGRect? {
        guard layout.countWidth > 0 else { return nil }
        let right = countRight(of: layout, formula: lines.first?.width ?? layout.width, value: value) + TypesStyle.overPadding
        let width = layout.countWidth + 2 * TypesStyle.overPadding
        return CGRect(x: right - width, y: row.minY + (TypesStyle.rowHeight - TypesStyle.overHeight) / 2, width: width, height: TypesStyle.overHeight)
    }

    /// A wavy line, 1 point, under a wrong part of a row: as a wrong value has.
    static func wave(from start: CGFloat, to end: CGFloat, midY: CGFloat, to cg: CGContext) {
        guard end > start else { return }
        let y = midY + TypesStyle.waveDrop
        let path = CGMutablePath()
        path.move(to: CGPoint(x: start, y: y))
        var x = start
        while x < end {
            x = min(end, x + 1)
            path.addLine(to: CGPoint(x: x, y: y + TypesStyle.waveAmplitude * sin((x - start) / TypesStyle.wavePeriod * 2 * .pi)))
        }
        cg.saveGState()
        cg.addPath(path)
        cg.setStrokeColor(TypesStyle.wrongInk.cgColor)
        cg.setLineWidth(1)
        cg.strokePath()
        cg.restoreGState()
    }
}
