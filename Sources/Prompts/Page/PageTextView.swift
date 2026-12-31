import AppKit
import Canvas
import Mentions
import TextEditing

/// The text view a page's lines are typed in, and a field's value: what it holds is the source with each pill and pull marker shown as one
/// character or a few, the first keeping the source it stands for. The text is the file: nothing typed is changed, and what's copied is the source.
public final class PageTextView: EditingTextView {
    /// The source a character shown as a pill or a block stands for.
    static let sourceKey = NSAttributedString.Key("prompts.pageSource")
    /// What the pill at a character was made of, for the next styling to keep it by.
    private static let pillKey = NSAttributedString.Key("prompts.pagePill")
    /// The page it's on.
    public internal(set) var page = ShapeID()
    var slot = PageSheet.Slot.chunk(.whole)
    /// Its lines as they're styled now.
    private(set) var styled: [PageLine] = []
    /// How the page's lines end: what's typed and pasted ends its lines so.
    var lineEnd = "\n"
    /// The list open at the caret.
    public var list: (any PageList)? {
        didSet { if oldValue !== list { oldValue?.close() } }
    }
    var typed: ((PageTrigger, Int) -> Void)?
    /// A `}}` typed, and where it ends.
    var closedName: ((Int) -> Void)?
    var pressedBlock: ((String, _ clicks: Int) -> Bool)?
    var pressedPill: ((PagePill, _ clicks: Int) -> Void)?
    var menuItems: (() -> [[NSMenuItem]])?
    /// `PageHooks.copies` and `pastes` of this page.
    var copies: ((String, NSPasteboard) -> Void)?
    var pastes: ((NSPasteboard) -> Bool)?
    /// A pull's marker as the words it shows.
    var says: ((String) -> String)?
    /// Where the last change was made, to be styled again.
    private var changed: NSRange?
    /// Between a change's start and its end, when the view and its lines say different things.
    private(set) var isChangingText = false
    /// Text is being put in its place by the view itself.
    private(set) var isSettling = false

    public override var caretListWindow: CaretListWindow? { list?.window }

    /// Where its words are on the card. The view itself stands at the card's corner: AppKit puts a view on whole pixels, which at most
    /// zooms would move words off where the card draws them.
    var place = CGRect.zero {
        didSet {
            guard place != oldValue else { return }
            frame = CGRect(x: 0, y: 0, width: place.maxX, height: place.maxY)
            textContainer?.size = CGSize(width: place.width, height: .greatestFiniteMagnitude)
            needsDisplay = true
        }
    }

    public override var textContainerOrigin: NSPoint { place.origin }

    /// TextKit 2 lays out what's in view and guesses how tall the rest is, so far down a long page its lines would stand off where the
    /// card has them, with what's drawn under them there and the headings gone to. All of it's laid out first: what's laid already stays.
    public override func layout() {
        textLayoutManager.map { $0.ensureLayout(for: $0.documentRange) }
        super.layout()
    }

    /// The pointer is on it only where its words are, and a little round them.
    public override func hitTest(_ point: NSPoint) -> NSView? {
        place.insetBy(dx: -4, dy: -1).contains(point) ? super.hitTest(point) : nil
    }

    public override func accessibilityFrame() -> NSRect {
        guard let window else { return super.accessibilityFrame() }
        return window.convertToScreen(convert(place, to: nil))
    }

    var isField: Bool { if case .field = slot { true } else { false } }

    /// The pulled words that flow in it, drawn over their characters.
    private lazy var flowedWords = FlowedWords(over: self)

    public override var needsDisplay: Bool {
        didSet { if needsDisplay { flowedWords.needsDisplay = true } }
    }

    func prepare() {
        addSubview(flowedWords)
        isRichText = false
        allowsUndo = true
        drawsBackground = false
        focusRingType = .none
        textContainer?.lineFragmentPadding = 0
        textContainerInset = .zero
        isVerticallyResizable = false
        isHorizontallyResizable = false
        textContainer?.widthTracksTextView = false
        insertionPointColor = PageStyle.ink
        typeAsKeyed()
        commitsOnLeaving = false
        commitsWhileReadOnly = true
        tabBehavior = .host
    }

