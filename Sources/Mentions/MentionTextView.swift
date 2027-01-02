import AppKit
import Canvas
import DetailPanel
import SlashCommands
import TextEditing

extension NSPasteboard.PasteboardType {
    /// Mention text on the pasteboard, in its stored form: what a mention text view copies beside
    /// the plain form, and pastes first, with its mentions' ids as they were.
    public static let mentionText = NSPasteboard.PasteboardType("com.example.InfiniteCanvas.mention-text")
    /// The plain string under its legacy name, which a text view is asked to write too: answering
    /// only `.string` would leave a raw U+FFFC for each pill there.
    static let legacyString = NSPasteboard.PasteboardType("NSStringPboardType")
}

/// The text view for editable mention text (TextKit 2): its pills, the `@` picker, slash commands,
/// copy and paste, accessibility, live labels. A host sets its delegate as usual and reads the text back as
/// `mentionText` in `textDidChange`; the view's own keys run first.
///
/// - A pill is one character, U+FFFC, holding a `MentionAttachment`, or, where its name has words to
///   break between, a few (`MentionAttachment.rest`), which act as one: the caret steps over it, a
///   selection takes it whole, one Backspace deletes it, and text typed beside it is plain. A
///   click on it selects it (the whole character); a double-click on a live one goes to its target
///   (`MentionState.follow`, on the next turn, since going ends the editing this view is part of).
///   Its release is the view's too, never the canvas's behind it. Pills aren't links. The pointer over a live one hovers its target on the canvas; over one
///   that isn't live, its tooltip says why ("Deleted"). Its menu adds Go to and Remove Mention.
/// - `@` typed where a word starts opens the picker (`MentionPicker`, shown in a child window that
///   never takes the keyboard: every caret list's, `CaretListWindow`, the view's `caretListWindow`):
///   what's typed after it is the query, the keys that move and pick come to it first (as they do
///   to every `EditingTextView`'s list), and a pick puts the pill in the query's place, then a space,
///   as one undoable change.
/// - It hosts slash commands (`SlashCommandTyping`, with `SlashCommandsPlugin` installed and a shape
///   to own the text): a `/` typed on an empty line lists what the shape offers in the same kind of
///   list, and Return on a line that is a command runs it and takes the line out of the text. A
///   pill in a command line is a shape it's given (`SlashArguments`), and on the line of a command
///   that takes one shape the `@` picker lists only the shapes the command admits, ranking only
///   those of the kinds it names (`SlashCommandTyping.admittedShapes(at:)`), so what's picked there
///   is one it can take. The `@` picker's keys come first while it's open, so Return in the picker
///   picks. With no owner it may host them for another target (`hostSlashCommands(for:)`: the command
///   bar's field, typing for the shapes selected, which the `@` picker then lists for).
/// - Text of which only some takes mentions (a form's one editor, over a number and then a name) says so (`takesMentions`): where it
///   doesn't, `@` is a letter and a mention pasted as text is its characters. A host that makes the view before it knows whose text it
///   holds gives it the shape and the style later (`host(_:owner:style:)`), and a subclass whose text stands for more than its
///   characters (a row's field, whose spaces may be line breaks) says what it holds (`mentionText`).
/// - It may be one line (`isOneLine`, the command bar's field): Return and line breaks insert
///   nothing, one pasted is a space, and `onEmptied` hears the text emptied.
/// - Copy writes the stored form (`.mentionText`) and the plain one ("@Label"); paste reads the
///   stored form first, then plain text, where a whole `@[label](shape:UUID)` becomes a pill.
/// - Each pill shows its target as it's called now: the view observes its targets
///   (`MentionState.observe`) and redraws the pills of those that change, with no edit.
/// - Under TextKit 2 its own undo and redo change the text without telling the delegate: after
///   either, it shows the pills put back as their targets are now and, if the text differs from
///   what it last reported, reports it (`didChangeText`), in any window. A board's window tells the
///   text it changed after its undo too; the text is reported by then, so the host writes once.
/// - It's an `EditingTextView`, so the panel's boxes take it (`MentionTextArea`): while its picker is
///   open it holds keys (`holdsKeys`, every caret list's), so Return, ⌘↩ and Escape are the
///   picker's, not the box's commit or the panel's exit, and a box shows it text from outside with
///   `show(_:)`. On the canvas, where nothing of the panel's is set, it's the text view it always
///   was.
@MainActor
open class MentionTextView<Scope: MentionScope>: EditingTextView {
    /// The shape the text is on: the picker measures nearness from it, and may offer it.
    public private(set) var owner: ShapeID?
    public private(set) weak var mentions: MentionState?
    /// Its style; nil for one made without (`init(frame:textContainer:)`), which makes no pills.
    public private(set) var style: MentionTextStyle?

    // Made once NSTextView's init has run (`setUp`): `init(frame:)` calls `init(frame:textContainer:)`
    // on the view, which would otherwise make them twice.
    /// The host's delegate, behind the view's own.
    private var forwarder: MentionTextDelegate?
    /// The view's Objective-C face: notifications, menu items, tooltips.
    private var helper: MentionTextViewHelper?

    /// The pointer moved over the view (a point in its coordinates), or left it (nil): for a host
    /// that shows something of its own where the pointer is (a type's highlights).
    public var onPointer: (@MainActor (CGPoint?) -> Void)?

    /// The open picker, and the window its list shows in.
    public private(set) var picker: MentionPicker?
    private var pickerWindow: CaretListWindow?
    /// The slash commands typed in the text: nil without a shape that owns it (unless it hosts them
    /// for another target), or without the plugin that offers them.
    public private(set) var slashCommands: SlashCommandTyping?
    /// One line of text (the command bar's field): Return and line breaks insert nothing, and a line
    /// break or tab put in some other way (a paste, a drop) is a space, a pill staying a pill. Its
    /// container's lines are its host's to set.
    public var isOneLine = false
    /// Whether `@` opens the picker, and a mention pasted as plain text is a pill. A pill the text already holds stays one.
    public var takesMentions = true {
        didSet { if !takesMentions { closePicker() } }
    }
    /// The widest a pill may be in a box that grows with its text, whose line is that wide once a longer text is in it; nil: the line as it is.
    public var widestPill: CGFloat? {
        didSet { if widestPill != oldValue { fitPills() } }
    }
    /// The text was emptied, while it's one line (the command bar closes as its `/` goes).
    public var onEmptied: (@MainActor () -> Void)?
    /// A host that takes words as well as shapes (a rule's box, whose words become a query): its
    /// picker ends with the words typed after the `@`, and picking them closes it and hands the host
    /// the words and where they and their `@` are in the text, which the host then writes as it will.
    /// Set before the picker opens.
    public var onWords: (@MainActor (_ words: String, _ range: NSRange) -> Void)?
    /// A shape picked, when set: the host puts in what it does for it, where `@query` is (the range covers the `@`), in
    /// place of a pill (a rule's box, whose shape is a chip of its name).
    public var onShape: (@MainActor (_ candidate: MentionCandidate, _ range: NSRange) -> Void)?
    /// The substitutions the picker turned off while it's open, to put back as they were.
    private var substitutions: CaretListSubstitutions?
    /// The target the picker's highlight hovers, and the one the pointer hovers.
    private var pickerHover: ShapeID?
    private var pointerHover: ShapeID?
    /// Between `shouldChangeText` and `didChangeText`: the selection moving then is the edit's.
    private var isChangingText = false
    /// A press the view took on a pill, until its release: the drags and the release are the
    /// view's too, so none of them reaches the canvas behind it.
    private var tookPillPress = false
    /// The pointer is selecting text, not the keys.
    private var isPointing = false

