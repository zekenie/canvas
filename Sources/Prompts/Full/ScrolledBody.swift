import AppKit
import Canvas
import FullPage

/// What both full pages' contents are: a column of words that scrolls, each part of it at a height, told to the list as it comes to the top.
class ScrolledBody: NSView {
    final class Document: NSView {
        var draws: (@MainActor (CGRect) -> Void)?
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) { draws?(dirtyRect) }
    }

    let scroll = NSScrollView()
    let document = Document()
    var onPartAtTop: (@MainActor (AnyHashable) -> Void)?
    /// Where each part is in the document, top down.
    var anchors: [(part: AnyHashable, y: CGFloat)] = []
    private var laidWidth: CGFloat = -1
    private var isScrolling = false
    private var watch: NSKeyValueObservation?
    private var hadKeyboard = false
    /// Told as the keyboard goes from in it to elsewhere, and each time it moves.
    var keyboardLeft: (@MainActor () -> Void)?
    var keyboardMoved: (@MainActor () -> Void)?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: FullPage.PageStyle.contentsWidth, height: 600))
        scroll.documentView = document
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.contentView.postsBoundsChangedNotifications = true
        addSubview(scroll)
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watch = window?.observe(\.firstResponder) { [weak self] _, _ in MainActor.assumeIsolated { self?.follow() } }
    }

    private func follow() {
        let has = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true
        if hadKeyboard, !has { keyboardLeft?() }
        hadKeyboard = has
        keyboardMoved?()
    }

    override func layout() {
        super.layout()
        place()
    }

    /// What a layout does: where its width is new, what's in it is put again.
    func place() {
        scroll.frame = bounds
        guard bounds.width != laidWidth else { return }
        laidWidth = bounds.width
        arrange()
    }

    /// Puts what there is at the width it has now, and says how tall it is with `size`.
    func arrange() {}

    func size(height: CGFloat) {
        document.setFrameSize(CGSize(width: bounds.width, height: max(height, scroll.contentSize.height)))
        document.needsDisplay = true
    }

    @objc private func scrolled() {
        guard !isScrolling, let part = part(at: scroll.contentView.bounds.minY) else { return }
        onPartAtTop?(part)
    }

    private func part(at y: CGFloat) -> AnyHashable? { (anchors.last { $0.y <= y + 1 } ?? anchors.first)?.part }

    func scroll(to y: CGFloat) {
        layoutSubtreeIfNeeded()
        isScrolling = true
        defer { isScrolling = false }
        scroll.contentView.scroll(to: CGPoint(x: 0, y: min(max(0, y), max(0, document.frame.height - scroll.contentSize.height))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    func y(of part: AnyHashable) -> CGFloat? { anchors.first { $0.part == part }?.y }

    var spot: PageSpot {
        let top = scroll.contentView.bounds.minY, part = part(at: top)
        return PageSpot(part: part, offset: top - (part.flatMap(y) ?? 0))
    }

    func go(to spot: PageSpot) { scroll(to: (spot.part.flatMap(y) ?? 0) + spot.offset) }
}
