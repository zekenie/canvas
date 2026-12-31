import AppKit
import Canvas
import Chrome
import SwiftUI
import TextEditing

/// What the window shows in place of its board (`registrar.hostPage`): the page's view, made anew for each page shown.
struct PageHost: View {
    let editor: CanvasEditor
    @Environment(\.paneTitleRow) private var row
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let pages = editor.pages, let page = pages.page {
            PageRepresentable(editor: editor, pages: pages, row: row, reduceMotion: reduceMotion).id(page.serial)
        }
    }
}

private struct PageRepresentable: NSViewRepresentable {
    let editor: CanvasEditor
    let pages: PageState
    let row: PaneTitleRow?
    let reduceMotion: Bool

    func makeNSView(context: Context) -> PageView { PageView(editor: editor, pages: pages) }

    func updateNSView(_ view: PageView, context: Context) {
        view.row = row
        view.reducesMotion = reduceMotion
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PageView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 800, height: 600))
    }
}

/// A page: its list, the way back over it, its shape's name, and the contents its kind draws (`PageBody`).
@MainActor
final class PageView: NSView {
    private let editor: CanvasEditor
    private let pages: PageState
    private(set) var body: (any PageBody)?
    let list = PageList()
    let filter = NSSearchField()
    let back = NSButton()
    private let sidebar = PagePane()
    private let listScroll = NSScrollView()
    private let header = PagePane()
    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let scrim = PageScrim()
    private let noMatches = NSTextField(labelWithString: PageStyle.noMatches)
    private var chips: [PageChipButton] = []
    private(set) var gone: PageGoneView?
    private var parts: [PagePart] = []
    /// Says how many the filter found, once the typing stops.
    private var said: ScheduledTask?
    private var hasShown = false

    var row: PaneTitleRow? { didSet { if row != oldValue { needsLayout = true } } }
    var reducesMotion = false

    init(editor: CanvasEditor, pages: PageState) {
        self.editor = editor
        self.pages = pages
        super.init(frame: CGRect(x: 0, y: 0, width: 1000, height: 700))
        pages.view = self
        build()
        load()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        PageStyle.paper.setFill()
        bounds.intersection(dirtyRect).fill()
    }

    /// A click on the paper is nothing's, and not the board's under it.
    override func mouseDown(with event: NSEvent) {}

    // MARK: Its parts

