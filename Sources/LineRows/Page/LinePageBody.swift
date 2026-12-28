import AppKit
import Canvas
import FullPage

// The contents of a page made of rows: the shape's own lines, then a form a row under its line, headers' words over the rows they head,
// in one column that scrolls. Only the forms in view, and the ones just past it, are made: a row out of view is the room its form would
// take. Nothing here is a copy: a form reads its row and writes it as its card does on the board, and a change anyone makes is read
// again with the person's place, and the words they're typing, kept.

/// A form as the page holds one, whatever it's of.
@MainActor
protocol LinePageForm: LineFormView {
    var labels: [String] { get }
    var size: LineFormSize { get }
    var focusedRect: CGRect? { get }
    var firstResponderStop: NSResponder? { get }
    var said: [CardStop: String] { get }
    @discardableResult func reload(keepingDrafts: Bool) -> Bool
    @discardableResult func enter(last: Bool) -> Bool
    func light(_ stops: Set<CardStop>)
    func mark(_ query: String)
}

extension LineForm: LinePageForm {}

@MainActor
final class LinePageBody<Model: LineModel>: NSView {
    typealias Row = Model.Row

    /// One thing down the column: the shape's own lines, a row, or the line a new one is typed on.
    enum Item: Hashable {
        case shape
        case row(PartID)
        case waiting
    }

    private struct Block {
        let item: Item
        /// The row, for a header's words or a row's form.
        var isHeader = false
        var y: CGFloat = 0
        var height: CGFloat
        /// Where the contents scroll to for it to be at the top: its hairline, or its header's.
        var anchor: CGFloat = 0
    }

    let model: Model
    let shape: ShapeID
    unowned let editor: CanvasEditor
    private let scroll = NSScrollView()
    private let document = LinePageDocument()
    private(set) var rows: [Row] = []
    private var blocks: [Block] = []
    /// Each row's height as its form last was, or as it would be.
    private var sizes: [PartID: LineFormSize] = [:]
    private var forms: [Item: any LinePageForm] = [:]
    /// Where a new row's line waits, among the rows; nil for nowhere.
    private var waitingAt: Int?
    /// The row the waiting line has just become.
    private var made: PartID?
    private var isReadOnly = false
    /// A commit of the page's own is being written: the form that makes it reads its row again itself.
    private var isWriting = false
    /// The contents are scrolled by the page, not the person.
    private var isPlacing = false
    /// Rows whose forms have other lines now, made again once what's under way is done.
    private var stale: Set<PartID> = []
    private var query = ""
    private var pending: ScheduledTask?
    private var unlighting: ScheduledTask?
    var onPartAtTop: (@MainActor (AnyHashable) -> Void)?

