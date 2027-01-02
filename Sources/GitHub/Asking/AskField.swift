import AppKit
import Canvas
import LanguageModels
import Mentions
import Palette
import TextEditing

/// The line the field's words are typed on, over the card, which draws the rest: its bounds are the card's, world units. Each change is written at
/// once. Return looks for what they mean, and a link pasted needs none; `@` mentions a shape; Escape lets go of what it's looking for, then of the
/// field. Return on a line with a button does the button's.
final class AskField: NSView, NSTextViewDelegate {
    let textView: MentionTextView<AnyMentionable>
    private let context: EditContext<AskCard>
    /// What it said as it was opened: what Escape puts back.
    private let before: MentionText
    /// The words' part of the card, which they slide along under the caret.
    private let line = NSView()
    private let button = AskButton()
    /// More than a letter was put in by the change under way: pasted, or dropped.
    private var isPasting = false

    init(_ words: MentionText, context: EditContext<AskCard>) {
        self.context = context
        before = words
        textView = MentionTextView(frame: CGRect(origin: .zero, size: AskLook.words(in: .zero).size), text: words, style: AskLook.text, owner: context.shapeID,
                                   mentions: context.service(MentionState.self), hostsSlashCommands: false)
        super.init(frame: .zero)
        textView.isRichText = false
        textView.isOneLine = true
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.focusRingType = .none
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = false
        textView.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = .zero
        textView.widestPill = AskLook.words(in: .zero).width
        textView.typingAttributes = AskLook.text.attributes
        textView.insertionPointColor = AskLook.text.color
        textView.standing = NSAttributedString(string: AskLook.placeholder, attributes: [
            .font: CardStyle.wordsFont, .foregroundColor: NSColor(CardStyle.inks(.bright, dark: false).quiet),
        ])
        textView.spelling = .none
        textView.commitsOnLeaving = false
        textView.tabBehavior = .host
        textView.onCommit = { [weak self] in self?.context.end() }
        textView.setAccessibilityLabel(AskLook.label)
        line.clipsToBounds = true
        line.addSubview(textView)
        addSubview(line)
        addSubview(button)
        button.pressed = { _ = ModelSettingsView.showSettings() }
        textView.delegate = self
        textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
        stateChanged()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    private var desk: AskDesk? { context.service(AskDesk.self) }

    override func setBoundsSize(_ newSize: NSSize) {
        super.setBoundsSize(newSize)
        // TextKit 2 sets a line's glyphs a point lower than they're drawn.
        line.frame = AskLook.words(in: CGRect(origin: CGPoint(x: 0, y: -1), size: newSize))
        button.frame = AskLook.button
        showCaret()
    }

    /// A press on the card beside its words types in them still.
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(textView) }

    /// It's looking, or has something to say, or neither: the card says so, and the words step back while it looks.
    func stateChanged() {
        textView.alphaValue = desk?.state(of: context.shapeID) == .looking ? AskLook.quietly : 1
        button.isHidden = desk?.note(of: context.shapeID)?.opensSettings != true
    }

    private func ask() { desk?.ask(context.shapeID) }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch KeyMeaning.Reading(command: selector)?.meaning {
        case .activate, .finish:
            if self.textView.mentionText.isBlank { context.end() } else if !button.isHidden { button.pressed?() } else { ask() }
        case .back:
            if desk?.state(of: context.shapeID) != nil { desk?.stop(context.shapeID) } else {
                context.update { $0.text = before }
                context.end()
            }
        case .next, .previous: context.end()
        default: return false
        }
        return true
    }

    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        isPasting = (text?.utf16.count ?? 0) > 1
        return true
    }

    func textDidChange(_ notification: Notification) {
        let words = textView.mentionText, wasPasted = isPasting
        isPasting = false
        if context.shape?.props.text != words { context.update { $0.text = words } }
        showCaret()
        // A whole link put in at once is all there is to say.
        if wasPasted, GitHubLink(link: textView.string) != nil { ask() }
    }

    func textViewDidChangeSelection(_ notification: Notification) { showCaret() }

    /// More words than there's room for slide along under the caret.
    private func showCaret() {
        let room = line.bounds.size
        guard room.width > 0 else { return }
        textView.minSize = room
        let text = textView.textStorage?.size().width ?? 0, width = max(room.width, text.rounded(.up) + Self.caretRoom)
        if textView.frame.size != CGSize(width: width, height: room.height) { textView.setFrameSize(CGSize(width: width, height: room.height)) }
        guard let caret = textView.caretFrame else { return }
        var x = textView.frame.minX
        if caret.maxX + x > room.width { x = room.width - caret.maxX }
        if caret.minX + x < 0 { x = -caret.minX }
        x = max(min(x, 0), room.width - width)
        if textView.frame.origin != CGPoint(x: x, y: 0) { textView.setFrameOrigin(CGPoint(x: x, y: 0)) }
    }

    private static let caretRoom: CGFloat = 2
}

/// The button the card draws at its note's end, to press: what a click and VoiceOver reach of it. Return does the same from the words.
private final class AskButton: NSView {
    var pressed: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(AskLook.settings)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { pressed?() } }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func accessibilityPerformPress() -> Bool {
        pressed?()
        return true
    }
}
