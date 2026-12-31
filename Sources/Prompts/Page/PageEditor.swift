import AppKit
import Canvas
import FullPage
import Selection
import TextEditing
import Titles

/// A file typed in: a text view on each slot of its sheet, the fields above the page and the part of the page that was pressed, over its
/// card or its full page (`PageSurface`), which draws the rest. Its bounds are the sheet's box in world units. An answer is typed in with it too.
class PageEditorView: NSView, NSTextViewDelegate {
    private let surface: any PageSurface
    /// The editor's own, which go with it: the view may be there for a moment after.
    private weak var hooks: PageHooks?
    private weak var looks: PageLooks?
    private weak var board: PromptBoard?
    /// The part typed in, and the source round it.
    private(set) var chunk = PageChunk.whole
    private var piece = PageEdits.chunk(.whole, of: "", isMain: false)
    private var isUnfolded = true
    private var isMain = false
    /// A closed section typing began in: it's kept open once something's typed, so leaving it as it was leaves no step.
    private var opens: String?
    /// The heading over the section typed in, by which it's found again where something else moved it.
    private var anchor: String?
    /// The text as this view last wrote or read it: a page that says otherwise was written from outside.
    private var known = ""
    private(set) var texts: [PageSheet.Slot: PageTextView] = [:]
    private var addField: PageStop?
    /// The stops for what else is pressed (`PageSurface.walksPresses`).
    private var presses: [PageStop] = []
    /// Told the sheet each time it's laid out.
    var didLayOut: (@MainActor (PageSheet) -> Void)?
    private(set) var sheet: PageSheet?
    private var isWriting = false
    /// A key is being written: the text views are ahead of the sheet until it's done.
    private var isTyping = false
    private(set) var first: NSResponder?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    convenience init(context: EditContext<SkillFile>) { self.init(surface: CardSurface(context)) }

    init(surface: any PageSurface) {
        self.surface = surface
        if surface.isPage {
            hooks = surface.service(PageHooks.self)
            looks = surface.service(PageLooks.self)
            board = surface.service(PromptBoard.self)
        }
        super.init(frame: .zero)
        clipsToBounds = true
        guard let shape = surface.shape, shape.props.isPage else {
            // Nothing of it is typed here.
            Task { @MainActor in surface.end() }
            return
        }
        begin(shape)
        follow()
        hooks?.typing = self
        // Undo and redo change a text view's words without saying so to its delegate.
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(undid(_:)), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var body: PageTextView? { texts[.chunk(chunk)] }
    var shapeID: ShapeID { surface.shapeID }
    /// What the keyboard comes to first: the name, on `SKILL.md`, else the page.
    var entry: PageTextView? { texts[.field(.name)] ?? body }
    var hasKeyboard: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }
    /// On a full page, whether its words have the keyboard: no editing session says so there.
    var isHeld: Bool { surface.walksPresses && hasKeyboard }

