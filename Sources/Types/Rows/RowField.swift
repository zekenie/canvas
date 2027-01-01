import AppKit
import Canvas
import Mentions
import TextEditing

// The one-line editor of a row's value: Mentions' text view, as a note's words have, made for a value: no wrapping, no
// autocorrect, no smart quotes or dashes, no replacement, no spelling marks and no slash commands (`/` is a letter here, and `@`
// is one where the value is a number, a date or a choice). What it holds and is shown is mention text in its stored form, which is
// the text itself where nothing is mentioned. Its keys are the rows' (`RowsView` decides what each does), but while the `@` picker
// is open; the text view never holds a real line break, whatever is pasted: a value that holds one has, in its place, a space that
// carries the break it stands for.

/// What a key does in a row's field: the table of the rows' keys.
enum RowKey {
    /// Tab, ⇧Tab.
    case next, previous
    /// ↓ and ↑: the row after, the row before.
    case down, up
    /// Return: done (a row with more in it: its card). Escape: done.
    case commit, escape
    /// Space on a row that is not typed.
    case space
    /// ⇧Return: a new note beside this one, edited.
    case addBeside
}

@MainActor
final class RowField: MentionTextView<AnyMentionable> {
    /// The attribute of a space that stands for a line break: its value is the break it stands for.
    static let lineBreak = NSAttributedString.Key("RowField.lineBreak")

    /// A key that moves between rows or ends editing.
    var onKey: ((RowKey) -> Void)?
    /// The text changed by typing, pasting or an undo (not by `show`).
    var onChange: (() -> Void)?
    /// The field has the keyboard, or lost it.
    var onFocus: (() -> Void)?
    var onBlur: (() -> Void)?
    /// `=` typed where it would be the first character of the value: the row hands over to the field that writes a formula. True where
    /// it was taken.
    var onEquals: (() -> Bool)?
    /// The list of notes a relation row's field finds in while it is typed in, and its window: the keys are the list's first.
    var picking: (picker: any NotePicking, window: CaretListWindow)?

    override var caretListWindow: CaretListWindow? { picking?.window ?? super.caretListWindow }

    /// What every character of the text is drawn in: nothing typed or pasted ever takes another look.
    private let plain = RowMentionStyle.plain.attributes
    private var isShowing = false

    /// The field of a value of `note`, or of a list of notes that is typed in over one (with no `mentions`, `@` is a letter).
    init(of note: ShapeID? = nil, mentions: MentionState? = nil) {
        // `init(frame:)` calls `init(frame:textContainer:)` on the view, which sets it up.
        super.init(frame: .zero, text: "", style: RowMentionStyle.plain, owner: note, mentions: mentions, hostsSlashCommands: false)
        takesMentions = mentions != nil
    }

