import AppKit
import Chrome
import TextEditing

/// A page's list: a row a part, under its group's name, the one at the top of the contents selected. A table, so the arrows, the
/// scrolling and what VoiceOver says of it are the system's; what else its keys do, its page says (`onKey`).
@MainActor
final class PageList: NSTableView {
    enum Row {
        case group(String, count: Int)
        /// A part, and the line of its contents the filter found, shown under it.
        case part(PagePart, match: String?)

        var part: PagePart? { if case .part(let part, _) = self { part } else { nil } }
    }

    private(set) var rows: [Row] = []
    /// What the rows were filtered by.
    private(set) var query = ""
    /// A key that isn't the table's own: true where it's taken.
    var onKey: (@MainActor (KeyMeaning.Reading) -> Bool)?
    /// Something typed with the list focused: the filter's.
    var onTyped: (@MainActor (String) -> Void)?
    /// The person picked a part, by a click or a key; `opens` for a double-click, which goes on into its contents.
    var onPick: (@MainActor (AnyHashable, _ opens: Bool) -> Void)?
    private var isPicking = false

    init() {
        super.init(frame: .zero)
        let column = NSTableColumn(identifier: .init("part"))
        column.resizingMask = .autoresizingMask
        addTableColumn(column)
        headerView = nil
        backgroundColor = .clear
        style = .plain
        intercellSpacing = .zero
        selectionHighlightStyle = .regular
        focusRingType = .none
        columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        allowsEmptySelection = true
        allowsMultipleSelection = false
        allowsTypeSelect = false
        dataSource = self
        delegate = self
        target = self
        action = #selector(clicked)
        doubleAction = #selector(doubleClicked)
        setAccessibilityLabel(PageStyle.listLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Rows

    /// Shows the parts the query finds (all, for none), the part selected still selected if it is among them.
    func show(_ parts: [PagePart], query: String) {
        let kept = selectedPart, isFiltered = query != self.query
        self.query = query
        rows = Self.rows(of: parts, query: query)
        isPicking = true
        reloadData()
        // Scrolled to only as the filter changes: a change to the file leaves the list where the person has it.
        if isFiltered { select(kept) } else if kept != selectedPart {
            if let row = rows.firstIndex(where: { $0.part != nil && $0.part?.id == kept }) { selectRowIndexes([row], byExtendingSelection: false) } else { deselectAll(nil) }
        }
        isPicking = false
    }

    static func rows(of parts: [PagePart], query: String) -> [Row] {
        var rows: [Row] = []
        var group: String?, header: Int?, count = 0
        func close() {
            if let header, let group { rows[header] = .group(group, count: count) }
            (header, count) = (nil, 0)
        }
        for part in parts {
            guard let match = match(of: query, in: part) else { continue }
            if part.group != group {
                close()
                group = part.group
                if let name = part.group {
                    header = rows.count
                    rows.append(.group(name, count: 0))
                }
            }
            rows.append(.part(part, match: match.line))
            count += 1
        }
        close()
        return rows
    }

    /// Whether the query finds a part, and by which line of its contents, where its own words don't say it.
    static func match(of query: String, in part: PagePart) -> (line: String?, Void)? {
        guard !query.isEmpty else { return (nil, ()) }
        if finds(query, in: part.label.words.string) || finds(query, in: part.label.spoken) { return (nil, ()) }
        if let line = part.searchText.first(where: { finds(query, in: $0) }) { return (line, ()) }
        return part.group.map { finds(query, in: $0) } == true ? (nil, ()) : nil
    }

    static func finds(_ query: String, in text: String) -> Bool { range(of: query, in: text) != nil }

    static func range(of query: String, in text: String) -> NSRange? {
        let range = (text as NSString).range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
        return range.location == NSNotFound ? nil : range
    }

    var partCount: Int { rows.count { $0.part != nil } }
    var firstPart: AnyHashable? { rows.lazy.compactMap { $0.part?.id }.first }
    /// The part at a row, else the first after it, else the last before it.
    func part(near row: Int) -> AnyHashable? {
        rows.dropFirst(max(0, row)).lazy.compactMap { $0.part?.id }.first ?? rows.prefix(max(0, row)).reversed().lazy.compactMap { $0.part?.id }.first
    }
    var selectedPart: AnyHashable? { rows.indices.contains(selectedRow) ? rows[selectedRow].part?.id : nil }

    /// Selects a part's row, in view, and tells no one: what the contents scrolled to.
    func select(_ part: AnyHashable?) {
        guard part != selectedPart || part == nil else { return scrollRowToVisible(max(0, selectedRow)) }
        let was = isPicking
        isPicking = true
        defer { isPicking = was }
        guard let part, let row = rows.firstIndex(where: { $0.part?.id == part }) else { return deselectAll(nil) }
        selectRowIndexes([row], byExtendingSelection: false)
        scrollToSee(row)
    }

    /// A row in view, with its group's name when it is the first under it.
    private func scrollToSee(_ row: Int) {
        if row > 0, case .group = rows[row - 1] { scrollRowToVisible(row - 1) }
        scrollRowToVisible(row)
    }

    /// The part `step` rows on from the one selected, clear of the groups' names.
    func step(_ step: Int) -> Bool {
        var row = selectedRow < 0 ? (step > 0 ? -1 : rows.count) : selectedRow
        repeat { row += step } while rows.indices.contains(row) && rows[row].part == nil
        guard rows.indices.contains(row), let part = rows[row].part else { return false }
        select(part.id)
        onPick?(part.id, false)
        return true
    }

    // MARK: The mouse and the keys

    @objc private func clicked() {
        guard rows.indices.contains(clickedRow), let part = rows[clickedRow].part else { return }
        onPick?(part.id, false)
    }

    @objc private func doubleClicked() {
        guard rows.indices.contains(clickedRow), let part = rows[clickedRow].part else { return }
        onPick?(part.id, true)
    }

    override func keyDown(with event: NSEvent) {
        if let reading = KeyMeaning.Reading(event: event) {
            if onKey?(reading) == true { return }
        } else if let typed = Self.typed(event) {
            onTyped?(typed)
            return
        } else if event.modifierFlags.contains(.option), ["\t", "\u{19}"].contains(event.charactersIgnoringModifiers) {
            // ⌥Tab goes into the parts of what's selected, and a row has none: AppKit would take it for Tab.
            return
        }
        super.keyDown(with: event)
    }

    /// ⌘↓ and ⌘↑ are the menu bar's on the board; with the list focused, they're the list's first.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, let reading = KeyMeaning.Reading(event: event), reading.modifiers == .command, onKey?(reading) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// What a key types: a character, with no more than ⇧ and ⌥ held.
    private static func typed(_ event: NSEvent) -> String? {
        guard event.modifierFlags.isDisjoint(with: [.command, .control]), let characters = event.characters,
              let scalar = characters.unicodeScalars.first, scalar.value > 0x20, scalar.value != 0x7F, !(0xF700...0xF8FF).contains(scalar.value) else { return nil }
        return characters
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        // Never focused with nothing to show for it.
        if became, selectedPart == nil, let first = firstPart { select(first) }
        return became
    }
}

extension PageList: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[row] {
        case .group: PageStyle.groupHeight
        case .part(_, let match): PageStyle.partHeight + (match == nil ? 0 : PageStyle.matchHeight) + gap(over: row)
        }
    }