    private func begin(_ shape: ShapeRecord<SkillFile>) {
        known = shape.props.text
        isMain = PageSheet.Source(shape, reading: nil).isMain
        // Where the press was, on the card as it was drawn.
        let press = surface.startPoint.flatMap { point in surface.frame.map { CGPoint(x: point.x - $0.minX, y: point.y - $0.minY) } }
        let rest = surface.sheet(of: shape)
        let wanted = hooks?.wanted.flatMap { $0.page == shape.id ? $0.place : nil }
        hooks?.wanted = nil
        let caret: Int? = if case .caret(let at) = wanted { at } else { nil }
        board?.turnBack(shape.id)
        // Typed in, a description that's cut is opened.
        let pressedCut = press.flatMap { point in rest.isDescriptionCut ? rest.slots[.field(.description)]?.rect.contains(point) : nil } ?? false
        if pressedCut || wanted == .description { openDescription() }
        isUnfolded = !rest.isFolded
        chunk = .whole
        if rest.isFolded {
            let pressed = press.flatMap { point in
                rest.slots.first { if case .chunk = $0.key { $0.value.rect.insetBy(dx: -PageStyle.side, dy: 0).contains(point) } else { false } }?.key
            }
            let heading = press.flatMap { point in rest.headings.first { $0.rect.contains(point) } }
            let headings = PageSheet.read(known).headings
            if case .chunk(let part) = pressed {
                chunk = part
            } else if let heading {
                chunk = .section(heading.index)
            } else if let caret {
                chunk = headings.lastIndex { $0.line.lowerBound <= caret }.map { .section($0) } ?? .preamble
            } else if let opened = shape.props.open.reversed().lazy.compactMap({ anchor in
                // Only one the card shows: not one under a closed heading.
                headings.firstIndex { $0.anchor == anchor }.flatMap { index in rest.headings.contains { $0.index == index } ? index : nil }
            }).first {
                // Nothing pressed: the section opened last, which is how the keys say which.
                chunk = .section(opened)
            } else {
                // Else the lines above the headings, where there are any.
                let above = PageEdits.chunk(.preamble, of: known, isMain: isMain).text.contains { !$0.isWhitespace }
                let read = PageSheet.read(known), first = read.headings.indices.first { $0 != read.titleHeading && read.parents(of: $0).isEmpty }
                chunk = if above { .preamble } else if let first { .section(first) } else { .preamble }
            }
            if case .section(let index) = chunk, headings.indices.contains(index), !shape.props.open.contains(headings[index].anchor) { opens = headings[index].anchor }
        }
        cut()
        compose()
        layOut()
        var target: PageTextView? = body
        if let press, let pressed = texts.first(where: { $0.value.place.insetBy(dx: -PageStyle.side, dy: -2).contains(press) })?.value {
            target = pressed
        } else if wanted == .name {
            target = texts[.field(.name)] ?? body
        } else if wanted == .description {
            target = texts[.field(.description)] ?? body
        }
        first = target
        guard let target else { return }
        if let press {
            target.placeSelection(at: press, selectingWord: surface.startClickCount >= 2)
        } else if let caret, target === body {
            select(source: caret)
        } else {
            target.setSelectedRange(NSRange(location: (target.string as NSString).length, length: 0))
        }
    }

    /// Shows the whole of a long description, for as long as it's typed in: typed, it's kept open.
    private func openDescription() {
        guard let shape = surface.shape, !shape.props.open.contains(PageSheet.descriptionKey),
              board?.reading(of: shape.id).turned.contains(PageSheet.descriptionKey) != true else { return }
        board?.turn(PageSheet.descriptionKey, of: shape.id)
    }

    /// The same once it's being typed in, with a text view on it.
    private func showDescription() {
        guard sheet?.isDescriptionCut == true else { return }
        openDescription()
        compose()
        layOut()
    }

    private func isTyped(_ slot: PageSheet.Slot) -> Bool {
        switch slot {
        case .field(.description): sheet?.isDescriptionCut != true
        case .field: true
        case .chunk(let part): part == chunk
        }
    }

    /// The part typed in, cut from the page as it is now.
    private func cut() {
        piece = PageEdits.chunk(chunk, of: known, isMain: isMain)
        anchor = if case .section(let index) = chunk { PageSheet.read(known).headings[index].anchor } else { nil }
        say(piece.text)
    }

    /// Tells the card which part is typed in, and how many lines it has now.
    private func say(_ text: String) {
        surface.say(PageEditing(isUnfolded: isUnfolded, chunk: chunk, first: piece.line, lines: piece.lines(holding: text)))
    }

    private func compose() {
        guard let shape = surface.shape else { return }
        sheet = surface.sheet(of: shape)
    }

