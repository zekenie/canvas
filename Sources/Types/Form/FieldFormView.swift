import AppKit
import Canvas
import CanvasRPC
import Foundation
import Mentions
import TextEditing

// The form a card and the panel hold: one AppKit view that draws a `FieldSheet` and owns one text editor,
// which it moves over the cell with the caret. Every key of rows-and-cards is a text command AppKit already
// hands over (`FieldFormKeys.swift`), the writes are `FieldFormWrites.swift`'s, the drawing and the hit
// testing `FieldGridView.swift`'s. What a file does not hold (a blank line, half a pair) is a `FieldDraft`
// here, for each list or pairs level.

/// One level of what is shown: the root, and each row with more in it opened inside it (a card replaces the
/// sheet by the member's, with a line to go back; the panel nests, and has no levels).
struct FormLevel {
    var path: FieldPath
    var field: Resolved.Field
    var kind: FieldKind
    /// What the line above says it goes back to: `‹ shipping address`.
    var title: String
    /// The stop it was opened from, in the level above.
    var from: FieldStop?
    /// An either's branch the person picked.
    var branch: Int?
    /// The shape whose values the level is, when not the form's own: the arrow a row's card opened it from.
    var owner: ShapeID? = nil
}

@MainActor
public final class FieldFormView: NSView {
    public enum Closing: Equatable { case escaped, returned, tabbed(forward: Bool) }

    public let editor: CanvasEditor
    public let shape: ShapeID
    let root: FieldFormRoot
    let mode: FieldFormMode
    public internal(set) var isReadOnly: Bool
    public let presentation: FieldFormContext.Presentation
    let cardKey: AnyHashable?
    let checkSource: (@MainActor (AnyShapeRecord) -> FieldCheck)?

    /// The top level asks to close (the card; the panel's form never does): Esc, Return on a blank last line,
    /// Tab off the last stop and ⇧Tab off the first.
    public var onClose: (@MainActor (Closing) -> Void)?
    /// What it holds changed size: the panel's host sets its height.
    public var onResize: (@MainActor () -> Void)?
    /// Where a menu goes; nil: `NSMenu.popUp`. Tests note the menu.
    public var menuPresenter: (@MainActor (NSMenu, CGPoint) -> Void)?
    /// The field it is for is gone from its type, or its kind has no card now.
    public var onGone: (@MainActor () -> Void)?
    /// The shape became read-only under it.
    public var onReadOnly: (@MainActor () -> Void)?

    public internal(set) var sheet = FieldSheet()
    public var depth: Int { levels.count - 1 }
    public internal(set) var focus: FieldStop?
    /// The one text editor, over the focused text cell.
    public let cellEditor = FieldCellEditor()
    /// Whether the JSON editor is over a box: the focused `Other` field's, while it can be edited.
    public var isShowingJSONEditor: Bool { !jsonClip.isHidden }
    /// The one editor of the panel's JSON box, over the box of the focused `Other` field.
    public let jsonEditor = FieldJSONEditor()