    /// Room over a part of no group that comes after a group's, which it would else read as one of.
    private func gap(over row: Int) -> CGFloat {
        guard row > 0, rows[row].part.map({ $0.group == nil }) == true, rows[row - 1].part?.group != nil else { return 0 }
        return PageStyle.apartGap
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { rows[row].part != nil }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = tableView.makeView(withIdentifier: PageListRow.identifier, owner: nil) as? PageListRow ?? PageListRow()
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: PageListCell.identifier, owner: nil) as? PageListCell ?? PageListCell()
        cell.show(rows[row], query: query, gap: gap(over: row))
        return cell
    }

    /// A row VoiceOver selected (a click and the keys say so themselves).
    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isPicking, NSApp?.currentEvent?.type != .leftMouseDown, let part = selectedPart else { return }
        onPick?(part, false)
    }
}

/// A row's highlight: the accent while the list has the keyboard, else the chrome's quiet fill.
@MainActor
final class PageListRow: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("PageListRow")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isSelected: Bool { didSet { look() } }
    override var isEmphasized: Bool { didSet { look() } }

    private func look() {
        needsDisplay = true
        // Told as the row is made too, before it has a column to ask for.
        for case let cell as PageListCell in subviews { cell.isLit = isSelected && isEmphasized }
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        (subview as? PageListCell)?.isLit = isSelected && isEmphasized
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard isSelected else { return }
        (isEmphasized ? NSColor.selectedContentBackgroundColor : ChromeStyle.selectedFill).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: ChromeStyle.rowHighlightInset, dy: 0), xRadius: ChromeStyle.itemCorner, yRadius: ChromeStyle.itemCorner).fill()
    }
}

