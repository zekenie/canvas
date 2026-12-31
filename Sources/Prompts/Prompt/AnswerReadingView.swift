import AppKit
import Canvas
import TextEditing

/// An answer's words as text that's selected and copied, over where the card draws them: a text view on each part of it that shows. Typing does
/// nothing, Escape ends it and ⌘⏎ presses the card's button. More of an answer that's still coming comes here too.
@MainActor
final class AnswerReadingView: NSView {
    let prompt: ShapeID
    private let turn: PartID
    private weak var state: PromptState?
    private let run: @MainActor () -> Void
    private let end: @MainActor () -> Void
    private var parts: [PageSheet.Slot: AnswerText] = [:]
    /// What has the keys as it opens: the part that was pressed, else the first.
    private(set) var first: NSTextView!

    /// `press` is where on the card it was pressed. Nil where the turn has no words of an answer.
    init?(_ turn: PartID, of prompt: ShapeID, in state: PromptState, board: PromptBoard, at press: CGPoint? = nil, selectingWord: Bool = false,
          run: @escaping @MainActor () -> Void, end: @escaping @MainActor () -> Void) {
        guard var words = state.answer(of: turn, on: prompt) else { return nil }
        if words.sheet.slots.isEmpty, let heading = words.sheet.headings.first {
            // All folded, there's nothing to select: the first part opens.
            board.look(at: prompt) { $0.open[turn, default: []].append(heading.anchor) }
            words = state.answer(of: turn, on: prompt) ?? words
        }
        self.prompt = prompt
        self.turn = turn
        self.state = state
        self.run = run
        self.end = end
        super.init(frame: CGRect(x: 0, y: 0, width: words.sheet.width, height: words.top + words.sheet.height))
        show(words.sheet, from: words.top)
        let inOrder = parts.values.sorted { $0.place.minY < $1.place.minY }
        guard let pressed = press.flatMap({ press in inOrder.last { $0.place.minY <= press.y } }) ?? inOrder.first else { return nil }
        first = pressed
        if let press { pressed.placeSelection(at: press, selectingWord: selectingWord) } else { pressed.setSelectedRange(NSRange()) }
        state.reader = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    /// ⌘. with the keys on the answer stops the run, and the words stay open.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if (window?.firstResponder as? NSView)?.isDescendant(of: self) == true, event.isStop, state?.stop(prompt) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// Only the words are its: the rest of the card is pressed as it is.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let found = super.hitTest(point)
        return found === self ? nil : found
    }

    /// Whether a part of the answer is drawn here, and not by its card.
    func isOver(_ slot: PageSheet.Slot, of turn: PartID, on prompt: ShapeID) -> Bool { prompt == self.prompt && turn == self.turn && window != nil && parts[slot] != nil }

    /// Its card was laid out again: the words follow, and with none to show it's over.
    func follow() {
        guard let words = state?.answer(of: turn, on: prompt), !words.sheet.slots.isEmpty else {
            // Once what says so is done.
            Task { @MainActor [end] in end() }
            return
        }
        show(words.sheet, from: words.top)
    }

    private func show(_ sheet: PageSheet, from top: CGFloat) {
        for (slot, text) in parts where sheet.slots[slot] == nil {
            text.removeFromSuperview()
            parts[slot] = nil
        }
        for (slot, frame) in sheet.slots {
            let text = parts[slot] ?? make(slot)
            text.place = frame.rect.offsetBy(dx: 0, dy: top)
            text.show(frame.lines)
        }
    }

    private func make(_ slot: PageSheet.Slot) -> AnswerText {
        let text = AnswerText(frame: .zero)
        text.prepare()
        text.onExit = end
        text.onCommit = run
        parts[slot] = text
        addSubview(text)
        return text
    }
}

/// One part of an answer: its lines as the card has them, on the same pixels.
private final class AnswerText: EditingTextView {
    private var lines: [PageLine] = []

    /// Where its words are on the card. The view itself stands at the card's corner: AppKit puts a view on whole pixels, which at most zooms would
    /// move words off where the card draws them.
    var place = CGRect.zero {
        didSet {
            guard place != oldValue else { return }
            frame = CGRect(x: 0, y: 0, width: place.maxX, height: place.maxY)
            textContainer?.size = CGSize(width: place.width, height: .greatestFiniteMagnitude)
            needsDisplay = true
        }
    }

    /// Tab leaves as Escape does: nothing is typed here, and a text that isn't typed in says no to Tab before it asks what it means.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 48 { onExit?() } else { super.keyDown(with: event) }
    }

    override var textContainerOrigin: NSPoint { place.origin }
    override func hitTest(_ point: NSPoint) -> NSView? { place.contains(convert(point, from: superview)) ? super.hitTest(point) : nil }

    override func accessibilityFrame() -> NSRect {
        guard let window else { return super.accessibilityFrame() }
        return window.convertToScreen(convert(place, to: nil))
    }

    func prepare() {
        isEditable = false
        isSelectable = true
        drawsBackground = false
        textContainer?.lineFragmentPadding = 0
        textContainerInset = .zero
        isVerticallyResizable = false
        isHorizontallyResizable = false
        textContainer?.widthTracksTextView = false
        commitsOnLeaving = false
        commitsWhileReadOnly = true
        setAccessibilityLabel("Answer")
    }

    /// What's selected stays selected where the words before its end are as they were.
    func show(_ shown: [PageLine]) {
        guard shown != lines else { return }
        lines = shown
        showKeepingSelection(PageStyler.attributed(shown))
    }
}

extension NSEvent {
    /// ⌘.
    var isStop: Bool { keyCode == 47 && modifierFlags.intersection([.command, .shift, .option, .control]) == .command }
}

extension NSTextView {
    /// Shows words that may have grown: what's selected stays selected where the words before its end are as they were.
    func showKeepingSelection(_ text: NSAttributedString) {
        let old = string as NSString, selected = selectedRange()
        textStorage?.setAttributedString(text)
        let end = NSMaxRange(selected), new = string as NSString
        let isSame = end <= min(old.length, new.length) && old.substring(to: end) == new.substring(to: end)
        setSelectedRange(isSame ? selected : NSRange())
    }
}
