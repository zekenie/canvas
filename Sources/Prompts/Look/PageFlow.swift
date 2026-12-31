import AppKit
import Mentions

/// Words in a sentence that flow with it: broken between words, on as many lines as they take. The text holds them as characters, one a word,
/// which only make their room; a line's words are drawn as one run over their fill, so words that fit their line are drawn as they're set.
@MainActor
final class PageFlow {
    /// What one line has of them.
    struct Part: Equatable, Sendable {
        /// Of the characters, those on it.
        let characters: Range<Int>
        let isFirst: Bool
        let isLast: Bool
    }

    /// Each character's width, in order: a word's, or nothing. As many however many words there are, so that words that change take no
    /// character from a text being typed in and give it none: its steps of undo hold places in it.
    let widths: [CGFloat]
    /// How wide a line's part is drawn: to its last word's letters, not the space after them.
    let breadth: @MainActor (Part) -> CGFloat
    private let draw: @MainActor (Part, CGRect) -> Void

    init(widths: [CGFloat], breadth: @escaping @MainActor (Part) -> CGFloat, draw: @escaping @MainActor (Part, CGRect) -> Void) {
        self.widths = widths
        self.breadth = breadth
        self.draw = draw
    }

    /// A line's part drawn at `rect` as the text system draws a block, through an image of its own: words that fit their line fall on the
    /// pixels a block of them would.
    func show(_ part: Part, in rect: CGRect) {
        let draw = draw
        let image = NSImage(size: rect.size, flipped: true) { @Sendable bounds in
            MainActor.assumeIsolated { draw(part, bounds) }
            return true
        }
        image.cacheMode = .never
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

/// A character of words that flow.
final class PulledPiece: NSTextAttachment, AttachmentPiece {
    let flow: PageFlow
    let index: Int
    var length: Int { flow.widths.count }

    /// It draws nothing: an image with nothing on it, else AppKit draws its own.
    private static let nothing = NSImage(size: CGSize(width: 1, height: 1))

    init(_ flow: PageFlow, at index: Int) {
        self.flow = flow
        self.index = index
        super.init(data: nil, ofType: nil)
        let width = flow.widths[index]
        // Under the baseline by a whole number of points, as a block of lines is.
        bounds = CGRect(x: 0, y: floor(PageStyle.body.descender), width: width, height: width > 0 ? PageStyle.lineHeight : 0)
        image = Self.nothing
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

extension NSTextLayoutManager {
    /// Each line's part of the words that flow in `text`: where its words start in it, and its place from the container's corner, as tall
    /// as a line of words and standing on the line's baseline.
    @MainActor
    func flowed(in text: NSAttributedString) -> [(flow: PageFlow, start: Int, part: PageFlow.Part, rect: CGRect)] {
        guard let content = textContentManager else { return [] }
        var found: [(flow: PageFlow, start: Int, part: PageFlow.Part, rect: CGRect)] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let first = value as? PulledPiece, first.index == 0,
                  let start = content.location(content.documentRange.location, offsetBy: range.location),
                  let end = content.location(start, offsetBy: first.length), let words = NSTextRange(location: start, end: end) else { return }
            let flow = first.flow, spoken = flow.widths.indices.filter { flow.widths[$0] > 0 }
            var last: CGRect?
            enumerateTextSegments(in: words, type: .standard, options: []) { segment, rect, baseline, _ in
                // TextKit says a range that ends the text twice over.
                guard rect.width > 0, rect != last, let segment else { return true }
                last = rect
                let from = content.offset(from: start, to: segment.location), to = content.offset(from: start, to: segment.endLocation)
                let here = spoken.filter { $0 >= from && $0 < to }
                guard let head = here.first, let tail = here.last else { return true }
                let part = PageFlow.Part(characters: head..<tail + 1, isFirst: head == spoken.first, isLast: tail == spoken.last)
                let top = rect.minY + baseline - floor(PageStyle.body.descender) - PageStyle.lineHeight
                found.append((flow, range.location, part, CGRect(x: rect.minX, y: top, width: flow.breadth(part), height: PageStyle.lineHeight)))
                return true
            }
        }
        return found
    }
}

/// Over a page's text view: the words that flow in its text, each line's part where its characters are.
@MainActor
final class FlowedWords: NSView {
    private unowned let text: NSTextView

    init(over text: NSTextView) {
        self.text = text
        super.init(frame: text.bounds)
        autoresizingMask = [.width, .height]
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override func hitTest(_: NSPoint) -> NSView? { nil }

    override func draw(_: NSRect) {
        guard let layout = text.textLayoutManager, let storage = text.textStorage else { return }
        layout.ensureLayout(for: layout.documentRange)
        let origin = text.textContainerOrigin
        for (flow, _, part, rect) in layout.flowed(in: storage) { flow.show(part, in: rect.offsetBy(dx: origin.x, dy: origin.y)) }
    }
}
