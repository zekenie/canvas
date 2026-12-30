import Canvas
import CoreGraphics
import Observation
import Selection
import SwiftUI

/// One row of the table of contents, with the rows nested under it.
@MainActor
public struct ContentsEntry: Identifiable {
    public let id: ShapeID
    public var kind: ShapeKind { row.record.kind }
    /// The row, when it's a plain `ContentsLabel` (as most are); nil for any other view.
    public var label: ContentsLabel? { row.label }
    /// The kind's symbol (`registry.label(of:)`), which a `ContentsLabel` without its own shows.
    public var symbol: String { row.symbol }
    /// What the kind is called (`registry.label(of:)`): what VoiceOver says of the row after its
    /// name ("Checkout, Note").
    public var kindName: String { row.kindName }
    /// What the row is called to assistive apps, where its own words aren't at hand (its disclosure
    /// triangle): its text, else what its kind is called.
    public var spokenName: String {
        let text = label?.text ?? ""
        return text.isEmpty ? kindName : text
    }
    /// The dots at the row's trailing end (`ContentsMarks`), in contribution order.
    public var marks: [ContentsMark] { row.marks }
    /// The rows nested under this one, in document order (the list shows them front to back); nil
    /// when there are none, so the list shows no disclosure triangle.
    public internal(set) var children: [ContentsEntry]?
    /// The board this row's shape owns (a `BoardOwning` kind's, not kept aside), whose rows the list
    /// nests under this one's, before `children`: that board's `ContentsState.outline(of:)`, read only
    /// once the row is expanded. Nil for a shape that owns none. The board may have no shapes yet.
    public var nestedBoard: BoardID? { row.ownsBoard ? BoardID(owner: id) : nil }
    /// Whether the row starts expanded: a container's (`registry.isContainer`), whose nested rows
    /// are what it holds, on the board shown, as the canvas shows them inside it; every other row
    /// starts collapsed (the arrows that start from a shape, a subboard's board). What the person
    /// turns its disclosure triangle to holds after that (`ContentsState.isExpanded(_:)`).
    public var startsExpanded: Bool { row.startsExpanded }
    /// The section its kind's rows gather in at each level (`ContentsSections`), nil for none: the
    /// list shows the row under the section's row, after the level's other rows. Where the row is
    /// listed, and what's nested under it, are as for any row.
    public var section: ContentsSection? { row.section }
    /// The shape's row, as its kind made it for the shape as listed, with its marks: the same
    /// object until the shape changes other than by moving, or its marks change.
    var row: ShapeRow

    init(row: ShapeRow, children: [ContentsEntry]?) {
        id = row.id
        self.row = row
        self.children = children
    }
}

/// A shape's row as its kind made it for one version of the shape, with its marks and what places
/// it in the list. Made again only when the shape changes other than by moving (a row says what a
/// shape is, never where it is), copied with its new marks when they change while the shape
/// doesn't, and shared by every listing that lists it.
@MainActor
final class ShapeRow {
    /// The shape as it is: as the row was made, or moved since (`follow(_:)`).
    private(set) var record: AnyShapeRecord
    /// Whether the kind lists the shape (`when`).
    let isListed: Bool
    /// The shape the row nests under, listed or not: the one its kind names (`nestedUnder`), else
    /// the container it's in, as the core goes by it (`registry.container(of:in:)`).
    let parent: ShapeID?
    let view: AnyView
    let label: ContentsLabel?
    let symbol: String
    let kindName: String
    let marks: [ContentsMark]
    /// Where the shape is in the stack, which orders rows among their siblings. Every shape in a
    /// document has a key.
    let key: StackingKey
    /// Whether the shape owns a board the editor can show wherever it shows the shape's own
    /// (`registry.ownsShowableBoard`): that board's rows nest under its row.
    let ownsBoard: Bool
    /// Whether the row starts expanded: a container's (`registry.isContainer`) that owns no board,
    /// whose nested rows are of what it holds on the board shown.
    let startsExpanded: Bool
    /// The section its kind's rows gather in (`ContentsSections`).
    let section: ContentsSection?

    init(record: AnyShapeRecord, isListed: Bool, parent: ShapeID?, ownsBoard: Bool, startsExpanded: Bool, section: ContentsSection?,
         row: ResolvedRow, symbol: String, kindName: String, marks: [ContentsMark]) {
        self.record = record
        self.isListed = isListed
        self.parent = parent
        self.ownsBoard = ownsBoard
        self.startsExpanded = startsExpanded
        self.section = section
        view = row.view
        label = row.label
        self.symbol = symbol
        self.kindName = kindName
        self.marks = marks
        key = record.stackingKey!
    }

    /// `row` made again (`resolved`, nil to keep its view) with other marks, for a shape whose row or
    /// marks changed while it didn't.
    init(_ row: ShapeRow, resolved: ResolvedRow?, marks: [ContentsMark]) {
        record = row.record
        isListed = row.isListed
        parent = row.parent
        ownsBoard = row.ownsBoard
        startsExpanded = row.startsExpanded
        section = row.section
        if let resolved {
            view = resolved.view
            label = resolved.label
        } else {
            view = row.view
            label = row.label
        }
        symbol = row.symbol
        kindName = row.kindName
        self.marks = marks
        key = row.key
    }

    /// The shape only moved (`ChangeSet.moved`): the row, which says what it is and not where, stays
    /// the same object, so no list redraws it, and holds the shape as it is now.
    func follow(_ moved: AnyShapeRecord) { record = moved }

    var id: ShapeID { record.id }
}

/// Per editor (so per window): what the table of contents lists, and each shape's row, made again
/// only when that shape changes other than by moving. What a commit changed is all a read after it
/// redoes: the rows of the shapes its change set names, and where those nest, but for those it only
/// moved (a drag's every event, a container carrying what it holds), whose rows stay and whose
/// marks are read again; and the rows and marks of the shapes whose rows and marks it may change
/// though it doesn't change them (`affected`). It lists the board shown; the rows and the listing of
/// every row of the boards shown last are kept for going back to them, and taken back while those
/// boards are as they were left (`BoardStash`). What changed on other boards meanwhile is handed to
/// `affected` on going back (as `ChangeSet.elsewhere`), so a row that reads a shape on another board
/// that was renamed or deleted since is made again. Which rows are expanded is kept too, by shape,
/// whatever's listed (`isExpanded(_:)`).
@MainActor
@Observable
public final class ContentsState {
    /// What's kept of a board that isn't shown: its rows, the listing of all of them, which rows to
    /// make again and whose marks to read again, and the editor's revision as it was left.
    private struct Kept {
        let rows: [ShapeID: ShapeRow]
        let remakes: Set<ShapeID>
        let remarks: Set<ShapeID>
        let board: ContentsListing?
        let revision: Int
    }