    /// The list open at the caret: the `@` picker's window, or the slash commands'. Its keys (Return
    /// and Tab pick, Escape closes) are the view's own, as every `EditingTextView`'s are, and it
    /// closes as the keyboard or the window goes, or the view is made read-only (a lock landing,
    /// something else writing the text).
    open override var caretListWindow: CaretListWindow? { pickerWindow ?? slashCommands?.window }

    /// What the host last heard the text is, to tell after an undo whether it changed.
    private var reported: ScopedMentionText<Scope>?
    /// What an undo or a redo under way here makes of the shape the words it changes made: gone with them, or there again.
    private var remade: (made: MentionMade, isThere: Bool)?
    private var observation: MentionObservation?
    private var observedTargets: Set<PartAddress> = []
    private var hoverArea: NSTrackingArea?
    private var toolTipTags: [NSView.ToolTipTag] = []
    private var toolTipsAreStale = true

    /// `hostsSlashCommands`, unless false (text that is a value, where `/` is a letter), has a `/` typed in an owner's text list its commands.
    public init(frame: CGRect, text: ScopedMentionText<Scope>, style: MentionTextStyle, owner: ShapeID?, mentions: MentionState?,
                hostsSlashCommands: Bool = true) {
        super.init(frame: frame)
        self.owner = owner
        self.mentions = mentions
        self.style = style
        isRichText = false
        typingAttributes = style.attributes
        textStorage?.setAttributedString(style.attributedString(text, width: pillWidth, flow: .edited(count: nil)) { [weak mentions] in mentions?.resolve($0) ?? .missing })
        reported = mentionText
        observeTargets()
        if hostsSlashCommands, let owner, let commands = mentions?.slashCommandState {
            slashCommands = SlashCommandTyping(over: self, owner: owner, commands: commands,
                                               arguments: { [weak self] in self?.arguments(in: $0) ?? SlashArguments([]) },
                                               shapes: { [weak self] in self?.shapes(matching: $0) ?? [] })
        }
    }