    var levels: [FormLevel]
    var foldFields: [Resolved.Field] = []
    var drafts: [FieldPath: FieldDraft] = [:]
    var localOpen: [FieldPath: Bool] = [:]
    let scroll = NSScrollView()
    let grid: FieldGridView
    let header: FieldHeaderView
    let cellClip = NSScrollView()
    let jsonClip = NSScrollView()
    /// What is typed in a JSON box and not yet done, by the field's path; the paths whose draft is not JSON.
    var jsonDrafts: [FieldPath: String] = [:]
    public internal(set) var jsonErrors: Set<FieldPath> = []
    var jsonStop: FieldStop?
    /// The elements VoiceOver was given for the stops, kept so each is the same object from one query to the next.
    var stopElements: [FieldStop: CardStopElement] = [:]
    var jsonPath: FieldPath?
    var isLeavingJSON = false
    var metrics = FormMetrics()
    /// The cell the editor is over, and the path it told the check it is typing in.
    var editorStop: FieldStop?
    var typingPath: FieldPath?
    var isLoadingEditor = false
    var isRebuilding = false
    /// A pair renamed to a name another has: marked until the caret moves; nothing was written.
    var conflict: FieldStop?
    var choiceStop: FieldStop?
    /// A note cell's list is open over it: the notes it lists, its window and the cell. Nothing is written until a pick.
    var picking: (picker: any NotePicking, window: CaretListWindow, stop: FieldStop)?
    /// Makes the list of notes a note cell of `shape` finds one in; nil makes none, and a cell then opens no list.
    /// Whatever lists notes for a card sets it.
    var makePicker: (@MainActor (_ shape: ShapeID) -> (any NotePicking)?)?
    var preferredWidthKept: CGFloat?
    var nameColumnKept: CGFloat?
    var bookRevision = -1
    var checkRevision = -1
    /// The arrows a row's card shows a line of, and the notes at their other ends: a commit that names one reloads the form.
    public internal(set) var owners: Set<ShapeID> = []
    /// The shapes its values, and those of its lines' arrows, mention: a commit that renames one reloads the form, which says its name.
    var mentioned: Set<ShapeID> {
        var found: Set<ShapeID> = []
        for id in owners.union([shape]) { editor.shape(inFile: id)?[FieldValuesProperty.self]?.forEachNamedShape { found.insert($0) } }
        return found
    }
    /// Whose values the cell with the caret is, when not the shape's own (an arrow's).
    var typingOwner: ShapeID?
    /// The formula the keyboard is in, whose it is, and what the value held before: what one emptied and left goes back to.
    var formula: (owner: ShapeID, typing: FormulaCaret, before: HeldValue)?
    /// The value of the shape's own that is typed in, which keeps its row though it is emptied.
    var ownValue: OwnValueTyping?
    /// What the cell with the keyboard is, which it stays on as lines come and go around it.
    private var focusPlace: CellPlace?
    /// What the line that adds a value says is wrong with its name, until it is typed in again.
    var newValueProblem: String?