    /// What's kept of a board's outline (`outline(of:)`): its rows, as listed, and the revisions
    /// they're up to date with.
    private struct Outline {
        /// The board's (`file.revision(of:)`), as its rows were made.
        let revision: Int
        /// The editor's, as its rows that read more than their shapes were last made.
        var heard: Int
        var rows: [ShapeID: ShapeRow]
        var entries: [ContentsEntry]
        /// Which rows these are: new each time they change, so a list showing them knows when to
        /// read them again (`outlineRows(of:)`).
        var version: Int
    }

    /// How a kind's shapes get their rows.
    private struct KindRows {
        let contribution: ContentsContribution?
        /// What its rows are called (`ContentsTitles`): the kind's own name for them, else every kind's.
        let title: ContentsTitles.Contribution?
        /// What marks its rows (`ContentsMarks`): the kind's own, then every kind's.
        let marks: [ContentsMarkContribution]
        /// The section its rows gather in (`ContentsSections`).
        let section: ContentsSection?
        /// The kind's label and symbol (`registry.label(of:)`), a dashed square for a kind without one.
        let name: String
        let symbol: String

        /// Whether its rows read more than their shapes, so a commit may change them without
        /// changing their shapes (`affected`).
        var readsOtherShapes: Bool { contribution?.affected != nil }
    }

    @ObservationIgnored unowned let editor: CanvasEditor
    /// Each kind's, found once: the registry is frozen.
    @ObservationIgnored private var kinds: [ShapeKind: KindRows] = [:]
    /// Each shape's row, made when the listing first takes the shape in, and again after it changes.
    @ObservationIgnored private var rows: [ShapeID: ShapeRow] = [:]
    /// Shapes whose rows are kept but whose marks may have changed (only shapes with a row here):
    /// the next read of each reads its marks again, and keeps the row object unless they changed.
    @ObservationIgnored private var remarks: Set<ShapeID> = []
    /// Shapes whose rows are kept but read more than their shapes, which a commit may have changed
    /// (only shapes with a row here): the next read of each makes its row again, and keeps the row
    /// object unless its label changed.
    @ObservationIgnored private var remakes: Set<ShapeID> = []
    /// What's listed of the board shown: kept, and brought up to date as it's read.
    @ObservationIgnored private var board: ContentsListing?
    /// The commit heard whose rows' and marks' `affected` haven't been asked yet: they're asked once every
    /// service has it (`noteAffectedIfDue`), since what they read is other services'.
    @ObservationIgnored private var toNote: ChangeSet?
    /// What the rows' and the marks' contributors say a commit affects besides the shapes it
    /// changes (`affected`).
    @ObservationIgnored private let rowAffected: [@MainActor (ChangeSet, ContentsContext) -> Set<ShapeID>]
    @ObservationIgnored private let markAffected: [@MainActor (ChangeSet, ContentsContext) -> Set<ShapeID>]
    /// What a plugin calls the board listed (`ContentsHeadings`), if one does.
    @ObservationIgnored private let namedHeading: ContentsHeadings.Contribution?
    /// The boards shown last, as they were left.
    @ObservationIgnored private var kept = BoardStash<Kept>()
    /// While boards are kept and some rows or marks read more than their shapes: the editor's
    /// revision as each shape was last touched on the board shown or elsewhere since the board kept
    /// longest was left. Going back to a board, those touched after it was left are what changed
    /// away from it.
    @ObservationIgnored private var touchedAway: [ShapeID: Int] = [:]
    /// The editor's revision as each board kept was left.
    @ObservationIgnored private var leftAt: [BoardID: Int] = [:]
    /// What changed on other boards while the board shown was away, still to hand the rows' and
    /// the marks' `affected` (on the next read, once every service has followed the switch).
    @ObservationIgnored private var missed: Set<ShapeID> = []
    /// The shape the pointer on its row hovered, until it leaves the row: all a row's leaving
    /// lets go of.
    @ObservationIgnored private var rowHover: ShapeID?
    /// The shape of a row of another board (nested under its owner's) the pointer is on, which it set
    /// as `editor.hoveredElsewhere`: all that row's leaving lets go of, never one another plugin set.
    @ObservationIgnored private var rowHoverElsewhere: ShapeID?
    /// The boards whose outlines have been read (`outline(of:)`), while they're on the path.
    @ObservationIgnored private var outlines: [BoardID: Outline] = [:]
    /// The lines of what's on the boards asked about (`lines(of:most:)`).
    @ObservationIgnored var keptLines: [BoardID: KeptLines] = [:]
    /// The editor's revision as of the last commit whose change set this service has heard, and as
    /// of the last that did more than move shapes: what the rows of an outline that read more than
    /// their shapes may have changed with (a move names nothing anew: a drag's every event).
    @ObservationIgnored private var changesHeard: Int
    @ObservationIgnored private var lastBeyondMoves: Int
    /// The rows whose disclosure triangle the person turned from how it starts
    /// (`ContentsEntry.startsExpanded`): observed per row, through `isExpanded(_:)`.
    @ObservationIgnored private var turned: Set<ShapeID> = []
    /// The sections the person opened, each at its level (a section starts closed): observed per
    /// section, through `isExpanded(_:)`.
    @ObservationIgnored private var openSections: Set<ContentsSectionKey> = []
    /// Where each section comes among a level's (`ContentsSections`' order: plugin order).
    @ObservationIgnored private let sectionRanks: [ContentsSection: Int]
    /// The lists showing the rows, told of each row turned wherever it was turned (spring-loading,
    /// a headless turn), so each opens or closes it.
    @ObservationIgnored private var turnWatchers: [WeakTurnWatcher] = []
    /// How many outlines' rows have been made or made again, for each one's `version`.
    @ObservationIgnored private var outlinesMade = 0
    /// Moves with each change that may change other boards or their rows: a commit that did more than
    /// move shapes on the board shown, the shapes' tints, another board shown or a file put in place.
    /// A list follows the boards open under its rows only when it moved, so a drag's every event costs
    /// it none of them.
    @ObservationIgnored private(set) var boardsMayHaveChanged = 0
    /// The shapes commits only moved since the rows were last read (`ChangeSet.moved`), whose rows,
    /// if kept, stay: the next read has them hold their shapes as they are, and reads their marks
    /// again (`followMoves`). So a drag's every event costs the table of contents one set's upkeep,
    /// whatever it carries (a frame and all it holds), and the rest only once something reads them.
    @ObservationIgnored private var movedSinceRead: Set<ShapeID> = []
    /// Where a drag over the rows points (`point(_:opening:)`), observed per row (`dropZone(for:)`).
    @ObservationIgnored var pointedDrop: ContentsDropTarget?
    /// The closed row a drag rests on, which opens unless it moves off first.
    @ObservationIgnored var springing: (entry: ContentsEntry, task: ScheduledTask)?
    /// What a drag of a selected row takes, as of the editor's revision, the selection's and how often
    /// a row was turned (`dragged(from:)`): the table asks every dragged row, so it's worked out once.
    @ObservationIgnored var selectionDrag: (revision: Int, selectionRevision: Int, turns: Int, shapes: [ShapeID])?
    /// Whether a drop at a target was taken, for the drag and the editor's revision it was asked at: a
    /// drag asks again on every move of the pointer over a row.
    @ObservationIgnored var admitted: (drag: Int, revision: Int, target: ContentsDropTarget, answer: Bool)?
    /// How many times a row's disclosure triangle has been turned.
    @ObservationIgnored private(set) var turns = 0
    /// The list's outline, which takes the keyboard when the window gives the sidebar the keyboard
    /// (`HostSidebar.keyboardEntry`): the last list made, while it's around.
    @ObservationIgnored weak var keyboardEntry: NSView?
    /// The walk by keys under way: where it began (`editor.navigationStart`), the one step back it is,
    /// and the selection its last key made (`editor.selectionRevision`), which the next key goes on from.
    @ObservationIgnored private var walk: (start: NavigationStart, selection: Int)?
    /// How many times a service has said rows changed outside a commit (`contentsDidChange(for:)`):
    /// read by `entries`, so whoever reads the list reads again.
    private var outsideChanges = 0
    #if DEBUG
    /// How many times the list has asked a row for its view (debug builds only), so tests can hold
    /// a change to redrawing the rows it changes.
    @ObservationIgnored public var rowsRedrawn = 0
    /// How many rows have been made (debug builds only): a kind asked for a shape's row. Going back
    /// to a board as it was left makes none.
    @ObservationIgnored public var rowsMade = 0
    /// How many times the list has shown a row it holds over its top afresh (debug builds only): a
    /// row comes to be held, or its shape changes while it is; a scroll under it shows none.
    @ObservationIgnored public var heldRowsShown = 0
    #endif