    private func make(_ slot: PageSheet.Slot) {
        guard let frame = sheet?.slots[slot] else { return }
        let text = PageTextView(frame: CGRect(x: 0, y: 0, width: frame.rect.maxX, height: frame.rect.maxY))
        text.prepare()
        text.place = frame.rect
        text.page = surface.shapeID
        text.slot = slot
        text.isQuiet = surface.isQuiet
        load(frame.lines, into: text)
        text.delegate = self
        text.onCommit = { [weak self] in self?.surface.commit() }
        text.isEditable = !surface.isReadOnly
        text.typed = { [weak self, weak text] trigger, location in
            guard let self, let text else { return }
            text.list = hooks?.lists[trigger]?(text, location)
        }
        text.copies = { [weak self] source, pasteboard in self.map { $0.hooks?.copies?(source, $0.surface.shapeID, pasteboard) } }
        // A field's value is one line of plain words: a pull's lines, never its marker.
        if !text.isField { text.pastes = { [weak self, weak text] pasteboard in text.flatMap { self?.hooks?.pastes?(pasteboard, $0) } ?? false } }
        text.says = { [weak self] marker in self.flatMap { page in page.board?.shown.said(marker, of: page.surface.shapeID) } ?? marker }
        text.pressedBlock = { [weak self] marker, clicks in self.flatMap { $0.hooks?.pressBlock?(marker, $0.surface.shapeID, clicks) } ?? false }
        text.closedName = { [weak self, weak text] end in if let text { self?.hooks?.typedName?(text, end) } }
        text.pressedPill = { [weak self] pill, clicks in self?.surface.press(pill, clicks: clicks) }
        text.menuItems = { [weak self, weak text] in text.map { text in self?.hooks?.menuItems.map { $0(text) } ?? [] } ?? [] }
        if case .field(let field) = slot {
            text.setAccessibilityLabel(field.key)
        } else {
            text.setAccessibilityLabel(surface.label)
        }
        texts[slot] = text
        addSubview(text)
    }

    /// Puts a slot's lines in its text view, each ended as the page's own is.
    private func load(_ lines: [PageLine], into text: PageTextView) {
        text.lineEnd = SourceLines.end(of: known)
        let source = piece.text as NSString, ranges = text.isField ? [] : SourceLines.ranges(in: source)
        text.load(lines, ends: zip(ranges, ranges.dropFirst()).map { source.substring(with: NSRange($0.upperBound..<$1.lowerBound)) })
    }

    /// A text view on each slot that's typed in, and none where there's no slot any more, as the sheet has them now.
    private func layOut() {
        guard let sheet else { return }
        for (slot, text) in texts where sheet.slots[slot] == nil {
            if window?.firstResponder === text { window?.makeFirstResponder(body) }
            text.removeFromSuperview()
            texts[slot] = nil
        }
        for slot in sheet.slots.keys where isTyped(slot) && texts[slot] == nil { make(slot) }
        for (slot, text) in texts {
            guard let rect = sheet.slots[slot]?.rect else { continue }
            text.place = rect
        }
        if sheet.addField == nil {
            if let addField, window?.firstResponder === addField { window?.makeFirstResponder(body) }
            addField?.removeFromSuperview()
            addField = nil
        }
        if let rect = sheet.addField, !surface.isReadOnly {
            if addField == nil {
                let button = PageStop("add field", role: .popUpButton)
                button.press = { [weak self] in self?.showFields() }
                button.pressedByPointer = true
                wire(button)
                addSubview(button)
                addField = button
            }
            addField?.frame = rect.insetBy(dx: -3, dy: 0)
        }
        if surface.walksPresses { layOutPresses(sheet) }
        didLayOut?(sheet)
    }

    private func wire(_ stop: PageStop) {
        stop.walk = { [weak self, weak stop] forward in self?.walk(from: stop, forward: forward) }
        stop.end = { [weak self] in self?.surface.end() }
    }

    /// A stop over each pulled line and each choice asked: pressed with Return or Space, a line's note gone to with ⌘↓ and the pull taken
    /// out with ⌫, as on the card.
    private func layOutPresses(_ sheet: PageSheet) {
        let asked = sheet.asked.map { $0.piece.presses(at: $0.origin) } ?? []
        let found = sheet.blockPresses + asked
        let held = presses.firstIndex { $0 === window?.firstResponder }
        for (index, press) in found.enumerated() {
            if index == presses.count {
                let stop = PageStop("", role: .button)
                wire(stop)
                addSubview(stop)
                presses.append(stop)
            }
            let stop = presses[index]
            stop.frame = press.rect
            stop.label = press.title
            stop.press = { [weak self] in (self?.surface.service(PageHooks.self)?.editor).map(press.press) }
            (stop.goBelow, stop.remove) = surface.keys(of: press)
        }
        while presses.count > found.count { presses.removeLast().removeFromSuperview() }
        if let held, window?.firstResponder === window, let next = presses.indices.contains(held) ? presses[held] : presses.last { window?.makeFirstResponder(next) }
    }

