import AppKit
import Canvas
import TextEditing

/// The command bar's field: one line of the app's text view, typing slash commands for the shapes
/// selected through the `SlashCommandTyping` it hosts, as a note's editor hosts one for its text. It
/// types commands, not prose: one line (a line break pasted is a space; Return and Tab with nothing to
/// pick insert nothing), every substitution off, its spelling unchecked. Its list's keys are every caret
/// list's; Tab with nothing to complete does nothing, ⇧Tab closes the list, and Escape with no list
/// open, the `/` deleted and the keyboard leaving close the bar (`onExit`, `onEmptied`, `onLeave`).
@MainActor
public final class SlashBarTextView: EditingTextView {
    /// The slash commands typed in it, for the shapes the bar was opened on.
    public internal(set) var slashCommands: SlashCommandTyping?
    /// Its text was emptied (the `/` deleted).
    var onEmptied: (@MainActor () -> Void)?
    /// Between `shouldChangeText` and `didChangeText`: the selection moving then is the edit's.
    private var isChangingText = false

    // `init(frame:)` makes the text system and goes through `init(frame:textContainer:)`, which AppKit
    // asks of this class: it's the one that sets the field up.
    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configure()
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func configure() {
        font = SlashBarStyle.font
        textColor = .labelColor
        isRichText = false
        allowsUndo = true
        SlashBarField.setUp(self)
    }

    public override var caretListWindow: CaretListWindow? { slashCommands?.window }

    // MARK: What it tells the typing

    public override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        let should = super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings)
        if should { isChangingText = true }
        return should
    }

    /// Text pasted in is one line: its line breaks and tabs are spaces. Emptied, the bar closes.
    public override func didChangeText() {
        if string.contains(where: { $0.isNewline || $0 == "\t" }) {
            let range = selectedRange()
            string = String(string.map { $0.isNewline || $0 == "\t" ? " " : $0 })
            setSelectedRange(range)
        }
        isChangingText = false
        super.didChangeText()
        slashCommands?.didChange(isEdit: true)
        if string.isEmpty { onEmptied?() }
    }

    public override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if !isChangingText { slashCommands?.didChange(isEdit: false) }
    }

    public override func insertText(_ string: Any, replacementRange: NSRange) {
        let wasComposing = hasMarkedText()
        super.insertText(string, replacementRange: replacementRange)
        let typed = (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
        if !wasComposing, !hasMarkedText() { slashCommands?.didType(typed) }
    }

    /// A plain Return is the command's first: it runs or completes the line.
    public override func keyDown(with event: NSEvent) {
        if slashCommands?.takesKey(event) == true { return }
        super.keyDown(with: event)
    }

    // One line: Return and Tab with nothing to pick, and a line break, insert nothing.
    public override func insertNewline(_ sender: Any?) {}
    public override func insertLineBreak(_ sender: Any?) {}
    public override func insertParagraphSeparator(_ sender: Any?) {}
    public override func insertNewlineIgnoringFieldEditor(_ sender: Any?) {}
}