    init(editor: CanvasEditor) {
        self.editor = editor
        changesHeard = editor.revision
        lastBeyondMoves = editor.revision
        rowAffected = editor.registry.contributions(to: ContentsRows.self).compactMap(\.value.affected)
        markAffected = editor.registry.contributions(to: ContentsMarks.self).compactMap(\.value.affected)
        namedHeading = editor.registry.contributions(to: ContentsHeadings.self).first?.value
        var ranks: [ContentsSection: Int] = [:]
        for contribution in editor.registry.contributions(to: ContentsSections.self) where ranks[contribution.value] == nil {
            ranks[contribution.value] = ranks.count
        }
        sectionRanks = ranks
    }

    // MARK: What's listed

    /// What the header calls the board listed: what a plugin says (`registrar.contentsHeading`), else
    /// "Board". Whoever reads it observes what the plugin's heading reads.
    public var heading: ContentsHeading { namedHeading?(editor) ?? ContentsHeading(ContentsStyle.heading) }

    /// The top-level rows in document order (back to front, as the core keeps shapes), each with the
    /// rows nested under it; the list shows every level the other way round, front to back, as a
    /// layers list does, so its top row is the shape painted over the rest (`ContentsList`). Every
    /// shape of the board shown that its kind lists has a row, whatever is selected: the list shows
    /// the selection on its rows. A row nests under the shape its kind names (`nestedUnder`) when that
    /// shape has a row too, unless that would make a loop: then the later shape stays at the top. Kept
    /// from one read to the next, so a read after a commit costs what the commit changed.
    public var entries: [ContentsEntry] {
        _ = outsideChanges
        // Ties whoever reads the list to every commit, as reading the document would.
        _ = editor.revision
        noteAffectedIfDue()
        followMoves()
        catchUpAway()
        keepUp()
        return board!.entries
    }

    /// Brings the listing up to date with what the commits since changed, or lists the board from
    /// scratch (none yet, or one listing again is quicker for): a new listing, which the list shows
    /// whole, where one brought up to date it follows row by row.
    private func keepUp() {
        if var kept = board {
            board = nil                 // so updating it doesn't copy it
            if kept.update(row: row(of:)) {
                board = kept
                return
            }
        }
        board = ContentsListing(shapes: editor.document.shapes.map(\.id), row: row(of:))
    }