    /// What NSTextView's `init(frame:)` calls on itself: a view made this way has no style, so it
    /// makes no pills, but keeps the host's delegate as any other does.
    public override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        setUp()
    }

    /// Whose text a view made without it holds from now on, and in what style: before the text is shown (`show(_:)`), and again as it is
    /// moved to another's. It hosts no slash commands.
    public func host(_ mentions: MentionState?, owner: ShapeID?, style: MentionTextStyle) {
        self.mentions = mentions
        self.owner = owner
        self.style = style
        typingAttributes = style.attributes
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        let forwarder = MentionTextDelegate()
        self.forwarder = forwarder
        super.delegate = forwarder
        helper = MentionTextViewHelper()
    }

    /// The host's delegate. The view's own stands in front of it, answering what only a delegate
    /// can (Writing Tools skip pills) and passing the host everything else.
    public override weak var delegate: (any NSTextViewDelegate)? {
        get { forwarder == nil ? super.delegate : forwarder?.host }
        set {
            guard let forwarder else { return super.delegate = newValue }
            forwarder.host = newValue
            super.delegate = forwarder
        }
    }

    // MARK: The text

    /// The text, from its storage (never `string`, which holds a raw U+FFFC for each pill), written
    /// canonically: each pill named as it shows now.
    open var mentionText: ScopedMentionText<Scope> {
        MentionTextStyle.mentionText(from: textStorage ?? NSAttributedString())
    }

    /// Each pill in the text, with its first character's index.
    private func pills() -> [(location: Int, pill: MentionAttachment)] {
        guard let storage = textStorage else { return [] }
        var found: [(Int, MentionAttachment)] = []
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let pill = value as? MentionAttachment else { return }
            for location in range.location..<NSMaxRange(range) { found.append((location, pill)) }
        }
        return found
    }

    /// The pill at a character index, its first character or any piece after it, if there's one.
    private func pill(at location: Int) -> MentionAttachment? { textStorage?.mention(at: location)?.pill }

    /// What a mention of `target` shows now; missing without a state to ask.
    private func resolve(_ target: PartAddress) -> MentionResolution { mentions?.resolve(target) ?? .missing }

    /// The widest a pill may be: the text's line, to a 64th of a point. A view scaled by the zoom
    /// has a frame a hair off its bounds (200.0000000000001 at 60%), which would otherwise make
    /// every pill again at each zoom, laying the text out again while it's being drawn.
    private var pillWidth: CGFloat? {
        if let widestPill { return widestPill }
        guard let container = textContainer, container.size.width < 1e6 else { return nil }
        return (max(0, container.size.width - 2 * container.lineFragmentPadding) * 64).rounded() / 64
    }

    /// A pill naming `target`, as it shows now, the text's attributes on its character.
    private func pillString(_ target: PartAddress, storedLabel: String) -> NSAttributedString? {
        guard let style else { return nil }
        return style.pill(MentionAttachment(target: target, storedLabel: storedLabel, resolution: resolve(target), style: style, width: pillWidth,
                                            flow: .edited(count: nil)))
    }

    /// Mention text as the view shows it, its pills made for the view's line.
    private func attributed(_ text: ScopedMentionText<Scope>) -> NSAttributedString {
        guard let style else { return NSAttributedString(string: text.plainText(), attributes: typingAttributes) }
        return style.attributedString(text, width: pillWidth, flow: .edited(count: nil)) { [weak mentions] in mentions?.resolve($0) ?? .missing }
    }

    /// What's typed in a range, as a command's arguments: each pill the shape it names, the rest text.
    private func arguments(in range: NSRange) -> SlashArguments {
        guard let storage = textStorage, range.length > 0, NSMaxRange(range) <= storage.length else { return SlashArguments([]) }
        var runs: [SlashArguments.Run] = []
        storage.enumerateAttribute(.attachment, in: range) { value, run, _ in
            if let pill = value as? MentionAttachment {
                runs += Array(repeating: .shape(pill.target.shape, part: pill.target.part, label: pill.shownLabel), count: run.length)
            } else if !(value is MentionContinuation) {
                runs.append(.text((storage.string as NSString).substring(with: run)))
            }
        }
        return SlashArguments(runs)
    }

    /// Replaces a range with `replacement`, as an edit a person makes: undoable, and heard by the
    /// host (`shouldChangeText`, `didChangeText`), its own step of undo. The caret lands after it.
    @discardableResult
    private func replace(_ range: NSRange, with replacement: NSAttributedString) -> Bool {
        breakUndoCoalescing()
        guard let storage = textStorage, shouldChangeText(in: range, replacementString: replacement.string) else { return false }
        storage.replaceCharacters(in: range, with: replacement)
        setSelectedRange(NSRange(location: range.location + replacement.length, length: 0))
        didChangeText()
        breakUndoCoalescing()
        return true
    }

    /// A change to part of a pill (Backspace after it takes one character, ⌘⌫ those back to where its line starts)
    /// is one to all of it, made here in its place. ⌃T beside one would swap a letter with its nearest piece: nothing changes.
    public override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        if affectedRanges.count == 1, let text = replacementStrings?.first {
            let range = affectedRanges[0].rangeValue, whole = textStorage?.keepingPillsWhole(range) ?? range
            if whole != range {
                guard !text.contains("\u{FFFC}") else { return false }
                replace(whole, with: NSAttributedString(string: text, attributes: typingAttributes))
                return false
            }
        }
        let should = super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings)
        if should { isChangingText = true }
        return should
    }

    open override func didChangeText() {
        if isOneLine { foldLineBreaks() }
        isChangingText = false
        reported = mentionText
        holdWrittenLabels()
        super.didChangeText()
        textDidChangeHere()
        if isOneLine, textStorage?.length == 0 { onEmptied?() }
    }

    /// Each line break and tab of one line's text a space, in place: a character for a character, so the
    /// selection and the steps of undo stay where they were, and a pill stays a pill.
    private func foldLineBreaks() {
        guard let storage = textStorage else { return }
        let breaks = CharacterSet.newlines.union(CharacterSet(charactersIn: "\t"))
        var found = (storage.string as NSString).rangeOfCharacter(from: breaks)
        guard found.location != NSNotFound else { return }
        storage.beginEditing()
        while found.location != NSNotFound {
            storage.replaceCharacters(in: found, with: String(repeating: " ", count: found.length))
            let rest = NSRange(location: NSMaxRange(found), length: storage.length - NSMaxRange(found))
            found = (storage.string as NSString).rangeOfCharacter(from: breaks, options: [], range: rest)
        }
        storage.endEditing()
    }

    // One line: Return with nothing to pick, and a line break, insert nothing.
    open override func insertNewline(_ sender: Any?) { if !isOneLine { super.insertNewline(sender) } }
    open override func insertLineBreak(_ sender: Any?) { if !isOneLine { super.insertLineBreak(sender) } }
    public override func insertParagraphSeparator(_ sender: Any?) { if !isOneLine { super.insertParagraphSeparator(sender) } }
    open override func insertNewlineIgnoringFieldEditor(_ sender: Any?) {
        if !isOneLine { super.insertNewlineIgnoringFieldEditor(sender) }
    }

    /// Each pill holds the name the host was last told it has (its live one, when the text was
    /// written), which is what the board holds: a pill whose shape goes shows that name, as the
    /// canvas does.
    private func holdWrittenLabels() {
        for (_, pill) in pills() { pill.hold(pill.writtenLabel) }
    }

    /// After any change to the characters: the targets to observe, the tooltips, the picker.
    private func textDidChangeHere() {
        observeTargets()
        toolTipsAreStale = true
        readPicker(isEdit: true)
        slashCommands?.didChange(isEdit: true)
    }

    /// Dimmed as one, text and pills alike, while its box is read-only (the text keeps its style's
    /// color, and a pill its own, so the whole view fades rather than its text alone).
    public override func showEnabled(_ isEnabled: Bool) {
        guard style != nil else { return super.showEnabled(isEnabled) }
        let opacity = isEnabled ? 1 : MentionStyle.disabledOpacity
        if alphaValue != opacity { alphaValue = opacity }
    }

    // MARK: Pills that fit and show as they are

    /// Makes again, for the view's line, each pill made for another width (a host sets the view's
    /// insets after making it). Only attributes change: nothing is heard, nothing undone. Not for a line
    /// longer by a pixel, which is AppKit putting the view on whole pixels, at a zoom between them: its
    /// pills break where the canvas's do, and it does it as it makes the view's layer, part way through
    /// drawing the text, which can't change under it.
    private func fitPills() {
        guard let storage = textStorage, let style else { return }
        let width = pillWidth, pixel = max(1, convertFromBacking(CGSize(width: 1, height: 1)).width)
        let unfit = pills().filter { _, pill in
            guard let made = pill.widthLimit, let width else { return pill.widthLimit != width }
            return width < made || width > made + pixel
        }
        guard !unfit.isEmpty else { return }
        storage.beginEditing()
        for (location, old) in unfit { remake(old, at: location, style: style, width: width, in: storage) }
        storage.endEditing()
        toolTipsAreStale = true
    }

    /// Puts a pill made for another width, or in another style, in the place of the one at `location`: in as many
    /// characters, so nothing in the text moves.
    private func remake(_ old: MentionAttachment, at location: Int, style: MentionTextStyle, width: CGFloat?, in storage: NSTextStorage) {
        let pill = MentionAttachment(target: old.target, storedLabel: old.storedLabel, resolution: old.resolution, style: style, width: width,
                                     flow: .edited(count: old.length))
        pill.isSelected = old.isSelected
        storage.addAttribute(.attachment, value: pill, range: NSRange(location: location, length: 1))
        for piece in pill.rest where location + piece.index < storage.length {
            storage.addAttribute(.attachment, value: piece, range: NSRange(location: location + piece.index, length: 1))
        }
    }

    /// Shows the text in another style, for a host whose letters change size as it is written (a plain note's): every
    /// character's attributes, its pills made again in it, and what is typed next. Only attributes change: nothing is
    /// heard, nothing undone, and the caret stays where it is. Text an undo put back in the style it had is brought
    /// into this one too. Nothing while a character is being composed, whose marks it would take off.
    public func restyle(_ style: MentionTextStyle) {
        guard self.style != nil, let storage = textStorage, !hasMarkedText() else { return }
        let all = NSRange(location: 0, length: storage.length)
        // By its lines' height: a character of another font (an emoji) keeps the font it was given.
        let paragraph = style.attributes[.paragraphStyle] as? NSParagraphStyle
        var isStyled = self.style == style
        if isStyled {
            storage.enumerateAttribute(.paragraphStyle, in: all) { value, _, stop in
                guard (value as? NSParagraphStyle)?.minimumLineHeight != paragraph?.minimumLineHeight else { return }
                isStyled = false
                stop.pointee = true
            }
        }
        guard !isStyled else { return }
        self.style = style
        let width = pillWidth
        storage.beginEditing()
        storage.addAttributes(style.attributes, range: all)
        MentionTextStyle.clearOpening(of: storage)
        style.setOpening(of: storage)
        for (location, old) in pills() { remake(old, at: location, style: style, width: width, in: storage) }
        storage.endEditing()
        typingAttributes = style.attributes
        toolTipsAreStale = true
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitPills()
    }

    public override var textContainerInset: NSSize {
        get { super.textContainerInset }
        set {
            super.textContainerInset = newValue
            fitPills()
        }
    }

    /// Observes the targets of the text's pills, so each shows its target as it is now.
    private func observeTargets() {
        guard let mentions else { return }
        let targets = Set(pills().map(\.pill.target))
        guard targets != observedTargets else { return }
        observation?.cancel()
        observedTargets = targets
        observation = targets.isEmpty ? nil : mentions.observe(Set(targets.map(\.shape)), rows: targets.filter { $0.part != nil }) { [weak self] changed in
            self?.refreshPills(of: changed)
        }
    }

    /// Shows the pills of `targets` (all, if nil) as their targets are now: new images and bounds,
    /// laid out again. A pill whose target stops being live shows the name the board holds for it
    /// (`holdWrittenLabels`), as the canvas does, so nothing changes as editing ends or begins.
    /// The characters don't change, so nothing is heard and nothing commits.
    private func refreshPills(of targets: Set<ShapeID>?) {
        guard let storage = textStorage else { return }
        var changed: [NSRange] = []
        storage.beginEditing()
        for (location, pill) in pills() where targets?.contains(pill.target.shape) ?? true {
            let now = resolve(pill.target)
            guard now != pill.resolution else { continue }
            pill.update(now)
            // The tooltip goes with the state: a pill that isn't live says why.
            let range = NSRange(location: location, length: pill.length)
            if let help = pill.help { storage.addAttribute(.toolTip, value: help, range: range) }
            else { storage.removeAttribute(.toolTip, range: range) }
            changed.append(range)
        }
        storage.endEditing()
        for range in changed { invalidateLayout(of: range) }
        if !changed.isEmpty { toolTipsAreStale = true }
    }

    /// Lays a range out again and redraws it: a pill's image or bounds changed.
    private func invalidateLayout(of range: NSRange) {
        guard let layout = textLayoutManager, let content = layout.textContentManager,
              let start = content.location(content.documentRange.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end) else { return }
        layout.invalidateLayout(for: textRange)
        needsDisplay = true
    }

    // MARK: Selection

    /// Never with an end inside a pill: the caret steps over it, and a selection takes it whole or leaves it.
    public override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        let ranges = ranges.map { NSValue(range: textStorage?.steppingOverPills($0.rangeValue, from: selectedRange(), isPointing: isPointing) ?? $0.rangeValue) }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        showSelectedPills()
        if !isChangingText {
            readPicker(isEdit: false)
            slashCommands?.didChange(isEdit: false)
        }
    }

    /// Draws each pill in the selection in the selection's colors: the system's highlight is
    /// drawn behind attachments, so it wouldn't show on one.
    private func showSelectedPills() {
        let selected = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        for (location, pill) in pills() {
            let isSelected = selected.contains { NSLocationInRange(location, $0) }
            guard pill.isSelected != isSelected else { continue }
            pill.isSelected = isSelected
            invalidateLayout(of: NSRange(location: location, length: pill.length))
        }
    }

    /// Selects the pill at a point in the view's coordinates (all its characters), if there's one.
    @discardableResult
    public func selectPill(at point: CGPoint) -> Bool {
        guard let range = pillRange(at: point) else { return false }
        setSelectedRange(range)
        return true
    }

    /// On a pill, the pill, whole; elsewhere, as in any text.
    public override func placeSelection(at point: CGPoint, selectingWord: Bool = false) {
        guard !selectPill(at: point) else { return }
        super.placeSelection(at: point, selectingWord: selectingWord)
    }

    /// The characters of the pill drawn at a point in the view's coordinates, on any of its lines.
    func pillRange(at point: CGPoint) -> NSRange? {
        for (location, pill) in pills() {
            let range = NSRange(location: location, length: pill.length)
            if pillFrames(in: range).contains(where: { $0.contains(point) }) { return range }
        }
        return nil
    }

    /// Where a pill is, in the view's coordinates: a rect for each line it's on.
    private func pillFrames(in range: NSRange) -> [CGRect] {
        guard let layout = textLayoutManager, let content = layout.textContentManager,
              let start = content.location(content.documentRange.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end) else { return [] }
        layout.ensureLayout(for: textRange)
        var frames: [CGRect] = []
        layout.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
            if frame.width > 0 { frames.append(frame.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)) }
            return true
        }
        return frames
    }

    // MARK: Clicks

    /// A plain click on a pill selects it whole; a double-click on a live one goes to its target,
    /// and on one that isn't live keeps it selected. Neither tracks the pointer as a click in text
    /// does. Anywhere else, or with a modifier, the click is the text view's.
    /// The press on a pill is the view's to its release, which it keeps from the canvas behind it
    /// (a release there would hover the shape being edited).
    public override func mouseDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty
        guard plain, let range = pillRange(at: convert(event.locationInWindow, from: nil)), let pill = pill(at: range.location) else {
            tookPillPress = false
            isPointing = true
            defer { isPointing = false }
            return super.mouseDown(with: event)
        }
        tookPillPress = true
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
        setSelectedRange(range)
        if event.clickCount == 2, pill.resolution.isLive { mentions?.follow(pill.target) }
    }

    public override func mouseDragged(with event: NSEvent) {
        guard !tookPillPress else { return }
        isPointing = true
        defer { isPointing = false }
        super.mouseDragged(with: event)
    }

    public override func mouseUp(with event: NSEvent) {
        guard !tookPillPress else {
            tookPillPress = false
            return
        }
        isPointing = true
        defer { isPointing = false }
        super.mouseUp(with: event)
    }

    // MARK: Hover and tooltips

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    /// The pointer over a live pill hovers its target (again on each move: the canvas ends hover
    /// once as the pointer comes onto the view, perhaps after this does). `onPointer` hears where.
    public override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        if toolTipsAreStale { updateToolTips() }
        let point = convert(event.locationInWindow, from: nil)
        let target = pillRange(at: point).flatMap { pill(at: $0.location) }
            .flatMap { $0.resolution.isLive ? $0.target.shape : nil }
        if let pointerHover, pointerHover != target { mentions?.endHover(pointerHover) }
        pointerHover = target
        if let target { mentions?.hover(target) }
        onPointer?(point)
    }

    public override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        endPointerHover()
        if event.trackingArea === hoverArea { onPointer?(nil) }
    }

    private func endPointerHover() {
        if let pointerHover { mentions?.endHover(pointerHover) }
        pointerHover = nil
    }

    public override func viewWillDraw() {
        super.viewWillDraw()
        if toolTipsAreStale { updateToolTips() }
    }

    /// A tooltip over each pill that isn't live, saying why: TextKit 2 is left to show none.
    private func updateToolTips() {
        toolTipsAreStale = false
        for tag in toolTipTags { removeToolTip(tag) }
        toolTipTags = []
        guard let helper else { return }
        for (location, pill) in pills() where !pill.resolution.isLive {
            for frame in pillFrames(in: NSRange(location: location, length: pill.length)) {
                toolTipTags.append(addToolTip(frame, owner: helper, userData: nil))
            }
        }
        helper.toolTip = { [weak self] point in self?.toolTip(at: point) }
    }

    /// What the tooltip says at a point in the view: why the pill there isn't live; nil elsewhere.
    public func toolTip(at point: CGPoint) -> String? {
        pillRange(at: point).flatMap { pill(at: $0.location) }?.help
    }

    // MARK: The pill's menu

    /// The text view's menu, with Go to, Show What Mentions and Remove Mention first on a pill
    /// (which it selects). Show What Mentions is for a live pill whose target another shape
    /// mentions, on any board: this text's shape does, unless it's the target (whose own mention
    /// doesn't count). Like Go to, it acts on the scheduler's next turn, once the editing it ends is
    /// over. Remove Mention is for text that can be edited (not a locked shape's in the panel).
    public override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        guard let range = pillRange(at: convert(event.locationInWindow, from: nil)), let pill = pill(at: range.location) else {
            return menu
        }
        setSelectedRange(range)
        let result = menu ?? NSMenu()
        var items: [NSMenuItem] = []
        if pill.resolution.isLive {
            let target = pill.target
            items.append(NSMenuItem(title: MentionStyle.goTo(pill.shownLabel)) { [weak self] in self?.mentions?.follow(target) })
            if canShowWhatMentions(of: pill) {
                items.append(NSMenuItem(title: MentionStyle.showWhatMentions(pill.shownLabel)) { [weak self] in
                    self?.mentions?.showWhatMentions([target])
                })
            }
        }
        if isEditable {
            items.append(NSMenuItem(title: MentionStyle.removeMention) { [weak self] in self?.removeMention(target: pill) })
        }
        if !items.isEmpty { items.append(.separator()) }
        for (index, item) in items.enumerated() { result.insertItem(item, at: index) }
        return result
    }

    /// Turns a pill into its name, as text: one undoable change the host hears.
    private func removeMention(target pill: MentionAttachment) {
        guard let location = pills().first(where: { $0.pill === pill })?.location else { return }
        replace(NSRange(location: location, length: pill.length), with: NSAttributedString(string: pill.writtenLabel, attributes: typingAttributes))
    }

    // MARK: The picker

    /// An `@` typed where a word starts opens the picker, and a `/` typed on an empty line the slash
    /// commands' list; nothing else does (a paste, an undo, what an input method is still composing).
    open override func insertText(_ string: Any, replacementRange: NSRange) {
        let wasComposing = hasMarkedText()
        super.insertText(string, replacementRange: replacementRange)
        let typed = (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
        if !wasComposing, !hasMarkedText() { slashCommands?.didType(typed) }
        if !wasComposing, !hasMarkedText(), typed.hasSuffix("@") { listMentions() }
    }

    /// Opens the picker for the `@` the caret is after, if it's one that opens it: as it's typed, and for a host that put it there itself (a
    /// field opened by typing it).
    public func listMentions() {
        guard takesMentions, picker == nil, let storage = textStorage else { return }
        let at = selectedRange().location - 1
        guard selectedRange().length == 0, MentionPicker.opens(in: storage.string as NSString, at: at),
              slashCommands?.listsChoices(at: at) != true else { return }
        openPicker(at: at)
    }

    /// Closes the slash commands' list, for a host whose own list takes the line that's typed (a prompt's, at a skill's name).
    public func closeSlashCommands() { slashCommands?.close() }

    /// Hosts slash commands typed for `target`, in place of those it hosts for its owner, if any: the
    /// command bar's field, typing for the shapes selected (`MentionSlashBarPlugin`). A pill is a shape
    /// given, as in an owner's text, and the `@` picker lists for the target's shapes. Nil, hosting
    /// none, without the plugin that offers them.
    @discardableResult
    public func hostSlashCommands(for target: SlashTarget) -> SlashCommandTyping? {
        slashCommands?.close()
        slashCommands = mentions?.slashCommandState.map { commands in
            SlashCommandTyping(over: self, target: target, commands: commands,
                               arguments: { [weak self] in self?.arguments(in: $0) ?? SlashArguments([]) },
                               shapes: { [weak self] in self?.shapes(matching: $0) ?? [] })
        }
        return slashCommands
    }

    /// A Return that runs a command line, or picks from the slash commands' list, is the commands'
    /// before the view's own; the `@` picker's keys come first while it's open.
    open override func keyDown(with event: NSEvent) {
        if picker == nil, slashCommands?.takesKey(event) == true { return }
        super.keyDown(with: event)
    }

    /// Opens the picker for the `@` at `location`: its list in a window under the `@` (every caret
    /// list's, which follows the `@` as the view moves, and closes the picker once the `@` is out of
    /// view or the window stops being key), what VoiceOver hears counted (`MentionAccessibility`).
    private func openPicker(at location: Int) {
        guard let mentions, style != nil, isEditable else { return }
        slashCommands?.close()
        let shapes = slashCommands?.admittedShapes(at: location)
        // Rows too (a table's columns, an API's endpoints) where what's picked is a mention: in a shape's own text, on a plain line.
        // And there alone, what a name nothing has yet makes.
        let listsRows = owner != nil && shapes == nil && onShape == nil && onWords == nil
        let picker = MentionPicker(at: location, mentions: mentions, scope: Scope.self, owners: pickerOwners,
                                   kinds: shapes?.kinds, admitting: shapes?.rule, listingRows: listsRows, wordsRow: onWords != nil,
                                   makings: listsRows ? mentions.makings(in: Scope.self) : [])
        self.picker = picker
        substitutions = CaretListSubstitutions(of: self)
        CaretListSubstitutions.off.apply(to: self)
        pickerWindow = CaretListWindow(picker.list, accessibilityLabel: MentionStyle.pickerAccessibilityLabel, over: self,
                                       anchor: { [weak self] in self?.pickerAnchor },
                                       pick: { [weak self] row in self?.pick(row: row) },
                                       close: { [weak self] in self?.closePicker() },
                                       post: MentionAccessibility.post)
        picker.onChange = { [weak self] in self?.pickerDidChange() }
        readPicker(isEdit: true)
        if self.picker != nil { pickerDidChange() }
    }

    /// What the picker lists for: the shapes its commands type for (the owner, or the bar's selection), else the
    /// owner. For every shape on the board (the bar with nothing selected), none: near all of them is near nothing.
    private var pickerOwners: [ShapeID] {
        switch slashCommands?.target {
        case .everything?: []
        case let target?: target.shapes
        case nil: owner.map { [$0] } ?? []
        }
    }

    /// The shapes what's typed after a `/` names (`SlashShapeSearch`): those the picker would list for it on a
    /// plain line, best first, each with where it is (else its kind). No command's rule is asked here: the
    /// slash list asks the commands of the best few alone.
    private func shapes(matching query: String) -> [SlashShapeMatch] {
        guard let mentions else { return [] }
        return mentions.candidates(matching: query, in: Scope.self, for: pickerOwners).matches.map {
            let appearance = $0.appearance
            return SlashShapeMatch($0.id, label: appearance.label, matched: $0.matched, detail: $0.place?.text ?? appearance.detail,
                                   detailTruncatesHead: $0.place != nil,
                                   spoken: ([appearance.kindName] + ($0.place.map { [$0.spoken] } ?? [])).joined(separator: ", "))
        }
    }

    /// Where the picker goes: under its `@`, while it's in the text.
    private var pickerAnchor: NSRange? {
        guard let picker, let storage = textStorage, picker.location < storage.length else { return nil }
        return NSRange(location: picker.location, length: 1)
    }

    /// Reads the picker's query again after a change (or a move of the caret), and closes it if
    /// that's what the change says.
    private func readPicker(isEdit: Bool) {
        guard let picker, let storage = textStorage else { return }
        if picker.read(storage.string as NSString, selection: selectedRange(), isEdit: isEdit) != nil { closePicker() }
    }

    /// Closes the picker, if it's open: its `@` stays as typed, and opens nothing until another is typed.
    /// VoiceOver hears its list go.
    public func closePicker() {
        guard picker != nil else { return }
        picker?.onChange = nil
        picker = nil
        substitutions?.apply(to: self)
        substitutions = nil
        pickerWindow?.dismiss()
        pickerWindow = nil
        if let pickerHover { mentions?.endHover(pickerHover) }
        pickerHover = nil
    }

    /// The picker's rows or highlight changed: the highlighted shape is hovered on the canvas, and
    /// the window shows them (VoiceOver hears it).
    private func pickerDidChange() {
        guard let picker, let pickerWindow else { return }
        let target = picker.highlightedCandidate?.id
        if target != pickerHover {
            if let pickerHover { mentions?.endHover(pickerHover) }
            pickerHover = target
            if let target { mentions?.hover(target) }
        }
        pickerWindow.listDidChange()
    }

    /// Where the picker's window is, in screen points, while it's open: shown or not, it's placed.
    public var pickerFrame: CGRect? { picker == nil ? nil : pickerWindow?.frame }

    /// Whether the picker's window is on screen: never while the text's window isn't.
    public var isPickerShown: Bool { pickerWindow?.isVisible ?? false }

    /// Picks the shape, or the words, of a row clicked in the picker's list (or the one highlighted, by keys).
    private func pick(row index: Int) {
        guard let picker, picker.rows.indices.contains(index) else { return }
        switch picker.rows[index] {
        case .candidate(let candidate): pick(candidate)
        case .words(let words): pick(words: words)
        case .new(let making, let name): pick(making, called: name)
        case .header, .empty: break
        }
    }

    /// Picks the words: the picker closes, the text as typed, and the host has them and where they are.
    private func pick(words: String) {
        guard let picker, let onWords else { return closePicker() }
        let caret = selectedRange().location
        closePicker()
        guard caret > picker.location else { return }
        onWords(words, NSRange(location: picker.location, length: caret - picker.location))
    }

    /// Picks a shape: the pill in the place of `@query`, then a space unless what follows is
    /// whitespace or closing punctuation, the caret after; one step of undo, which gives back the
    /// query as typed.
    private func pick(_ candidate: MentionCandidate) {
        guard let picker else { return }
        let caret = selectedRange().location
        if let onShape {
            closePicker()
            guard caret > picker.location else { return }
            if candidate.part?.isItsShape ?? true { mentions?.didPick(candidate.id) }
            return onShape(candidate, NSRange(location: picker.location, length: caret - picker.location))
        }
        // A row's mention holds the name its pill shows (an endpoint's full path, a column with its table's name).
        let label = candidate.part == nil ? candidate.appearance.label : mentions?.resolve(candidate.address).appearance?.label ?? candidate.appearance.label
        closePicker()
        // Recent picks are shapes: a row picked leaves its shape's place in the list as it was, but a shape that is all its one row
        // (an endpoint taken out of its API) is its row, so picking it is picking the shape.
        if mention(candidate.address, storedLabel: label, from: picker.location, to: caret), candidate.part?.isItsShape ?? true {
            mentions?.didPick(candidate.id)
        }
    }

    /// Picks what a name nothing has makes: the shape, titled with it, near the one typed in, and its pill in the place of `@query` as any
    /// pick puts one; one step of the text's undo, which takes the shape away too and gives back the query as typed (`takeInUndo`).
    /// Where nothing could be put down, the text stays as typed.
    private func pick(_ making: MentionMaking, called name: String) {
        guard let picker, let mentions else { return closePicker() }
        let caret = selectedRange().location
        closePicker()
        let made = mentions.make(making, called: name, for: owner) { mention(PartAddress($0), storedLabel: name, from: picker.location, to: caret) }
        if let made { registerUndo(of: made, isThere: true) }
    }

    /// Puts a pill naming `target` in the place of what's typed from `start` to `end`, a space after it where one belongs
    /// (`MentionPicker.spaceAfterPick`), the caret after. Whether it did.
    private func mention(_ target: PartAddress, storedLabel: String, from start: Int, to end: Int) -> Bool {
        guard let storage = textStorage, end > start, end <= storage.length, let pill = pillString(target, storedLabel: storedLabel) else { return false }
        let replacement = NSMutableAttributedString(attributedString: pill)
        let next: unichar? = end < storage.length ? (storage.string as NSString).character(at: end) : nil
        if MentionPicker.spaceAfterPick(before: next) { replacement.append(NSAttributedString(string: " ", attributes: typingAttributes)) }
        return replace(NSRange(location: start, length: end - start), with: replacement)
    }

    /// The keyboard leaving ends the pointer's hover (and closes the picker, as it closes every
    /// caret list).
    open override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            endPointerHover()
            mentions?.leave(self)
        }
        return resigned
    }

    /// The keyboard arriving makes this the text the pill commands (Go to Mention, Show What Mentions,
    /// Remove Mention) act on.
    open override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { mentions?.enter(self) }
        return became
    }

    // MARK: The pill commands

    /// The pill the commands act on: the one that is exactly the selection, else the one the caret
    /// touches (before it, else after it).
    var pillOnCaret: MentionAttachment? {
        let range = selectedRange()
        guard range.length > 0 else { return pill(at: range.location - 1) ?? pill(at: range.location) }
        guard let found = textStorage?.mention(at: range.location), found.range == range else { return nil }
        return found.pill
    }

    /// Whether the pill on the caret can be turned back into text: not in a text that can't be edited.
    var canRemovePillOnCaret: Bool { isEditable && pillOnCaret != nil }

    /// Turns the pill on the caret into its name, as Remove Mention in the pill's menu does.
    func removePillOnCaret() {
        guard isEditable, let pill = pillOnCaret else { return }
        removeMention(target: pill)
    }

    /// Whether the pill's menu offers Show What Mentions: its target is live and another shape
    /// mentions it (this text's shape does, unless it is the target, whose own mention doesn't count).
    func canShowWhatMentions(of pill: MentionAttachment) -> Bool {
        guard pill.resolution.isLive, let mentions else { return false }
        return owner != pill.target.shape || mentions.isMentioned(pill.target)
    }

    // MARK: Windows and undo

    /// Leaving its window, it takes its steps of undo with it, and only its own (its text's and
    /// its own actions): they'd change a text no one sees (the window's undo manager outlives an
    /// editing view), and write nothing back. A board's window forgets its text's undo as the text
    /// loses the keyboard anyway; any other window keeps what its undo manager holds. (Its picker
    /// closes, as every caret list does.)
    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            endPointerHover()
            mentions?.leave(self)
            if let undoManager {
                if let textStorage { undoManager.removeAllActions(withTarget: textStorage) }
                undoManager.removeAllActions(withTarget: self)
            }
            remade = nil
        }
        super.viewWillMove(toWindow: newWindow)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        fitPills()
        toolTipsAreStale = true
        if window != nil {
            helper?.observeUndo { [weak self] manager in self?.undoDidChangeText(manager) }
        } else {
            helper?.stopObservingUndo()
        }
    }

    /// An undo or redo in this view's undo manager: under TextKit 2 the text view changes its text
    /// without telling its delegate, so if the text isn't what the host last heard, tell it. The
    /// pills it put back show their targets as they are now (renamed or deleted meanwhile).
    private func undoDidChangeText(_ manager: UndoManager) {
        guard manager === undoManager else { return }
        isChangingText = false
        if let (made, isThere) = remade, let mentions {
            remade = nil
            mentions.remake(made, isThere: isThere) { takeInUndo() }
        } else {
            takeInUndo()
        }
    }

    /// Has the text's undo, of words that made a shape (`isThere`: it's on the board now), take it away with them, and its redo put it
    /// back: in the undo manager's own group, the words', and done once the words have changed (`undoDidChangeText`).
    private func registerUndo(of made: MentionMade, isThere: Bool) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { view in
            MainActor.assumeIsolated {
                view.remade = (made, !isThere)
                view.registerUndo(of: made, isThere: !isThere)
            }
        }
        undoManager.setActionName(made.step)
    }

    /// The text after an undo or a redo of it, its pills, its lists and its host brought up to what it says.
    private func takeInUndo() {
        fitPills()
        refreshPills(of: nil)
        observeTargets()
        readPicker(isEdit: false)
        slashCommands?.didChange(isEdit: false)
        if mentionText != reported { didChangeText() } else { holdWrittenLabels() }
    }

    // MARK: Copy and paste

    public override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.mentionText, .string] + super.writablePasteboardTypes.filter { $0 != .mentionText && $0 != .string }
    }

    /// The selection as stored mention text, and as plain text ("@Label") under both of the
    /// string's names; other types as the text view writes them.
    public override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        switch type {
        case .mentionText:
            return pboard.setString(selectedMentionText.stored, forType: type)
        case .string, .legacyString:
            return pboard.setString(selectedMentionText.plainText(), forType: type)
        default:
            return super.writeSelection(to: pboard, type: type)
        }
    }

    /// The selected ranges, as mention text, one after another: each pill named as it shows now.
    private var selectedMentionText: ScopedMentionText<Scope> {
        guard let storage = textStorage else { return "" }
        let selected = NSMutableAttributedString()
        for range in selectedRanges.map(\.rangeValue) where range.length > 0 {
            selected.append(storage.attributedSubstring(from: range))
        }
        return MentionTextStyle.mentionText(from: selected)
    }

    public override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.mentionText] + super.readablePasteboardTypes.filter { $0 != .mentionText }
    }

    /// Stored mention text as it was copied, ids and all; plain text with whole mentions in it
    /// (`@[label](shape:UUID)`, an agent's or a board's) as pills; any other text as the text view
    /// pastes it.
    public override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let text: ScopedMentionText<Scope>
        switch type {
        case .mentionText:
            guard let stored = pboard.string(forType: type) else { return false }
            text = takesMentions ? ScopedMentionText(stored: stored) : ScopedMentionText(plain: ScopedMentionText<Scope>.plainText(stored: stored))
        case .string, .legacyString:
            guard style != nil, takesMentions, let plain = pboard.string(forType: type) else { return super.readSelection(from: pboard, type: type) }
            let parsed = ScopedMentionText<Scope>(stored: plain)
            guard !parsed.mentioned.isEmpty else { return super.readSelection(from: pboard, type: type) }
            text = parsed
        default:
            return super.readSelection(from: pboard, type: type)
        }
        return replace(rangeForUserTextChange, with: attributed(text))
    }

    // MARK: Accessibility

    // Every range is the text's own, a pill its characters (its value, as the text view has it,
    // holds U+FFFC for each), so the value, the count and the selection agree; what VoiceOver reads for
    // a range, or the selection, says each pill once, as its name and kind, at its first character. The
    // caret steps over all of them at once, so what VoiceOver reads of a step is the pill.

    /// The range as VoiceOver reads it: each pill its name and kind ("Groceries, Note"), or its name
    /// and why it isn't live ("Groceries, deleted").
    public override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        NSAttributedString(string: spokenText(range, pill: MentionStyle.spoken))
    }

    public override func accessibilityString(for range: NSRange) -> String? { spokenText(range, pill: MentionStyle.spoken) }

    public override func accessibilitySelectedText() -> String? { spokenText(selectedRange(), pill: MentionStyle.spoken) }

    private func spokenText(_ range: NSRange?, pill spoken: (MentionAttachment) -> String) -> String {
        guard let storage = textStorage else { return "" }
        let whole = NSRange(location: 0, length: storage.length)
        let range = range.map { NSIntersectionRange($0, whole) } ?? whole
        var text = ""
        let characters = storage.string as NSString
        storage.enumerateAttribute(.attachment, in: range) { value, run, _ in
            if let pill = value as? MentionAttachment {
                for _ in 0..<run.length { text += spoken(pill) }
            } else if !(value is MentionContinuation) {
                text += characters.substring(with: run)
            }
        }
        return text
    }
}

