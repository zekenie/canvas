import AppKit
import Canvas
import Palette
import Selection
import TextEditing
import Titles

/// The text laid over a state being edited: its name on the first line and its words under it, set as the card sets them (`StateWords`),
/// so nothing moves as editing starts. Its bounds are the card's, world units. Each change is written at once, in the editing's step.
/// ↩ goes on from the name to a line for its words, and from there it's done, as Escape and ⌘↩ are anywhere; ⌥↩ breaks a line of its
/// words; ⇧↩ is a new state beside it, and Tab and ⇧Tab the next and the one before (`StateMachine`).
final class StateEditor: NSView, NSTextViewDelegate {
    let textView: EditingTextView
    private let context: EditContext<MachineState>

    init(_ state: ShapeRecord<MachineState>, context: EditContext<MachineState>) {
        self.context = context
        textView = EditingTextView(frame: .zero)
        super.init(frame: .zero)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.focusRingType = .none
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = false
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.size = CGSize(width: StateStyle.mostWordsWidth, height: .greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: StateWords.inset(isSigned: state[DiffProperty.self] != nil), height: StateStyle.topInset - StateStyle.editorRise)
        textView.insertionPointColor = NSColor(KitStyle.ink)
        textView.typingAttributes = StateWords.typedName
        textView.standing = NSAttributedString(string: StateStyle.label, attributes: StateWords.name(NSColor(StateStyle.placeholderInk)))
        textView.string = StateWords.joined(name: state[TitleProperty.self], words: state.props.text)
        textView.spelling = .app
        textView.commitsOnLeaving = false
        textView.onCommit = { [weak self] in self?.context.end() }
        textView.onKeyDown = { [weak self] event in self?.addsBeside(on: event) ?? false }
        textView.setAccessibilityLabel(StateStyle.fieldName)
        clipsToBounds = true
        addSubview(textView)
        style()
        textView.delegate = self
        if let start = context.startPoint, let frame = context.frame, frame.contains(start) {
            textView.setFrameSize(frame.size)
            textView.placeSelection(at: CGPoint(x: start.x - frame.minX, y: start.y - frame.minY), selectingWord: context.startClickCount >= 2)
        } else {
            textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    /// The card grows with what's typed, and the text view with it.
    override func setBoundsSize(_ newSize: NSSize) {
        super.setBoundsSize(newSize)
        if textView.frame.size != newSize { textView.setFrameSize(newSize) }
    }

    // MARK: Writing

    func textDidChange(_ notification: Notification) {
        style()
        let (name, words) = StateWords.split(textView.string), id = context.shapeID, title = TitleProperty.folded(name)
        context.service(StateMachine.self)?.setWaits(words == "", for: id)
        guard let shape = context.shape, shape[TitleProperty.self] != title || shape.props.text != words ?? "" else { return }
        context.transact(StateStyle.editStep) {
            $0.update(inFile: id) { record in
                record[TitleProperty.self] = title
                record.modify(as: MachineState.self) { $0.props.text = words ?? "" }
            }
        }
        keepCaretInView()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        // What's typed is set as the line it's typed on.
        textView.typingAttributes = isInName(textView.selectedRange().location) ? StateWords.typedName : StateWords.words
        keepCaretInView()
    }

    private func keepCaretInView() {
        guard window != nil, let caret = textView.caretFrame else { return }
        context.keepInView(convert(caret, from: textView))
    }

    /// Its first line set as a name, the rest as words.
    private func style() {
        guard let storage = textView.textStorage, storage.length > 0 else { return }
        let end = NSMaxRange((storage.string as NSString).lineRange(for: NSRange(location: 0, length: 0)))
        storage.beginEditing()
        storage.setAttributes(StateWords.typedName, range: NSRange(location: 0, length: end))
        storage.setAttributes(StateWords.words, range: NSRange(location: end, length: storage.length - end))
        storage.endEditing()
    }

    private func isInName(_ location: Int) -> Bool {
        let end = (textView.string as NSString).rangeOfCharacter(from: .newlines)
        return end.location == NSNotFound || location <= end.location
    }

    // MARK: Keys

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let reading = KeyMeaning.Reading(command: selector) else { return false }
        let id = context.shapeID, machine = context.service(StateMachine.self)
        switch reading.meaning {
        case .activate where isInName(textView.selectedRange().location): goToWords()
        case .activate where reading.modifiers.contains(.option): return false
        case .activate, .finish, .back: context.end()
        case .next: machine?.editState(.next, from: id)
        case .previous: machine?.editState(.previous, from: id)
        default: return false
        }
        return true
    }

    /// ↩ in the name: the caret at the end of the words, on a new line for them where it has none.
    private func goToWords() {
        let end = NSRange(location: (textView.string as NSString).length, length: 0)
        textView.setSelectedRange(end)
        if isInName(end.location) { textView.insertText("\n", replacementRange: end) }
    }

    /// ⇧↩; held, it makes one: its repeats come to the new state's text, and go no further.
    private func addsBeside(on event: NSEvent) -> Bool {
        guard let reading = KeyMeaning.Reading(event: event), reading.meaning == .activate, reading.modifiers == .shift else { return false }
        if !event.isARepeat { context.service(StateMachine.self)?.addState(beside: context.shapeID, ending: context.end) }
        return true
    }
}