    /// The shapes of `ids` still in the document, back to front.
    func inDocumentOrder(_ ids: Set<ShapeID>) -> [ShapeID] {
        let document = editor.document
        return ids.compactMap { id in document.index(of: id).map { (id, $0) } }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// What the last commit heard affected beyond what it touched, as the rows' and marks' contributors say,
    /// noted once: when every service has it (`documentDidSettle`), or first, when the list is read after.
    private func noteAffectedIfDue() {
        guard let changes = toNote else { return }
        toNote = nil
        noteAffected(by: changes)
    }

    /// After going back to a board: the rows and marks that read what changed on other boards
    /// while it wasn't shown (`affected`, given those shapes as `elsewhere`) are made and read again.
    private func catchUpAway() {
        guard !missed.isEmpty else { return }
        let changes = ChangeSet(elsewhere: missed)
        missed = []
        noteAffected(by: changes)
    }

    // MARK: Selecting

    /// What selecting rows does (a click, ⌘- and ⇧-clicks, the arrow keys): selects their shapes,
    /// in document order, and brings them into view, zoomed to fit (no closer than 120%; Selection's
    /// `editor.reveal`), as going somewhere does (Selection's `editor.navigate`: one step back, however
    /// near the shapes are, as an outline's pick is a place in VS Code's history; a walk by keys,
    /// `byKey`, is one step, from where it began, `navigate(from:)`). Selecting what's already selected
    /// moves nothing. A row of a board nested under its owner's (`nestedBoard`) is of a shape on another
    /// board, so selecting it goes there, as following a link does (Selection's `editor.goTo`: its
    /// board shown and it selected, one step back), and leaves the rest of the rows selected behind;
    /// but only when such rows are all a selection adds: a ⇧-click whose range passes over an open
    /// board's rows selects the board shown's rows in it, and no others.
    public func select(_ ids: Set<ShapeID>, byKey: Bool = false) {
        let away = elsewhere(ids)
        if !away.isEmpty, ids.subtracting(editor.selectedShapeIDs).isSubset(of: away) { return editor.goTo(Self.boardFirst(away, in: editor.file)) }
        let ordered = inDocumentOrder(ids)
        let isNew = Set(ordered) != Set(editor.selectedShapeIDs)
        let pick = {
            self.editor.selectedShapeIDs = ordered
            if isNew { self.editor.reveal(self.editor.selectedShapeIDs) }
        }
        // A walk by keys is one step, back to where it began, as Find's stepping is: a row a key at a time
        // would bury that place under every row walked. A key goes on from the last key's selection.
        guard byKey else {
            walk = nil
            return editor.navigate(pick)
        }
        guard let start = walk.flatMap({ $0.selection == editor.selectionRevision ? $0.start : nil }) ?? editor.navigationStart else { return pick() }
        editor.navigate(from: start, pick)
        walk = (start: start, selection: editor.selectionRevision)
    }

    /// A double-click on a row: what one on its shape does on the canvas (Selection's `editor.doubleClick`): goes where its kind's
    /// goes (a reference's original, from a row of a nested board too), else the row's primary action, `open`.
    public func doubleClick(_ id: ShapeID) {
        guard editor.goesByDoubleClick(id) else { return open([id]) }
        if elsewhere([id]).isEmpty, editor.selectedShapeIDs != [id] { select([id]) }
        editor.doubleClick(id)
    }

    /// A row's primary action (Return on it, or a double-click on one that goes nowhere): opens its shape as Return on the
    /// canvas does (Selection's `editor.open`: entering the board it owns, editing it, whatever its
    /// kind opens to), selecting it first if it isn't the only shape selected. Does nothing for
    /// several rows, or a shape that can't be opened (`editor.canOpen`).
    public func open(_ ids: Set<ShapeID>) {
        guard ids.count == 1, let id = ids.first else { return }
        // A row of a nested board: going to its shape and opening it there, one step back.
        guard elsewhere(ids).isEmpty else { return editor.goInto(id) }
        guard editor.canOpen(id) else { return }
        if editor.selectedShapeIDs != [id] { select(ids) }
        editor.open(id)
    }

    /// Those of `ids` on a board of the file other than the one shown (rows of a board nested under
    /// its owner's), in the order the list nests them, so which board several go to (the first's) is
    /// the one listed first, whatever a set's order.
    private func elsewhere(_ ids: Set<ShapeID>) -> [ShapeID] {
        let file = editor.file, board = editor.board
        return ids.filter { file.board(containing: $0).map { $0 != board } ?? false }
            .map { ($0, Self.place(of: $0, in: file)) }
            .sorted { $0.1.lexicographicallyPrecedes($1.1) }.map(\.0)
    }

    /// `ids` (as the list orders them) with those on the board of the first in document order first,
    /// then the rest: `goTo` goes to the first's board and selects them there in that order.
    private static func boardFirst(_ ids: [ShapeID], in file: CanvasFile) -> [ShapeID] {
        guard let first = ids.first, let board = file.board(containing: first) else { return ids }
        let document = file[board]
        let there = ids.filter { document[$0] != nil }.sorted { (document.index(of: $0) ?? 0) < (document.index(of: $1) ?? 0) }
        return there + ids.filter { document[$0] == nil }
    }

    /// Where a shape is listed when every board's rows are under their owner's: its owners' places in
    /// the stack, the outermost first, then its own, each counted from the top (the list goes front to
    /// back). Compared, places order shapes as the list does.
    private static func place(of id: ShapeID, in file: CanvasFile) -> [Int] {
        var place: [Int] = [], current = id, met: Set<ShapeID> = []
        while met.insert(current).inserted, let board = file.board(containing: current), let index = file[board].index(of: current) {
            place.append(file[board].shapes.count - 1 - index)
            guard let owner = board.owner else { break }
            current = owner
        }
        return place.reversed()
    }

    // MARK: Hovering

    /// The pointer is on the shape's row (and, called again as it moves there, still is): the
    /// shape is hovered (`editor.hovered`), as though the pointer were on it on the canvas. A shape
    /// on another board (a row of a board nested under its owner's) isn't: the canvas doesn't show
    /// it, so `editor.hovered` stays as it is, and the shape is `editor.hoveredElsewhere` instead.
    public func hover(_ id: ShapeID) {
        if editor.document[id] != nil {
            rowHover = id
            editor.hovered = id
        } else if editor.file.board(containing: id) != nil {
            rowHoverElsewhere = id
            editor.hoveredElsewhere = id
        }
    }

    /// The pointer left the shape's row, or the row went away: the shape isn't hovered any more,
    /// if the pointer on the row hovered it (or `editor.hoveredElsewhere`, if the canvas doesn't
    /// show it). Leaves any other hover: another row's, or one the canvas or another plugin set
    /// (the pointer on a shape there, while the rows are replaced under it).
    public func endHover(_ id: ShapeID) {
        if rowHoverElsewhere == id {
            rowHoverElsewhere = nil
            if editor.hoveredElsewhere == id { editor.hoveredElsewhere = nil }
        }
        guard rowHover == id else { return }
        rowHover = nil
        if editor.hovered == id { editor.hovered = nil }
    }

    /// Whether the shape's row shows as hovered: its shape is hovered, whether the pointer is on the
    /// row or on the shape on the canvas, and isn't selected (as the canvas outlines the hover only
    /// on an unselected shape). Observing it hears only this shape's hover change, and the selection
    /// only while the shape is hovered, so the hover moving down the list redraws the row it leaves
    /// and the row it reaches, not every row.
    public func isHovered(_ id: ShapeID) -> Bool { editor.isHovered(id) && !editor.isSelected(id) }

    // MARK: Expanding

    /// Whether the row shows the rows nested under it: as it starts (`startsExpanded`: a container's
    /// expanded, every other row collapsed) until the person turns its disclosure triangle, then as
    /// they left it, kept by shape for the editor's life, whatever's listed, so a row stays as it
    /// was through the list's rows replaced, or another board shown and back. Observing it
    /// hears only this row's turning, so turning one redraws that row and its own rows alone.
    public func isExpanded(_ entry: ContentsEntry) -> Bool {
        access(keyPath: \.[turned: entry.id])
        return entry.startsExpanded != turned.contains(entry.id)
    }

    /// The person turned the row's disclosure triangle (a click on it, → or ← in the list).
    public func setExpanded(_ entry: ContentsEntry, _ isExpanded: Bool) {
        guard isExpanded != (entry.startsExpanded != turned.contains(entry.id)) else { return }
        withMutation(keyPath: \.[turned: entry.id]) {
            if isExpanded == entry.startsExpanded { turned.remove(entry.id) } else { turned.insert(entry.id) }
        }
        turns += 1
        turnWatchers.removeAll { $0.watcher == nil }
        for watcher in turnWatchers { watcher.watcher?.rowTurned(entry.id) }
    }

    /// Tells `watcher` of each row turned from here on, for as long as it's around.
    func watchTurns(_ watcher: some ContentsTurnWatcher) {
        turnWatchers.removeAll { $0.watcher == nil || $0.watcher === watcher }
        turnWatchers.append(WeakTurnWatcher(watcher: watcher))
    }

    /// Whether a section's row shows the rows gathered in it at its level (`ContentsSections`): closed
    /// until the person opens it, then as they left it, kept by section and level for the editor's
    /// life, whatever's listed, as a row's disclosure is. Observing it hears only this section's
    /// turning.
    public func isExpanded(_ section: ContentsSectionKey) -> Bool {
        access(keyPath: \.[open: section])
        return openSections.contains(section)
    }

    /// The person opened or closed a section's row (a click on its triangle, → or ←, Return on it).
    public func setExpanded(_ section: ContentsSectionKey, _ isExpanded: Bool) {
        guard isExpanded != openSections.contains(section) else { return }
        withMutation(keyPath: \.[open: section]) {
            if isExpanded { openSections.insert(section) } else { openSections.remove(section) }
        }
        turns += 1
        turnWatchers.removeAll { $0.watcher == nil }
        for watcher in turnWatchers { watcher.watcher?.sectionTurned(section) }
    }

    /// Whether the board shown's row of a shape shows in the list as it's listed now: listed, every
    /// row it's nested under open, and the section it and each of those is gathered in. A dragged
    /// selected row takes only the selected rows that show, as the list's table drags only those.
    func showsRow(of id: ShapeID) -> Bool {
        guard let listing = board else { return true }
        guard listing.lists(id) else { return false }
        var current = id, steps = 0
        while true {
            let parent = listing.parent(of: current)
            if let section = listing.row(of: current)?.section,
               !openSections.contains(ContentsSectionKey(section, at: parent.map { .under($0) } ?? .top(editor.board))) { return false }
            guard let parent, steps <= rows.count else { return true }
            guard let row = rows[parent], row.startsExpanded != turned.contains(parent) else { return false }
            current = parent
            steps += 1
        }
    }

    /// Only a key: one key path per shape, under which Observation keeps the observers of each row's
    /// disclosure apart.
    private subscript(turned id: ShapeID) -> Bool { turned.contains(id) }

    /// Only a key, as `turned` is: one key path per section at its level.
    private subscript(open section: ContentsSectionKey) -> Bool { openSections.contains(section) }

    // MARK: Sections

    /// A level's rows as listed (back to front) as the list shows them, front to back: the rows in no
    /// section, then each section with its rows (`ContentsSections`), in the sections' order. A pass
    /// over the level; the rows as they are without a section declared.
    func gathered(_ level: [ContentsEntry]) -> ContentsGathering {
        var gathering = ContentsGathering()
        guard !sectionRanks.isEmpty else {
            gathering.rows = level.reversed()
            return gathering
        }
        var sections: [ContentsSection: [ContentsEntry]] = [:]
        for entry in level.reversed() {
            if let section = entry.section { sections[section, default: []].append(entry) } else { gathering.rows.append(entry) }
        }
        gathering.sections = sections.map { ContentsGathering.Section(section: $0.key, rank: rank(of: $0.key), rows: $0.value) }
            .sorted { $0.rank < $1.rank }
        return gathering
    }

    /// Where a section comes among a level's.
    func rank(of section: ContentsSection) -> Int { sectionRanks[section] ?? sectionRanks.count }

    // MARK: Another board

    /// A board's rows as the table of contents lists every shape of it, whether it's shown or not:
    /// what a view of a board of the file lists, the one shown or another (the path's crumb menus,
    /// each its crumb's board; the rows of a board nested under its owner's, `nestedBoard`). The rows
    /// are those `entries` would list there, less their marks, which are the
    /// board shown's (validation checks only it). Made on the first read, and kept while the board is
    /// as it was (its revision) and, once another board is shown, on the path to it; a read after a
    /// commit that did more than move shapes makes again the rows that read more than their shapes
    /// (`affected`, whose answers are the board shown's, can't say which), and keeps each unless its
    /// label changed. Reading it ties the reader to every commit, as `entries` does.
    public func outline(of board: BoardID) -> [ContentsEntry] {
        let revision = editor.file.revision(of: board), now = editor.revision
        guard var kept = outlines.removeValue(forKey: board), kept.revision == revision else {
            let made = makeOutline(of: board, revision: revision, at: now)
            outlines[board] = made
            return made.entries
        }
        if kept.heard != now {
            if mayHaveRenamed(since: kept.heard), remakeRowsReadingOthers(in: &kept.rows) {
                let rows = kept.rows
                kept.entries = ContentsListing(shapes: editor.contents(of: board).shapes.map(\.id)) { rows[$0] }.entries
                outlinesMade += 1
                kept.version = outlinesMade
            }
            kept.heard = now
        }
        outlines[board] = kept
        return kept.entries
    }

    /// Whether a row that reads more than its shape may say something else than at the editor's revision
    /// `heard`: a commit since did more than move shapes, or is one this service hasn't heard yet (read by a
    /// service that hears first).
    func mayHaveRenamed(since heard: Int) -> Bool { lastBeyondMoves > heard || changesHeard != editor.revision }

    /// A board's outline (`outline(of:)`), and which rows these are: a list showing them reads them
    /// again when the version changes, and does nothing when it doesn't.
    func outlineRows(of board: BoardID) -> (entries: [ContentsEntry], version: Int) {
        let entries = outline(of: board)
        return (entries, outlines[board]?.version ?? 0)
    }

    /// The board a row opens onto (`nestedBoard`), while it has shapes: nil for one with none, so its
    /// row shows no disclosure triangle. O(1): its rows are read only once the row is expanded
    /// (`outline(of:)`).
    func boardToOpen(under entry: ContentsEntry) -> BoardID? {
        guard let board = entry.nestedBoard, !editor.contents(of: board).shapes.isEmpty else { return nil }
        return board
    }

    /// Every row of `board`, listed as `outline(of:)` lists them.
    private func makeOutline(of board: BoardID, revision: Int, at now: Int) -> Outline {
        let document = editor.contents(of: board)
        var rows: [ShapeID: ShapeRow] = [:]
        rows.reserveCapacity(document.shapes.count)
        let listing = ContentsListing(shapes: document.shapes.map(\.id)) { id in
            guard let record = document[id] else { return nil }
            let made = makeRow(of: record, in: document, marked: false)
            rows[id] = made
            return made
        }
        outlinesMade += 1
        return Outline(revision: revision, heard: now, rows: rows, entries: listing.entries, version: outlinesMade)
    }

    /// Makes again the rows of kinds whose rows read more than their shapes: whether any label changed.
    private func remakeRowsReadingOthers(in rows: inout [ShapeID: ShapeRow]) -> Bool {
        guard !rowAffected.isEmpty else { return false }
        var changed = false
        for (id, made) in rows {
            let kind = kindRows(made.record.kind)
            guard kind.readsOtherShapes else { continue }
            let row = resolvedRow(of: made.record, kind: kind)
            if let label = row.label, let old = made.label, label.showsSame(as: old) { continue }
            rows[id] = ShapeRow(made, resolved: row, marks: [])
            changed = true
        }
        return changed
    }

    // MARK: The list's reads

    /// Which listing `entries` returned last (`ContentsListing.serial`): another is shown whole.
    var listedSerial: Int? { board?.serial }

    /// How many updates have changed the listing `entries` returned last, so a list reads again.
    var listedVersion: Int { board?.version ?? 0 }

    /// What the updates of the listing `entries` returned last changed since `taker` took them, for it
    /// to follow row by row; nil when it should show the listing whole (another took them since).
    func takeListedChanges(by taker: AnyObject) -> ContentsListingChanges? {
        board?.takeChanges(by: ObjectIdentifier(taker))
    }

    /// The shape's row as the listing `entries` returned last lists it, nested rows and all.
    func listedEntry(_ id: ShapeID) -> ContentsEntry? { board?.entry(of: id) }

    /// The shape's row as that listing lists it.
    func listedRow(_ id: ShapeID) -> ShapeRow? { board?.row(of: id) }

    /// The shape whose row the shape's row is nested under in that listing: nil at the top; and
    /// whether it's listed at all.
    func listedPlace(of id: ShapeID) -> (isListed: Bool, parent: ShapeID?) {
        guard let listing = board, listing.lists(id) else { return (false, nil) }
        return (true, listing.parent(of: id))
    }

    /// The rows nested under the shape's in that listing (nil: its top-level rows), back to front.
    func listedChildren(of id: ShapeID?) -> [ContentsEntry] { board?.children(of: id) ?? [] }

    // MARK: Rows

    /// The shape's row: its kind's, else its kind's label; called what `ContentsTitles` names it, if
    /// it's a `ContentsLabel`; with its marks. Made again after the shape changes other than by moving;
    /// made again when a commit may change it without changing the shape (`affected`), and kept
    /// unless its label changed; and copied with new marks when a commit changes them without
    /// changing the shape, or moves it; nil once it's gone. A shape the board keeps aside isn't
    /// listed, whatever its kind: nothing on the canvas sees it.
    private func row(of id: ShapeID) -> ShapeRow? {
        if let made = rows[id] {
            let remake = remakes.remove(id) != nil, remark = remarks.remove(id) != nil
            guard remake || remark else { return made }
            let kind = kindRows(made.record.kind)
            var remade: ResolvedRow?
            if remake {
                let row = resolvedRow(of: made.record, kind: kind)
                let isSame = if let label = row.label, let old = made.label { label.showsSame(as: old) } else { false }
                if !isSame { remade = row }
            }
            let marks = remark ? marks(of: made.record, isListed: made.isListed, kind: kind) : made.marks
            guard remade != nil || marks != made.marks else { return made }
            let replaced = ShapeRow(made, resolved: remade, marks: marks)
            rows[id] = replaced
            return replaced
        }
        let document = editor.document
        guard let record = document[id] else { return nil }
        let made = makeRow(of: record, in: document, marked: true)
        rows[id] = made
        return made
    }

    /// A shape of `document`'s row as its kind makes it, with its marks when `marked` (the board
    /// shown's rows are). It nests under the shape its kind names (`nestedUnder`), else under the
    /// container it's in: read from its record, as the core goes by it (a container the board keeps
    /// aside, or of a kind that holds nothing here, holds nothing). O(1) more than its row.
    private func makeRow(of record: AnyShapeRecord, in document: CanvasDocument, marked: Bool) -> ShapeRow {
        let kind = kindRows(record.kind), registry = editor.registry
        let isListed = lists(record)
        let ownsBoard = registry.ownsShowableBoard(record)
        #if DEBUG
        rowsMade += 1
        #endif
        return ShapeRow(record: record, isListed: isListed,
                        parent: parent(of: record, in: document),
                        ownsBoard: ownsBoard, startsExpanded: !ownsBoard && registry.isContainer(record), section: kind.section,
                        row: resolvedRow(of: record, kind: kind), symbol: kind.symbol, kindName: kind.name,
                        marks: marked ? marks(of: record, isListed: isListed, kind: kind) : [])
    }

    /// The shape's row as its kind makes it, else its kind's label, called what `ContentsTitles`
    /// names it if it's a `ContentsLabel`. A kind whose rows another plugin names has its label as a
    /// placeholder, dimmed until the shape is named, as an untitled note's is: twenty unnamed
    /// shapes of a kind don't read as named after it. A kind nobody names (an arrow) has its label at
    /// full strength: it's all such a shape is called.
    private func resolvedRow(of record: AnyShapeRecord, kind: KindRows) -> ResolvedRow {
        let fallback = kind.title == nil ? ContentsLabel(kind.name) : ContentsLabel("", placeholder: kind.name)
        let row = kind.contribution?.row?(record, ContentsContext(editor: editor)) ?? ResolvedRow(fallback)
        if let label = row.label, let title = kind.title?(record), !title.allSatisfy(\.isWhitespace) {
            return ResolvedRow(label.retitled(title))
        }
        return row
    }

    /// What the list calls a shape, wherever it is in the file: its row's text as its kind makes it
    /// and `ContentsTitles` names it (a title, else what the kind shows for a shape with none: a
    /// note's text, a placeholder), nil for a kind whose row is no `ContentsLabel` or says
    /// nothing. For a plugin that lists shapes of any board elsewhere and calls them as the list does
    /// (Neighbors' lists in the panel). Made for the call: no row is kept, and none is counted as
    /// made.
    public func name(of record: AnyShapeRecord) -> String? {
        guard let label = resolvedRow(of: record, kind: kindRows(record.kind)).label else { return nil }
        let text = label.text
        return text.isEmpty ? nil : text
    }

    // MARK: What a shape's line is made of (`lines(of:most:)`)

    /// The shape's line as its row says it; a row that is no `ContentsLabel` says its kind's name.
    func rowLine(of record: AnyShapeRecord) -> ContentsLine {
        let kind = kindRows(record.kind)
        return ContentsLine(resolvedRow(of: record, kind: kind).label ?? ContentsLabel(kind.name))
    }

    func symbol(of kind: ShapeKind) -> String { kindRows(kind).symbol }
    func name(of kind: ShapeKind) -> String { kindRows(kind).name }
    func section(of kind: ShapeKind) -> ContentsSection? { kindRows(kind).section }
    func readsOtherShapes(_ kind: ShapeKind) -> Bool { kindRows(kind).readsOtherShapes }

    /// Whether the list lists a shape, and the shape its row goes under, listed or not.
    func lists(_ record: AnyShapeRecord) -> Bool { !record.isOpaque && (kindRows(record.kind).contribution?.isListed(record) ?? true) }
    func parent(of record: AnyShapeRecord, in document: CanvasDocument) -> ShapeID? {
        kindNestingParent(of: record) ?? editor.registry.container(of: record, in: document)
    }

    /// The marks of a shape's row: none for a shape that isn't listed.
    private func marks(of record: AnyShapeRecord, isListed: Bool, kind: KindRows) -> [ContentsMark] {
        guard isListed, !kind.marks.isEmpty else { return [] }
        let context = ContentsContext(editor: editor)
        return kind.marks.compactMap { $0.mark(record, context) }
    }

    /// The shape a kind nests its shape's row under (`nestedUnder`), if it names one: where a row is
    /// that isn't where its shape is stacked (a pin, under what it's pinned to).
    func kindNestingParent(of record: AnyShapeRecord) -> ShapeID? {
        kindRows(record.kind).contribution?.parent?(record, ContentsContext(editor: editor))
    }

    private func kindRows(_ kind: ShapeKind) -> KindRows {
        if let found = kinds[kind] { return found }
        let registry = editor.registry
        let label = registry.label(of: kind)
        let found = KindRows(contribution: registry.contributions(to: ContentsRows.self, for: kind).first,
                             title: registry.contributions(to: ContentsTitles.self, for: kind).first,
                             marks: registry.contributions(to: ContentsMarks.self, for: kind),
                             section: registry.contributions(to: ContentsSections.self, for: kind).first,
                             name: label.name, symbol: label.systemImage ?? ContentsSymbolKey.defaultValue)
        kinds[kind] = found
        return found
    }
}

extension ContentsState {
    /// What these shapes' rows show, or where they nest, changed other than through the document (a
    /// service's answer arrived): their rows are made again on the next read, and the list reads again.
    func forget(_ ids: Set<ShapeID>) {
        for id in ids {
            rows[id] = nil
            remakes.remove(id)
            remarks.remove(id)
        }
        note(ids)
        outsideChanges += 1
    }
}

extension ContentsState: EditorService {
    /// The file's colors changed, and a row's symbol is in the color its shape has: every row, the
    /// boards kept and the outlines of others are made again as they are read, a row a shape's color
    /// is read for (`ContentsContext.color(of:)`) or a shape it stands for. Rare, and lazy: the next
    /// read makes the rows it shows.
    public func shapeTintsDidChange(in editor: CanvasEditor) {
        kept.removeAll()
        touchedAway = [:]
        outlines = [:]
        keptLines = [:]
        boardsMayHaveChanged += 1
        forget(Set(rows.keys))
    }