extension MentionTextView: DetailTextContent {
    /// The text, as the view writes it (`mentionText`): what its box writes to the binding.
    public var value: ScopedMentionText<Scope> { mentionText }

    /// Shows `text` in place of what's there, as something other than typing does (an undo of the
    /// board, a write from elsewhere): the storage alone, its pills as their targets are now and
    /// fitted to the line, the caret where it was as far as the new text reaches, the picker and
    /// the slash commands' list closed. It never calls `didChangeText`, so nothing is written back, and what the host last
    /// heard is the text shown.
    public func show(_ text: ScopedMentionText<Scope>) {
        closePicker()
        slashCommands?.close()
        guard let storage = textStorage else { return }
        let caret = selectedRange().location
        storage.setAttributedString(attributed(text))
        if let style { typingAttributes = style.attributes }
        setSelectedRange(NSRange(location: min(caret, storage.length), length: 0))
        reported = mentionText
        observeTargets()
        fitPills()
        refreshHighlights()
        toolTipsAreStale = true
        needsDisplay = true
    }
}

extension MentionStyle {
    static func goTo(_ label: String) -> String { "Go to “\(label)”" }
    static let removeMention = "Remove Mention"
    /// A note's part that follows a mention in its text, for ⌥Tab and VoiceOver.
    static func goToPart(_ label: String) -> String { "Go to \(label)" }