    // MARK: The source

    /// What's shown with each pill and block as the source it stands for.
    public var source: String { source(in: NSRange(location: 0, length: textStorage?.length ?? 0)) }

    func source(in range: NSRange) -> String {
        guard let storage = textStorage else { return "" }
        let words = storage.string as NSString, found = NSMutableString()
        storage.enumerateAttribute(Self.sourceKey, in: range) { value, run, _ in
            let text = words.substring(with: run)
            // Only the one character stands for it: what's typed beside it may have taken its attributes.
            // A long pill's other characters stand for nothing of their own.
            found.append(value.flatMap { $0 as? String }.map { text.replacingOccurrences(of: "\u{FFFC}", with: $0) } ?? text)
        }
        // Turned into Swift's own once, whole: a string still NSString's is slow to read byte by byte.
        var source = found as String
        source.makeContiguousUTF8()
        return source
    }

    /// Shows `lines` in place of what it holds, each but the last ended by its one of `ends`. The caret stays by the words it was by, and what's
    /// selected stays so where the words up to its end are as they were.
    func load(_ lines: [PageLine], ends: [String]) {
        let old = string as NSString, selected = selectedRange(), caret = selected.location
        effectiveAppearance.performAsCurrentDrawingAppearance { MainActor.assumeIsolated { put(lines, ends: ends) } }
        let new = string as NSString, most = min(old.length, new.length)
        if selected.length > 0, NSMaxRange(selected) <= most, old.substring(to: NSMaxRange(selected)) == new.substring(to: NSMaxRange(selected)) { return setSelectedRange(selected) }
        var before = 0, after = 0
        while before < min(most, caret), old.character(at: before) == new.character(at: before) { before += 1 }
        while after < min(most, old.length - caret), old.character(at: old.length - 1 - after) == new.character(at: new.length - 1 - after) { after += 1 }
        let isAfter = before < caret && after == old.length - caret
        setSelectedRange(NSRange(location: isAfter ? new.length - after : min(caret, new.length), length: 0))
    }