    /// Where the caret is in the file's text; nil out of the part typed in.
    var caret: Int? {
        guard let body, window?.firstResponder === body else { return nil }
        return piece.prefix.utf16.count + body.source(in: NSRange(location: 0, length: body.selectedRange().location)).utf16.count
    }

    /// The caret at an offset of the file's text, in the part typed in.
    func caret(atSource offset: Int) {
        guard let body else { return }
        window?.makeFirstResponder(body)
        select(source: offset)
    }

    private func select(source offset: Int) {
        guard let body else { return }
        body.setSelectedRange(NSRange(location: body.location(ofSource: max(0, offset - piece.prefix.utf16.count)), length: 0))
    }

    /// Composed again at the width its surface has now.
    func recompose() {
        guard sheet != nil else { return }
        refresh()
    }

    /// Marks what's searched for in what's typed in.
    func mark(_ query: String) {
        for text in texts.values {
            guard let layout = text.textLayoutManager, let content = layout.textContentManager else { continue }
            layout.removeRenderingAttribute(.backgroundColor, for: layout.documentRange)
            for range in (text.string as NSString).ranges(of: query) {
                guard let start = content.location(content.documentRange.location, offsetBy: range.location),
                      let end = content.location(start, offsetBy: range.length), let words = NSTextRange(location: start, end: end) else { continue }
                layout.addRenderingAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.4), for: words)
            }
            text.needsDisplay = true
        }
    }

    /// ⌥⌘↩ follows the link at the caret, on a full page.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard surface.walksPresses, event.keyCode == 36, event.modifierFlags.intersection([.command, .option, .control, .shift]) == [.command, .option],
              let text = window?.firstResponder as? PageTextView, text.isDescendant(of: self), let pill = text.caretPill else {
            return super.performKeyEquivalent(with: event)
        }
        surface.press(pill, clicks: 2)
        return true
    }

    /// The canvas lays the editor over the card, which grows and narrows with what's typed, dragged and pulled.
    override func setBoundsSize(_ newSize: NSSize) {
        let changed = abs(newSize.width - bounds.width) > 0.01 || abs(newSize.height - bounds.height) > 0.01
        super.setBoundsSize(newSize)
        if changed, !isTyping, !isWriting, sheet != nil { refresh() }
    }

    /// Once what says so is done; what a key does is composed as it's typed.
    func refreshSoon() {
        guard !isTyping, !isWriting else { return }
        Task { @MainActor [weak self] in
            guard let self, isBeingTypedIn else { return }
            refresh()
        }
    }

    /// The view may be there for a moment after the typing ended, and after its editor's gone, which `context` says.
    private var isBeingTypedIn: Bool { surface.isLive }

    /// The card composed again, and each text view whose pills or pulled lines are no longer the card's given them.
    private func refresh() {
        compose()
        isWriting = true
        defer { isWriting = false }
        // Locked or unlocked under a full page.
        for text in texts.values { text.isEditable = !surface.isReadOnly }
        for (slot, text) in texts {
            guard let lines = sheet?.slots[slot]?.lines, !text.hasMarkedText(),
                  lines.map(\.pills) != text.styled.map(\.pills) || lines.map(\.blocks) != text.styled.map(\.blocks) else { continue }
            // Only where the words are the same: else they're being read again from the page.
            guard lines.map(\.text) == text.styled.map(\.text) else { continue }
            text.settle(lines)
        }
        layOut()
    }

    // MARK: Typing

    func textDidChange(_ notification: Notification) {
        guard let text = notification.object as? PageTextView, !isWriting, !text.isSettling else { return }
        isTyping = true
        defer { isTyping = false }
        switch text.slot {
        case .field(let field): write(field, from: text)
        case .chunk: write(text)
        }
        text.list?.read(text)
        keepCaretInView(text)
    }

    private func write(_ text: PageTextView, undone: Bool = false) {
        let typed = text.source, full = piece.spliced(typed)
        known = full
        say(typed)
        // A page typed past the length that folds keeps the section the caret is in open for when it does.
        let page = PageSheet.read(full)
        var open: String?
        if isUnfolded, chunk == .whole, page.paragraphs.count > PageEditing.foldsPast {
            let at = piece.prefix.utf16.count + text.source(in: NSRange(location: 0, length: text.selectedRange().location)).utf16.count
            open = page.headings.last { $0.line.lowerBound <= at }?.anchor
        }
        let above = open.flatMap { anchor in page.headings.firstIndex { $0.anchor == anchor } }.map { page.parents(of: $0).map { page.headings[$0].anchor } } ?? []
        surface.update { props in
            props.text = full
            for open in above + [opens, open].compactMap({ $0 }) where !props.open.contains(open) { props.open.append(open) }
        }
        settle(text, whole: text.isPuttingIn, undone: undone)
        // Front matter typed or pasted at the top of a page that had none: its lines are fields from here on.
        if isMain, piece.prefix.isEmpty, FrontMatter(full).map({ $0.problem == nil }) == true { show(full) }
    }

    private func write(_ field: PageSheet.Field, from text: PageTextView, undone: Bool = false) {
        // A value the file has on several lines keeps them; a line of one stays one, whatever is put in it.
        var value = self.value(of: field).contains(where: \.isNewline) ? text.source : text.source.components(separatedBy: .newlines).joined(separator: " ")
        if field == .name, !undone, PullMarker.all(in: value).isEmpty {
            let name = SkillName.typed(value)
            if name != value {
                value = name
                isWriting = true
                let caret = text.selectedRange().location
                text.insertText(name, replacementRange: NSRange(location: 0, length: (text.string as NSString).length))
                text.setSelectedRange(NSRange(location: min(caret, name.utf16.count), length: 0))
                isWriting = false
            }
        }
        write(FrontMatter.setting(field.key, to: value.trimmingCharacters(in: .whitespaces), in: known))
        if field == .description, value.count > PageStyle.longDescription, surface.shape?.props.open.contains(PageSheet.descriptionKey) == false {
            board?.turnBack(surface.shapeID)
            surface.update { $0.open.append(PageSheet.descriptionKey) }
            compose()
            layOut()
        }
        dropEmptyFields()
        settle(text, whole: false, undone: undone)
    }

    @objc private func undid(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager else { return }
        for text in texts.values where text.undoManager === manager {
            let changed = switch text.slot {
            case .field(let field): text.source != value(of: field)
            case .chunk: !PageSheet.isSameBytes(piece.spliced(text.source), known)
            }
            text.tookUndo()
            guard changed else { continue }
            isTyping = true
            defer { isTyping = false }
            switch text.slot {
            case .field(let field): write(field, from: text, undone: true)
            case .chunk: write(text, undone: true)
            }
        }
    }

    private func value(of field: PageSheet.Field) -> String {
        FrontMatter(known)?.fields.first { $0.key == field.key }?.value ?? ""
    }

    /// A source that differs only above the part typed in (a field written): the part's text stays as it's typed.
    private func write(_ source: String) {
        guard source != known else { return }
        let after = known.utf8.count - piece.prefix.utf8.count
        piece = piece.moved(to: String(decoding: source.utf8.prefix(max(0, source.utf8.count - after)), as: UTF8.self))
        known = source
        say(body?.source ?? piece.text)
        surface.update { $0.text = source }
        compose()
        layOut()
    }

    /// The pills, the styles and the places, as the sheet of what's written has them.
    private func settle(_ text: PageTextView, whole: Bool, undone: Bool = false) {
        compose()
        if let lines = sheet?.slots[text.slot]?.lines {
            isWriting = true
            text.settle(lines, whole: whole, undone: undone)
            isWriting = false
        }
        layOut()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        // Mid-change, the lines are of another text: `textDidChange` follows.
        guard let text = notification.object as? PageTextView, !isWriting, !text.isSettling, !text.isChangingText else { return }
        // The caret left a link typed by hand.
        if let lines = sheet?.slots[text.slot]?.lines, text.styled.count == lines.count {
            isWriting = true
            text.settle(lines)
            isWriting = false
        }
        text.typeAsCaretLine()
        text.list?.read(text)
        keepCaretInView(text)
    }

    private func keepCaretInView(_ text: PageTextView) {
        guard window != nil, let caret = text.caretFrame else { return }
        surface.showCaret(convert(caret, from: text), in: self)
    }

    // MARK: Walking

    /// The places the keyboard stops, in the order they're read.
    private var stops: [NSView] {
        var stops: [NSView] = (sheet?.fields ?? []).compactMap { texts[.field($0)] }
        if let addField { stops.append(addField) }
        if let body { stops.append(body) }
        return stops + presses
    }

    /// From a stop (nil: "add field") to the next one, or out to the file beside.
    private func walk(from view: NSView?, forward: Bool) {
        showDescription()
        let stops = stops
        guard let at = stops.firstIndex(where: { $0 === (view ?? addField) }) else { return }
        let next = at + (forward ? 1 : -1)
        guard stops.indices.contains(next) else { return toFile(forward: forward) }
        window?.makeFirstResponder(stops[next])
        if let text = stops[next] as? PageTextView { text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0)) }
    }

    /// The next of the skill's pages, or the one before, typed in in turn.
    private func toFile(forward: Bool) {
        guard !surface.walkedPast(forward: forward), let hooks, let container = hooks.editor.document[surface.shapeID]?.container,
              let files = SkillContents(of: container, on: hooks.editor.document)?.files.filter({ $0.props.isPage }), files.count > 1,
              let at = files.firstIndex(where: { $0.id == surface.shapeID }) else { return }
        let next = files[(at + (forward ? 1 : files.count - 1)) % files.count]
        surface.end()
        hooks.editor.goTo([next.id])
        hooks.edit(next.id, at: forward && next.path?.isMain == true ? .name : .body)
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let text = textView as? PageTextView else { return false }
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)):
            if hooks?.escapes?(text) != true { surface.end() }
        case #selector(NSResponder.insertTab(_:)): walk(from: text, forward: true)
        case #selector(NSResponder.insertBacktab(_:)): walk(from: text, forward: false)
        // Return goes from the name to the description and from it into the page; no field takes a second line.
        case #selector(NSResponder.insertNewline(_:)) where text.isField:
            showDescription()
            let target = text.slot == .field(.name) ? texts[.field(.description)] : body
            window?.makeFirstResponder(target)
            target?.setSelectedRange(NSRange(location: (target?.string as NSString?)?.length ?? 0, length: 0))
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)):
            let down = selector == #selector(NSResponder.moveDown(_:))
            guard text.selectedRange().length == 0, let caret = text.caretFrame else { return false }
            if down { text.moveDown(nil) } else { text.moveUp(nil) }
            // With no line that way, on to the stop that is.
            guard let moved = text.caretFrame, abs(moved.minY - caret.minY) < 1 else { return true }
            // Another open section of a folded page is between this one and the fields.
            if !text.isField, let part = openPart(below: down) {
                move(to: part)
                guard let body else { return true }
                window?.makeFirstResponder(body)
                body.setSelectedRange(NSRange(location: down ? 0 : (body.string as NSString).length, length: 0))
                return true
            }
            showDescription()
            let stops = stops.compactMap { $0 as? PageTextView }
            guard let at = stops.firstIndex(of: text), stops.indices.contains(at + (down ? 1 : -1)) else { return true }
            let next = stops[at + (down ? 1 : -1)]
            window?.makeFirstResponder(next)
            next.setSelectedRange(NSRange(location: down ? 0 : (next.string as NSString).length, length: 0))
        default: return false
        }
        return true
    }

    // MARK: Fields

    /// The fields "add field" can add: those Claude Code knows that the page hasn't.
    var addableFields: [String] {
        let present = Set(FrontMatter(known)?.fields.map(\.key) ?? [])
        return FrontMatter.knownFields.filter { !present.contains($0) }
    }

    private func showFields() {
        guard let addField else { return }
        let menu = NSMenu()
        for key in addableFields {
            let item = NSMenuItem(title: key, action: #selector(picked(_:)), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: CGPoint(x: 0, y: addField.bounds.maxY), in: addField)
    }

    @objc private func picked(_ item: NSMenuItem) { add(item.title) }

    /// A field with nothing in it yet, typed next.
    func add(_ key: String) {
        write(FrontMatter.setting(key, to: "", in: known))
        dropEmptyFields()
        window?.makeFirstResponder(texts[.field(.other(key))])
    }

    /// A field left with nothing in it goes from the file, in the typing's own step; the name and description stay.
    private func dropEmptyFields() {
        guard isMain, let editor = hooks?.editor else { return }
        let page = surface.shapeID
        editor.undoHistory.finishing(EmptyFields(page: page)) { [weak editor] in
            guard let editor, editor.service(PageHooks.self)?.isTypedIn(page) != true, let text = editor.document[page]?.typed(as: SkillFile.self)?.props.text,
                  let matter = FrontMatter(text), matter.problem == nil else { return }
            let empty = matter.fields.filter { $0.key != "name" && $0.key != "description" && $0.value.isEmpty }.map(\.key)
            guard !empty.isEmpty else { return }
            let left = empty.reduce(text) { FrontMatter.setting($1, to: nil, in: $0) }
            editor.transact { $0.update(page, as: SkillFile.self) { $0.props.text = left } }
        }
    }

    private struct EmptyFields: Hashable { let page: ShapeID }

    // MARK: Presses

    /// It reaches past its card as far as a question hung there does, and only the question is its there.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = superview.map { convert(point, from: $0) } ?? point
        if let sheet, local.y > sheet.height, sheet.asked.map({ CGRect(origin: $0.origin, size: $0.piece.size).contains(local) }) != true { return nil }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let sheet else { return }
        if let heading = sheet.headings.first(where: { $0.rect.contains(point) }) { return toggle(heading) }
        // "+N lines" above the part typed in: the whole of it is on the full page.
        if sheet.more?.rect.contains(point) == true { _ = surface.service(PageHooks.self)?.editor.openPage(surface.shapeID); return }
        if let turn = sheet.descriptionTurn, turn.insetBy(dx: -4, dy: 0).contains(point) || sheet.isDescriptionCut && sheet.slots[.field(.description)]?.rect.contains(point) == true {
            showDescription()
            if let text = texts[.field(.description)] {
                window?.makeFirstResponder(text)
                text.placeSelection(at: point)
            }
            return
        }
        // What's asked of the file is answered while it's typed in.
        if let asked = sheet.asked, CGRect(origin: asked.origin, size: asked.piece.size).contains(point) {
            // It lies over the words, so a press beside its choices isn't one on them.
            if let press = asked.piece.presses(at: asked.origin).last(where: { $0.rect.contains(point) }), let hooks { press.press(hooks.editor) }
            return
        }
        // Another open section: typed in instead.
        if let (slot, _) = sheet.slots.first(where: { if case .chunk = $0.key { $0.value.rect.contains(point) } else { false } }),
           case .chunk(let part) = slot, part != chunk, surface.shape != nil {
            move(to: part)
            guard let body else { return }
            window?.makeFirstResponder(body)
            body.placeSelection(at: point)
            return
        }
        let target = texts.values.min { abs($0.place.midY - point.y) < abs($1.place.midY - point.y) }
        guard let target else { return }
        window?.makeFirstResponder(target)
        target.placeSelection(at: point)
    }

    /// The part of the page open next to the one typed in, under it or over it.
    private func openPart(below: Bool) -> PageChunk? {
        let parts = (sheet?.slots ?? [:]).compactMap { slot, frame in if case .chunk(let part) = slot { (part, frame.rect.minY) } else { nil } }.sorted { $0.1 < $1.1 }
        guard let at = parts.firstIndex(where: { $0.0 == chunk }), parts.indices.contains(at + (below ? 1 : -1)) else { return nil }
        return parts[at + (below ? 1 : -1)].0
    }

    private func toggle(_ heading: PageSheet.Heading) {
        // The section typed in stays open.
        if case .section(let index) = chunk, index == heading.index { return }
        surface.update { $0.turn(heading.anchor) }
        compose()
        layOut()
    }

    /// Another part of a folded page typed in.
    func move(to part: PageChunk) {
        body?.removeFromSuperview()
        texts[.chunk(chunk)] = nil
        chunk = part
        cut()
        compose()
        layOut()
    }

    // MARK: Written from outside

    /// Reads the page again when something other than this view wrote it: a link renamed, its folder, undo's redo; and where its links
    /// go, which says which pills are missing.
    private func follow() {
        let props = withObservationTracking {
            surface.shape.map { ($0.props.text, $0.props.links) }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.follow() }
        }
        guard let props else { return wordsWent() }
        guard isBeingTypedIn else { return }
        read(props.0)
    }

    /// There are no such words any more.
    func wordsWent() {}

    /// The same of what says no change of itself: an answer that's still coming.
    func readAnew() {
        guard !isTyping, !isWriting, isBeingTypedIn, let text = surface.shape?.props.text else { return }
        read(text)
    }

    private func read(_ text: String) {
        if !PageSheet.isSameBytes(text, known) {
            show(text)
        } else if sheet != nil {
            refresh()
        }
    }

    private func show(_ source: String) {
        if case .section(let index) = chunk {
            let headings = PageSheet.read(source).headings
            guard let now = headings.firstIndex(where: { $0.anchor == anchor }) ?? (headings.count == PageSheet.read(known).headings.count ? index : nil) else {
                return surface.end()
            }
            // Its text view goes on as the section's, wherever that is now.
            if now != index, let body {
                texts[.chunk(chunk)] = nil
                chunk = .section(now)
                body.slot = .chunk(chunk)
                texts[body.slot] = body
            }
        }
        known = source
        cut()
        compose()
        isWriting = true
        defer { isWriting = false }
        for (slot, text) in texts {
            // Words being composed are left as they are: put in again, they'd be lost.
            guard let lines = sheet?.slots[slot]?.lines, !text.hasMarkedText() else { continue }
            // A list open at the caret is of words that are gone.
            text.list = nil
            load(lines, into: text)
            // Typing's undo is of text that isn't there.
            text.forgetUndo()
        }
        layOut()
    }
}