    private func build() {
        header.fill = PageStyle.paper
        header.line = .bottom
        icon.contentTintColor = .secondaryLabelColor
        icon.symbolConfiguration = .init(pointSize: 14, weight: .medium)
        icon.setAccessibilityElement(false)
        name.font = ChromeStyle.rowTitleFont
        name.lineBreakMode = .byTruncatingTail
        name.setAccessibilityRole(.staticText)
        name.setAccessibilitySubrole(nil)
        header.addSubview(icon)
        header.addSubview(name)

        sidebar.fill = ChromeStyle.surface
        sidebar.line = .trailing
        filter.placeholderString = PageStyle.filterPlaceholder
        filter.setAccessibilityLabel(PageStyle.filterPlaceholder)
        filter.delegate = self
        filter.focusRingType = .default
        filter.controlSize = .large
        filter.font = PageStyle.rowFont
        listScroll.documentView = list
        listScroll.drawsBackground = false
        listScroll.hasVerticalScroller = true
        listScroll.autohidesScrollers = true
        noMatches.textColor = .secondaryLabelColor
        noMatches.font = PageStyle.rowFont
        sidebar.addSubview(filter)
        sidebar.addSubview(listScroll)
        sidebar.addSubview(noMatches)

        back.isBordered = false
        back.image = NSImage(systemSymbolName: PageStyle.backSymbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
        back.imagePosition = .imageLeading
        back.imageHugsTitle = true
        back.contentTintColor = .labelColor
        back.toolTip = PageStyle.backHelp
        back.target = self
        back.action = #selector(goBack)

        addSubview(header)
        addSubview(scrim)
        addSubview(sidebar)
        addSubview(back)

        list.onKey = { [weak self] in self?.listKey($0) ?? false }
        list.onTyped = { [weak self] in self?.typed($0) }
        list.onPick = { [weak self] part, opens in
            guard let self else { return }
            self.body?.reveal(part)
            if opens { self.enter(part) }
        }
        scrim.onPress = { [weak self] in self?.pages.showList(false) }
    }

    private func load() {
        nameThings()
        guard let record = pages.record, let page = editor.detailPage(of: record) else { return showGone() }
        parts = page.parts(record, editor)
        let body = page.makeBody(record, editor)
        self.body = body
        if let body {
            body.setAccessibilityLabel(PageStyle.contentsLabel)
            addSubview(body, positioned: .below, relativeTo: header)
            body.onPartAtTop = { [weak self] part in self?.list.select(part) }
        }
        showParts()
    }

    private func nameThings() {
        let shape = pages.page?.shape
        name.stringValue = shape.flatMap(pages.name(of:)) ?? pages.goneName ?? ""
        let symbol = pages.record.flatMap { editor.registry.label(of: $0.kind).systemImage }
        if symbol != nil { icon.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) } }
        let title = pages.backName
        back.attributedTitle = NSAttributedString(string: title, attributes: [.font: ChromeStyle.rowTitleFont, .foregroundColor: NSColor.labelColor])
        back.setAccessibilityLabel(PageStyle.back(to: title))
        showChips(pages.chips)
        needsLayout = true
    }

    /// The chips the page has now: the ones there stay while they say the same, the keyboard and VoiceOver on them.
    private func showChips(_ now: [PageChip]) {
        if now.count == chips.count, zip(chips, now).allSatisfy({ $0.says($1) }) {
            for (button, chip) in zip(chips, now) { button.press = chip.press }
            return
        }
        let wasOnOne = chips.contains { $0 === window?.firstResponder }
        for chip in chips { chip.removeFromSuperview() }
        chips = now.map { PageChipButton($0) }
        for chip in chips { header.addSubview(chip) }
        if wasOnOne, !focusList() { focusContents() }
    }

    private func showParts() {
        let query = filter.stringValue, wasInList = isInList
        list.show(parts, query: query)
        noMatches.isHidden = query.isEmpty || list.partCount > 0
        let empty = parts.isEmpty
        filter.isHidden = empty && query.isEmpty
        listScroll.isHidden = empty
        needsLayout = true
        if empty, wasInList { focusContents() }
    }

    /// Whether the keyboard is in the list, or its filter.
    private var isInList: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: sidebar) ?? false }

    /// The file changed: what it says now, the person's place and words kept.
    func shapeDidChange(_ changes: ChangeSet) {
        guard gone == nil else { return }
        guard pages.goneName == nil, let record = pages.record, let page = editor.detailPage(of: record) else { return showGone(offersUndo: !changes.restoredStep) }
        reread(record, page) { body?.refresh(changes) }
    }

    /// The kind's parts read otherwise now, with no commit (`PageState.partsDidChange(of:)`).
    func partsDidChange() {
        guard gone == nil, let record = pages.record, let page = editor.detailPage(of: record) else { return }
        reread(record, page) {}
    }

    private func reread(_ record: AnyShapeRecord, _ page: AnyDetailPage, contents: () -> Void) {
        nameThings()
        let picked = list.selectedPart
        let row = list.selectedRow
        parts = page.parts(record, editor)
        contents()
        showParts()
        // The part picked was taken out: the one that took its place in the list, else the last there.
        if picked != nil, list.selectedPart == nil, let next = list.part(near: row) {
            list.select(next)
            if window?.firstResponder === list, let now = list.selectedPart { body?.reveal(now) }
        }
    }

    /// The shape is gone. Undo has it back only where a step took it, and that was the last: not where an undo did.
    private func showGone(offersUndo: Bool = false) {
        let hadKeyboard = (window?.firstResponder as? NSView)?.isDescendant(of: self) ?? false
        nameThings()
        body?.removeFromSuperview()
        body = nil
        filter.isHidden = true
        listScroll.isHidden = true
        noMatches.isHidden = true
        for chip in chips { chip.isHidden = true }
        let gone = PageGoneView(message: PageStyle.wasDeleted(pages.goneName ?? ""), back: PageStyle.back(to: pages.backName), offersUndo: offersUndo && editor.canPerform(.undo))
        gone.onUndo = { [weak self] in _ = self?.editor.perform(.undo) }
        gone.onBack = { [weak self] in self?.pages.goBack() }
        addSubview(gone, positioned: .below, relativeTo: header)
        self.gone = gone
        needsLayout = true
        if hadKeyboard { window?.makeFirstResponder(gone) }
    }

    // MARK: Layout

    private var listShows: Bool { pages.isNarrow ? pages.isListOver : pages.wantsList }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        pages.fits(width: size.width)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let height = row?.height ?? PageStyle.rowHeight
        let beside = !pages.isNarrow && pages.wantsList
        let left = beside ? PageStyle.listWidth : 0
        sidebar.frame = CGRect(x: listShows ? 0 : -PageStyle.listWidth, y: 0, width: PageStyle.listWidth, height: bounds.height)
        // A window made too narrow for the list has it away, and the keyboard with it.
        let wasInList = isInList
        sidebar.isHidden = !listShows
        scrim.frame = bounds
        scrim.isHidden = !(pages.isNarrow && pages.isListOver)
        let backSize = back.fittingSize, backLeft = row?.leading ?? ChromeStyle.headerInset
        let backMost = listShows ? PageStyle.listWidth - backLeft - ChromeStyle.headerInset : bounds.width / 3
        back.frame = CGRect(x: backLeft, y: (height - backSize.height) / 2, width: min(backSize.width, max(40, backMost)), height: backSize.height).integral

        header.frame = CGRect(x: left, y: 0, width: bounds.width - left, height: height)
        var right = header.bounds.width - PageStyle.chipInset
        for chip in chips.reversed() {
            let width = chip.fittingSize.width + PageStyle.chipPadding * 2
            chip.frame = CGRect(x: right - width, y: (height - PageStyle.chipHeight) / 2, width: width, height: PageStyle.chipHeight).integral
            right = chip.frame.minX - PageStyle.headerGap
        }
        var x = beside ? body?.leading(in: header.bounds.width) ?? PageStyle.inset(in: header.bounds.width) : back.frame.maxX + PageStyle.backGap
        icon.isHidden = icon.image == nil
        if !icon.isHidden {
            let size = icon.fittingSize
            icon.frame = CGRect(x: x, y: (height - size.height) / 2, width: size.width, height: size.height).integral
            x = icon.frame.maxX + PageStyle.headerGap
        }
        let nameSize = name.fittingSize
        name.frame = CGRect(x: x, y: (height - nameSize.height) / 2, width: max(0, min(nameSize.width, right - x)), height: nameSize.height).integral

        filter.frame = CGRect(x: PageStyle.filterInset, y: height + PageStyle.filterTop, width: PageStyle.listWidth - PageStyle.filterInset * 2, height: PageStyle.filterHeight)
        let top = filter.frame.maxY + PageStyle.listTop
        listScroll.frame = CGRect(x: 0, y: top, width: PageStyle.listWidth - ChromeStyle.hairlineWidth, height: max(0, bounds.height - top))
        noMatches.frame = CGRect(origin: CGPoint(x: PageStyle.rowInset, y: top + 6), size: noMatches.fittingSize)

        let contents = CGRect(x: left, y: height, width: bounds.width - left, height: max(0, bounds.height - height))
        body?.frame = contents
        gone?.frame = contents
        if !listShows, wasInList { focusContents() }
        if !hasShown, window != nil, bounds.width > 0 { arrive() }
    }

    /// The list came or went: the keyboard isn't left in what's out of sight.
    func listDidChange() {
        let wasInList = isInList
        if pages.isNarrow, listShows, !reducesMotion {
            // Slid in over the contents.
            layoutSubtreeIfNeeded()
            sidebar.isHidden = false
            sidebar.frame.origin.x = -PageStyle.listWidth
            NSAnimationContext.runAnimationGroup { context in
                context.duration = PageStyle.slide
                sidebar.animator().frame.origin.x = 0
            }
        }
        needsLayout = true
        if !listShows, wasInList { focusContents() }
        if pages.isNarrow, listShows { focusList() }
    }

    // MARK: The keyboard

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { said?.cancel(); return }
        needsLayout = true
    }

    /// Where the person is as it shows: at the part it was opened at, the keyboard on the list, or in the contents where there's none
    /// to walk.
    private func arrive() {
        hasShown = true
        if let start = pages.start {
            body?.layoutSubtreeIfNeeded()
            body?.go(to: start)
        }
        list.select(body?.spot.part ?? parts.first?.id)
        if gone == nil, let typing = pages.start?.typing { return body?.focus(typing) ?? () }
        if gone != nil { window?.makeFirstResponder(gone) } else if parts.isEmpty || !focusList() { focusContents() }
    }

    func keyboardEntry(_ part: HostPage.Part) -> NSView? {
        switch part {
        case .list: listShows && gone == nil && !parts.isEmpty ? list : nil
        case .contents: gone ?? body?.keyboardEntry
        }
    }

    @discardableResult
    func focusList() -> Bool {
        guard listShows, gone == nil, !listScroll.isHidden else { return false }
        if list.selectedPart == nil { list.select(body?.spot.part) }
        return window?.makeFirstResponder(list) ?? false
    }

    private func focusContents() {
        if let gone { window?.makeFirstResponder(gone) } else { body?.focus(list.selectedPart) }
    }

    func focusFilter() -> Bool {
        guard !filter.isHidden else { return false }
        layoutSubtreeIfNeeded()
        return window?.makeFirstResponder(filter) ?? false
    }

    /// The keyboard out of the contents, so what is typed in them is written as it is when it goes to the list.
    func finishTyping() {
        guard let window, let body, (window.firstResponder as? NSView)?.isDescendant(of: body) == true else { return }
        window.makeFirstResponder(nil)
    }

    /// Into a part's contents, the list out of the way where it was over them.
    private func enter(_ part: AnyHashable?) {
        if pages.isNarrow { pages.showList(false) }
        body?.focus(part)
    }

    func reveal(_ part: AnyHashable) {
        body?.reveal(part)
        list.select(part)
    }

    func go(to spot: PageSpot) {
        body?.go(to: spot)
        list.select(body?.spot.part)
        if let typing = spot.typing { body?.focus(typing) }
    }

    var spot: PageSpot? { hasShown ? body?.spot : pages.start }

    @objc private func goBack() { pages.goBack() }

    private func listKey(_ key: KeyMeaning.Reading) -> Bool {
        let picked = list.selectedPart
        switch (key.meaning, key.modifiers) {
        case (.down, []): _ = list.step(1)
        case (.up, []): _ = list.step(-1)
        case (.down, .option), (.up, .option):
            guard let picked else { return false }
            // Past what the filter hides it would move unseen.
            guard filter.stringValue.isEmpty else { return true }
            apply(.move(picked, down: key.meaning == .down))
            list.select(picked)
        case (.activate, []), (.down, .command), (.next, []): enter(picked)
        case (.activate, .shift): apply(.add(after: picked))
        case (.previous, .shift): window?.makeFirstResponder(filter)
        case (.delete, []):
            guard let picked else { return false }
            apply(.delete(picked))
        case (.back, []): escapeList()
        case (.up, .command): pages.goBack()
        default: return false
        }
        return true
    }

    /// Escape in the list: the filter cleared, the list over the contents put away, then back.
    private func escapeList() {
        if !filter.stringValue.isEmpty { return clearFilter() }
        if pages.isNarrow, pages.isListOver { return pages.showList(false) }
        pages.goBack()
    }

    @discardableResult
    private func apply(_ edit: PageListEdit) -> Bool {
        guard let record = pages.record, let page = editor.detailPage(of: record) else { return false }
        if editor.isReadOnly(record.id) {
            editor.refuseChanges(to: [record.id])
            return false
        }
        let before = Set(parts.map(\.id))
        guard page.apply(edit, record.id, editor) else { return false }
        if case .add = edit {
            if !filter.stringValue.isEmpty { clearFilter() }
            if pages.isNarrow { pages.showList(false) }
            if let new = parts.first(where: { !before.contains($0.id) }) {
                reveal(new.id)
                enter(new.id)
            }
        }
        return true
    }

    /// A try at what is locked shakes what says so: the board's own shake is under the page.
    func shake() {
        guard let chip = chips.first, !reducesMotion else { return }
        chip.wantsLayer = true
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.values = [0, -5, 5, -3, 3, 0]
        shake.duration = 0.3
        chip.layer?.add(shake, forKey: "refused")
    }

    // MARK: The filter

    private func typed(_ text: String) {
        guard !filter.isHidden, window?.makeFirstResponder(filter) == true else { return }
        filter.stringValue += text
        filter.currentEditor()?.selectedRange = NSRange(location: (filter.stringValue as NSString).length, length: 0)
        filterDidChange()
    }

    private func clearFilter() {
        filter.stringValue = ""
        filterDidChange()
    }

    private func filterDidChange() {
        let query = filter.stringValue
        let was = list.selectedPart
        showParts()
        body?.mark(query)
        said?.cancel()
        guard !query.isEmpty else {
            if let was { list.select(was) } else { list.select(body?.spot.part) }
            return
        }
        // At the first it finds, unless where it was is one of them.
        if list.selectedPart == nil, let first = list.firstPart {
            list.select(first)
            body?.reveal(first)
        }
        let count = list.partCount
        said = editor.scheduler.schedule(after: .milliseconds(600)) { [weak self] in self?.editor.announce(PageStyle.matches(count)) }
    }
}

