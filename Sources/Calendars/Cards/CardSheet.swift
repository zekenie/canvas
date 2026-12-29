import AppKit
import CoreText
import Palette

/// What a card draws, laid out: its lines of text, cut to their room, and its rectangles, each where it goes from the card's top left corner.
/// Made once for what a card says and how big it is (`CardSheets`), and drawn as it is every frame after.
@MainActor
struct CardSheet {
    private enum Piece {
        case text(CTLine, at: CGPoint)
        case rect(CGRect, corner: CGFloat, RGB)
    }

    /// Part of a field's words as set on one line: where they start in the field (UTF-16) and the box they're drawn in.
    private struct Span {
        let start: Int
        let line: CTLine
        let length: Int
        let box: CGRect
    }

    private var pieces: [Piece] = []
    private var spans: [String: [Span]] = [:]
    /// Where the picture of its board goes.
    var well: CGRect?
    /// The fields with a line that ends in "…".
    private(set) var cut: Set<String> = []
    /// How much is seen of each text that is of no field, in points of its width.
    private(set) var seen: [String: CGFloat] = [:]

    /// How much is seen of a field's words, in points of their width over all their lines.
    func shown(_ field: String) -> CGFloat { (spans[field] ?? []).reduce(0) { $0 + $1.box.width } }

