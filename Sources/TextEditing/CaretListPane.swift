import AppKit

/// A caret list while it's shown, however it is: in a window of its own under the text (`CaretListWindow`), or in a panel with the field
/// it's narrowed in (`CaretListPane`). What the text view's keys act on.
@MainActor
public protocol CaretListShowing: AnyObject {
    var list: CaretList { get }
    /// Picks the highlighted item, as a click on its row does. Nothing while none is highlighted.
    func pickHighlighted()
    /// Closes the list as its owner does. Only once.
    func closeList()
}

/// A caret list as a part of a panel that has the field too, one surface with it: the rows alone, scrolling, on whatever is behind them. Its
/// owner frames it, `wantedHeight` tall or less, and calls `listDidChange()` after each change to the list. Its keys, its picks and what
/// VoiceOver hears are the window's (`CaretListWindow`).
@MainActor
public final class CaretListPane: NSView, CaretListShowing {
    public let list: CaretList
    private let rowsView: CaretListRowsView
    private let scrollView = NSScrollView()
    private weak var textView: NSTextView?
    private let pickByOwner: @MainActor (Int) -> Void
    private let closeByOwner: @MainActor () -> Void
    private let post: CaretListPost
    private var isClosed = false

    public init(_ list: CaretList, accessibilityLabel: String, for textView: NSTextView, pick: @escaping @MainActor (Int) -> Void,
                close: @escaping @MainActor () -> Void, post: CaretListPost? = nil) {
        self.list = list
        rowsView = CaretListRowsView(list: list, pick: pick)
        self.textView = textView
        pickByOwner = pick
        closeByOwner = close
        self.post = post ?? CaretListWindow.postToVoiceOver
        super.init(frame: .zero)
        scrollView.hold(rowsView)
        addSubview(scrollView)
        rowsView.setAccessibilityLabel(accessibilityLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// As tall as its rows, or as many of them as show at once.
    public var wantedHeight: CGFloat { list.shownHeight }

    public override func layout() {
        super.layout()
        scrollView.frame = bounds
        rowsView.fit(width: bounds.width)
        keepHighlightInView()
    }

    public func pickHighlighted() {
        guard !isClosed, let index = list.highlighted else { return }
        pickByOwner(index)
    }

    public func closeList() {
        guard !isClosed else { return }
        isClosed = true
        closeByOwner()
        post(rowsView, .uiElementDestroyed, nil)
    }

    /// The list's rows or highlight changed: they're drawn, the highlight in view, and VoiceOver hears it.
    public func listDidChange() {
        guard !isClosed else { return }
        rowsView.fit(width: bounds.width)
        rowsView.needsDisplay = true
        keepHighlightInView()
        if let textView { rowsView.announce(over: textView, by: post) }
    }

    private func keepHighlightInView() {
        if let index = list.highlighted { rowsView.scrollToVisible(rowsView.rect(ofRow: index)) }
    }
}