/// What beside the words the keyboard stops at, pressed with Space or Return: "add field", and on a full page what else is pressed.
private final class PageStop: NSView {
    var label: String
    private let role: NSAccessibility.Role
    var press: (() -> Void)?
    var walk: ((Bool) -> Void)?
    var end: (() -> Void)?
    /// ⌘↓, and ⌫, where it has them.
    var goBelow: (() -> Void)?
    var remove: (() -> Void)?
    /// Else a press by the pointer is what's under it.
    var pressedByPointer = false

    init(_ label: String, role: NSAccessibility.Role) {
        self.label = label
        self.role = role
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var acceptsFirstResponder: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill() }
    override func hitTest(_ point: NSPoint) -> NSView? { pressedByPointer ? super.hitTest(point) : nil }
    override func mouseDown(with event: NSEvent) { press?() }

    override func keyDown(with event: NSEvent) {
        let isCommand = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 36 where isCommand, 76 where isCommand: end?()
        case 36, 49, 76: press?()
        case 48: walk?(!event.modifierFlags.contains(.shift))
        case 51, 117: if let remove { remove() } else { super.keyDown(with: event) }
        case 53: end?()
        default: super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.keyCode == 125, event.modifierFlags.contains(.command), let goBelow else {
            return super.performKeyEquivalent(with: event)
        }
        goBelow()
        return true
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { role }
    override func accessibilityLabel() -> String? { label }
    override func accessibilityPerformPress() -> Bool {
        press?()
        return true
    }

    override func becomeFirstResponder() -> Bool {
        noteFocusRingMaskChanged()
        return true
    }
}
