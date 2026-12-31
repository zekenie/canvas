import AppKit
import Canvas
import Mentions
import TextEditing

/// The text view over a prompt's words while they're typed, on its card or its full page: a mention text, as a note's is, with each `{{name}}` tinted, the names
/// already there and the notes of the file offered after `{{`, and a note's name typed out between braces filling its row.
final class PromptEditor: NSView, NSTextViewDelegate {
    let textView: MentionTextView<AnyMentionable>
    private let surface: any PromptSurface
    private weak var state: PromptState?
    /// The text as this view last wrote or showed it: a prompt that says otherwise was written from outside.
    private var known: MentionText
    /// Where each name that has gone from between its braces stood, so the one typed there takes its cards: a blank renamed keeps them.
    private var gone: [Int: String] = [:]
    private let names = CaretList(metrics: PromptStyle.nameList)
    private(set) var namesWindow: CaretListWindow?
    /// What the list at the caret offers: a name, and the note it is where it's one's.
    private var offered: [(name: String, note: NamedNote?)] = []
    /// What the name being typed can be of, read as it's begun: a letter of it costs the names and never the file.
    private var choices: NoteChoices?
    /// The note just picked, which its name alone may not tell from another.
    private var picked: NamedNote?

    convenience init(prompt: ShapeRecord<PromptCard>, context: EditContext<PromptCard>, turn: PartID? = nil) {
        self.init(prompt: prompt, surface: CardPromptSurface(context, turn: turn))
    }

    init(prompt: ShapeRecord<PromptCard>, surface: any PromptSurface) {
        self.surface = surface
        state = surface.service(PromptState.self)
        let text = prompt.props.asked(at: surface.turn)?.text ?? ""
        known = text
        let frame = surface.frame ?? prompt.frame
        textView = MentionTextView(frame: CGRect(origin: .zero, size: frame.size), text: text, style: PromptFront.style,
                                   owner: surface.shapeID, mentions: surface.service(MentionState.self))
        super.init(frame: .zero)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.focusRingType = .none
        textView.textContainer?.lineFragmentPadding = 0
        // Its frame has this much on either side of the words, for the tint of a name that begins them.
        textView.textContainerInset = NSSize(width: PromptStyle.nameRoom, height: 0)
        textView.typingAttributes = PromptFront.style.attributes
        textView.insertionPointColor = PromptStyle.ink
        textView.spelling = .app
        textView.highlighting = { [weak surface] string in
            @MainActor func tint(_ range: NSRange, padding: CGFloat) -> TextHighlight {
                TextHighlight(range: range, fill: PromptStyle.blankFill, height: PromptStyle.lineHeight - PromptStyle.blankInset * 2, cornerRadius: PromptStyle.blankRadius,
                              padding: padding, isName: true, drop: PromptStyle.blankDrop)
            }
            return PageText.blanks(in: string).map { tint(NSRange($0.range), padding: 0) }
                + (Self.command(in: string, on: surface).map { [tint($0, padding: PromptStyle.nameRoom)] } ?? [])
        }
        names.onChange = { [weak self] in self?.namesWindow?.listDidChange() }
        textView.tabBehavior = .host
        textView.delegate = self
        // ⌘↩ runs, and the keyboard leaving doesn't: clicking away never sends anything.
        textView.commitsOnLeaving = false
        textView.commitsWhileReadOnly = true
        textView.onCommit = { [weak self] in self?.runIt() }
        textView.onKeyDown = { [weak self] event in self?.key(event) ?? false }
        asked(!prompt.props.turns.isEmpty)
        textView.isEditable = !surface.isReadOnly
        clipsToBounds = true
        addSubview(textView)
        if let start = surface.startPoint, frame.contains(start) {
            textView.placeSelection(at: CGPoint(x: start.x - frame.minX, y: start.y - frame.minY), selectingWord: surface.startClickCount >= 2)
        }
        setName()
        follow()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    override func setBoundsSize(_ newSize: NSSize) {
        super.setBoundsSize(newSize)
        if textView.frame.size != newSize { textView.setFrameSize(newSize) }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { closeNames() }
    }

    /// The box is a reply's once the prompt was asked: what stands in it empty, and what VoiceOver calls it.
    func asked(_ asked: Bool) {
        guard surface.turn == nil else { return textView.setAccessibilityLabel(PromptCardStyle.label) }
        textView.standing = PromptFront.placeholder(asked: asked)
        textView.setAccessibilityLabel(asked ? ThreadStyle.reply : PromptCardStyle.label)
    }

    private static func command(in string: String, on surface: (any PromptSurface)?) -> NSRange? {
        guard string.hasPrefix("/"), let surface, let state = surface.service(PromptState.self) else { return nil }
        return PromptWords.command(in: string, naming: state.skillNames(of: surface.shapeID))
    }

    /// The letters of a skill's name before the words are the card's own, as they are at rest.
    private func setName() { textView.restyle(PromptFront.style(naming: Self.command(in: textView.string, on: surface))) }

    private func follow() {
        withObservationTracking {
            _ = surface.asked?.text
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.follow() }
        }
        guard let text = surface.asked?.text, text != known else { return }
        known = text
        textView.show(text)
        setName()
    }