extension PageView: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) { filterDidChange() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard let key = KeyMeaning.Reading(command: command) else { return false }
        switch (key.meaning, key.modifiers) {
        case (.down, []), (.activate, []), (.next, []): focusList()
        case (.back, []): if filter.stringValue.isEmpty { focusList() } else { clearFilter() }
        default: return false
        }
        return true
    }
}

/// A pane of a page: a fill, a hairline along an edge, and the window's own presses in the title bar's row where nothing else takes them.
@MainActor
final class PagePane: NSView {
    enum Edge { case trailing, bottom }
    var fill: NSColor = .clear
    var line: Edge?

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        fill.setFill()
        bounds.intersection(dirtyRect).fill()
        ChromeStyle.hairline.setFill()
        let width = ChromeStyle.hairlineWidth
        switch line {
        case .trailing: CGRect(x: bounds.maxX - width, y: 0, width: width, height: bounds.height).fill()
        case .bottom: CGRect(x: 0, y: bounds.maxY - width, width: bounds.width, height: width).fill()
        case nil: break
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, let page = superview as? PageView, page.convert(event.locationInWindow, from: nil).y < (page.row?.height ?? 0) else { return }
        TitleRow.press(event, in: window)
    }
}

/// The shade over the contents while the list is over them: a press puts the list away.
@MainActor
final class PageScrim: NSView {
    var onPress: (@MainActor () -> Void)?
    override func draw(_ dirtyRect: NSRect) {
        PageStyle.scrim.setFill()
        bounds.intersection(dirtyRect).fill(using: .sourceOver)
    }
    override func mouseDown(with event: NSEvent) { onPress?() }
}