    /// Forgets the rows of the shapes the commit touched, for the next read to make again and
    /// place, but for those it only moved (`ChangeSet.moved`: a drag's every event, a container
    /// carrying all it holds), whose rows say what they are and not where, so they stay, noted for
    /// the next read to follow them (`followMoves`); and notes the shapes whose rows or marks it may
    /// change though it doesn't touch them (as the rows' and the marks' contributors say), for the
    /// next read to make their rows again or read their marks again. The listing notes them all.
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        changesHeard = editor.revision
        if !changes.onlyMoves {
            lastBeyondMoves = editor.revision
            boardsMayHaveChanged += 1
        }
        let moved = changes.moved
        let forgotten: Set<ShapeID>
        if moved.isEmpty {
            forgotten = changes.shapeIDs
        } else {
            movedSinceRead.formUnion(moved)
            let onlyMoved = changes.added.isEmpty && changes.removed.isEmpty && changes.changed.count == moved.count
            forgotten = onlyMoved ? [] : changes.shapeIDs.subtracting(moved)
        }
        for id in forgotten {
            rows[id] = nil
            remakes.remove(id)
            remarks.remove(id)
        }
        note(forgotten)
        guard readsOtherShapes else { return }
        if !kept.boards.isEmpty {
            for id in changes.shapeIDs { touchedAway[id] = editor.revision }
            for id in changes.elsewhere { touchedAway[id] = editor.revision }
        }
        toNote = changes
    }