    /// A pill as VoiceOver reads it: "Groceries, Note", or "Groceries, deleted".
    static func spoken(_ pill: MentionAttachment) -> String {
        switch pill.resolution {
        case .live(let appearance): "\(appearance.label), \(appearance.kindName)"
        case .missing: "\(pill.shownLabel), deleted"
        case .unavailable: "\(pill.shownLabel), not available"
        }
    }
}

/// The view's delegate, in front of the host's: it answers what only a delegate can for mention
/// text (Writing Tools leave pills alone) and hands the host the rest of what a text view asks its
/// delegate (`HostlessTextDelegate`'s methods), which the text view reports as its delegate.
///
/// A text view asks its delegate what it answers once, as it's set, and the host is held weakly (it
/// holds the view), so it may be gone while the view is still asking (a panel's box let go before
/// its view leaves the window): then each question gets the answer a text view with no delegate
/// has, never an unrecognized selector.
@MainActor
private final class MentionTextDelegate: NSObject, NSTextViewDelegate {
    nonisolated(unsafe) weak var host: (any NSTextViewDelegate)?
    /// What answers in the host's place once it's gone.
    private let hostless: HostlessTextDelegate

    override init() {
        hostless = HostlessTextDelegate()
        super.init()
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || ((host as AnyObject?)?.responds(to: selector) == true && hostless.responds(to: selector))
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
        if let host = host as AnyObject?, host.responds(to: selector) { return host }
        return hostless.responds(to: selector) ? hostless : nil
    }