    public init(editor: CanvasEditor, shape: ShapeID, root: FieldFormRoot, mode: FieldFormMode, isReadOnly: Bool,
                presentation: FieldFormContext.Presentation, cardKey: AnyHashable? = nil,
                check: (@MainActor (AnyShapeRecord) -> FieldCheck)? = nil) {
        self.editor = editor
        self.shape = shape
        self.root = root
        self.mode = mode
        self.isReadOnly = isReadOnly
        self.presentation = presentation
        self.cardKey = cardKey
        self.checkSource = check
        switch root {
        case .field(let path, let field, let kind):
            levels = [FormLevel(path: path, field: field, kind: kind, title: FieldName.words(of: field.field))]
        case .fold(let fields), .shape(let fields):
            foldFields = fields
            let placeholder = Resolved.Field(field: ChainField(name: "", schema: .null), source: shape, introducedBy: shape)
            levels = [FormLevel(path: FieldPath(), field: placeholder, kind: .group, title: "")]
        case .relations(let relations):
            let placeholder = Resolved.Field(field: ChainField(name: "", schema: .null), source: relations.row.key.type, introducedBy: relations.row.key.type)
            levels = [FormLevel(path: FieldPath(), field: placeholder, kind: .group, title: "")]
        }
        grid = FieldGridView()
        header = FieldHeaderView()
        super.init(frame: NSRect(x: 0, y: 0, width: TypesStyle.formMinWidth, height: 100))
        grid.form = self
        header.form = self
        wantsLayer = false
        scroll.documentView = grid
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        addSubview(header)
        addSubview(scroll)
        cellClip.drawsBackground = false
        cellClip.hasVerticalScroller = false
        cellClip.hasHorizontalScroller = false
        cellClip.borderType = .noBorder
        cellClip.documentView = cellEditor
        cellClip.isHidden = true
        grid.addSubview(cellClip)
        jsonClip.drawsBackground = false
        jsonClip.hasVerticalScroller = true
        jsonClip.autohidesScrollers = true
        jsonClip.scrollerStyle = .overlay
        jsonClip.hasHorizontalScroller = false
        jsonClip.borderType = .noBorder
        jsonClip.documentView = jsonEditor
        jsonClip.isHidden = true
        grid.addSubview(jsonClip)
        jsonEditor.delegate = self
        jsonEditor.onCommit = { [weak self] in self?.commitJSON() }
        jsonEditor.onLeave = { [weak self] in self?.editorLeft() }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(linesScrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        cellEditor.delegate = self
        cellEditor.onLeave = { [weak self] in self?.editorLeft() }
        cellEditor.onCommit = { [weak self] in self?.finish() }
        if case .fold = root { levels[0].title = foldTitle() }
        editor.fieldCards?.follow(self)
        rebuild()
    }

    /// The lines scrolled: a table's names, which stay put above them, follow them sideways.
    @objc private func linesScrolled(_ notification: Notification) {
        header.needsDisplay = true
    }

    /// The panel's, and a test's: root `.field(context.path, context.field, context.kind)`, the key of
    /// `context.step` if it is `.card`.
    public convenience init(_ context: FieldFormContext, check: (@MainActor (AnyShapeRecord) -> FieldCheck)? = nil) {
        var key: AnyHashable?
        if case .card(let held) = context.step { key = held }
        self.init(editor: context.editor, shape: context.shape, root: .field(path: context.path, field: context.field, kind: context.kind), mode: context.mode,
                  isReadOnly: context.isReadOnly, presentation: context.presentation, cardKey: key, check: check)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }

    // MARK: What it is made from

    var level: FormLevel { levels[levels.count - 1] }
    /// A level of lines that are each a field's own, under no row of the shape's: a fold's, and the shape's (an arrow's card).
    var isFold: Bool {
        switch root {
        case .fold, .shape: true
        case .field, .relations: false
        }
    }
    var isShape: Bool { if case .shape = root { true } else { false } }
    var font: NSFont { presentation == .card ? TypesStyle.formCardFont : TypesStyle.formPanelFont }
    /// The row's card, when it is one.
    var relations: RelationCardRoot? { if case .relations(let root) = root { root } else { nil } }
    var types: [ShapeID] {
        if let relations { return [relations.row.key.type] }
        // A shape's card is its relationship types' fields, where it has any; a plain type beside them is not the relationship's.
        if isShape { return FieldCards.cardTypes(of: shape, in: editor) }
        return mode == .kinds ? [shape] : editor.document[shape]?[IsAProperty.self]?.map(\.shape) ?? []
    }

    /// Whose values a cell is: its arrow's on a line of a row's card, else the level's, else the form's shape's.
    func owner(of cell: FieldCell) -> ShapeID { cell.owner ?? level.owner ?? shape }

    /// What the check says of a shape (the form's own, or an arrow of a row's card), less the cell with the caret: it is not red
    /// while it is typed in.
    func effectiveCheck(of id: ShapeID? = nil) -> FieldCheck {
        let id = id ?? level.owner ?? shape
        guard let record = editor.shape(inFile: id) else { return .clean }
        let check = (id == shape ? checkSource?(record) : nil) ?? editor.fieldChecks?.check(of: record) ?? .clean
        guard let path = typingPath, (typingOwner ?? shape) == id else { return check }
        return check.leaving(out: path)
    }

    private func makeSheet() -> FieldSheet {
        guard let book = editor.fieldBook, let writer = editor.fieldWriter else { return FieldSheet() }
        let at = level.owner ?? shape
        let values = writer.values(of: at), check = effectiveCheck(of: at)
        let open = openNodes
        var made: FieldSheet
        if let relations, depth == 0 {
            made = relationSheet(relations, book: book)
        } else if isFold, depth == 0 {
            let says = mode == .values ? editor.shape(inFile: at).map { book.says(of: $0, fields: foldFields) } ?? [:] : [:]
            made = FieldSheets.foldSheet(foldFields, values: values, check: check, book: book, types: types, mode: mode, isReadOnly: isReadOnly, says: says,
                                         typing: typing(on: at), adds: isShape, refusal: newValueProblem)
        } else {
            let at = level
            made = FieldSheets.sheet(path: at.path, field: at.field, kind: at.kind, values: values, check: check, book: book, types: types, mode: mode,
                                     isReadOnly: isReadOnly, presentation: presentation, drafts: drafts, open: open,
                                     back: depth > 0 ? FieldWords.back(levels[depth - 1].title) : nil, branch: at.branch)
        }
        if let held = conflict, made.lines.indices.contains(held.line), made.lines[held.line].cells.indices.contains(held.column) {
            made.lines[held.line].cells[held.column].mark = .wrong
        }
        return made
    }

    /// The formula the keyboard is in, if it is this shape's.
    func typing(on owner: ShapeID) -> FormulaCaret? { formula?.owner == owner ? formula?.typing : nil }

    /// The panel's open nodes, kept for the session by shape and path (`FieldCards.panelOpen`).
    var openNodes: [FieldPath: Bool] {
        get { editor.fieldCards?.panelOpen[shape] ?? localOpen }
        set {
            if let cards = editor.fieldCards { cards.panelOpen[shape] = newValue } else { localOpen = newValue }
        }
    }

    /// What the line back from inside a fold says, as the fold's own row does (`RowList`): `from Person` when the type that
    /// brought every row is not on the shape's own list (`from 2 types` for several), else `+12 more`.
    private func foldTitle() -> String {
        let own = Set(types)
        guard !foldFields.isEmpty, foldFields.allSatisfy({ !own.contains($0.introducedBy) }) else { return FieldWords.more(foldFields.count) }
        var sources: [ShapeID] = []
        for field in foldFields where !sources.contains(field.introducedBy) { sources.append(field.introducedBy) }
        return sources.count == 1 ? FieldWords.from(chipName(sources[0]).text) : FieldWords.fromTypes(sources.count)
    }

    // MARK: Reloading

    /// Asks `FieldSheets` again for the level shown and draws it; the editor keeps its text unless its own
    /// cell's stored value changed under it.
    public func reload() {
        guard editor.document[shape] != nil, revalidate() else { return }
        reloadedAt = Reloaded(revision: editor.revision, book: editor.fieldBook?.revision ?? 0, checks: editor.fieldChecks?.revision ?? 0)
        reconcileDrafts()
        rebuild()
    }

    /// What `reload` last saw, so that a commit heard from two places (the service's, the relationship index's) reloads once.
    private struct Reloaded: Equatable { var revision: Int, book: Int, checks: Int }
    private var reloadedAt: Reloaded?

    /// A reload unless this form already reloaded for this commit, as the book and the check are now.
    func reloadOnce() {
        if reloadedAt == Reloaded(revision: editor.revision, book: editor.fieldBook?.revision ?? 0, checks: editor.fieldChecks?.revision ?? 0) { return }
        reload()
    }

    /// The panel's host: what it hands changed.
    public func update(_ context: FieldFormContext) {
        isReadOnly = context.isReadOnly
        levels[0].field = context.field
        levels[0].kind = context.kind
        reload()
    }

    /// A reload only if a type or the check moved since: what the service's turn-later pass asks.
    func reloadIfStale() {
        let book = editor.fieldBook?.revision ?? 0, checks = editor.fieldChecks?.revision ?? 0
        guard book != bookRevision || checks != checkRevision else { return }
        reload()
    }

    /// The field a level shows is still the type's, with a kind that has a form; else the levels above it, else
    /// gone (`onGone`, and false: there is nothing to show).
    private func revalidate() -> Bool {
        guard let book = editor.fieldBook else { return true }
        if !isReadOnly, editor.isReadOnly(shape), mode == .values {
            isReadOnly = true
            onReadOnly?()
        }
        if isFold {
            let given = book.fields(types: types)
            // A fold keeps the rows it hid that are still the types' or the shape's own; the shape's are all of them, as it has them now.
            var kept = isShape ? FieldCards.cardFields(of: shape, in: editor) : foldFields.compactMap { given.field(named: $0.field.name) ?? ownField($0.field.name) }
            if let ownValue, foldFields.contains(where: { $0.field.name == ownValue.key }) { kept = ownValue.among(kept) }
            if kept.isEmpty { onGone?() }
            foldFields = kept
        }
        if let relations {
            // The row is gone from the note (its types, the ends, the note itself): nothing is left to show.
            guard editor.document[shape] != nil, row(of: relations) != nil else {
                onGone?()
                return false
            }
        }
        let flat = isFold || relations != nil
        let starts = flat ? 1 : 0
        var keep = starts
        for place in starts..<levels.count {
            var held = levels[place]
            if flat && place == 0 { keep = place + 1; continue }
            guard let field = resolve(held.path, book: book) else { break }
            held.field = field
            held.kind = book.kind(of: field)
            levels[place] = held
            keep = place + 1
        }
        if keep == 0 {
            onGone?()
            return false
        }
        if keep < levels.count {
            levels.removeSubrange(keep...)
            focus = levels.last?.from
            focusPlace = nil
        }
        if !flat, !hasForm(levels[0].kind) { onGone?() }
        return true
    }

    /// The field a path names at a level, through the root field's own path: a type's, else the shape's own.
    func resolve(_ path: FieldPath, book: FieldBook) -> Resolved.Field? {
        if let given = book.field(at: path, types: types) { return given }
        if let held = ownField(path.field) { return book.field(at: path, from: held) }
        return book.field(at: path, of: level.owner ?? shape, types: types)
    }

    /// One of the shape's own values this form opened on, as it was then: nothing says what one is but what it holds, and a line
    /// emptied or half typed would make it another under the hand that types.
    private func ownField(_ name: String?) -> Resolved.Field? {
        switch root {
        case .field(_, let field, _): field.isOwn && field.field.name == name ? field : nil
        case .fold(let fields): fields.first { $0.isOwn && $0.field.name == name }
        case .shape, .relations: nil
        }
    }

    private func hasForm(_ kind: FieldKind) -> Bool {
        if presentation == .panel { return kind.hasMore || kind == .other }
        return mode == .kinds ? kind.opensOnType : kind.hasMore && kind != .other
    }

    /// Drafts follow what is stored: a list whose count differs is all stored again, pairs lose a gone key.
    private func reconcileDrafts() {
        guard let writer = editor.fieldWriter else { return }
        let values = writer.values(of: level.owner ?? shape)
        for path in Array(drafts.keys) {
            drafts[path]?.reconcile(with: values.value(at: path))
        }
    }

    func rebuild() {
        sheet = makeSheet()
        clearSizes()
        bookRevision = editor.fieldBook?.revision ?? 0
        checkRevision = editor.fieldChecks?.revision ?? 0
        if let held = focus, let now = stop(after: held) {
            // The caret goes on in its cell, wherever its line is now.
            if now != held, editorStop == held, place(of: now) == focusPlace { editorStop = now }
            focus = now
        }
        focusPlace = focus.flatMap(place(of:))
        metrics = computeMetrics(width: bounds.width > 0 ? bounds.width : preferredWidth())
        needsLayout = true
        layoutSubtreeIfNeeded()
        let typing = typingPath
        isRebuilding = true
        syncEditor()
        isRebuilding = false
        if typingPath != typing { refreshMarks() }
        grid.needsDisplay = true
        header.needsDisplay = true
        onResize?()
    }

    /// What tells a cell from the others wherever its line is: whose value it is, and whether it is the value, its formula or the line that
    /// adds one. Nil for a line of a list, which is known by its slot.
    private struct CellPlace: Equatable {
        enum Part { case value, formula, newValue }
        var owner: ShapeID
        var path: FieldPath
        var part: Part
    }

    private func place(of stop: FieldStop) -> CellPlace? {
        guard let held = line(at: stop), held.list == nil, let cell = cell(at: stop) else { return nil }
        let part: CellPlace.Part = switch cell.control {
        case .formula where held.cells.count == 1: .formula
        case .newValue: .newValue
        default: .value
        }
        return CellPlace(owner: owner(of: cell), path: cell.path, part: part)
    }

    /// Where the keyboard is after the lines changed: in the cell it was in, else at the stop it was at, else the nearest.
    private func stop(after held: FieldStop) -> FieldStop? {
        if let focusPlace, place(of: held) != focusPlace, let moved = sheet.stops.first(where: { place(of: $0) == focusPlace }) { return moved }
        return sheet.stops.contains(held) ? held : nearestStop(to: held)
    }

    /// Where a stop that is gone left the keyboard: its line's other stop, else the nearest line before it.
    private func nearestStop(to stop: FieldStop) -> FieldStop? {
        if let same = sheet.stops.first(where: { $0.line == stop.line }) { return same }
        return sheet.stops.last { $0.line <= stop.line } ?? sheet.stops.first
    }

    // MARK: Cells

    func cell(at stop: FieldStop) -> FieldCell? {
        guard sheet.lines.indices.contains(stop.line) else { return nil }
        let cells = sheet.lines[stop.line].cells
        return cells.indices.contains(stop.column) ? cells[stop.column] : stop.column == -1 ? cells.first : nil
    }

    func line(at stop: FieldStop) -> FieldLine? {
        sheet.lines.indices.contains(stop.line) ? sheet.lines[stop.line] : nil
    }

    func isTypedControl(_ control: FieldCell.Control) -> Bool {
        switch control {
        case .text, .oneOf, .formula, .newValue: true
        default: false
        }
    }

    /// What the stored value of a text cell is for the text in the editor, mention text in its stored form.
    func typedValue(_ text: String, for cell: FieldCell) -> JSONValue? {
        switch cell.control {
        // One of the shape's own is what it looks like, as in its row.
        case .text where cell.field.isOwn, .oneOf where cell.field.isOwn: FieldText.value(from: text)
        case .text(let kind): FieldText.value(from: text, as: kind)
        case .oneOf(let kinds): FieldText.value(from: text, asOneOf: kinds)
        default: nil
        }
    }

    // MARK: The editor

    /// Puts the editor over the focused text cell, or takes it away.
    func syncEditor() {
        // A note cell's list open: the editor stays over its cell, as a query.
        if let picking = picking {
            if focus == picking.stop, let cell = cell(at: picking.stop), case .note = cell.control, cell.isEditable, !isReadOnly {
                placeNoteEditor(at: picking.stop)
                return
            }
            endNotePicking()
        }
        if let stop = focus, let cell = cell(at: stop), case .json = cell.control, cell.isEditable, !isReadOnly {
            syncJSON()
            return
        }
        hideJSON()
        guard let stop = focus, let cell = cell(at: stop), isTypedControl(cell.control), cell.isEditable, !isReadOnly else {
            hideEditor()
            return
        }
        let rect = grid.cellRect(line: stop.line, column: stop.column)
        cellClip.frame = rect
        let inset = max((rect.height - font.boundingRectForFont.height) / 2, 0)
        cellEditor.textContainerInset = NSSize(width: 0, height: inset)
        cellEditor.minSize = rect.size
        if editorStop != stop || cellClip.isHidden {
            loadEditor(cell, at: stop)
            return
        }
        // Its text stays, unless its own cell's stored value was written by something else. A formula's line and the line that adds a
        // value hold no stored value: what is typed in them is their own.
        let text = cellEditor.mentionText, typed = typedValue(text.stored, for: cell)
        if typed != cell.value, !text.says(cell.typed), conflict != stop { setEditorText(cell.typed) }
        if cellEditor.frame.height != rect.height { cellEditor.frame.size.height = rect.height }
    }

    private func setEditorText(_ text: MentionText) {
        isLoadingEditor = true
        cellEditor.show(text)
        cellEditor.setSelectedRange(NSRange(location: (cellEditor.string as NSString).length, length: 0))
        isLoadingEditor = false
    }

    private func loadEditor(_ cell: FieldCell, at stop: FieldStop) {
        editorStop = stop
        isLoadingEditor = true
        cellEditor.font = font
        cellEditor.textColor = TypesStyle.formValueInk
        cellEditor.load(cell.typed, font: font, owner: owner(of: cell), mentions: editor.mentions, takesMentions: cell.takesMentions)
        let isFormula = cell.control.isFormula
        if isFormula, let key = cell.path.field, formula?.owner != owner(of: cell) || formula?.typing.key != key { holdFormula(key, of: owner(of: cell)) }
        // A formula's caret is at its end, a value's selects it whole.
        let length = (cellEditor.string as NSString).length
        cellEditor.setSelectedRange(NSRange(location: isFormula ? length : 0, length: isFormula ? 0 : length))
        cellEditor.frame = NSRect(origin: .zero, size: cellClip.frame.size)
        cellClip.isHidden = false
        isLoadingEditor = false
        // The editor goes from cell to cell, and the window clears a text's undo only when the keyboard changes hands.
        cellEditor.undoManager?.removeAllActions()
        typingPath = cell.path
        typingOwner = owner(of: cell)
        let current = showsCurrentCheck
        editor.fieldChecks?.typing = (owner(of: cell), cell.path)
        if let window, window.firstResponder !== cellEditor { window.makeFirstResponder(cellEditor) }
        if !isRebuilding { refreshMarks() }
        keepCheckCurrent(if: current)
    }

    func hideEditor() {
        let wasEditing = editorStop != nil
        editorStop = nil
        if window?.firstResponder === cellEditor { window?.makeFirstResponder(self) }
        cellClip.isHidden = true
        if wasEditing { stopTyping() }
    }

    /// The caret left the editor, for another stop or out of the form.
    private func editorLeft() {
        stopTyping()
        ownValue = nil
        if formula != nil {
            letGoOfFormula()
            // Once the keyboard is where it is going: the line may be going too.
            _ = editor.scheduler.schedule(after: .zero) { [weak self] in
                guard let self, formula == nil, self.window != nil else { return }
                reload()
            }
        }
    }

    /// Tells the check the caret is not in a cell any more, if this form told it that it was, and shows the
    /// cell as the check marks it.
    func stopTyping() {
        guard let path = typingPath else { return }
        let owner = typingOwner ?? shape
        typingPath = nil
        typingOwner = nil
        let current = showsCurrentCheck
        if let checks = editor.fieldChecks, let typing = checks.typing, typing.shape == owner, typing.path == path { checks.typing = nil }
        if !isRebuilding { refreshMarks() }
        keepCheckCurrent(if: current)
    }

    /// Whether the marks drawn are the check's latest. Asked before this form moves the caret the check keeps (it
    /// draws that for itself), so the pass a turn later does not take the form apart for a move it already shows.
    public var showsCurrentCheck: Bool { checkRevision == (editor.fieldChecks?.revision ?? 0) }

    func keepCheckCurrent(if current: Bool) {
        if current { checkRevision = editor.fieldChecks?.revision ?? 0 }
    }

    /// The check's marks again, with no layout: the cell with the caret came or went.
    func refreshMarks() {
        sheet = makeSheet()
        grid.needsDisplay = true
        needsDisplay = true
    }

    /// The form is going: the check is told, the editor stands down.
    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil, window != nil {
            endNotePicking()
            editorStop = nil
            jsonStop = nil
            stopTyping()
        }
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        if let stop = focus, let cell = cell(at: stop), isTypedControl(cell.control) || cell.control == .json { editorStop = nil; jsonStop = nil; syncEditor() }
        else if focus != nil { window?.makeFirstResponder(self) }
    }