    init(model: Model, shape: ShapeID, editor: CanvasEditor) {
        self.model = model
        self.shape = shape
        self.editor = editor
        super.init(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        scroll.documentView = document
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentView.postsBoundsChangedNotifications = true
        document.children = { [weak self] in self?.accessibleBlocks() ?? [] }
        addSubview(scroll)
        NotificationCenter.default.addObserver(self, selector: #selector(contentsScrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        read()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    // MARK: Reading the shape

    private var record: ShapeRecord<Model.Props>? { editor.document[shape]?.typed(as: Model.Props.self) }

    func row(_ id: PartID) -> Row? { rows.first { model.id(of: $0) == id } }

    private func context(_ row: PartID?) -> LineContext { LineContext(editor: editor, shape: shape, row: row) }

    private func look(of row: Row) -> LineFormLook { model.isHeader(row) ? LinePageStyle.headerLook : LinePageStyle.rowLook(model.style) }

    /// A row's form: its own line, then its card's.
    func card(of row: Row) -> LineCard<Row> {
        let context = context(model.id(of: row))
        let heading = model.pageHeading(of: row, in: context).leading()
        guard !model.isHeader(row), let card = model.card(of: row, in: context) else {
            return LineCard(header: LineCardHeader(name: heading.said(row, in: context).first ?? ""), lines: [heading])
        }
        return LineCard(header: card.header, lines: [heading] + card.lines)
    }

    /// Reads the rows, and how tall each is where that may be other than it was.
    private func read() {
        let was = Dictionary(rows.map { (model.id(of: $0), $0) }, uniquingKeysWith: { first, _ in first })
        let above = waitingAt.map { rows.prefix($0).map(model.id(of:)) }
        rows = record.map { model.rows(of: $0.props) } ?? []
        let locked = editor.isReadOnly(shape)
        // A header's words are in what its rows say (a path): every row is read again where one changed, or came or went.
        let afresh = locked != isReadOnly || was.isEmpty || headers(Array(was.values)) != headers(rows)
        isReadOnly = locked
        var kept: [PartID: LineFormSize] = [:]
        for row in rows {
            let id = model.id(of: row)
            if !afresh, was[id] == row, let size = sizes[id] { kept[id] = size; continue }
            kept[id] = LineForm<Row>.size(of: card(of: row), row: row, in: context(id), look: look(of: row))
        }
        sizes = kept
        if rows.isEmpty, !isReadOnly { waitingAt = 0 } else if isReadOnly || rows.isEmpty { waitingAt = nil }
        // The waiting line stays after the row it was opened under, or the nearest left above it.
        if waitingAt != nil, let above, !rows.isEmpty {
            let places = Dictionary(rows.enumerated().map { (model.id(of: $1), $0) }, uniquingKeysWith: { first, _ in first })
            waitingAt = above.reversed().lazy.compactMap { places[$0] }.first.map { $0 + 1 } ?? 0
        }
        lay()
    }

    private func headers(_ rows: [Row]) -> [PartID: String] {
        rows.reduce(into: [:]) { found, row in
            guard model.isHeader(row) else { return }
            let id = model.id(of: row)
            found[id] = model.grammar(for: model.role(of: row)).print(row, in: context(id)).string
        }
    }

    // MARK: Where things are

    /// How wide a form is: the column, and the bands' bleed either side of it.
    private var formWidth: CGFloat { column.width + LinePageStyle.bleed * 2 }

    private var column: (x: CGFloat, width: CGFloat) {
        let inset = PageStyle.inset(in: bounds.width)
        return (inset, min(PageStyle.contentsWidth, max(1, bounds.width - inset * 2)))
    }

    /// The blocks down the column, and the hairlines between them.
    private func lay() {
        var made: [Block] = [], lines: [CGFloat] = []
        var y = PageStyle.contentsTop, needsLine = false, header: CGFloat?
        func add(_ item: Item, height: CGFloat, isHeader: Bool, after gap: CGFloat) {
            let top = made.isEmpty ? 0 : y
            if needsLine {
                lines.append(y)
                y += isHeader ? LinePageStyle.headerTop : LinePageStyle.rowTop
            } else if isHeader, !made.isEmpty {
                y += LinePageStyle.rowGap
            }
            made.append(Block(item: item, isHeader: isHeader, y: y, height: height, anchor: header ?? top))
            header = isHeader ? top : nil
            y += height + gap
            needsLine = !isHeader
        }
        if model.pageLines(in: context(nil)) != nil {
            let height = form(.shape)?.size.height(in: formWidth) ?? 0
            add(.shape, height: height, isHeader: false, after: LinePageStyle.shapeGap)
        }
        for index in 0...rows.count {
            if index == waitingAt { add(.waiting, height: LinePageStyle.headingHeight + LinePageStyle.bleed, isHeader: false, after: LinePageStyle.rowGap) }
            guard index < rows.count else { break }
            let row = rows[index], id = model.id(of: row), isHeader = model.isHeader(row)
            add(.row(id), height: sizes[id]?.height(in: formWidth) ?? 0, isHeader: isHeader, after: isHeader ? 0 : LinePageStyle.rowGap)
        }
        blocks = made
        moveForms()
        let (x, width) = column
        document.show(lines: lines, x: x, width: width)
        let room = scroll.contentSize.height
        // Room under the last row for it to come to the top, where they don't all fit.
        let last = blocks.last?.anchor ?? 0, end = y + LinePageStyle.bottom
        let height = end <= room ? room : max(end, last + room)
        let size = CGSize(width: bounds.width, height: height)
        if document.frame.size != size { quietly { document.setFrameSize(size) } }
    }

    /// Every form made where its block is now, those out of view too, or one would lie over what has its place.
    private func moveForms() {
        var left = forms.count
        for block in blocks {
            guard left > 0 else { return }
            guard let form = forms[block.item] else { continue }
            left -= 1
            if form.frame.minY != block.y { form.setFrameOrigin(CGPoint(x: form.frame.minX, y: block.y)) }
        }
    }

    private var top: CGFloat { scroll.contentView.bounds.minY }

    private func quietly(_ body: () -> Void) {
        let was = isPlacing
        isPlacing = true
        body()
        isPlacing = was
    }

    private func scrollTo(_ y: CGFloat) {
        let most = max(0, document.frame.height - scroll.contentSize.height)
        quietly {
            scroll.contentView.scroll(to: CGPoint(x: 0, y: min(max(0, y), most)))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    /// The first block whose foot is under `y`.
    private func index(under y: CGFloat) -> Int {
        var low = 0, high = blocks.count
        while low < high {
            let middle = (low + high) / 2
            if blocks[middle].y + blocks[middle].height > y { high = middle } else { low = middle + 1 }
        }
        return low
    }

    private func index(of item: Item) -> Int? { blocks.firstIndex { $0.item == item } }

    private func item(of part: AnyHashable) -> Item? { (part.base as? PartID).map { .row($0) } }

    /// `change` made to the blocks with what the person looks at where it was: the line with the keyboard, if it's in view, else the row at
    /// the top.
    private func keepingPlace(_ change: () -> Void) {
        let top = top, room = scroll.contentSize.height
        let kept = focused.flatMap { index(of: $0) }.flatMap { blocks[$0].y < top + room && blocks[$0].y + blocks[$0].height > top ? $0 : nil } ?? index(under: top)
        let item = blocks.indices.contains(kept) ? blocks[kept].item : nil, offset = item == nil ? 0 : top - blocks[kept].y
        change()
        if let item, top > 0, let now = index(of: item) { scrollTo(blocks[now].y + offset) }
    }

    override func setFrameSize(_ size: NSSize) {
        let was = frame.size
        super.setFrameSize(size)
        guard size != was else { return }
        scroll.frame = bounds
        keepingPlace { lay() }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        fill()
    }

    @objc private func contentsScrolled(_ notification: Notification) { didScroll() }

    private func didScroll() {
        guard !isPlacing else { return }
        fill()
        if let part = partAtTop { onPartAtTop?(part) }
    }

    /// The row at the top of what shows: a header's first.
    private var partAtTop: AnyHashable? {
        let first = index(under: top + LinePageStyle.topSlack)
        for block in blocks[min(first, blocks.count)...] { if case .row(let id) = block.item, !block.isHeader { return AnyHashable(id) } }
        for block in blocks.reversed() { if case .row(let id) = block.item, !block.isHeader { return AnyHashable(id) } }
        return nil
    }

    // MARK: Forms

    /// Makes and places the forms in view, and a few past it a turn later; lets go of the ones far from it.
    private func fill() {
        guard bounds.width > 0, window != nil || !blocks.isEmpty else { return }
        let room = scroll.contentSize.height
        // A form may be taller than was reckoned (what it shows changed elsewhere): the ones under it are placed again.
        for _ in 0..<4 {
            var grew = false
            var at = index(under: top)
            while at < blocks.count, blocks[at].y < top + room {
                if place(at) { grew = true }
                at += 1
            }
            guard grew else { break }
            keepingPlace { lay() }
        }
        let kept = (top - room * LinePageStyle.kept)...(top + room * (1 + LinePageStyle.kept))
        let near = Set(blocks.filter { $0.y + $0.height > kept.lowerBound && $0.y < kept.upperBound }.map(\.item)), focused = focused
        for (item, form) in forms where item != .shape && item != focused && item != .waiting && !near.contains(item) {
            form.removeFromSuperview()
            forms[item] = nil
        }
        makeAhead()
    }

    private func makeAhead() {
        guard pending == nil, nextAhead() != nil else { return }
        pending = editor.scheduler.schedule(after: .milliseconds(8)) { [weak self] in
            guard let self else { return }
            self.pending = nil
            guard self.window != nil, let next = self.nextAhead() else { return }
            if self.place(next) { self.keepingPlace { self.lay() } }
            self.fill()
        }
    }

    /// The nearest block past the window, below it or above, with no form yet.
    private func nextAhead() -> Int? {
        let room = scroll.contentSize.height, reach = room * LinePageStyle.ahead
        let first = index(under: top - reach)
        var above: Int?
        for at in first..<max(first, blocks.count) {
            let block = blocks[at]
            if block.y > top + room + reach { break }
            guard forms[block.item] == nil else { continue }
            if block.y >= top { return at }
            above = at
        }
        return above
    }

    /// The form of block `at`, made if it isn't, where it goes: true where it is another height than was reckoned.
    private func place(_ at: Int) -> Bool {
        let block = blocks[at], x = column.x
        guard let form = form(block.item) else { return false }
        let size = form.size, height = size.height(in: formWidth)
        let frame = CGRect(x: x - LinePageStyle.bleed, y: block.y, width: formWidth, height: height)
        if form.frame != frame { form.frame = frame }
        guard height != block.height else { return false }
        if case .row(let id) = block.item { sizes[id] = size }
        return true
    }

    private func form(_ item: Item) -> (any LinePageForm)? {
        if let form = forms[item] { return form }
        guard let form = makeForm(item) else { return nil }
        forms[item] = form
        document.addSubview(form)
        if !query.isEmpty { form.mark(query) }
        return form
    }

    private func makeForm(_ item: Item) -> (any LinePageForm)? {
        switch item {
        case .shape:
            guard let lines = model.pageLines(in: context(nil)) else { return nil }
            return LineForm(card: LineCard(header: LineCardHeader(name: ""), lines: lines.lines), style: model.style,
                            host: LinePageShapeHost(self, stepName: lines.stepName), look: LinePageStyle.shapeLook)
        case .row(let id):
            guard let row = row(id) else { return nil }
            return LineForm(card: card(of: row), style: model.style, host: LinePageRowHost(self, row: id), look: look(of: row))
        case .waiting:
            let host = LinePageWaitingHost(self)
            return LineForm(card: host.card, style: model.style, host: host, look: LinePageStyle.rowLook(model.style))
        }
    }

    /// What has the keyboard.
    private var focused: Item? {
        guard let view = window?.firstResponder as? NSView, view.isDescendant(of: document) else { return nil }
        return forms.first { view.isDescendant(of: $0.value) }?.key
    }

    func didResize(_ item: Item) {
        guard let at = index(of: item), let form = forms[item], form.size.height(in: formWidth) != blocks[at].height else { return }
        if case .row(let id) = item { sizes[id] = form.size }
        keepingPlace { lay() }
        fill()
    }

    // MARK: The keyboard

    /// The keyboard to block `at`, made and in view.
    @discardableResult
    private func enter(_ at: Int, last: Bool = false) -> Bool {
        guard blocks.indices.contains(at) else { return false }
        let block = blocks[at]
        if block.y < top || block.y + min(block.height, LinePageStyle.headingHeight) > top + scroll.contentSize.height { scrollTo(block.anchor) }
        if place(at) { keepingPlace { lay() } }
        fill()
        return forms[block.item]?.enter(last: last) ?? false
    }

    /// The line with the keyboard in view, and the list at its row.
    func didFocus(_ item: Item) {
        guard let at = index(of: item), let form = forms[item], let line = form.focusedRect else { return }
        let rect = line.offsetBy(dx: 0, dy: blocks[at].y).insetBy(dx: 0, dy: -LinePageStyle.focusMargin), room = scroll.contentSize.height
        if rect.minY < top { scrollTo(rect.minY) } else if rect.maxY > top + room { scrollTo(rect.maxY - room) }
        fill()
        if case .row(let id) = item, !blocks[at].isHeader { onPartAtTop?(AnyHashable(id)) }
    }

    /// A key past a form's ends: into the form after or before it, or what it does to its row. False past the last, where Tab comes round.
    func passes(_ key: LineKey, from item: Item) -> Bool {
        guard let at = index(of: item) else { return false }
        switch key {
        case .next, .down:
            if enter(at + 1) { return true }
            if key == .next { editor.pages?.leaveContents() }
            return true
        case .previous, .up:
            if enter(at - 1, last: true) { return true }
            if key == .previous { editor.pages?.leaveContents() }
            return true
        case .moveUp, .moveDown:
            guard case .row(let id) = item, let row = row(id) else { return true }
            writing { _ = model.step(row, by: key == .moveUp ? -1 : 1, in: shape, editor) }
            if let form = forms[item], focused != item { form.enter(last: false) } else { didFocus(item) }
            return true
        case .addBeside:
            if case .row(let id) = item { _ = openLine(after: AnyHashable(id)) }
            return true
        case .deleteEmpty:
            guard case .row(let id) = item, let row = row(id) else { return false }
            guard writing({ model.write([.delete([row])], to: shape, in: editor) }) else { return true }
            enter(min(at, blocks.count - 1))
            return true
        default: return false
        }
    }

    /// The line a new row is typed on, after the part (nil: the first), with the keyboard. Nothing is written until it says something.
    func openLine(after part: AnyHashable?) -> Bool {
        guard !isReadOnly else { editor.refuseChanges(to: [shape]); return false }
        let after = part.flatMap(item(of:)).flatMap { item -> Int? in
            guard case .row(let id) = item else { return nil }
            return rows.firstIndex { model.id(of: $0) == id }
        }
        dropWaiting()
        waitingAt = after.map { $0 + 1 } ?? rows.count
        keepingPlace { lay() }
        guard let at = index(of: .waiting) else { return false }
        return enter(at)
    }

    private func dropWaiting() {
        waitingAt = nil
        made = nil
        forms.removeValue(forKey: .waiting)?.removeFromSuperview()
    }

    /// The waiting line is done with, by a key or a click: gone, unless the shape has no rows and it's where the first goes. The block it
    /// became, or the one that has its place.
    @discardableResult
    func leaveWaiting() -> Int? {
        let became = made, at = index(of: .waiting)
        guard became != nil || !rows.isEmpty else { return at }
        keepingPlace {
            dropWaiting()
            lay()
        }
        fill()
        return became.flatMap { index(of: .row($0)) } ?? at
    }

    /// A key that leaves the waiting line. What was typed is a row now, and the keyboard goes on into it.
    func waitingPasses(_ key: LineKey) -> Bool {
        let wasMade = made != nil
        switch key {
        case .next, .down:
            guard let at = leaveWaiting() else { return true }
            if wasMade { enterDetails(at) } else if blocks[at].item != .waiting { enter(at) } else if key == .next { editor.pages?.leaveContents() }
        case .previous, .up:
            guard let at = leaveWaiting() else { return true }
            if !enter(at - 1, last: true), key == .previous { editor.pages?.leaveContents() }
        case .deleteEmpty:
            guard !rows.isEmpty, let at = leaveWaiting() else { return false }
            enter(max(0, at - 1), last: true)
        case .addBeside:
            guard let now = made, leaveWaiting() != nil else { return true }
            _ = openLine(after: AnyHashable(now))
        default: return false
        }
        return true
    }

    func waitingIsDone(by returned: Bool) {
        let wasMade = made != nil
        guard let at = leaveWaiting() else { return }
        if wasMade, returned { enterDetails(at) } else { editor.pages?.leaveContents() }
    }

    /// Past a new row's own line, to the first thing it doesn't say yet.
    private func enterDetails(_ at: Int) {
        guard enter(at), let form = forms[blocks[at].item] else { return }
        let stops = form.stopNames
        if stops.count > 1 { form.go(to: stops[1]) }
    }

    func isDone() { editor.pages?.leaveContents() }

    func follows(_ target: PartAddress) -> Bool { editor.followFromPage(target) }

    // MARK: Writing

    @discardableResult
    func writing<Result>(_ write: () -> Result) -> Result {
        let was = isWriting
        isWriting = true
        defer {
            isWriting = was
            if !stale.isEmpty { remakeSoon() }
        }
        return write()
    }

    func write(_ row: Row, over held: Row) -> CardCommit {
        guard row != held else { return .unchanged }
        guard editor.canTransact, self.row(model.id(of: held)) != nil else { return .refused }
        return writing { model.write([.change(from: held, to: row)], to: shape, in: editor) } ? .written : .refused
    }

    /// A row written as its heading says it: put where that belongs, where it isn't where the row was, all one change of it.
    func writeWhole(_ row: Row, over held: Row) -> CardCommit {
        guard editor.canTransact, let props = record?.props, let at = rows.firstIndex(where: { model.id(of: $0) == model.id(of: held) }) else { return .refused }
        let (placed, to) = model.placed(row, at: at, in: props)
        guard to != at else { return write(placed, over: held) }
        let change = LineChange<Row>.change(from: held, to: placed)
        return writing { model.write([.move(held, to: to), change], to: shape, in: editor, named: change) } ? .written : .refused
    }

    /// The shape's own lines written, one step the kind names.
    func write(_ props: Model.Props, over held: Model.Props, named step: String) -> CardCommit {
        guard props != held else { return .unchanged }
        let shape = shape
        let written: Bool? = writing {
            editor.transactWhole(step, shaking: [shape]) { transaction in
                guard transaction.document[shape]?.typed(as: Model.Props.self)?.props == held else { throw Transaction.Refused([shape]) }
                transaction.update(shape, as: Model.Props.self) { $0.props = props }
                // A shape that refuses writes (locked) is left as it was: refused, and it shakes.
                guard transaction.document[shape]?.typed(as: Model.Props.self)?.props == props else { throw Transaction.Refused([shape]) }
                return true
            }
        }
        guard written == true else { return .refused }
        editor.announce(step)
        return .written
    }

    /// What was typed on the waiting line, put in where it waits.
    func add(_ lines: [LineText]) -> CardCommit {
        guard let props = record?.props, let at = waitingAt else { return .refused }
        let grammar = model.grammar(for: model.roleOfNewRow(at: at, in: props))
        let read = lines.compactMap { grammar.read($0, id: PartID(), in: context(nil)).row }
        guard !read.isEmpty else { return .refused }
        let one = lines.count == 1 ? model.placed(read[0], at: at, in: props) : nil
        let changes = one.map { [LineChange.add([$0.row], at: $0.index)] } ?? model.placing(read: read, at: at, among: rows)
        guard writing({ model.write(changes, to: shape, in: editor) }) else { return .refused }
        made = read.map(model.id(of:)).last { id in rows.contains { model.id(of: $0) == id } }
        return .written
    }

    // MARK: Changes

    func refresh(_ changes: ChangeSet) {
        let before = rows, lost = focused, lostAt = lost.flatMap(index(of:))
        let said = changes.byAgent ? forms.mapValues(\.said) : [:]
        keepingPlace { read() }
        let ids = Set(rows.map(model.id(of:)))
        for (item, form) in forms {
            switch item {
            case .row(let id):
                guard ids.contains(id), let row = row(id) else {
                    forms[item] = nil
                    form.removeFromSuperview()
                    continue
                }
                if card(of: row).lines.map(\.label) != form.labels {
                    stale.insert(id)
                    if !isWriting { remake() }
                } else if !(isWriting && item == lost) {
                    form.reload(keepingDrafts: true)
                }
            case .shape: if !(isWriting && item == lost) { form.reload(keepingDrafts: true) }
            case .waiting: if waitingAt == nil { form.removeFromSuperview(); forms[item] = nil }
            }
        }
        for at in blocks.indices { if let form = forms[blocks[at].item], form.size.height(in: formWidth) != blocks[at].height, case .row(let id) = blocks[at].item { sizes[id] = form.size } }
        keepingPlace { lay() }
        fill()
        if changes.byAgent { light(said, before) }
        // The row with the keyboard was taken out: the one in its place has it.
        if !isWriting, let lost, let lostAt, forms[lost] == nil { if !enter(min(lostAt, blocks.count - 1)) { editor.pages?.leaveContents() } }
    }

    private func remakeSoon() {
        _ = editor.scheduler.schedule(after: .zero) { [weak self] in self?.remake() }
    }

    /// Forms whose rows have other lines now, made again, the keyboard where it was in each.
    private func remake() {
        let ids = stale
        stale = []
        for id in ids {
            guard let old = forms.removeValue(forKey: .row(id)) as? LineForm<Row> else { continue }
            if let form = form(.row(id)) as? LineForm<Row>, let at = index(of: .row(id)) {
                _ = place(at)
                form.layoutSubtreeIfNeeded()
                form.takeOver(from: old)
            }
            old.removeFromSuperview()
        }
        keepingPlace { lay() }
        fill()
    }

    /// Lights what an agent changed for a moment, and says it.
    private func light(_ said: [Item: [CardStop: String]], _ before: [Row]) {
        for (item, form) in forms {
            guard let was = said[item] else { continue }
            form.light(Set(form.said.filter { !was.values.contains($0.value) }.keys))
        }
        let was = Dictionary(before.map { (model.id(of: $0), $0) }, uniquingKeysWith: { first, _ in first })
        let changed = rows.filter { was[model.id(of: $0)] != $0 && !model.isHeader($0) }
        if !changed.isEmpty { editor.announce(LinePageStyle.changed(changed.prefix(2).map { card(of: $0).header.name } + changed.dropFirst(2).map { _ in "" }, model.noun)) }
        unlighting?.cancel()
        unlighting = editor.scheduler.schedule(after: LinePageStyle.litTime) { [weak self] in self?.forms.values.forEach { $0.light([]) } }
    }

    // MARK: VoiceOver

    private var stands: [Item: LineRowElement] = [:]

    /// Every block, in order: its form, or, for one out of view, its name as a heading, which pressed goes to it.
    private func accessibleBlocks() -> [Any] {
        guard let window else { return [] }
        let (x, width) = column
        var now: [Item: LineRowElement] = [:]
        defer { stands = now }
        return blocks.compactMap { block -> Any? in
            if let form = forms[block.item] { return form }
            guard case .row(let id) = block.item, let row = row(id) else { return nil }
            let element = stands[block.item] ?? LineRowElement()
            now[block.item] = element
            element.setAccessibilityRole(LineCardStyle.headingRole)
            element.setAccessibilityParent(document)
            element.setAccessibilityLabel(card(of: row).header.name)
            element.setAccessibilityFrame(window.convertToScreen(document.convert(CGRect(x: x, y: block.y, width: width, height: block.height), to: nil)))
            element.press = { [weak self] in self?.focus(AnyHashable(id)) }
            return element
        }
    }

    // MARK: For tests

    func form(of item: Item) -> LineFormView? { forms[item] }
    var formCount: Int { forms.count }
    var scrollView: NSScrollView { scroll }
}

extension LinePageBody: PageBody {
    func reveal(_ part: AnyHashable) {
        guard let item = item(of: part), let at = index(of: item) else { return }
        scrollTo(blocks[at].anchor)
        fill()
        // The forms made on the way may have moved it.
        if let now = index(of: item) { scrollTo(blocks[now].anchor) }
        fill()
    }

    func focus(_ part: AnyHashable?) {
        if let part, let item = item(of: part), let at = index(of: item) {
            enter(at)
        } else if let at = index(of: .waiting) ?? blocks.firstIndex(where: { if case .row = $0.item { !$0.isHeader } else { false } }) ?? blocks.indices.first {
            enter(at)
        }
    }

    func mark(_ query: String) {
        self.query = query
        for form in forms.values { form.mark(query) }
    }

    var spot: PageSpot {
        guard let part = partAtTop, let item = item(of: part), let at = index(of: item) else { return PageSpot(part: nil, offset: top) }
        return PageSpot(part: part, offset: top - blocks[at].anchor)
    }

    func go(to spot: PageSpot) {
        guard let part = spot.part, let item = item(of: part), index(of: item) != nil else { return scrollTo(spot.part == nil ? spot.offset : 0) }
        reveal(part)
        if spot.offset != 0, let at = index(of: item) { scrollTo(blocks[at].anchor + spot.offset); fill() }
    }

    var keyboardEntry: NSView? {
        let item = focused ?? partAtTop.flatMap(item(of:)) ?? .waiting
        return (forms[item] ?? forms[.shape])?.firstResponderStop as? NSView
    }
}

/// The column the blocks are on: the hairlines between them, and what VoiceOver reads down it.
@MainActor
final class LinePageDocument: NSView {
    var children: (@MainActor () -> [Any])?
    private var lines: [CGFloat] = []
    private var column: (x: CGFloat, width: CGFloat) = (0, 0)

    override var isFlipped: Bool { true }

    func show(lines: [CGFloat], x: CGFloat, width: CGFloat) {
        guard lines != self.lines || column.x != x || column.width != width else { return }
        self.lines = lines
        column = (x, width)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        for y in lines where y >= dirtyRect.minY - 1 && y <= dirtyRect.maxY { CGRect(x: column.x, y: y, width: column.width, height: 1).fill() }
    }

    override func accessibilityChildren() -> [Any]? { children?() }
}
