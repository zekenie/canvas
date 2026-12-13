import AppKit

/// Names written on shapes zoomed out (a reference's block, a title's plate): each a line set once in one font and kept by what it
/// says (made again from 4,096 of them), drawn at whatever size the block has room for, in the color the context fills with.
@MainActor
public final class SkeletonNames {
    /// A name's line, and how wide it is in its font.
    public struct Line {
        let line: CTLine
        public let width: CGFloat

        init(_ line: CTLine) {
            self.line = line
            width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        }
    }

    private let font: NSFont
    private var kept: [String: Line] = [:]

    public init(font: NSFont) { self.font = font }

    public func line(_ name: String) -> Line {
        if let known = kept[name] { return known }
        let made = Line(CTLineCreateWithAttributedString(NSAttributedString(string: name, attributes: [
            .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])))
        if kept.count >= 4096 { kept = [:] }
        kept[name] = made
        return made
    }

    /// `line` ended with "…" to fit `width` of its font; nil where not even that does.
    public func cut(_ line: Line, to width: CGFloat) -> Line? {
        CTLineCreateTruncatedLine(line.line, Double(width), .end, self.line("…").line).map(Line.init)
    }

    /// Draws `line` from `start`, its letters centered about that height, a point of its font `scale` long.
    public func draw(_ line: Line, from start: CGPoint, scale: CGFloat, in cg: CGContext) {
        cg.saveGState()
        // The context is scaled, not the text matrix: a scaled text matrix draws large glyphs at unscaled advances.
        cg.translateBy(x: start.x, y: start.y + (font.ascender + font.descender) / 2 * scale)
        cg.scaleBy(x: scale, y: -scale)
        cg.textMatrix = .identity
        cg.textPosition = .zero
        CTLineDraw(line.line, cg)
        cg.restoreGState()
    }
}