    /// Writing Tools skip each pill in the range.
    @available(macOS 15.0, *)
    func textView(_ textView: NSTextView, writingToolsIgnoredRangesInEnclosingRange enclosingRange: NSRange) -> [NSValue] {
        guard let storage = textView.textStorage else { return [] }
        var ranges: [NSValue] = []
        let range = NSIntersectionRange(enclosingRange, NSRange(location: 0, length: storage.length))
        storage.enumerateAttribute(.attachment, in: range) { value, run, _ in
            if value is MentionAttachment || value is MentionContinuation { ranges.append(NSValue(range: run)) }
        }
        return ranges
    }
}

/// A text view's delegate that answers as though there were none: what `MentionTextDelegate` hands
/// the host, answered once the host is gone. Only what's here is handed to the host.
@MainActor
private final class HostlessTextDelegate: NSObject {}

extension HostlessTextDelegate: NSTextViewDelegate {
    func textShouldBeginEditing(_ textObject: NSText) -> Bool { true }
    func textShouldEndEditing(_ textObject: NSText) -> Bool { true }
    func textDidBeginEditing(_ notification: Notification) {}
    func textDidEndEditing(_ notification: Notification) {}
    func textDidChange(_ notification: Notification) {}
    func textViewDidChangeSelection(_ notification: Notification) {}
    func textViewDidChangeTypingAttributes(_ notification: Notification) {}
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool { false }
    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool { true }
    func textView(_ textView: NSTextView, shouldChangeTextInRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool { true }
    func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange oldSelectedCharRange: NSRange,
                  toCharacterRange newSelectedCharRange: NSRange) -> NSRange {
        newSelectedCharRange
    }
    func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRanges oldSelectedCharRanges: [NSValue],
                  toCharacterRanges newSelectedCharRanges: [NSValue]) -> [NSValue] {
        newSelectedCharRanges
    }
    func textView(_ textView: NSTextView, shouldChangeTypingAttributes oldTypingAttributes: [String: Any] = [:],
                  toAttributes newTypingAttributes: [NSAttributedString.Key: Any] = [:]) -> [NSAttributedString.Key: Any] {
        newTypingAttributes
    }
    func textView(_ textView: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? { menu }
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool { false }
    func textView(_ view: NSTextView, willDisplayToolTip tooltip: String, forCharacterAt characterIndex: Int) -> String? { tooltip }
    func textView(_ textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange,
                  indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String] {
        words
    }
    /// The window's, as a text view without a delegate has.
    func undoManager(for view: NSTextView) -> UndoManager? { view.window?.undoManager }
}