    private func put(_ lines: [PageLine], ends: [String]) {
        let text = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: ends.indices.contains(index - 1) ? ends[index - 1] : lineEnd, attributes: base(lines[index - 1]))) }
            text.append(shown(line))
        }
        textStorage?.setAttributedString(text)
        styled = lines
        changed = nil
        typeAsCaretLine()
    }

    /// All of its words in the quiet ink, whatever marks them.
    var isQuiet = false

    private func base(_ line: PageLine) -> [NSAttributedString.Key: Any] {
        PageStyler.base(line).merging(isQuiet ? [.foregroundColor: PageStyle.quiet] : [:]) { $1 }
    }

    /// A line as it's shown, with the pill that stands at each place of the display already (`start`, the line's) where it's the same one.
    private func shown(_ line: PageLine, at start: Int? = nil) -> NSAttributedString {
        let source = line.text as NSString, stands = line.stands
        var made: [(Int, PageStyler.MadePill)] = []
        let storage = textStorage
        let text = PageStyler.attributed(line) { pill, place in
            let location = PageLine.shown(place.range.lowerBound, past: stands)
            made.append((location, pill))
            if let start, let storage, start + location < storage.length,
               storage.attribute(Self.pillKey, at: start + location, effectiveRange: nil) as? PageStyler.MadePill == pill,
               let held = storage.attribute(.attachment, at: start + location, effectiveRange: nil) as? MentionAttachment { return held }
            return PageStyler.attachment(pill.pill, font: pill.font, lineHeight: pill.lineHeight, width: pill.width)
        }
        if isQuiet { text.addAttribute(.foregroundColor, value: PageStyle.quiet, range: NSRange(location: 0, length: text.length)) }
        for (location, pill) in made { text.addAttribute(Self.pillKey, value: pill, range: NSRange(location: location, length: 1)) }
        for stand in stands {
            let location = PageLine.shown(stand.range.lowerBound, past: stands)
            text.addAttribute(Self.sourceKey, value: source.substring(with: NSRange(stand.range)), range: NSRange(location: location, length: 1))
            if stand.length > 1 { text.addAttribute(Self.sourceKey, value: "", range: NSRange(location: location + 1, length: stand.length - 1)) }
        }
        return text
    }

    /// Pills are made again in the appearance it has now.
    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard !hasMarkedText(), styled.contains(where: { !$0.pills.isEmpty }) else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance { MainActor.assumeIsolated { style(styled, at: shownLines, all: true) } }
    }

    /// The display's lines, without their ends.
    var shownLines: [NSRange] {
        SourceLines.ranges(in: string as NSString).map(NSRange.init)
    }

    /// Collapses each link that's complete and that the caret has left into its pill, and opens a pill that's no link any more back into its
    /// words; then styles the lines that changed. Undo takes a collapse back as it does typing.
    func settle(_ lines: [PageLine], whole: Bool = false, undone: Bool = false) {
        effectiveAppearance.performAsCurrentDrawingAppearance { MainActor.assumeIsolated { put(lines, whole: whole, undone: undone) } }
    }

    private func put(_ lines: [PageLine], whole: Bool, undone: Bool) {
        guard !isSettling, !hasMarkedText() else { return }
        isSettling = true
        defer { isSettling = false }
        // What undo put back stays as it put it: a pill made again at once couldn't be taken back.
        let undoing = undone || undoManager.map { $0.isUndoing || $0.isRedoing } ?? false
        var shownRanges = shownLines
        guard shownRanges.count == lines.count else { return }
        if !undoing, isEditable {
            for index in lines.indices.reversed() {
                let line = lines[index]
                let at = shownRanges[index]
                // A line with nothing to show as one character, that hasn't changed, holds none.
                if line.pills.isEmpty, line.blocks.isEmpty, !isTouched(at), index < styled.count, styled[index] == line { continue }
                var collapsed = collapsed(in: at)
                let wanted = line.stands
                // One whose name is another now takes other characters: opened, and made again.
                func isWanted(_ one: (range: Range<Int>, location: Int, length: Int)) -> Bool { wanted.contains { $0.range == one.range && $0.length == one.length } }
                for one in collapsed.reversed() where !isWanted(one) {
                    replace(NSRange(location: one.location, length: one.length), with: NSAttributedString(string: (line.text as NSString).substring(with: NSRange(one.range)),
                                                                                                        attributes: base(line)))
                }
                collapsed.removeAll { !isWanted($0) }
                let caret = selectedRange()
                let caretInLine = caret.length == 0 && caret.location >= at.location && caret.location <= NSMaxRange(at)
                    ? source(in: NSRange(location: at.location, length: caret.location - at.location)).utf16.count : nil
                let missing = wanted.map(\.range).filter { range in !collapsed.contains { $0.range == range } }.sorted { $0.lowerBound > $1.lowerBound }
                for range in missing {
                    // Still being typed.
                    if !whole, let caretInLine, caretInLine > range.lowerBound, caretInLine <= range.upperBound { continue }
                    let before = collapsed.filter { $0.range.upperBound <= range.lowerBound }.reduce(0) { $0 + $1.range.count - $1.length }
                    let display = NSRange(location: at.location + range.lowerBound - before, length: range.count)
                    var one = line
                    one.pills = line.pills.filter { $0.range == range }
                    one.blocks = line.blocks.filter { $0.range == range }
                    let attributed = shown(one)
                    let start = one.shown(range.lowerBound)
                    replace(display, with: attributed.attributedSubstring(from: NSRange(location: start, length: one.shown(range.upperBound) - start)))
                }
            }
            shownRanges = shownLines
        }
        style(lines, at: shownRanges, all: undoing)
        typeAsCaretLine()
    }

    /// The pills and blocks of a line of the display: the range of the line's source each stands for, and where it is.
    private func collapsed(in line: NSRange) -> [(range: Range<Int>, location: Int, length: Int)] {
        // How much longer the source is than what's shown, up to each stand-in.
        var longer = 0
        return standIns(in: line).map { location, stood, length in
            let start = location - line.location + longer
            longer += stood.utf16.count - length
            return (start..<start + stood.utf16.count, location, length)
        }
    }

    /// Each stand-in of a range: where it starts, the source it stands for and how many characters it takes. Two alike side by side are one
    /// run of the attribute, and what's typed beside one may have taken it.
    private func standIns(in range: NSRange) -> [(location: Int, source: String, length: Int)] {
        guard let storage = textStorage else { return [] }
        let words = storage.string as NSString
        var found: [(Int, String, Int)] = []
        storage.enumerateAttribute(Self.sourceKey, in: range) { value, run, _ in
            guard let value = value as? String, !value.isEmpty else { return }
            for location in run.location..<NSMaxRange(run) where words.character(at: location) == 0xFFFC {
                found.append((location, value, storage.thing(at: location)?.length ?? 1))
            }
        }
        return found
    }

    private func replace(_ range: NSRange, with text: NSAttributedString) {
        guard let storage = textStorage, shouldChangeText(in: range, replacementString: text.string) else { return }
        let caret = selectedRange()
        // A step of undo of its own: it takes back the pill and leaves what was typed.
        breakUndoCoalescing()
        storage.replaceCharacters(in: range, with: text)
        didChangeText()
        // A caret past it stays by the words it was by.
        if caret.location >= NSMaxRange(range) { setSelectedRange(NSRange(location: caret.location + text.length - range.length, length: caret.length)) }
    }

    /// The attributes of each line that changed, or was typed on, set again, its pills and blocks as they are now. Its characters stay.
    private func style(_ lines: [PageLine], at ranges: [NSRange], all: Bool) {
        guard let storage = textStorage, ranges.count == lines.count else { return }
        storage.beginEditing()
        for (index, line) in lines.enumerated() {
            let range = ranges[index]
            guard all || isTouched(range) || index >= styled.count || styled[index] != line else { continue }
            // A link still being typed keeps its words.
            let held = collapsed(in: range).map(\.range)
            var here = line
            here.pills = line.pills.filter { held.contains($0.range) }
            here.blocks = line.blocks.filter { held.contains($0.range) }
            let attributed = shown(here, at: range.location)
            guard attributed.length == range.length else { continue }
            attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, run, _ in
                storage.setAttributes(attributes, range: NSRange(location: range.location + run.location, length: run.length))
            }
            let next = index + 1 < ranges.count ? ranges[index + 1].location : storage.length
            if next > NSMaxRange(range) { storage.setAttributes(base(line), range: NSRange(location: NSMaxRange(range), length: next - NSMaxRange(range))) }
        }
        storage.endEditing()
        flowedWords.needsDisplay = true
        styled = lines
        changed = nil
        if selectedRange().length > 0 { showSelectedPills() }
    }

    private func isTouched(_ range: NSRange) -> Bool {
        changed.map { $0.location <= NSMaxRange(range) && NSMaxRange($0) >= range.location } ?? false
    }

    /// The line of the display an offset is on.
    func line(at location: Int) -> Int {
        let text = string as NSString
        var index = 0, start = 0
        while index < styled.count - 1 {
            let end = text.range(of: "\n", options: .literal, range: NSRange(location: start, length: text.length - start)).location
            guard end != NSNotFound, end < location else { break }
            start = end + 1
            index += 1
        }
        return index
    }

    func typeAsCaretLine() {
        guard !styled.isEmpty else { return }
        typingAttributes = base(styled[line(at: selectedRange().location)])
    }

    /// Whether an offset is in code, where `@` and `=` are only characters.
    public func isCode(at location: Int) -> Bool {
        guard !styled.isEmpty else { return false }
        let index = line(at: location), line = styled[index]
        if case .text(let kind) = line.role, kind == .code || kind == .fence { return true }
        let offset = location - shownLines[index].location
        return line.code.contains { offset > line.shown($0.lowerBound) && offset < line.shown($0.upperBound) }
    }

    // MARK: Undo

    /// Undo or redo changed the text, which nothing else says it did.
    func tookUndo() { isChangingText = false }

    /// Lets go of its steps of undo, and only its own: they're of a text that isn't there any more.
    func forgetUndo() {
        guard let undoManager else { return }
        if let textStorage { undoManager.removeAllActions(withTarget: textStorage) }
        undoManager.removeAllActions(withTarget: self)
    }

    /// The window's undo manager outlives it.
    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { forgetUndo() }
        super.viewWillMove(toWindow: newWindow)
    }

    // MARK: Typing

    /// A text that isn't typed in says no to Tab before it asks what it means: it walks on from one all the same.
    public override func keyDown(with event: NSEvent) {
        guard !isEditable, event.keyCode == 48 else { return super.keyDown(with: event) }
        let isBack = event.modifierFlags.contains(.shift)
        _ = delegate?.textView?(self, doCommandBy: isBack ? #selector(NSResponder.insertBacktab(_:)) : #selector(NSResponder.insertTab(_:)))
    }

    public override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
        let should = super.shouldChangeText(in: range, replacementString: replacementString)
        if should, let replacementString {
            let here = NSRange(location: range.location, length: (replacementString as NSString).length)
            changed = changed.map { NSUnionRange($0, here) } ?? here
        }
        if should { isChangingText = true }
        return should
    }

    public override func didChangeText() {
        isChangingText = false
        super.didChangeText()
    }

    public override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        guard !hasMarkedText(), !isField, let text = string as? String, ["@", "=", "{", "}"].contains(text) else { return }
        let location = selectedRange().location - 1
        guard location >= 0, !isCode(at: location) else { return }
        let words = self.string as NSString
        // In a backtick not closed yet, braces are being typed as code.
        if (text == "{" || text == "}"), words.substring(with: NSRange(shownLines[line(at: location)].location..<location)).count(where: { $0 == "`" }) % 2 == 1 { return }
        if text == "{" || text == "}" {
            // The second of a pair, and no third.
            let brace = words.character(at: location)
            guard location >= 1, words.character(at: location - 1) == brace, location < 2 || words.character(at: location - 2) != brace, !isCode(at: location - 1) else { return }
            if text == "{" { typed?(.note, location - 1) } else { closedName?(location + 1) }
        } else if text == "@" {
            if MentionPicker.opens(in: words, at: location) { typed?(.link, location) }
        } else if location == 0 || Unicode.Scalar(words.character(at: location - 1)).map({ $0.properties.isWhitespace }) == true {
            typed?(.pull, location)
        }
    }

    /// Puts source in a range's place: its links as pills.
    public func replace(_ range: NSRange, withSource source: String) {
        isPuttingIn = true
        defer { isPuttingIn = false }
        insertText(SourceLines.ended(source, by: isField ? " " : lineEnd), replacementRange: range)
    }

    /// In a list the next item starts marked, and an empty one ends it.
    public override func insertNewline(_ sender: Any?) {
        let caret = selectedRange()
        guard caret.length == 0, !styled.isEmpty, !isField else { return super.insertNewline(sender) }
        let index = line(at: caret.location), start = shownLines[index].location
        let whole = source(in: shownLines[index]), before = source(in: NSRange(location: start, length: caret.location - start)).utf16.count
        let isCode = if case .text(.code) = styled[index].role { true } else { false }
        let change = PageEdits.newline(after: whole, at: before, isCode: isCode)
        let from = caret.location - (before - change.replacing.lowerBound)
        insertText(SourceLines.ended(change.with, by: lineEnd), replacementRange: NSRange(location: from, length: caret.location - from))
    }

    /// ⌥↩ and ⌃↩ end the line as the page does, with no list gone on with.
    public override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { if !isField { insertText(lineEnd, replacementRange: selectedRange()) } }
    public override func insertLineBreak(_ sender: Any?) { insertNewlineIgnoringFieldEditor(sender) }

    /// ⌥Tab indents the lines the selection is on; in code it types a tab.
    public override func insertTabIgnoringFieldEditor(_ sender: Any?) {
        guard isEditable, !isField, !styled.isEmpty else { return }
        let selection = selectedRange()
        if isCode(at: selection.location) { return insertText("\t", replacementRange: selection) }
        let first = line(at: selection.location), last = line(at: NSMaxRange(selection))
        let starts = shownLines[first...last].map(\.location)
        for start in starts.reversed() { insertText("  ", replacementRange: NSRange(location: start, length: 0)) }
        setSelectedRange(NSRange(location: selection.location + 2, length: selection.length + 2 * (starts.count - 1)))
    }

    // MARK: Pills

    private func isPill(_ location: Int) -> Bool {
        guard let storage = textStorage, location >= 0, location < storage.length else { return false }
        return storage.attribute(.attachment, at: location, effectiveRange: nil) != nil
    }

    /// All the characters of the pill or block at one.
    private func stand(at location: Int) -> NSRange { textStorage?.thing(at: location) ?? NSRange(location: location, length: 1) }

    /// The first press at a pill selects it; the next removes it.
    public override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, isPill(selection.location - 1) { return setSelectedRange(stand(at: selection.location - 1)) }
        super.deleteBackward(sender)
    }

    public override func deleteForward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, isPill(selection.location) { return setSelectedRange(stand(at: selection.location)) }
        super.deleteForward(sender)
    }

    /// Never with an end inside a pill: the caret steps over it, and a selection takes it whole or leaves it.
    public override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        let ranges = ranges.map { NSValue(range: textStorage?.steppingOverPills($0.rangeValue, from: selectedRange(), isPointing: isPointing) ?? $0.rangeValue) }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        showSelectedPills()
    }

    /// The system's highlight is behind attachments, so a pill in the selection draws itself as selected.
    private func showSelectedPills() {
        guard let storage = textStorage, let layout = textLayoutManager, let content = layout.textContentManager else { return }
        let selected = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let pill = value as? MentionAttachment else { return }
            let isSelected = selected.contains { NSLocationInRange(range.location, $0) }
            guard pill.isSelected != isSelected else { return }
            pill.isSelected = isSelected
            guard let start = content.location(content.documentRange.location, offsetBy: range.location),
                  let end = content.location(start, offsetBy: pill.length), let words = NSTextRange(location: start, end: end) else { return }
            layout.invalidateLayout(for: words)
            needsDisplay = true
        }
    }

    /// A click on a pill selects it whole, and says so (a missing one's fixes, a double-click's going to the file); one on a pull's lines opens them.
    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let (location, source) = attachment(at: point) else {
            isPointing = true
            defer { isPointing = false }
            return super.mouseDown(with: event)
        }
        window?.makeFirstResponder(self)
        if let marker = PullMarker.all(in: source).first, pressedBlock?(marker.id, event.clickCount) == true { return }
        setSelectedRange(stand(at: location))
        if let pill = textStorage?.attribute(Self.pillKey, at: location, effectiveRange: nil) as? PageStyler.MadePill { pressedPill?(pill.pill, event.clickCount) }
    }

    /// The pointer is what's selecting.
    private var isPointing = false

    /// Where an offset of its source is in what it shows.
    func location(ofSource offset: Int) -> Int {
        var longer = 0
        for (location, stood, length) in standIns(in: NSRange(location: 0, length: textStorage?.length ?? 0)) where location + longer < offset {
            longer += stood.utf16.count - length
        }
        return max(0, min(textStorage?.length ?? 0, offset - longer))
    }

    /// The pill the caret is at, before or after it, or that's selected.
    var caretPill: PagePill? {
        guard let storage = textStorage else { return nil }
        let at = selectedRange().location
        return [at, at - 1].lazy.filter { $0 >= 0 && $0 < storage.length }
            .compactMap { (storage.attribute(Self.pillKey, at: self.stand(at: $0).location, effectiveRange: nil) as? PageStyler.MadePill)?.pill }.first
    }

    /// The pill or block at a point of the view.
    func attachment(at point: CGPoint) -> (location: Int, source: String)? {
        guard let layout = textLayoutManager, let content = layout.textContentManager else { return nil }
        let inContainer = CGPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        return standIns(in: NSRange(location: 0, length: textStorage?.length ?? 0)).first { location, _, length in
            guard let start = content.location(content.documentRange.location, offsetBy: location),
                  let end = content.location(start, offsetBy: length), let words = NSTextRange(location: start, end: end) else { return false }
            var isHere = false
            layout.enumerateTextSegments(in: words, type: .standard, options: []) { _, rect, _, _ in
                if rect.contains(inContainer) { isHere = true }
                return true
            }
            return isHere
        }.map { ($0.location, $0.source) }
    }

    /// A change to part of a pill (a word's delete) is one to all of it.
    public override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        if affectedRanges.count == 1, let text = replacementStrings?.first, let storage = textStorage {
            let range = affectedRanges[0].rangeValue, whole = storage.keepingPillsWhole(range)
            if whole != range {
                insertText(text, replacementRange: whole)
                return false
            }
        }
        return super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings)
    }

    /// Where on the card its menu was asked for, while its items are.
    public private(set) var menuPoint: CGPoint?

    public override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        menuPoint = convert(event.locationInWindow, from: nil)
        defer { menuPoint = nil }
        guard let menu else { return nil }
        for own in (menuItems?() ?? []).reversed() where !own.isEmpty {
            menu.insertItem(.separator(), at: 0)
            for item in own.reversed() { menu.insertItem(item, at: 0) }
        }
        return menu
    }

    // MARK: The pasteboard

    public override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    public override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    public override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let copied = selectedRanges.map { source(in: $0.rangeValue) }.joined(separator: "\n")
        pboard.declareTypes([.string], owner: nil)
        let isSet = pboard.setString(copied, forType: .string)
        copies?(copied, pboard)
        return isSet
    }

    public override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard isEditable else { return false }
        if pastes?(pboard) == true { return true }
        guard let pasted = pboard.string(forType: .string) else { return false }
        replace(selectedRange(), withSource: pasted)
        return true
    }

    /// What's being put in is whole, not typed: its links are pills at once.
    private(set) var isPuttingIn = false

    // MARK: Accessibility

    // A pill is one character of the text, as its ranges and its count have it; what's read for a range says what it shows.

    public override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? { NSAttributedString(string: spoken(range)) }
    public override func accessibilityString(for range: NSRange) -> String? { spoken(range) }
    public override func accessibilitySelectedText() -> String? { spoken(selectedRange()) }

    private func spoken(_ range: NSRange) -> String {
        guard let storage = textStorage else { return "" }
        let words = storage.string as NSString
        var said = ""
        storage.enumerateAttributes(in: NSIntersectionRange(range, NSRange(location: 0, length: storage.length))) { attributes, run, _ in
            switch attributes[.attachment] {
            case let pill as MentionAttachment: said += pill.resolution.isLive ? "\(pill.shownLabel), \(SkillFileStyle.label)" : pill.shownLabel
            case is MentionContinuation: break
            // Once, at the first of its characters.
            case let piece as PulledPiece where piece.index > 0: break
            case is NSTextAttachment: if let marker = attributes[Self.sourceKey] as? String { said += says?(marker) ?? marker }
            default:
                // Once, however many runs it's in.
                guard let blank = attributes[.pageBlank] as? String else { return said += words.substring(with: run) }
                if run.location == 0 || storage.attribute(.pageBlank, at: run.location - 1, effectiveRange: nil) == nil { said += PageMarkStyle.blank(blank) }
            }
        }
        return said
    }
}

extension NSString {
    /// Where `words` are in it, whatever their case; none for no words.
    func ranges(of words: String) -> [NSRange] {
        guard !words.isEmpty else { return [] }
        var found: [NSRange] = [], from = 0
        while from < length {
            let range = range(of: words, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: from, length: length - from))
            guard range.location != NSNotFound, range.length > 0 else { break }
            found.append(range)
            from = NSMaxRange(range)
        }
        return found
    }
}
