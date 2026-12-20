import AppKit
import CoreText

// Rows whose words go over onto more lines: most rows are a line each, whatever they say, cut short or slid past its end; a kind
// may have some whose words run on (a table's rule: `check (status in ('pending', 'paid', …))`) broken over lines instead, where
// they're wider than the shape is. The row stays one row, as tall as its lines. How it's broken is here, once: the kind draws it by
// this at rest, and the line it's typed in is broken in the same room, so nothing moves as the caret comes onto it.

/// How a row's words go over onto more lines (`LineModel.wrapped`), world units.
public struct LineWrapping: Hashable, Sendable {
    /// What its words are set in (a font never changes, so it's as safe on any thread as a number).
    public nonisolated(unsafe) let font: NSFont
    /// How much further down each line after the first is.
    public let pitch: CGFloat
    /// How much further in each line after the first starts, so a row gone over isn't read as two.
    public let indent: CGFloat
    /// What of the shape's width its words never have: from the paper's left edge to where they start, and from its right edge to
    /// where they end.
    public let sides: CGFloat
    /// The widest such a row makes its shape as it's typed: past it, its words go over.
    public let widest: CGFloat

    public init(font: NSFont, pitch: CGFloat, indent: CGFloat, sides: CGFloat, widest: CGFloat) {
        self.font = font
        self.pitch = pitch
        self.indent = indent
        self.sides = sides
        self.widest = widest
    }

    /// The room its words have in a shape `width` wide.
    public func room(in width: CGFloat) -> CGFloat { max(0, width - sides) }

    /// The lines `text` takes in a shape `width` wide: the UTF-16 range of each, the space it's broken at at the end of the line
    /// before. One, the whole of it, where it fits.
    @MainActor
    public func lines(of text: String, in width: CGFloat) -> [Range<Int>] { WrappedLines.ranges(of: text, as: self, in: room(in: width)) }

    /// How much taller than a row of one line `text` makes its row in a shape `width` wide.
    @MainActor
    public func extra(for text: String, in width: CGFloat) -> CGFloat { CGFloat(lines(of: text, in: width).count - 1) * pitch }

    /// How wide `text` is on one line.
    @MainActor
    func width(of text: String) -> CGFloat { WrappedLines.width(of: text, in: font) }

    /// The same for the text view a line is typed in: its lines as far down and as far in.
    var paragraph: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.headIndent = indent
        style.minimumLineHeight = pitch
        style.maximumLineHeight = pitch
        return style
    }

    /// Text exactly as wide as its room fits it, however the two sums were rounded: the kind's and the text view's.
    static let slack: CGFloat = 0.5
}

/// A row's words and how they go over. An object, so a row that has none (all but a table's rules) carries no more than a nil: an arrow
/// at a row reads every row of its shape.
public final class WrappedWords: Hashable, Sendable {
    public let text: String
    public let wrapping: LineWrapping

    public init(_ text: String, _ wrapping: LineWrapping) {
        self.text = text
        self.wrapping = wrapping
    }

    public static func == (one: WrappedWords, other: WrappedWords) -> Bool { one === other || one.text == other.text && one.wrapping == other.wrapping }
    public func hash(into hasher: inout Hasher) { hasher.combine(text) }

    /// How much taller than a row of one line it is in a shape `width` wide.
    @MainActor
    func extra(in width: CGFloat) -> CGFloat { wrapping.extra(for: text, in: width) }
}

/// Where words were broken, kept by the words and their room, so a shape laid out again breaks nothing again.
@MainActor
private enum WrappedLines {
    private struct Key: Hashable {
        let text: String
        let wrapping: LineWrapping
        let room: CGFloat
    }

    /// How many are kept; past it the lot is let go.
    private static let capacity = 4096
    private static var kept: [Key: [Range<Int>]] = [:]
    /// How wide a character of a font whose characters are all as wide is, nil for another font.
    private static var advances: [NSFont: CGFloat?] = [:]

