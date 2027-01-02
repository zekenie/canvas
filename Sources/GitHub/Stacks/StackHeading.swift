import AppKit
import Canvas
import Palette
import TextEditing
import Titles

/// The one line a stack's heading is typed on, over the card's title, set as the title is, so nothing moves as it starts. Its bounds are the title's,
/// world units. Each change is written at once, in the editing's step; Return, Escape and a click elsewhere end it.
final class StackHeading: NSView, NSTextViewDelegate {
    let textView = EditingTextView(frame: .zero)
    private let context: EditContext<StackCard>

    /// Where it is on a card in `frame`: after the dot, where it's the person's turn.
    static func place(on frame: CGRect, isYours: Bool) -> CGRect {
        let row = CardForm.stack.titleRow(frame.width), start = CardStyle.titleInset(isYours: isYours)
        return CGRect(x: frame.minX + start, y: frame.minY + row.minY,
                      width: max(0, row.width - start - CardStyle.inset - StackStyle.noteRoom), height: row.height)
    }

    init(_ heading: String, context: EditContext<StackCard>) {
        self.context = context
        super.init(frame: .zero)
        let font = CardStyle.titleFont
        func ink(_ color: @escaping @MainActor (CardStyle.Inks) -> RGB) -> NSColor {
            NSColor(name: nil) { appearance in MainActor.assumeIsolated { NSColor(color(CardStyle.inks(dark: appearance.isDark))) } }
        }
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.focusRingType = .none
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = false
        textView.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        // The title's middle is a point under its row's.
        textView.textContainerInset = NSSize(width: 0, height: CardStyle.titleHeight / 2 + 1 - (font.ascender - font.descender) / 2)
        textView.font = font
        textView.textColor = ink(\.ink)
        textView.insertionPointColor = ink(\.ink)
        textView.standing = NSAttributedString(string: StackStyle.heading, attributes: [.font: font, .foregroundColor: ink(\.quiet)])
        textView.string = heading
        textView.spelling = .app
        textView.commitsOnLeaving = false
        textView.onCommit = { [weak self] in self?.context.end() }
        textView.setAccessibilityLabel(StackStyle.heading)
        clipsToBounds = true
        addSubview(textView)
        textView.delegate = self
        textView.setSelectedRange(NSRange(location: (heading as NSString).length, length: 0))
        if let start = context.startPoint, let frame = context.frame, frame.contains(start) {
            textView.setFrameSize(frame.size)
            textView.placeSelection(at: CGPoint(x: start.x - frame.minX, y: start.y - frame.minY), selectingWord: context.startClickCount >= 2)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    override func setBoundsSize(_ newSize: NSSize) {
        super.setBoundsSize(newSize)
        showCaret()
    }

    /// A heading is one line: Return ends it, with ⇧ or ⌥ as without, and so does Escape.
    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch KeyMeaning.Reading(command: selector)?.meaning {
        case .activate, .finish, .back: context.end()
        default: return false
        }
        return true
    }

    /// Lines pasted are put in as one.
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        guard let text, text.contains(where: \.isNewline) else { return true }
        textView.insertText(text.split(whereSeparator: \.isNewline).joined(separator: " "), replacementRange: range)
        return false
    }

    func textDidChange(_ notification: Notification) {
        let heading = TitleProperty.folded(textView.string) ?? ""
        if context.shape?.props.heading != heading { context.update { $0.heading = heading } }
        showCaret()
    }

    func textViewDidChangeSelection(_ notification: Notification) { showCaret() }

    /// A heading longer than its room slides along under the caret.
    private func showCaret() {
        guard bounds.width > 0 else { return }
        textView.minSize = bounds.size
        let text = textView.textStorage?.size().width ?? 0, width = max(bounds.width, text + Self.caretRoom)
        if textView.frame.size != CGSize(width: width, height: bounds.height) { textView.setFrameSize(CGSize(width: width, height: bounds.height)) }
        guard let caret = textView.caretFrame else { return }
        var x = textView.frame.minX
        if caret.maxX + x > bounds.width { x = bounds.width - caret.maxX }
        if caret.minX + x < 0 { x = -caret.minX }
        x = max(min(x, 0), bounds.width - width)
        if textView.frame.origin != CGPoint(x: x, y: 0) { textView.setFrameOrigin(CGPoint(x: x, y: 0)) }
    }

    private static let caretRoom: CGFloat = 2
}