/// What a mention text view needs of Objective-C, kept off the generic view: the notifications
/// it observes (undo) and its tooltips. (Its picker's window follows the view by itself; its menu
/// items are the core's `NSMenuItem(title:run:)`.)
@MainActor
final class MentionTextViewHelper: NSObject, NSViewToolTipOwner {
    private var undone: ((UndoManager) -> Void)?
    var toolTip: ((CGPoint) -> String?)?

    func observeUndo(_ changed: @escaping (UndoManager) -> Void) {
        stopObservingUndo()
        undone = changed
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(undoManagerDidChange(_:)), name: .NSUndoManagerDidUndoChange, object: nil)
        center.addObserver(self, selector: #selector(undoManagerDidChange(_:)), name: .NSUndoManagerDidRedoChange, object: nil)
    }

    func stopObservingUndo() {
        let center = NotificationCenter.default
        center.removeObserver(self, name: .NSUndoManagerDidUndoChange, object: nil)
        center.removeObserver(self, name: .NSUndoManagerDidRedoChange, object: nil)
        undone = nil
    }

    @objc private func undoManagerDidChange(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager else { return }
        undone?(manager)
    }

    nonisolated func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        MainActor.assumeIsolated { toolTip?(point) ?? "" }
    }
}

/// What Mentions posts to VoiceOver (its picker's list posts through it too), posted, and in debug
/// builds counted, so a test can hold the picker to what it says.
@MainActor
public enum MentionAccessibility {
    #if DEBUG
    /// Each notification posted, in order (debug builds).
    public private(set) static var posted: [NSAccessibility.Notification] = []
    #endif

    static func post(element: Any, notification: NSAccessibility.Notification, userInfo: [NSAccessibility.NotificationUserInfoKey: Any]? = nil) {
        #if DEBUG
        posted.append(notification)
        #endif
        if let userInfo {
            NSAccessibility.post(element: element, notification: notification, userInfo: userInfo)
        } else {
            NSAccessibility.post(element: element, notification: notification)
        }
    }
}