/// What the bar shows: the field at its left, and at its right what it acts on, quieter ("Groceries",
/// "5 shapes", "All shapes"); while it waits for a command that answers later a spinner in the label's place,
/// and when one fails, why ("No matches"). A failure one thing puts right is under the field instead, on a line of its
/// own with that thing's button ("Needs an API key", Set up…).
@MainActor
final class SlashBarView: NSView, CardAccessibilityLabeling {
    let field: NSView
    let acting: NSTextField
    private let spinner = NSProgressIndicator()
    /// The line under the field: why a command failed, and the button that puts it right.
    let why = NSTextField(labelWithString: "")
    private let whySymbol = NSImageView()
    private(set) lazy var fix = NSButton(title: "", target: self, action: #selector(pressFix))
    /// What it acts on, as it says when it says nothing else.
    private var actingText: String
    /// What VoiceOver calls the bar now, once what it acts on has changed since it opened.
    private(set) var cardAccessibilityLabel: String?
    private(set) var state: State = .acting

    /// What the label's place shows.
    enum State: Equatable {
        /// What it acts on.
        case acting
        /// A spinner: a command that answers later hasn't yet.
        case waiting
        /// Why the command that answered didn't do what it was asked, and what puts it right.
        case failed(String, SlashRemedy?)
    }

    /// How tall it is to show that: a line more with a remedy.
    var height: CGFloat { SlashBarStyle.height + (remedy == nil ? 0 : SlashBarStyle.remedyHeight) }
    private var remedy: SlashRemedy? {
        if case .failed(_, let remedy) = state { remedy } else { nil }
    }

    init(field: NSView, acting label: String) {
        self.field = field
        actingText = label
        acting = NSTextField(labelWithString: label)
        super.init(frame: CGRect(x: 0, y: 0, width: SlashBarStyle.width, height: SlashBarStyle.height))
        acting.font = SlashBarStyle.labelFont
        acting.textColor = .secondaryLabelColor
        acting.alignment = .right
        acting.lineBreakMode = .byTruncatingHead
        acting.setAccessibilityElement(false)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityElement(false)
        addSubview(field)
        addSubview(acting)
        addSubview(spinner)
        why.font = SlashBarStyle.labelFont
        why.textColor = .secondaryLabelColor
        why.lineBreakMode = .byTruncatingTail
        whySymbol.contentTintColor = .secondaryLabelColor
        whySymbol.symbolConfiguration = .init(pointSize: SlashBarStyle.labelFont.pointSize, weight: .regular)
        whySymbol.setAccessibilityElement(false)
        fix.controlSize = .small
        fix.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        fix.bezelStyle = .rounded
        for part in [whySymbol, why, fix] {
            part.isHidden = true
            addSubview(part)
        }
        layoutParts()
    }

    @objc private func pressFix() { remedy?.run() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    /// Says what the bar acts on now (a command typed that names the board it acts on), and what VoiceOver calls the bar.
    func act(on label: String, spoken: String) {
        guard label != actingText || spoken != cardAccessibilityLabel else { return }
        actingText = label
        cardAccessibilityLabel = spoken
        if state == .acting { show(.acting) }
    }

    /// Shows what the label's place says now.
    func show(_ state: State) {
        self.state = state
        for part in [whySymbol, why, fix] { part.isHidden = remedy == nil }
        switch state {
        case .failed(let message, let remedy?):
            sayWhatItActsOn()
            why.stringValue = message
            whySymbol.image = remedy.symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
            fix.title = remedy.title
        case .acting:
            sayWhatItActsOn()
        case .waiting:
            acting.isHidden = true
            spinner.startAnimation(nil)
        case .failed(let message, nil):
            spinner.stopAnimation(nil)
            acting.isHidden = false
            acting.stringValue = message
            acting.lineBreakMode = .byTruncatingTail
            acting.toolTip = message
        }
        layoutParts()
    }

    private func sayWhatItActsOn() {
        spinner.stopAnimation(nil)
        acting.isHidden = false
        acting.stringValue = actingText
        acting.lineBreakMode = .byTruncatingHead
        acting.toolTip = nil
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        layoutParts()
    }

    /// The field takes what the label (or the spinner) leaves, the label at most `labelShare` of the bar,
    /// a failure's words `failureShare`.
    private func layoutParts() {
        let inset = SlashBarStyle.inset, line = remedy == nil ? bounds.height : SlashBarStyle.height
        let room = max(0, bounds.width - inset * 3)
        let side: CGFloat
        if state == .waiting {
            let size = spinner.fittingSize
            side = min(size.width, room)
            spinner.frame = CGRect(x: bounds.width - inset - side, y: ((line - size.height) / 2).rounded(), width: side, height: size.height)
        } else {
            // The cell's size, its padding with it: the intrinsic width leaves that out, and the label would cut its head off.
            let wanted = ceil(acting.cell?.cellSize.width ?? acting.intrinsicContentSize.width)
            let share = state == .acting || remedy != nil ? SlashBarStyle.labelShare : SlashBarStyle.failureShare
            side = min(wanted, room * share)
            let labelHeight = ceil(acting.intrinsicContentSize.height)
            acting.frame = CGRect(x: bounds.width - inset - side, y: ((line - labelHeight) / 2).rounded(),
                                  width: side, height: labelHeight)
        }
        field.frame = CGRect(x: inset, y: 0, width: max(0, room - side), height: line)
        if remedy != nil { layoutRemedy(under: line) }
    }

    /// The symbol and the words at the left, the button at the right, which keeps its width.
    private func layoutRemedy(under top: CGFloat) {
        let inset = SlashBarStyle.inset
        func centered(_ height: CGFloat) -> CGFloat { top + ((bounds.height - top - height) / 2).rounded() }
        let button = fix.fittingSize
        fix.frame = CGRect(x: bounds.width - inset - button.width, y: centered(button.height), width: button.width, height: button.height)
        let symbol = whySymbol.image?.size ?? .zero
        whySymbol.frame = CGRect(x: inset, y: centered(symbol.height), width: symbol.width, height: symbol.height)
        let left = inset + (symbol.width > 0 ? symbol.width + SlashBarStyle.symbolGap : 0)
        let height = ceil(why.intrinsicContentSize.height)
        why.frame = CGRect(x: left, y: centered(height), width: max(0, fix.frame.minX - inset - left), height: height)
    }
}
