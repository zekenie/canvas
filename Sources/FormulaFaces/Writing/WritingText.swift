import AppKit
import Canvas
import Mentions
import TextEditing
import Types

/// A key the field's text answers before the text does.
enum WritingKey: Equatable {
    case `return`, escape, tab, backtab
    /// Delete in text with nothing in it.
    case deleteInEmpty
    case up, down
    /// ⌥Tab, ⌥⇧Tab: the next value of the board to point at.
    case aim(back: Bool)

    init?(_ event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        if event.keyCode == 48, event.modifierFlags.contains(.option), event.modifierFlags.isDisjoint(with: [.command, .control]) {
            self = .aim(back: event.modifierFlags.contains(.shift))
            return
        }
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        switch event.keyCode {
        case 36, 76: self = .return
        case 53: self = .escape
        case 48: self = event.modifierFlags.contains(.shift) ? .backtab : .tab
        case 126: self = .up
        case 125: self = .down
        default: return nil
        }
    }
}

/// A part of a formula's text, in characters, and how it is marked.
struct WritingMark {
    var range: Range<Int>
    var color: NSColor
    var isWrong = false
}

/// The text of the field: a name, a value or a formula. It never takes a line break (Return is the field's, and one pasted in is a
/// space), and wraps where it is longer than the field. A formula is marked as it reads (`mark(_:)`). A value that may mention shapes does as a
/// note's words do, Mentions' text view that it is: `@` lists them, each a pill (`host(_:owner:)`); in a name and a formula `@` is a letter.
@MainActor
final class WritingText: MentionTextView<AnyMentionable> {
    /// Asked of each key before the text; true keeps it.
    var onKey: ((WritingKey) -> Bool)?
    /// The text changed by typing, pasting or an undo, not by `show`. Not while an input method is composing: once it has its text.
    var onChange: (() -> Void)?
    /// What an input method is composing changed, which is none of the text yet.
    var onCompose: (() -> Void)?
    /// The caret or the selection moved by itself, not by what was shown.
    var onCaretMove: (() -> Void)?
    private var isShowing = false
    private var look = WritingStyle.Look.ordinary(14)
    private var ink = WritingStyle.ink
    /// Where the formula is wrong, in units of UTF-16.
    private var wrong: [NSRange] = [] { didSet { if wrong != oldValue { needsDisplay = true } } }

    init() {
        super.init(frame: .zero, text: "", style: WritingStyle.Look.ordinary(14).mentions(WritingStyle.ink), owner: nil, mentions: nil, hostsSlashCommands: false)
        takesMentions = false
    }

    /// Whose value it is, for what its mentions are called and what the list of them has first.
    func host(_ mentions: MentionState?, owner: ShapeID) { host(mentions, owner: owner, style: look.mentions(ink)) }

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        isRichText = false
        allowsUndo = true
        drawsBackground = false
        focusRingType = .none
        isHorizontallyResizable = false
        isVerticallyResizable = false
        textContainer?.widthTracksTextView = true
        textContainer?.heightTracksTextView = false
        textContainer?.lineFragmentPadding = 0
        textContainerInset = .zero
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        CaretListSubstitutions.off.apply(to: self)
        commitsOnLeaving = false
        tabBehavior = .host
        insertionPointColor = WritingStyle.ring
        setAccessibilityRole(.textField)
        onKeyDown = { [weak self] event in self?.read(event) ?? false }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var typingAttributes: [NSAttributedString.Key: Any] {
        get { look.attributes(ink) }
        set {}
    }

    /// Sets what the words are drawn in.
    func dress(_ look: WritingStyle.Look, _ ink: NSColor) {
        guard look != self.look || ink != self.ink else { return }
        self.look = look
        self.ink = ink
        restyle(look.mentions(ink))
        mark([])
    }

    /// What it holds, mention text in its stored form: what a value is kept as.
    var stored: String { mentionText.stored }