    /// What the commit affected beyond what it touched, asked of the rows' and marks' contributors now that
    /// every service has it.
    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        noteAffectedIfDue()
    }

    /// Whether some row or mark reads more than its shape (`affected`).
    private var readsOtherShapes: Bool { !rowAffected.isEmpty || !markAffected.isEmpty }

    /// The shapes commits only moved since the rows were last read, as the rows are read (or kept
    /// for going back to their board): each kept row stays, the same object, holding its shape as it
    /// is now, since a row says what a shape is, never where (its kind's row, `when`, `nestedUnder`,
    /// its name; and its container, which a move never changes); and those listed with marks have
    /// their marks read again, since a mark from a service may follow where a shape is (a
    /// validation rule that doesn't ignore moves), the listing noting them. A row made
    /// again since, or gone, needs nothing.
    private func followMoves() {
        guard !movedSinceRead.isEmpty else { return }
        let document = editor.document
        var marked: Set<ShapeID> = []
        for id in movedSinceRead {
            guard let row = rows[id], let record = document[id] else { continue }
            row.follow(record)
            if row.isListed, !kindRows(record.kind).marks.isEmpty { marked.insert(id) }
        }
        movedSinceRead = []
        remarks.formUnion(marked)
        note(marked)
    }

    /// Notes the shapes whose rows or marks `changes` may change though it doesn't touch them (as
    /// the rows' and the marks' contributors say), for the next read to make their rows again or
    /// read their marks again.
    private func noteAffected(by changes: ChangeSet) {
        // A shape without a kept row gets its row and marks when its row is made.
        let context = ContentsContext(editor: editor)
        if !rowAffected.isEmpty {
            let remade = rowAffected.reduce(into: Set<ShapeID>()) { $0.formUnion($1(changes, context)) }
                .filter { id in rows[id].map { kindRows($0.record.kind).readsOtherShapes } ?? false }
            remakes.formUnion(remade)
            note(remade)
        }
        if !markAffected.isEmpty {
            let remarked = markAffected.reduce(into: Set<ShapeID>()) { $0.formUnion($1(changes, context)) }.filter { rows[$0] != nil }
            remarks.formUnion(remarked)
            note(remarked)
        }
    }

    /// Keeps the board left's rows, and its listing of every row, for going back to it.
    public func boardWillChange(from old: BoardID, to new: BoardID, in editor: CanvasEditor) {
        guard old != new else { return }            // a file put in place over the board shown
        noteAffectedIfDue()
        followMoves()
        catchUpAway()
        kept.keep(Kept(rows: rows, remakes: remakes, remarks: remarks, board: board, revision: editor.revision), for: old, in: editor)
        leftAt[old] = editor.revision
    }

    /// Lists the board shown: what was kept of it, if it's as it was left (and, when some rows read
    /// other shapes, no file was put in place since), else nothing yet (the next read makes its rows).
    public func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        // A file put in place says nothing of what it changed on the boards kept, so rows that
        // read other boards can't tell what they missed: they're made again.
        if change.isFileReplaced, readsOtherShapes {
            kept.removeAll()
            touchedAway = [:]
        }
        let taken = kept.take(for: change.to, in: editor)
        movedSinceRead = []                 // the board left's, followed as it was kept
        rows = taken?.rows ?? [:]
        remakes = taken?.remakes ?? []
        remarks = taken?.remarks ?? []
        board = taken?.board
        rowHover = nil                  // the board left's, whose hovers Selection let go of
        rowHoverElsewhere = nil
        if pointedDrop != nil || springing != nil { point(nil) }
        toNote = nil
        missed = []
        if let taken, readsOtherShapes {
            missed = Set(touchedAway.lazy.filter { $0.value > taken.revision }.map(\.key))
        }
        forgetTouchedAway()
        let path = Set(editor.boardPath)
        outlines = outlines.filter { path.contains($0.key) }
        // A switch names nothing anew; a file put in place with it may have renamed anything.
        changesHeard = editor.revision
        if change.isFileReplaced {
            lastBeyondMoves = editor.revision
            keptLines = [:]
        }
        boardsMayHaveChanged += 1
    }

    /// Keeps what was touched away only as far back as the board kept longest ago was left.
    private func forgetTouchedAway() {
        let boards = kept.boards
        leftAt = leftAt.filter { boards.contains($0.key) }
        guard !touchedAway.isEmpty else { return }
        guard let oldest = leftAt.values.min() else { return touchedAway = [:] }
        touchedAway = touchedAway.filter { $0.value > oldest }
    }

    /// Tells the listing to look at these shapes' rows again on its next read.
    private func note(_ ids: Set<ShapeID>) {
        guard !ids.isEmpty else { return }
        board?.pending.formUnion(ids)
    }
}