    // MARK: Typing

    func textDidChange(_ notification: Notification) {
        let text = textView.mentionText
        let before = Self.letters(of: known), after = Self.letters(of: text)
        known = text
        surface.update { asked in
            guard asked.text != text else { return }
            rename(&asked, from: before, to: after)
            asked.text = text
        }
        fillClosed()
        joinNamed()
        setName()
        offerNames()
        keepCaretInView()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        if namesWindow != nil, typedName == nil, tiedName == nil { closeNames() }
        let caret = textView.selectedRange()
        state?.typedBlank = PageText.blanks(in: textView.string).first { $0.range.lowerBound <= caret.location && NSMaxRange(caret) <= $0.range.upperBound }?.name
    }

    /// The words as they're counted, a pill being one letter.
    private static func letters(of text: MentionText) -> String {
        text.runs.map { if case .text(let words) = $0 { words } else { "\u{FFFC}" } }.joined()
    }

    private func rename(_ prompt: inout any PromptAsking, from before: String, to after: String) {
        let was = PageText.blanks(in: before), now = PageText.blanks(in: after), names = Set(now.map(\.name)), text = after as NSString
        if !gone.isEmpty {
            // What was typed or taken away before one moves it.
            let same = zip(before.utf16, after.utf16).prefix { $0 == $1 }.count, moved = text.length - before.utf16.count
            gone = Dictionary(gone.map { ($0.key >= same ? $0.key + moved : $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        for blank in was where !names.contains(blank.name) { gone[blank.range.lowerBound] = blank.name }
        // With its braces gone too it was taken out, not renamed.
        gone = gone.filter { place, name in !names.contains(name) && place >= 0 && place + 2 <= text.length && text.substring(with: NSRange(location: place, length: 2)) == "{{" }
        for blank in now {
            guard let old = gone[blank.range.lowerBound] else { continue }
            gone[blank.range.lowerBound] = nil
            guard prompt.values(of: blank.name).isEmpty, prompt.blanks.contains(where: { $0.name == old }) else { continue }
            prompt.blanks.removeAll { $0.name == blank.name }
            guard let index = prompt.blanks.firstIndex(where: { $0.name == old }) else { continue }
            prompt.blanks[index].name = blank.name
        }
    }

    private func keepCaretInView() {
        guard window != nil, let caret = textView.caretFrame else { return }
        surface.showCaret(convert(caret, from: textView), in: self)
    }

    // MARK: A note by its name

    private var canvas: CanvasEditor? { surface.service(PromptPicks.self)?.editor }

    /// The blank the caret has just closed, filled with the note of that name, where one is meant and the row never held any.
    private func fillClosed() {
        let caret = textView.selectedRange()
        guard caret.length == 0, let canvas, canvas.isOn(PromptKit.id),
              let blank = PageText.blanks(in: textView.string).first(where: { $0.range.upperBound == caret.location }) else { return }
        let chosen = picked.flatMap { $0.name.caseInsensitiveCompare(blank.name) == .orderedSame ? $0 : nil }
        guard let note = chosen ?? canvas.promptNote(called: blank.name, from: surface.shapeID) else { return }
        surface.update { $0.fill(blank.name, with: note, isPicked: chosen != nil) }
    }

    // MARK: Names after `{{`

    /// What's typed of a name before the caret, and where it starts.
    private var typedName: (typed: String, range: NSRange)? {
        let caret = textView.selectedRange()
        guard caret.length == 0 else { return nil }
        let before = (textView.string as NSString).substring(to: caret.location)
        guard let opening = before.range(of: "{{", options: .backwards) else { return nil }
        let typed = String(before[opening.upperBound...])
        guard !typed.contains(where: { $0 == "}" || $0 == "{" || $0.isNewline }) else { return nil }
        let length = typed.utf16.count
        return (typed, NSRange(location: caret.location - length, length: length))
    }

    /// A name just closed that two notes are as near by, so its row is empty still: where it stands between its braces.
    private var tiedName: (typed: String, range: NSRange)? {
        let caret = textView.selectedRange()
        guard caret.length == 0, let blank = PageText.blanks(in: textView.string).first(where: { $0.range.upperBound == caret.location }),
              surface.asked?.values(of: blank.name).isEmpty == true,
              let canvas, let choices = readChoices(), choices.notes.filter({ canvas.rowNotes($0.id) != nil }).called(blank.name).count > 1 else { return nil }
        return (blank.name, NSRange(location: blank.range.lowerBound + 2, length: blank.name.utf16.count))
    }

    /// What's typed of a skill's name after a `/` that begins the words, and where it is, the `/` with it.
    private var typedSkill: (typed: String, range: NSRange)? {
        let caret = textView.selectedRange(), string = textView.string
        guard caret.length == 0, string.hasPrefix("/") else { return nil }
        let before = (string as NSString).substring(to: caret.location)
        guard before.hasPrefix("/"), !before.contains(where: \.isWhitespace) else { return nil }
        return (String(before.dropFirst()), NSRange(location: 0, length: caret.location))
    }

    /// A skill's name typed out after a `/`, and a space: it's joined, if it wasn't.
    private func joinNamed() {
        guard textView.string.hasPrefix("/"), textView.selectedRange().location > 1, let picks = surface.service(PromptPicks.self) else { return }
        let before = (textView.string as NSString).substring(to: textView.selectedRange().location)
        guard before.hasSuffix(" "), !before.dropLast().contains(where: \.isWhitespace) else { return }
        picks.join(surface.shapeID, named: String(before.dropFirst().dropLast()))
    }

    private func readChoices() -> NoteChoices? {
        if choices == nil, let canvas, canvas.isOn(PromptKit.id) { choices = NoteChoices(canvas, from: surface.shapeID) }
        return choices
    }

    private func offerNames() {
        // Once a letter of a skill's name is typed: a `/` alone is a slash command's, as is one no skill's name begins with.
        if let (typed, _) = typedSkill, !typed.isEmpty, let picks = surface.service(PromptPicks.self) {
            let found = picks.skillNames(matching: typed).filter { $0 != typed }
            if !found.isEmpty { textView.closeSlashCommands() }
            return offer(found.map { ($0, nil, CaretListItem($0, spoken: $0)) }, at: { [weak self] in self?.typedSkill?.range })
        }
        let tied = tiedName
        guard let (typed, range) = tied ?? typedName else {
            choices = nil
            return closeNames()
        }
        // The one being typed is in the words only once it's closed.
        let rest = (textView.string as NSString).substring(from: NSMaxRange(range)), asked = surface.asked?.names ?? []
        // Of two as near only the notes themselves tell them apart.
        var found: [(name: String, note: NamedNote?, item: CaretListItem)] = tied != nil ? [] : asked.filter { name in
            name != typed && !rest.hasPrefix(String(name.dropFirst(typed.count)) + "}}") && (typed.isEmpty || name.localizedCaseInsensitiveContains(typed))
        }.map { ($0, nil, CaretListItem($0, spoken: $0)) }
        if let canvas, let choices = readChoices() {
            found += choices.rows(for: typed).compactMap { row, item in
                guard case .note(let id, let name) = row, tied != nil ? name.caseInsensitiveCompare(typed) == .orderedSame : !asked.contains(name), canvas.rowNotes(id) != nil,
                      let note = choices.notes.first(where: { $0.id == id }) else { return nil }
                // Picked for a blank typed whole, the blank keeps the name as it was typed.
                return (tied != nil ? typed : name, note, item)
            }
        }
        offer(found, at: { [weak self] in self?.typedName?.range ?? self?.tiedName?.range })
    }

    /// A list at the caret of names to finish what's typed with.
    private func offer(_ found: [(name: String, note: NamedNote?, item: CaretListItem)], at anchor: @escaping @MainActor () -> NSRange?) {
        offered = found.map { ($0.name, $0.note) }
        guard !offered.isEmpty else { return closeNames() }
        names.setRows(found.map { .item($0.item) })
        guard namesWindow == nil, window != nil else { return }
        let listWindow = CaretListWindow(names, accessibilityLabel: "Names", over: textView, anchor: anchor,
                                         pick: { [weak self] row in self?.pickName(row) }, close: { [weak self] in self?.namesWindow = nil })
        namesWindow = listWindow
        listWindow.listDidChange()
    }

    private func pickName(_ row: Int) {
        guard offered.indices.contains(row) else { return }
        let (name, note) = offered[row]
        if let (_, range) = typedSkill {
            closeNames()
            // With its space, which is what joins it.
            return textView.insertText("/\(name) ", replacementRange: range)
        }
        guard let (_, range) = typedName ?? tiedName else { return }
        let isClosed = (textView.string as NSString).substring(from: NSMaxRange(range)).hasPrefix("}}")
        closeNames()
        picked = note
        defer { picked = nil }
        // Closed already, the caret steps past the braces, so the blank is finished either way.
        textView.insertText(name + "}}", replacementRange: NSRange(location: range.location, length: range.length + (isClosed ? 2 : 0)))
    }

    private func closeNames() {
        let listWindow = namesWindow
        namesWindow = nil
        listWindow?.dismiss()
    }

    // MARK: Keys

    /// ⌘. would end the typing, and the card's selection with it: while a run goes it stops the run and leaves both.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === textView, event.isStop, state?.stop(surface.shapeID) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    private func key(_ event: NSEvent) -> Bool {
        let held = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if let namesWindow, held.isEmpty {
            let command: Selector? = switch event.keyCode {
            case 126: #selector(NSResponder.moveUp(_:))
            case 125: #selector(NSResponder.moveDown(_:))
            case 36, 76: #selector(NSResponder.insertNewline(_:))
            case 48: #selector(NSResponder.insertTab(_:))
            case 53: #selector(NSResponder.cancelOperation(_:))
            default: nil
            }
            if let command {
                let (taken, action) = namesWindow.list.perform(command)
                switch action {
                case .pick: namesWindow.pickHighlighted()
                case .close: closeNames()
                default: break
                }
                if taken { return true }
            }
        }
        // ⇧↩ goes on to another prompt of the same skill, as it does from a selected one, which ends this one's typing.
        guard event.keyCode == 36 || event.keyCode == 76, held == .shift, !textView.hasMarkedText() else { return false }
        return surface.addBeside()
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            surface.end()
            return true
        }
        // In the empty box ↑ brings back what was said next last time.
        if commandSelector == #selector(NSResponder.moveUp(_:)), surface.turn == nil, textView.string.isEmpty, let said = state?.saidNext(on: surface.shapeID) {
            known = said.text
            self.textView.show(said.text)
            textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
            surface.update { ($0.text, $0.blanks) = (said.text, said.blanks) }
            keepCaretInView()
            return true
        }
        let isBack = commandSelector == #selector(NSResponder.insertBacktab(_:))
        guard isBack || commandSelector == #selector(NSResponder.insertTab(_:)) else { return false }
        surface.walkedPast(forward: !isBack)
        return true
    }

    private func runIt() { surface.run() }
}