    /// What NSTextView's `init(frame:)` calls on itself, with the text system it makes.
    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        setUp()
    }

    private func setUp() {
        isRichText = false
        allowsUndo = true
        drawsBackground = false
        focusRingType = .none
        isHorizontallyResizable = false
        isVerticallyResizable = false
        textContainer?.widthTracksTextView = false
        textContainer?.heightTracksTextView = false
        textContainer?.containerSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainer?.lineFragmentPadding = 0
        textContainerInset = TypesStyle.fieldInset
        insertionPointColor = TypesStyle.rowInk
        // A value is typed as it is: nothing rewrites it, nothing is underlined.
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        CaretListSubstitutions.off.apply(to: self)
        commitsOnLeaving = false
        setAccessibilityRole(.textField)
        onKeyDown = { [weak self] event in self?.rowKey(event) ?? false }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Nothing typed or pasted beside a stand-in takes its attribute.
    override var typingAttributes: [NSAttributedString.Key: Any] {
        get { plain }
        set {}
    }

    // MARK: The text

    /// Shows `value`, mention text in its stored form, as the field's text: a line break becomes the stand-in space that carries it.
    func show(_ value: String) {
        isShowing = true
        defer { isShowing = false }
        super.show(MentionText(stored: value))
        replaceLineBreaks()
        if let manager = undoManager {
            if let storage = textStorage { manager.removeAllActions(withTarget: storage) }
            manager.removeAllActions(withTarget: self)
        }
    }

    /// What the field holds, each stand-in put back as the break it stands for.
    override var mentionText: MentionText {
        guard let storage = textStorage else { return "" }
        let text = NSMutableAttributedString(attributedString: storage)
        storage.enumerateAttribute(Self.lineBreak, in: NSRange(location: 0, length: storage.length), options: .reverse) { found, range, _ in
            guard let found = found as? String else { return }
            text.replaceCharacters(in: range, with: String(repeating: found, count: range.length))
        }
        return MentionTextStyle.mentionText(from: text)
    }

    /// The same as it is stored.
    var stored: String { mentionText.stored }

    private func standIn(for text: String) -> NSAttributedString {
        var attributes = plain
        attributes[Self.lineBreak] = text
        return NSAttributedString(string: " ", attributes: attributes)
    }

    /// Each real line break (`\n`, `\r\n`, `\r`, `\u{2028}`, `\u{2029}`), which a value shown, a paste or a drop brings, is replaced by a
    /// stand-in, the selection kept.
    private func replaceLineBreaks() {
        guard let storage = textStorage, storage.string.contains(where: \.isNewline) else { return }
        let selection = selectedRange()
        var shift = 0
        let text = storage.string
        var found: [(range: NSRange, text: String)] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byComposedCharacterSequences) { character, range, _, _ in
            if let character, character.count == 1, character.first?.isNewline == true { found.append((NSRange(range, in: text), character)) }
        }
        for item in found.reversed() {
            // Real breaks only: a stand-in is a space.
            storage.replaceCharacters(in: item.range, with: standIn(for: item.text))
        }
        for item in found where item.range.location < selection.location { shift += item.range.length - 1 }
        setSelectedRange(NSRange(location: max(0, selection.location - shift), length: 0))
    }

    override func didChangeText() {
        replaceLineBreaks()
        super.didChangeText()
        if !isShowing { onChange?() }
    }

    // MARK: Keys

    /// A `=` typed first, or over all the text, is a formula's start (`onEquals`): it is not a character of the value.
    override func insertText(_ string: Any, replacementRange: NSRange) {
        let range = selectedRange(), length = textStorage?.length ?? 0
        if (string as? String) == "=", range.location == 0, range.length == 0 || range.length == length, onEquals?() == true { return }
        super.insertText(string, replacementRange: replacementRange)
    }

    /// The keys of the table: Tab and ⇧Tab, ↑ and ↓, Return and Escape are the rows'. Everything else is a text
    /// view's.
    override func doCommand(by selector: Selector) {
        // Picking a note for a relationship: the list's keys come first, as `NotePicking.perform` says them. Tab and ⇧Tab are never a pick:
        // the list closes with nothing stored, and the key goes on as the rows' (`EditingTextView` would hand it to the list).
        let reading = KeyMeaning.Reading(command: selector)
        if let (picker, window) = picking {
            let (taken, action) = picker.perform(selector)
            if taken {
                switch action {
                case .pick: window.pickHighlighted()
                case .close: window.closeList()
                default: break
                }
                return
            }
            if action == .close {
                let onKey = onKey
                window.closeList()
                switch reading?.meaning {
                case .next: onKey?(.next)
                case .previous: onKey?(.previous)
                default: break
                }
                return
            }
        }
        // The `@` picker's keys are its own while it is open; Tab with nothing to pick closes it and goes on.
        if picking == nil, listTakes(selector) { return }
        switch reading?.meaning {
        case .next: onKey?(.next)
        case .previous: onKey?(.previous)
        case .down: onKey?(.down)
        case .up: onKey?(.up)
        case .activate: onKey?(.commit)
        case .back: onKey?(.escape)
        default: super.doCommand(by: selector)
        }
    }

    /// ⇧Return adds a note beside the note; a held Return is one press. Every other key is the text view's.
    private func rowKey(_ event: NSEvent) -> Bool {
        guard let reading = KeyMeaning.Reading(event: event), reading.meaning == .activate else { return false }
        if event.isARepeat { return true }
        guard reading.modifiers == .shift else { return false }
        onKey?(.addBeside)
        return true
    }

    // MARK: The keyboard

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocus?() }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onBlur?() }
        return resigned
    }
}