    static func ranges(of text: String, as wrapping: LineWrapping, in room: CGFloat) -> [Range<Int>] {
        let length = text.utf16.count, whole = 0..<length
        guard length > 0, width(of: text, in: wrapping.font) > room + LineWrapping.slack else { return [whole] }
        let key = Key(text: text, wrapping: wrapping, room: room)
        if let known = kept[key] { return known }
        if kept.count >= capacity { kept.removeAll(keepingCapacity: true) }
        let setter = CTTypesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: wrapping.font]))
        var lines: [Range<Int>] = [], start = 0
        while start < length {
            let wide = room + LineWrapping.slack - (lines.isEmpty ? 0 : wrapping.indent)
            // Never none: a room too narrow for a character holds one all the same.
            let count = max(1, CTTypesetterSuggestLineBreak(setter, start, Double(max(1, wide))))
            lines.append(start..<min(length, start + count))
            start += count
        }
        kept[key] = lines
        return lines
    }

    static func width(of text: String, in font: NSFont) -> CGFloat {
        // Most rules are a line of plain letters in a font whose letters are as wide: counted, not set.
        if let advance = advance(of: font), text.utf8.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) { return CGFloat(text.utf8.count) * advance }
        return set(text, in: font)
    }

    private static func set(_ text: String, in font: NSFont) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font])), nil, nil, nil))
    }

    private static func advance(of font: NSFont) -> CGFloat? {
        if let known = advances[font] { return known }
        let advance: CGFloat? = font.isFixedPitch ? set(String(repeating: "0", count: 64), in: font) / 64 : nil
        advances[font] = .some(advance)
        return advance
    }
}

/// The lines of a shape that are taller than one: their row's words gone over (`LineWrapping`), or something the kind draws under
/// the row's own line (`LineModel.roomUnder`). Where the lines under them are, and how tall they are, which a kind lays itself out by
/// and the line editor, a fold and a drag find its lines by.
public struct TallLines: Equatable, Sendable {
    private struct Tall: Equatable {
        let line: Int
        let extra: CGFloat
        /// How much of it is under the row's own line.
        let under: CGFloat
        /// What those above it add.
        let above: CGFloat
    }

    private let tall: [Tall]
    /// What they add to the shape's height.
    public let total: CGFloat

    /// How much taller than one some lines are, in any order, by their words (`extras`) and by what is drawn under them (`under`); a
    /// line may be in both, and those that aren't may be left out.
    public init(_ extras: [(line: Int, extra: CGFloat)] = [], under: [(line: Int, room: CGFloat)] = []) {
        var rooms: [Int: (extra: CGFloat, under: CGFloat)] = [:]
        for (line, extra) in extras where extra > 0 { rooms[line, default: (0, 0)].extra += extra }
        for (line, room) in under where room > 0 { rooms[line, default: (0, 0)].under += room }
        var above: CGFloat = 0, tall: [Tall] = []
        for (line, room) in rooms.sorted(by: { $0.key < $1.key }) {
            tall.append(Tall(line: line, extra: room.extra + room.under, under: room.under, above: above))
            above += room.extra + room.under
        }
        self.tall = tall
        total = above
    }

    /// `rect`, where line `line` would be with every line as tall, moved down past the tall lines above it, and as tall as it is.
    public func rect(_ rect: CGRect, ofLine line: Int) -> CGRect {
        guard let last = tall.last(where: { $0.line <= line }) else { return rect }
        guard last.line == line else { return rect.offsetBy(dx: 0, dy: last.above + last.extra) }
        return CGRect(x: rect.minX, y: rect.minY + last.above, width: rect.width, height: rect.height + last.extra)
    }

    /// How much of line `line` is under its row's own line: 0 for most.
    public func under(_ line: Int) -> CGFloat { tall.first { $0.line == line }?.under ?? 0 }

    /// The same, without what is drawn under the row's own line: where its words are, and where a connection to it comes in.
    public func own(_ rect: CGRect, ofLine line: Int) -> CGRect {
        let whole = self.rect(rect, ofLine: line)
        return CGRect(x: whole.minX, y: whole.minY, width: whole.width, height: whole.height - under(line))
    }
}
