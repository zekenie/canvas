import AppKit
import Palette

/// One line of a short list by a field, or the list a count opens.
struct WritingRow: Equatable {
    var words: String
    /// What is said at the right, quietly: what a shape says and what the formula would.
    var about = ""
    /// What was meant, in a frame of its own beside why the words are wrong.
    var hint: String?
    /// A line that says something and can't be picked: why a name can't be had.
    var isNote = false
    /// A note that says whose the rows are, in the corner.
    var isHeading = false
    /// What the formula would be asked of the model in words (`✦`).
    var isAsk = false
    /// A color the answer is, drawn as its dot.
    var dot: WritingDot?

    /// The whole of it in one line, as VoiceOver hears it.
    var spoken: String { [words, about, dot?.name ?? "", hint ?? ""].filter { !$0.isEmpty }.joined(separator: ", ") }
}

/// The color a formula comes to, as the list shows it.
struct WritingDot: Equatable {
    var name: String
    var color: RGB
}

/// A short list in a dark bubble, the same in the light and the dark. The field that holds it keeps the keyboard, or, where the list is all
/// there is, the list has it: ↑ and ↓ go round, Return or Space picks, a letter goes to the next row that starts with it, Escape and Tab shut.
@MainActor
final class WritingListView: NSView {
    private(set) var rows: [WritingRow]
    private(set) var lit: Int?
    var onLight: ((Int) -> Void)?
    var onPick: ((Int) -> Void)?
    /// A key of the list's, where it has the keyboard itself.
    var onKey: ((WritingKey) -> Bool)?
    var hasKeyboard = false
    /// The keyboard left it, where it had it.
    var onLeave: (() -> Void)?
    private var elements: [WritingRowElement] = []

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { hasKeyboard }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned, hasKeyboard { onLeave?() }
        return resigned
    }

    init(rows: [WritingRow], lit: Int? = nil) {
        self.rows = rows
        self.lit = lit
        super.init(frame: .zero)
        clipsToBounds = false
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ rows: [WritingRow], lit: Int?) {
        guard rows != self.rows || lit != self.lit else { return }
        self.rows = rows
        self.lit = lit
        elements = []
        needsDisplay = true
    }

    func light(_ index: Int) {
        guard lit != index else { return }
        lit = index
        needsDisplay = true
        NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
    }

    /// The row after or before the lit one, round, over the rows that can be picked.
    func next(by step: Int) -> Int? {
        let pickable = rows.indices.filter { !rows[$0].isNote }
        guard !pickable.isEmpty else { return nil }
        guard let lit, let at = pickable.firstIndex(of: lit) else { return step > 0 ? pickable.first : pickable.last }
        return pickable[(at + step + pickable.count) % pickable.count]
    }

    /// The next row after the lit one that starts with this, round.
    func next(startingWith beginning: String) -> Int? {
        let from = (lit ?? -1) + 1, order = rows.indices.map { ($0 + from) % rows.count }
        return order.first { !rows[$0].isNote && rows[$0].words.lowercased().hasPrefix(beginning.lowercased()) }
    }

    // MARK: Measures

    private func words(_ text: String, _ ink: NSColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: WritingStyle.listFont), .foregroundColor: ink])
    }

    private func width(of text: String) -> CGFloat { text.isEmpty ? 0 : ceil(words(text, .white).size().width) }

    /// What stands at a row's right, with the room before it.
    private func aside(_ row: WritingRow) -> CGFloat {
        if let hint = row.hint { return width(of: hint) + 2 * WritingStyle.hintPadding + WritingStyle.listAboutGap }
        if row.dot != nil { return WritingStyle.listDot + WritingStyle.listAboutGap }
        return row.about.isEmpty ? 0 : width(of: row.about) + WritingStyle.listAboutGap
    }

    /// The size it takes, up to `most` wide: what a row says wraps where it is longer.
    func size(in most: CGFloat) -> CGSize {
        let around = 2 * (WritingStyle.listPadding + WritingStyle.listRowPadding.width)
        let widest = rows.map { width(of: $0.words) + aside($0) }.max() ?? 0
        let wide = min(min(WritingStyle.listWidth.upperBound, most), max(WritingStyle.listWidth.lowerBound, widest + around))
        return CGSize(width: wide, height: rects(in: wide).last.map { $0.maxY + WritingStyle.listPadding } ?? 0)
    }

    private func rects(in width: CGFloat) -> [CGRect] {
        var y = WritingStyle.listPadding
        return rows.map { row in
            let room = width - 2 * (WritingStyle.listPadding + WritingStyle.listRowPadding.width) - aside(row)
            let tall = words(row.words, .white).boundingRect(with: CGSize(width: max(1, room), height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height
            let rect = CGRect(x: WritingStyle.listPadding, y: y, width: width - 2 * WritingStyle.listPadding,
                              height: max(WritingStyle.listRow, ceil(tall) + 2 * WritingStyle.listRowPadding.height))
            y = rect.maxY
            return rect
        }
    }

    private func row(at point: CGPoint) -> Int? {
        rects(in: bounds.width).firstIndex { $0.contains(point) }.flatMap { rows[$0].isNote ? nil : $0 }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let bubble = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: WritingStyle.listRadius, yRadius: WritingStyle.listRadius)
        cg.saveGState()
        WritingStyle.setShadow(WritingStyle.listShadow, 0.67, in: cg)
        WritingStyle.listFill.setFill()
        bubble.fill()
        cg.restoreGState()
        WritingStyle.listEdge.setStroke()
        bubble.stroke()
        for (index, rect) in rects(in: bounds.width).enumerated() { draw(rows[index], in: rect, isLit: index == lit) }
    }

    private func draw(_ row: WritingRow, in rect: CGRect, isLit: Bool) {
        if isLit {
            WritingStyle.listLit.setFill()
            NSBezierPath(roundedRect: rect, xRadius: WritingStyle.listRowRadius, yRadius: WritingStyle.listRowRadius).fill()
        }
        let inner = rect.insetBy(dx: WritingStyle.listRowPadding.width, dy: WritingStyle.listRowPadding.height)
        if row.isHeading {
            let said = words(row.words, WritingStyle.listAbout), size = said.size()
            said.draw(at: CGPoint(x: inner.maxX - size.width, y: inner.midY - size.height / 2))
            return
        }
        let ink = isLit ? NSColor.white : row.hint != nil ? WritingStyle.listSlip : row.isNote ? WritingStyle.listNote : WritingStyle.listInk
        let text = words(row.words, ink), room = inner.width - aside(row)
        let tall = text.boundingRect(with: CGSize(width: max(1, room), height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height
        text.draw(with: CGRect(x: inner.minX, y: inner.midY - tall / 2, width: max(1, room), height: tall), options: .usesLineFragmentOrigin)
        if let dot = row.dot {
            NSColor(srgbRed: dot.color.red, green: dot.color.green, blue: dot.color.blue, alpha: 1).setFill()
            NSBezierPath(ovalIn: CGRect(x: inner.maxX - WritingStyle.listDot, y: inner.midY - WritingStyle.listDot / 2, width: WritingStyle.listDot, height: WritingStyle.listDot)).fill()
            return
        }
        guard let aside = row.hint ?? (row.about.isEmpty ? nil : row.about) else { return }
        let said = words(aside, isLit ? WritingStyle.listLitAbout : row.hint != nil ? WritingStyle.listInk : WritingStyle.listAbout), size = said.size()
        var at = CGPoint(x: inner.maxX - size.width, y: inner.midY - size.height / 2)
        if row.hint != nil {
            at.x -= WritingStyle.hintPadding
            WritingStyle.hintFill.setFill()
            NSBezierPath(roundedRect: CGRect(origin: at, size: size).insetBy(dx: -WritingStyle.hintPadding, dy: -1), xRadius: WritingStyle.hintRadius, yRadius: WritingStyle.hintRadius).fill()
        }
        said.draw(at: at)
    }

    // MARK: The pointer and the keys

    override func mouseMoved(with event: NSEvent) {
        guard let index = row(at: convert(event.locationInWindow, from: nil)), index != lit else { return }
        onLight?(index)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if let index = row(at: convert(event.locationInWindow, from: nil)) { onPick?(index) }
    }

    override func keyDown(with event: NSEvent) {
        let held = event.modifierFlags.intersection([.command, .option, .control])
        if held.isEmpty, event.keyCode == 49 {
            if let lit { onPick?(lit) }
        } else if let key = WritingKey(event), onKey?(key) == true {
            return
        } else if held.isEmpty, let typed = event.characters, typed.first?.isLetter == true || typed.first?.isNumber == true, let index = next(startingWith: typed) {
            onLight?(index)
        } else {
            super.keyDown(with: event)
        }
    }

    // MARK: VoiceOver

    override func accessibilityChildren() -> [Any]? {
        let rects = rects(in: bounds.width)
        if elements.count != rows.count {
            elements = rows.indices.map { index in WritingRowElement(rows[index]) { [weak self] in self?.onPick?(index) } }
        }
        for (index, element) in elements.enumerated() {
            element.setAccessibilityParent(self)
            element.setAccessibilityFrameInParentSpace(rects[index])
            element.setAccessibilitySelected(index == lit)
        }
        return elements
    }

    override func accessibilitySelectedChildren() -> [Any]? {
        lit.flatMap { index in (accessibilityChildren() as? [WritingRowElement])?[index] }.map { [$0] }
    }
}

/// A row of the list as VoiceOver hears it, which its press picks.
final class WritingRowElement: NSAccessibilityElement {
    private let pick: (() -> Void)?

    init(_ row: WritingRow, pick: @escaping () -> Void) {
        self.pick = row.isNote ? nil : pick
        super.init()
        setAccessibilityRole(row.isNote ? .staticText : .button)
        setAccessibilityLabel(row.spoken)
    }

    override func accessibilityPerformPress() -> Bool {
        pick?()
        return pick != nil
    }
}