/// A row's words: a part's chip and label, and the line the filter found under them; or a group's name and how many it has.
@MainActor
final class PageListCell: NSView {
    static let identifier = NSUserInterfaceItemIdentifier("PageListCell")
    private var row: PageList.Row?
    private var query = ""
    private var gap: CGFloat = 0
    /// On the accent: everything in white.
    var isLit = false { didSet { if isLit != oldValue { needsDisplay = true } } }

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    func show(_ row: PageList.Row, query: String, gap: CGFloat) {
        self.row = row
        self.query = query
        self.gap = gap
        needsDisplay = true
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        switch row {
        case .group(let name, let count):
            setAccessibilityLabel("\(name), \(count)")
            toolTip = nil
        case .part(let part, let match):
            setAccessibilityLabel([part.label.spoken, match].compactMap { $0 }.joined(separator: ", "))
            // A label too long for the list is said whole.
            toolTip = part.label.words.size().width > PageStyle.listWidth - PageStyle.rowInset * 2 - PageStyle.methodLeast ? part.label.spoken : nil
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let row else { return }
        let right = bounds.width - PageStyle.rowInset
        switch row {
        case .group(let name, let count):
            let ink = NSColor.secondaryLabelColor
            let total = NSAttributedString(string: "\(count)", attributes: [.font: PageStyle.countFont, .foregroundColor: ink])
            let width = total.size().width
            draw(total, x: right - width, middle: PageStyle.groupMiddle, to: right)
            draw(marked(NSAttributedString(string: name, attributes: [.font: PageStyle.groupFont, .foregroundColor: ink])), x: PageStyle.rowInset, middle: PageStyle.groupMiddle,
                 to: right - width - PageStyle.methodGap)
        case .part(let part, let match):
            var x = PageStyle.rowInset + CGFloat(part.depth) * PageStyle.indent
            let middle = gap + PageStyle.partHeight / 2
            var right = right
            if let trailing = part.label.trailing {
                let count = NSAttributedString(string: trailing, attributes: [.font: PageStyle.countFont, .foregroundColor: isLit ? PageStyle.selectedInk : NSColor.secondaryLabelColor])
                let width = count.size().width
                draw(count, x: right - width, middle: middle, to: right)
                right -= width + PageStyle.methodGap
            }
            if let chip = part.label.chip { x = draw(chip, x: x, middle: middle) + PageStyle.methodGap }
            draw(marked(part.label.words), x: x, middle: middle, to: right)
            if let match {
                let text = NSAttributedString(string: shortened(match), attributes: [.font: PageStyle.matchFont, .foregroundColor: NSColor.secondaryLabelColor])
                draw(marked(text), x: PageStyle.rowInset + PageStyle.methodLeast + PageStyle.methodGap, middle: gap + PageStyle.partHeight + PageStyle.matchHeight / 2 - 3, to: right)
            }
        }
    }

    /// A line found by words far along it, started nearer them.
    private func shortened(_ line: String) -> String {
        guard let found = PageList.range(of: query, in: line), found.location > 18 else { return line }
        let text = line as NSString
        let from = text.range(of: " ", options: .backwards, range: NSRange(location: 0, length: found.location - 8)).location
        return from == NSNotFound ? line : "…" + text.substring(from: from + 1)
    }

    /// The words with what the filter found in them marked; on the accent all white, what was found underlined.
    private func marked(_ words: NSAttributedString) -> NSAttributedString {
        let text = NSMutableAttributedString(attributedString: words)
        let all = NSRange(location: 0, length: text.length)
        if isLit { text.addAttribute(.foregroundColor, value: PageStyle.selectedInk, range: all) }
        if !query.isEmpty, let found = PageList.range(of: query, in: text.string) {
            if isLit { text.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: found) } else {
                text.addAttribute(.backgroundColor, value: PageStyle.found, range: found)
            }
        }
        return text
    }

    private func draw(_ text: NSAttributedString, x: CGFloat, middle: CGFloat, to right: CGFloat) {
        guard right > x else { return }
        let size = text.size()
        text.draw(with: CGRect(x: x, y: middle - size.height / 2, width: right - x, height: size.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func draw(_ chip: PageLabel.Chip, x: CGFloat, middle: CGFloat) -> CGFloat {
        let word = NSAttributedString(string: chip.text, attributes: [.font: PageStyle.methodFont, .foregroundColor: chip.ink])
        let size = word.size()
        let width = max(PageStyle.methodLeast, size.width + PageStyle.methodPadding * 2)
        let rect = CGRect(x: x, y: middle - PageStyle.methodHeight / 2, width: width, height: PageStyle.methodHeight)
        let path = NSBezierPath(roundedRect: rect, xRadius: PageStyle.methodRadius, yRadius: PageStyle.methodRadius)
        chip.fill.setFill()
        path.fill()
        if isLit {
            // Its color may be the accent's: a line sets it off.
            PageStyle.selectedInk.withAlphaComponent(0.8).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
        word.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
        return rect.maxX
    }
}