    /// Shows the characters of `text`, a name's or a formula's, the caret `fromEnd` of them from its end unless `all` selects it. What was typed
    /// before is not taken back: it is none of this text.
    func show(_ text: String, selectingAll all: Bool = false, fromEnd: Int = 0) { put(MentionText(plain: text), selectingAll: all, fromEnd: fromEnd) }

    /// The same for a value, mention text in its stored form.
    func show(stored text: String, selectingAll all: Bool = false, fromEnd: Int = 0) { put(MentionText(stored: text), selectingAll: all, fromEnd: fromEnd) }

    private func put(_ text: MentionText, selectingAll all: Bool, fromEnd: Int) {
        isShowing = true
        defer { isShowing = false }
        if hasMarkedText() {
            inputContext?.discardMarkedText()
            unmarkText()
        }
        show(text)
        let length = textStorage?.length ?? 0
        textStorage?.addAttributes(look.attributes(ink), range: NSRange(location: 0, length: length))
        setSelectedRange(all ? NSRange(location: 0, length: length) : NSRange(location: min(max(0, length - fromEnd), length), length: 0))
        undoManager?.removeAllActions(withTarget: self)
        if let storage = textStorage { undoManager?.removeAllActions(withTarget: storage) }
    }

    /// Takes what an input method is composing as it stands, as a click elsewhere does.
    func settle() {
        guard hasMarkedText() else { return }
        unmarkText()
        inputContext?.discardMarkedText()
        onChange?()
    }

    /// Where the caret is, in characters.
    var caret: Int { string.character(at: selectedRange().location) }

    /// Colors what reads, the words quiet and a slip marked, as `marks` say; the characters, its pills and the selection stay as they are.
    func mark(_ marks: [WritingMark]) {
        guard let storage = textStorage, !hasMarkedText() else { return }
        let whole = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.addAttributes(look.attributes(ink), range: whole)
        for mark in marks {
            let range = string.units(of: mark.range)
            storage.addAttribute(.foregroundColor, value: mark.color, range: range)
        }
        storage.endEditing()
        wrong = marks.filter(\.isWrong).map { string.units(of: $0.range) }
    }

    /// With the background, under the text, as its highlights are.
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        for range in wrong {
            for frame in frames(of: TextHighlight(range: range, fill: .clear)) { FormMarks.wave(from: frame.minX + 2, to: frame.maxX - 2, at: frame.maxY) }
        }
    }

    override func didChangeText() {
        super.didChangeText()
        guard !isShowing else { return }
        hasMarkedText() ? onCompose?() : onChange?()
    }

    override func setSelectedRange(_ charRange: NSRange, affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        super.setSelectedRange(charRange, affinity: affinity, stillSelecting: stillSelectingFlag)
        if !isShowing, !stillSelectingFlag, !hasMarkedText() { onCaretMove?() }
    }

    // MARK: Keys

    private func read(_ event: NSEvent) -> Bool {
        guard let onKey else { return false }
        if event.type == .keyDown, event.keyCode == 51, string.isEmpty { return onKey(.deleteInEmpty) }
        return WritingKey(event).map(onKey) ?? false
    }

    override func insertNewline(_ sender: Any?) {}
    override func insertLineBreak(_ sender: Any?) {}
    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) {}
}

// A formula's ranges are in characters, a text view's in units of UTF-16.
extension String {
    /// A range of characters in units of UTF-16, as much of it as there is.
    func units(of characters: Range<Int>) -> NSRange {
        let from = index(startIndex, offsetBy: max(0, characters.lowerBound), limitedBy: endIndex) ?? endIndex
        let to = index(from, offsetBy: max(0, characters.count), limitedBy: endIndex) ?? endIndex
        return NSRange(from..<to, in: self)
    }

    /// How many characters there are before a place in units of UTF-16.
    func character(at unit: Int) -> Int {
        guard let place = utf16.index(utf16.startIndex, offsetBy: max(0, unit), limitedBy: utf16.endIndex) else { return count }
        return distance(from: startIndex, to: place)
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