    private static func set(_ text: String, _ font: NSFont, _ ink: RGB) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink.cgColor])
    }

    private static func width(_ line: CTLine) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) }

    /// How wide `text` is on one line.
    static func width(of text: String, _ font: NSFont) -> CGFloat { width(CTLineCreateWithAttributedString(set(text, font, .black))).rounded(.up) }

    /// How far lower a line in `font` goes than one in `other` beside it, for the two to stand on one baseline.
    static func level(_ font: NSFont, with other: NSFont) -> CGFloat { (other.ascender + other.descender - font.ascender - font.descender) / 2 }

    /// `text`, whatever it holds, as one line says it.
    static func oneLine(_ text: String) -> String { text.split(whereSeparator: \.isNewline).joined(separator: " ") }

    mutating func rect(_ rect: CGRect, corner: CGFloat = 0, _ color: RGB) { pieces.append(.rect(rect, corner: corner, color)) }

    /// One line from `start`, its middle at `middle`, ending in "…" where it's wider than `room`; how wide it came out. `field` keeps where
    /// it went, for `rects(of:in:)`.
    @discardableResult
    mutating func line(_ text: String, _ font: NSFont, _ ink: RGB, at start: CGFloat, middle: CGFloat, room: CGFloat, as field: String? = nil) -> CGFloat {
        wrapped(text, font, ink, in: CGRect(x: start, y: middle, width: room, height: 0), lineHeight: 0, most: 1, as: field).width
    }

    /// Lines from the top of `box`, `most` of them, broken between words, the last ending in "…" where there's more: how many there are, and
    /// how wide the widest is.
    @discardableResult
    mutating func wrapped(_ text: String, _ font: NSFont, _ ink: RGB, in box: CGRect, lineHeight: CGFloat, most: Int,
                          as field: String? = nil) -> (lines: Int, width: CGFloat) {
        guard box.width > 4, most > 0, !text.isEmpty else { return (0, 0) }
        let string = Self.set(text, font, ink), whole = string.length
        let setter = CTTypesetterCreateWithAttributedString(string)
        var start = 0, lines = 0, widest: CGFloat = 0
        while start < whole, lines < most {
            let natural = max(CTTypesetterSuggestLineBreak(setter, start, Double(box.width)), 1)
            let full = CTTypesetterCreateLine(setter, CFRange(location: start, length: natural))
            var line = full, shown = natural, visible = Self.width(full) - CGFloat(CTLineGetTrailingWhitespaceWidth(full))
            if lines == most - 1, start + natural < whole {
                if let field { cut.insert(field) }
                let dots = CTLineCreateWithAttributedString(Self.set("…", font, ink))
                // Its paragraph to the end, cut where the room is; and cut all the same where only what comes after it is left out.
                let rest = string.attributedSubstring(from: NSRange(location: start, length: whole - start)), end = (rest.string as NSString).range(of: "\n").location
                let own = end == NSNotFound ? rest : Self.set((rest.string as NSString).substring(to: end) + "…", font, ink)
                let uncut = CTLineCreateWithAttributedString(own)
                if Self.width(uncut) > box.width {
                    guard let cut = CTLineCreateTruncatedLine(uncut, Double(box.width), .end, dots) else { break }
                    line = cut
                } else {
                    line = uncut
                }
                shown = CTLineGetStringRange(uncut).length
                visible = max(Self.width(line) - Self.width(dots), 0)
                keep(text, uncut, font, visible, shown, from: start, in: box, line: lines, lineHeight, as: field)
                visible = Self.width(line)
            } else {
                keep(text, full, font, visible, shown, from: start, in: box, line: lines, lineHeight, as: field)
            }
            let middle = box.minY + (CGFloat(lines) + 0.5) * lineHeight
            pieces.append(.text(line, at: CGPoint(x: box.minX, y: middle + (font.ascender + font.descender) / 2)))
            widest = max(widest, visible)
            start += natural
            lines += 1
        }
        return (lines, widest)
    }

    private mutating func keep(_ text: String, _ line: CTLine, _ font: NSFont, _ width: CGFloat, _ length: Int, from start: Int, in box: CGRect, line index: Int,
                               _ lineHeight: CGFloat, as field: String?) {
        guard let field else {
            seen[text, default: 0] += width
            return
        }
        let height = font.ascender - font.descender, middle = box.minY + (CGFloat(index) + 0.5) * lineHeight
        spans[field, default: []].append(Span(start: start, line: line, length: length, box: CGRect(x: box.minX, y: middle - height / 2, width: width, height: height)))
    }

    /// Where UTF-16 `range` of `field`'s words is drawn, from the card's top left corner: none for what has no room.
    func rects(of range: Range<Int>, in field: String) -> [CGRect] {
        (spans[field] ?? []).compactMap { span in
            let part = range.clamped(to: span.start..<(span.start + span.length))
            guard !part.isEmpty else { return nil }
            // A line of its own begins at 0; one set from the whole keeps the whole's places.
            let first = CTLineGetStringRange(span.line).location, shift = first == 0 ? span.start : 0
            // In words that run right to left the range's start is the further along. One that takes in both directions comes out roughly.
            let ends = [part.lowerBound, part.upperBound].map { min(max(CTLineGetOffsetForStringIndex(span.line, $0 - shift, nil), 0), span.box.width) }
            let from = ends.min()!, to = ends.max()!
            return to > from ? CGRect(x: span.box.minX + from, y: span.box.minY, width: to - from, height: span.box.height) : nil
        }
    }

    /// Draws it with the card's corner at `origin`: everything is where it was laid out, nothing measured.
    func draw(at origin: CGPoint, scale: CGFloat = 1, in cg: CGContext) {
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: origin.x, y: origin.y)
        cg.scaleBy(x: scale, y: scale)
        cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for piece in pieces {
            switch piece {
            case .text(let line, let place):
                cg.textPosition = place
                CTLineDraw(line, cg)
            case .rect(let rect, let corner, let color):
                cg.setFillColor(color.cgColor)
                cg.addPath(CardSheet.path(rect, corner))
                cg.fillPath()
            }
        }
    }

    static func path(_ rect: CGRect, _ corner: CGFloat) -> CGPath {
        let corner = max(0, min(corner, rect.width / 2, rect.height / 2))
        return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    }
}

/// The sheets kept, by what each says, how big it is and the appearance.
@MainActor
public enum CardSheets {
    private struct Key: Hashable {
        let says: AnyHashable
        let size: CGSize
        let dark: Bool
        func hash(into hasher: inout Hasher) {
            hasher.combine(says)
            hasher.combine(size.width)
            hasher.combine(size.height)
            hasher.combine(dark)
        }
    }

    /// How many are kept; past it the lot is let go.
    static let capacity = 1024
    private static var kept: [Key: CardSheet] = [:]
    /// How many have been laid out, for the tests that say a frame lays out none.
    public private(set) static var laidOut = 0

    static func sheet(_ says: some Hashable, _ size: CGSize, dark: Bool, _ make: () -> CardSheet) -> CardSheet {
        let key = Key(says: AnyHashable(says), size: size, dark: dark)
        if let sheet = kept[key] { return sheet }
        if kept.count >= capacity { kept.removeAll(keepingCapacity: true) }
        let sheet = make()
        laidOut += 1
        kept[key] = sheet
        return sheet
    }
}
