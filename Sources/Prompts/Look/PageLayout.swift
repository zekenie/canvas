import AppKit
import Palette

/// A line laid out by TextKit 2, which lays out the editor too: its lines as they'd fall in a text view, `width` wide.
@MainActor
final class LaidLine {
    let height: CGFloat
    private let content = NSTextContentStorage()
    private let layout = NSTextLayoutManager()
    private var fragments: [(line: NSTextLineFragment, origin: CGPoint)] = []
    /// The words that flow in it, a line's part each.
    private(set) var flowed: [(flow: PageFlow, start: Int, part: PageFlow.Part, rect: CGRect)] = []

    fileprivate init(_ line: PageLine, width: CGFloat) {
        content.addTextLayoutManager(layout)
        let container = NSTextContainer(size: CGSize(width: width, height: 0))
        container.lineFragmentPadding = 0
        layout.textContainer = container
        let string = PageStyler.attributed(line)
        content.textStorage!.setAttributedString(string)
        var height: CGFloat = 0
        var found: [(line: NSTextLineFragment, origin: CGPoint)] = []
        layout.enumerateTextLayoutFragments(from: layout.documentRange.location, options: [.ensuresLayout]) { fragment in
            for part in fragment.textLineFragments {
                let bounds = part.typographicBounds, frame = fragment.layoutFragmentFrame
                found.append((part, CGPoint(x: frame.minX + bounds.minX, y: frame.minY + bounds.minY)))
            }
            height = max(height, fragment.layoutFragmentFrame.maxY)
            return true
        }
        fragments = found
        if !line.blocks.isEmpty { flowed = layout.flowed(in: string) }
        // A text view leaves the room under a paragraph between it and the next; alone, it has none.
        self.height = (string.length == 0 ? PageStyler.lineHeight(of: line.role) : height) + line.spacing
    }

    func draw(at origin: CGPoint, in cg: CGContext) {
        for (line, at) in fragments { line.draw(at: CGPoint(x: origin.x + at.x, y: origin.y + at.y), in: cg) }
        for (flow, _, part, rect) in flowed { flow.show(part, in: rect.offsetBy(dx: origin.x, dy: origin.y)) }
    }

    /// The box round a blank, from the line's corner: one a row it's on.
    func boxes(of blank: PageText.Blank, on line: PageLine) -> [CGRect] {
        let words = line.shown(blank.range.lowerBound)..<line.shown(blank.range.upperBound), rooms = PageStyler.rooms(line)
        var boxes = rects(words)
        guard let first = boxes.first, let last = boxes.last else { return [] }
        // Of the room between two characters TextKit gives each half.
        if words.lowerBound > 0, rects(words.lowerBound - 1..<words.lowerBound).last?.minY == first.minY {
            let half = (rooms[words.lowerBound - 1] ?? 0) / 2
            boxes[0].origin.x += half
            boxes[0].size.width -= half
        }
        if rects(words.upperBound..<words.upperBound + 1).first?.minY == last.minY { boxes[boxes.count - 1].size.width -= (rooms[words.upperBound - 1] ?? 0) / 2 }
        return boxes.map { CGRect(x: $0.minX - PageStyle.blankReach, y: $0.minY + PageStyle.inlineGap, width: $0.width + PageStyle.blankReach * 2, height: $0.height - PageStyle.inlineGap) }
    }

    /// Where a range of what's shown is, from the line's corner: a rect a row it's on.
    func rects(_ range: Range<Int>) -> [CGRect] {
        let start = content.documentRange.location
        guard let from = content.location(start, offsetBy: range.lowerBound), let to = content.location(start, offsetBy: range.upperBound),
              let words = NSTextRange(location: from, end: to) else { return [] }
        var rects: [CGRect] = []
        layout.enumerateTextSegments(in: words, type: .standard, options: []) { _, rect, _, _ in
            // TextKit says a range that ends the text twice over.
            if rect.width > 0, rect != rects.last { rects.append(rect) }
            return true
        }
        return rects
    }
}

/// Lines laid out, by what they are and how wide: a page draws, and a keystroke lays out, only what it hasn't seen.
@MainActor
enum PageLayout {
    private struct Key: Hashable {
        let line: PageLine
        let width: CGFloat
        /// A pill's colors are fixed when it's made, in the appearance drawn in then: a line is kept for each.
        let isDark: Bool
    }

    private static var recent: [Key: LaidLine] = [:]
    private static var older: [Key: LaidLine] = [:]
    private static let most = 2_000

    static func laid(_ line: PageLine, width: CGFloat) -> LaidLine {
        let key = Key(line: line, width: width, isDark: !line.pills.isEmpty && NSAppearance.currentDrawing().isDark)
        if let laid = recent[key] { return laid }
        let laid = older[key] ?? LaidLine(line, width: width)
        if recent.count >= most {
            older = recent
            recent = [:]
        }
        recent[key] = laid
        return laid
    }
}