    // MARK: Focus

    /// The keyboard goes to the first stop: a text cell gets the caret with its text selected.
    public func focusFirst() {
        focus(sheet.stops.first)
    }

    /// Moves the keyboard to a stop (nil: to the form itself, no stop).
    public func focus(_ stop: FieldStop?) {
        var stop = stop
        if let held = stop, !sheet.stops.contains(held) { return }
        stop = leavingTyped(for: stop)
        if let picking = picking, stop != picking.stop { endNotePicking() }
        let old = focus
        focus = stop
        focusPlace = stop.flatMap(place(of:))
        syncEditor()
        // The keyboard is where the focus is, if it was somewhere else (a click on a control beside the form, and back).
        if let window {
            if editorStop != nil, window.firstResponder !== cellEditor {
                window.makeFirstResponder(cellEditor)
            } else if jsonStop != nil, window.firstResponder !== jsonEditor {
                window.makeFirstResponder(jsonEditor)
            }
        }
        if stop != nil, editorStop == nil, jsonStop == nil, let window, window.firstResponder !== self { window.makeFirstResponder(self) }
        if let stop { scrollToVisible(stop) }
        grid.needsDisplay = true
        needsDisplay = true
        announceFocus(from: old)
    }

    /// The keyboard goes from the value or the formula it is in to `stop`: a value of the shape's own that was emptied, and a formula that says
    /// nothing, have no line from here on. Where `stop` is then.
    private func leavingTyped(for stop: FieldStop?) -> FieldStop? {
        let next = stop.flatMap(place(of:))
        let leavesValue = ownValue.map { next != CellPlace(owner: $0.shape, path: FieldPath(field: $0.key), part: .value) } ?? false
        let leavesFormula = formula.map { held in next.map { $0.owner != held.owner || $0.path != FieldPath(field: held.typing.key) || cell(at: stop!)?.control.isFormula != true } ?? true } ?? false
        guard leavesValue || leavesFormula else { return stop }
        if leavesValue { ownValue = nil }
        if leavesFormula { letGoOfFormula() }
        // The editor stands down first, so that the lines made again don't find it over a cell that is gone.
        editorStop = nil
        focus = nil
        focusPlace = nil
        reload()
        guard let next else { return stop.flatMap { sheet.stops.contains($0) ? $0 : nearestStop(to: $0) } }
        return sheet.stops.first { place(of: $0) == next } ?? stop.flatMap(nearestStop)
    }