/// What hears of each row and section turned (`ContentsState.setExpanded`): a list showing the rows.
@MainActor
protocol ContentsTurnWatcher: AnyObject {
    func rowTurned(_ id: ShapeID)
    func sectionTurned(_ section: ContentsSectionKey)
}

/// A level of the list's rows as it shows them, front to back: those in no section, then each
/// section's (`ContentsSections`), in the sections' order (`ContentsState.gathered(_:)`).
struct ContentsGathering {
    struct Section {
        let section: ContentsSection
        let rank: Int
        var rows: [ContentsEntry]
    }

    var rows: [ContentsEntry] = []
    var sections: [Section] = []

    /// `other` after this, as one level: its rows after these, and each of its sections' rows after
    /// those this has of the section (a board's rows under its owner's, then those nested under the
    /// owner where it is).
    mutating func append(_ other: ContentsGathering) {
        rows += other.rows
        for section in other.sections {
            if let index = sections.firstIndex(where: { $0.section == section.section }) {
                sections[index].rows += section.rows
            } else {
                sections.insert(section, at: sections.firstIndex { $0.rank > section.rank } ?? sections.count)
            }
        }
    }
}

/// A list told of turns, held weakly: the state is the editor's, and outlives the list.
@MainActor
private struct WeakTurnWatcher {
    weak var watcher: (any ContentsTurnWatcher)?
}

extension CanvasEditor {
    /// The table of contents' state; nil without TableOfContentsPlugin.
    public var tableOfContents: ContentsState? { service(ContentsState.self) }

    /// What these shapes' rows show, or where they nest, changed other than through a commit (what a
    /// service lends a row, `ContentsContext.service`, or `nestedUnder` reads: its answer arrived):
    /// their rows are made again, and the list redrawn, as `adornmentsDidChange(for:)` does for
    /// adornments; and their lines where another shape draws them (`contentsLinesDidChange(for:)`), whichever
    /// board they're on. No row is for a shape not on the board shown.
    public func contentsDidChange(for ids: Set<ShapeID>) {
        tableOfContents?.forget(ids)
        contentsLinesDidChange(for: ids)
    }
}
