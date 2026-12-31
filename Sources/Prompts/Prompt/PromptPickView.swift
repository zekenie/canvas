import AppKit
import Palette
import TextEditing

/// One thing a row's list offers, or a heading over some.
@MainActor
struct PromptPickItem {
    let title: String
    var symbol: String?
    var detail: String?
    /// It's chosen already: picked again, it's taken out.
    var isOn = false
    let pick: @MainActor () -> Void
    /// How its row is drawn where that isn't as a card's is (a skill's, a heading, a switch).
    var row: CaretListRow?

    init(_ title: String, symbol: String? = nil, detail: String? = nil, isOn: Bool = false, pick: @escaping @MainActor () -> Void) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self.isOn = isOn
        self.pick = pick
    }

    init(_ row: CaretListRow, pick: @escaping @MainActor () -> Void = {}) {
        self.init(row.item?.title ?? "", pick: pick)
        self.row = row
    }
}

/// A row's list: a field to type in with what it narrows under it, on one panel. A pick leaves it open, so several are picked in a go; Escape
/// closes it.
final class PromptPickView: NSView, NSTextViewDelegate {
    let field = PromptPickField(frame: .zero)
    var onClose: (@MainActor () -> Void)?
    /// It's taller or shorter than it was: whatever holds it makes room.
    var onResize: (@MainActor () -> Void)?
    private let list: CaretList
    private let items: @MainActor (String) -> [PromptPickItem]
    private(set) var shown: [PromptPickItem] = []
    private(set) lazy var pane = CaretListPane(list, accessibilityLabel: label, for: field, pick: { [weak self] row in self?.pick(row) },
                                               close: { [weak self] in self?.onClose?() })
    private let label: String

    init(placeholder: String, label: String, rowsShown: Int, items: @escaping @MainActor (String) -> [PromptPickItem]) {
        list = CaretList(metrics: CaretListMetrics(width: 0, rowHeight: PromptPickStyle.row, rowsShown: rowsShown, offset: 0))
        self.label = label
        self.items = items
        super.init(frame: .zero)
        field.isRichText = false
        field.drawsBackground = false
        field.font = PromptStyle.font
        field.textColor = PromptStyle.ink
        field.placeholder = placeholder
        field.textContainer?.lineFragmentPadding = 0
        CaretListSubstitutions.off.apply(to: field)
        field.isContinuousSpellCheckingEnabled = false
        field.delegate = self
        field.commitsOnLeaving = false
        field.setAccessibilityLabel(label)
        field.owner = self
        addSubview(field)
        addSubview(pane)
        // Before it's up there's nobody to hear it.
        list.onChange = { [weak self] in if self?.window != nil { self?.pane.listDidChange() } }
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    /// Its size: as wide as its row is shown, so its sides are in line with it, or as it can be read at, in `room`.
    func wanted(under row: CGFloat, in room: CGSize) -> CGSize {
        CGSize(width: min(max(row, PromptPickStyle.least), room.width), height: min(PromptPickStyle.top + pane.wantedHeight + PromptPickStyle.foot, room.height))
    }

    /// The box round the field.
    private var box: CGRect {
        CGRect(x: PromptPickStyle.inset, y: PromptPickStyle.inset, width: max(0, bounds.width - 2 * PromptPickStyle.inset), height: PromptPickStyle.box)
    }

    override func layout() {
        super.layout()
        let box = box, x = box.minX + PromptPickStyle.textInset
        field.frame = CGRect(x: x, y: box.midY - PromptStyle.lineHeight / 2, width: max(0, box.maxX - PromptPickStyle.inset - x), height: PromptStyle.lineHeight)
        pane.frame = CGRect(x: 0, y: PromptPickStyle.top, width: bounds.width, height: max(0, bounds.height - PromptPickStyle.top - PromptPickStyle.foot))
    }

    override func draw(_ dirtyRect: NSRect) {
        PromptPickStyle.panel.setFill()
        bounds.fill()
        let box = box, edge = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: PromptPickStyle.radius, yRadius: PromptPickStyle.radius)
        PromptPickStyle.field.setFill()
        edge.fill()
        PromptPickStyle.edge.setStroke()
        edge.stroke()
        let symbol = CardPiece.symbol(PromptPickStyle.symbol)
        symbol.draw(at: CGPoint(x: box.minX + (PromptPickStyle.textInset - symbol.size.width) / 2, y: box.midY - symbol.size.height / 2))
    }

    /// The highlighted row stays where it was, by its place in the list.
    func reload(keeping row: Int? = nil) {
        let height = pane.wantedHeight
        shown = items(field.string)
        list.setRows(shown.map { item in
            item.row ?? .item(CaretListItem(item.title, symbol: item.symbol, detail: item.detail, trailingSymbol: item.isOn ? "checkmark" : nil,
                                            spoken: item.isOn ? "\(item.title), chosen" : item.title))
        }, highlighting: row.map { min($0, shown.count - 1) })
        if pane.wantedHeight != height { onResize?() }
    }

    private func pick(_ row: Int) {
        guard shown.indices.contains(row) else { return }
        shown[row].pick()
        reload(keeping: row)
    }

    func textDidChange(_ notification: Notification) { reload() }
}

/// The field of a row's list, whose keys are the list's.
final class PromptPickField: EditingTextView {
    weak var owner: PromptPickView?

    /// Once it's up: put in its window it isn't leaving one.
    override var openCaretList: (any CaretListShowing)? { window == nil ? nil : owner?.pane }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { owner?.pane.listDidChange() }
        return became
    }

    /// Where nothing is highlighted Return picks nothing, and it's one line.
    override func insertNewline(_ sender: Any?) {}
}

/// A row's list, in view points: the same at any zoom.
@MainActor
enum PromptPickStyle {
    /// How narrow it is under a row narrower than that, and how wide in a page's popover, whose sides are in line with nothing.
    static let least: CGFloat = 260, most: CGFloat = 420
    static let inset: CGFloat = 7, box: CGFloat = 26, radius: CGFloat = 6, textInset: CGFloat = 26
    /// Where its rows start, what's under them, and how tall each is.
    static let top: CGFloat = 38, foot: CGFloat = 5, row: CGFloat = 24
    static let cards = 8
    /// The skills', with their boards' names among them.
    static let skills = 12
    static let symbol = "magnifyingglass"
    static let panel = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.22 : 0.98, alpha: 1) }
    static let field = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.15 : 1, alpha: 1) }
    static let edge = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.2) : NSColor(white: 0, alpha: 0.2) }
}