    /// The keyboard is in a formula: what its value holds now is what it goes back to when the formula is emptied and left.
    func holdFormula(_ key: String, of owner: ShapeID, isBegun: Bool = false) {
        sealStep()
        formula = (owner, FormulaCaret(key: key, isBegun: isBegun), editor.fieldWriter?.held(key, of: owner) ?? HeldValue())
    }

    func letGoOfFormula() {
        if formula != nil { sealStep() }
        formula = nil
    }

    /// A value and its formula are typed in steps of their own, but in a card whose writes are all one.
    private func sealStep() {
        if case .ownRun = step { editor.undoHistory.seal() }
    }

    /// Scrolls the grid so the stop is in view, under what stays put.
    func scrollToVisible(_ stop: FieldStop) {
        guard stop.line >= 0, sheet.lines.indices.contains(stop.line) else { return }
        grid.scrollToVisible(grid.lineRect(stop.line))
    }

    /// Where a stop is, in the form's coordinates (the grid's, scrolled and offset).
    public func rect(of stop: FieldStop) -> CGRect {
        if stop.line < 0 { return header.branchRect(stop.column).offsetBy(dx: header.frame.minX, dy: header.frame.minY) }
        let inGrid = stop.column == -1 ? grid.lineRect(stop.line) : grid.cellRect(line: stop.line, column: stop.column)
        return grid.convert(inGrid, to: self)
    }
}