/// What a plugin says of the shape, in the title bar's row (`PageChip`).
@MainActor
final class PageChipButton: NSButton {
    var press: (@MainActor () -> Void)?
    private let help: String?
    private let symbol: String

    init(_ chip: PageChip) {
        press = chip.press
        help = chip.help
        symbol = chip.systemImage
        super.init(frame: .zero)
        isBordered = false
        image = NSImage(systemSymbolName: chip.systemImage, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
        imagePosition = .imageLeading
        imageHugsTitle = true
        contentTintColor = .secondaryLabelColor
        attributedTitle = NSAttributedString(string: chip.title, attributes: [.font: PageStyle.chipFont, .foregroundColor: NSColor.secondaryLabelColor])
        toolTip = chip.help
        setAccessibilityLabel(chip.title)
        if press == nil {
            setAccessibilityRole(.staticText)
            refusesFirstResponder = true
        } else {
            target = self
            action = #selector(pressed)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        PageStyle.fieldFill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        super.draw(dirtyRect)
    }

    /// Whether it is the chip `chip` would be, whatever a press runs.
    func says(_ chip: PageChip) -> Bool { title == chip.title && symbol == chip.systemImage && help == chip.help && (press == nil) == (chip.press == nil) }

    @objc private func pressed() { press?() }
}

/// What a page shows once its shape is deleted: that it was, a way to have it again, and the way back. Return goes back; ⌘Z is the
/// window's own.
@MainActor
final class PageGoneView: NSView {
    var onUndo: (@MainActor () -> Void)?
    var onBack: (@MainActor () -> Void)?
    private let message: NSTextField
    let undo = NSButton(title: PageStyle.undo, target: nil, action: nil)
    let back: NSButton

    /// Whether the last step is the one that took the shape out.
    var offersUndo: Bool {
        get { !undo.isHidden }
        set {
            guard newValue != offersUndo else { return }
            if window?.firstResponder === undo { window?.makeFirstResponder(self) }
            undo.isHidden = !newValue
            needsLayout = true
        }
    }

    init(message: String, back: String, offersUndo: Bool) {
        self.message = NSTextField(labelWithString: message)
        self.back = NSButton(title: back, target: nil, action: nil)
        super.init(frame: .zero)
        self.message.font = PageStyle.messageFont
        for button in [undo, self.back] {
            button.bezelStyle = .rounded
            button.controlSize = .large
            button.target = self
            addSubview(button)
        }
        undo.action = #selector(undoPressed)
        undo.isHidden = !offersUndo
        self.back.action = #selector(backPressed)
        self.back.keyEquivalent = "\r"
        addSubview(self.message)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func layout() {
        super.layout()
        let words = message.fittingSize, last = back.fittingSize, first = undo.isHidden ? .zero : undo.fittingSize
        let gap: CGFloat = undo.isHidden ? 0 : 8
        let middle = CGPoint(x: bounds.midX, y: bounds.height * 0.45)
        message.frame = CGRect(x: middle.x - words.width / 2, y: middle.y - words.height, width: words.width, height: words.height).integral
        var x = middle.x - (first.width + gap + last.width) / 2
        if !undo.isHidden {
            undo.frame = CGRect(origin: CGPoint(x: x, y: middle.y + 14), size: first).integral
            x += first.width + gap
        }
        back.frame = CGRect(origin: CGPoint(x: x, y: middle.y + 14), size: last).integral
    }

    override func keyDown(with event: NSEvent) {
        guard let key = KeyMeaning.Reading(event: event) else { return super.keyDown(with: event) }
        switch (key.meaning, key.modifiers) {
        case (.back, []), (.activate, []), (.up, .command): onBack?()
        case (.next, []): window?.selectKeyView(following: self)
        case (.previous, .shift): window?.selectKeyView(preceding: self)
        default: super.keyDown(with: event)
        }
    }

    @objc private func undoPressed() { onUndo?() }
    @objc private func backPressed() { onBack?() }
}
