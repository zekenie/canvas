import AppKit

/// Over a page's text view: the box round the words after a `=`, `reading…` while they're worked out, and a line under them where they
/// couldn't be. It stays on its words as the text around them changes, and says when they're others.
@MainActor
final class PullMark: NSView {
    enum State { case typing, reading, failed }

    /// The words were changed, or are gone: said once the text is as it's to be.
    var onChange: (() -> Void)?
    /// Where its words are, in what the text view shows.
    private(set) var range: NSRange
    private let state: State
    private weak var textView: NSTextView?
    private var observer: NSObjectProtocol?

    init(_ range: NSRange, _ state: State, over textView: NSTextView) {
        self.range = range
        self.state = state
        self.textView = textView
        super.init(frame: textView.bounds)
        autoresizingMask = [.width, .height]
        textView.addSubview(self)
        setAccessibilityElement(state == .reading)
        if state == .reading { setAccessibilityLabel(PullWords.reading) }
        observer = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: textView.textStorage, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("no coder") }

    override var isFlipped: Bool { true }
    override func hitTest(_: NSPoint) -> NSView? { nil }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if superview == nil, let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
    }

    func move(to range: NSRange) {
        self.range = range
        needsDisplay = true
    }

    /// What was typed before its words moves them; what's typed in them, or on from words that failed, changes them.
    private func follow() {
        needsDisplay = true
        guard state != .typing, let storage = textView?.textStorage, storage.editedMask.contains(.editedCharacters) else { return }
        let edited = storage.editedRange, longer = storage.changeInLength
        let start = edited.location, end = NSMaxRange(edited) - longer
        if end <= range.location {
            range.location += longer
            return
        }
        let goesOn = state == .failed && start == NSMaxRange(range) && edited.length > 0
            && !(storage.string as NSString).substring(with: NSRange(location: start, length: 1)).contains(where: \.isNewline)
        guard start < NSMaxRange(range) || goesOn else { return }
        range = NSRange(range.location..<max(range.location, max(NSMaxRange(range), end) + longer))
        Task { @MainActor [weak self] in self?.onChange?() }
    }

    /// One rect a row.
    private var rects: [CGRect] {
        guard let textView, let layout = textView.textLayoutManager, let content = layout.textContentManager,
              let start = content.location(content.documentRange.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: range.length), let words = NSTextRange(location: start, end: end) else { return [] }
        layout.ensureLayout(for: words)
        let origin = textView.textContainerOrigin
        var rects: [CGRect] = []
        layout.enumerateTextSegments(in: words, type: .standard, options: []) { _, rect, _, _ in
            rects.append(rect.offsetBy(dx: origin.x, dy: origin.y))
            return true
        }
        return rects
    }

    override func draw(_: NSRect) {
        guard let textView, let first = rects.first else { return }
        let all = rects.dropFirst().reduce(first) { $0.union($1) }, width = textView.textContainer?.size.width ?? all.width
        let box = CGRect(x: textView.textContainerOrigin.x - PullStyle.boxInset, y: all.minY + PullStyle.boxTop, width: width + PullStyle.boxInset * 2,
                         height: all.height - PullStyle.boxTop + PullStyle.boxUnder)
        NSColor.controlAccentColor.setStroke()
        let path = NSBezierPath(roundedRect: box, xRadius: PullStyle.boxRadius, yRadius: PullStyle.boxRadius)
        path.lineWidth = 1.5
        path.stroke()
        switch state {
        case .typing: break
        case .reading:
            let text = PageSheet.string(PullWords.reading, PageStyle.quiet, PageStyle.caption, trailing: true)
            text.draw(with: CGRect(x: box.minX, y: box.minY + 3, width: box.width - PullStyle.boxInset * 2, height: PageStyle.captionHeight),
                      options: .usesLineFragmentOrigin)
        case .failed:
            PageStyle.red.setStroke()
            for rect in rects {
                let wave = NSBezierPath()
                var x = rect.minX, up = true
                wave.move(to: CGPoint(x: x, y: rect.maxY - 2))
                while x < rect.maxX {
                    x = min(rect.maxX, x + PullStyle.waveLength / 2)
                    wave.line(to: CGPoint(x: x, y: rect.maxY - (up ? 0 : 2)))
                    up.toggle()
                }
                wave.stroke()
            }
        }
    }
}
