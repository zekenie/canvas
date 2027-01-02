import CoreGraphics
import Geometry

/// The only way to change a document: `editor.transact { tx in ... }`. Everything in one
/// transaction commits together, into the undo step it's part of (`UndoHistory`: every commit from
/// a press to its release is one step, and so is every commit while a shape is being edited).
///
/// A board must always save, so a shape's frame stays finite: a shape inserted with a frame that
/// isn't (a NaN, an infinity) isn't inserted, and a change that would make one so is dropped.
///
/// A read-only shape (`registrar.readOnlyShapes`: a locked one) that was in the document before the
/// transaction isn't changed, restacked, moved or deleted by it, unless the change leaves it no
/// longer read-only (unlocking it), or it comes from outside the file and the rule is for such shapes
/// alone (`CanvasEditor.fromOutside(_:)`). Whatever the transaction was asked to do to it is dropped, the
/// rest of the transaction stands, and once it's done services hear which shapes it refused
/// (`EditorService.didRefuseChanges`). What a deletion does to keep the board whole goes through,
/// read-only or not: its `willDelete` handlers' changes (a shape's dependents going with it), and
/// shapes letting go of what's deleted (`ShapeReferencing`).
///
/// A transaction is on one board of the file, the one the editor shows (`board`), and changes that
/// board's shapes. Five things reach other boards: deleting a shape takes the board it owns with it,
/// and every board under that (`ChangeSet.boardsRemoved`); shapes on any board can be deleted
/// (`delete(_:on:)`), with their handlers and the same cascade; a shape can go in with its board and the
/// boards under it (`insert(_:contents:)`, a paste; `ChangeSet.boardsAdded`); and shapes can move onto
/// any other board of the file (`move(_:to:)`, or `move(_:toBoardOwnedBy:)` onto the board a shape on
/// this one owns; `boardsAdded`, or `boardsChanged` if the board held shapes already, as the root
/// does), to be moved there (`translate(_:by:on:)`) and put down there by the in-or-out rule
/// (`settle(_:on:)`); and a shape on any board can be changed (`update(_:on:_:)`), in the same commit,
/// so the same undo step. `contents(of:)` is any board as the transaction leaves it. A shape whose
/// board, or a board under it, holds a shape held whole (a locked one) isn't deleted, as the Finder won't trash a
/// folder holding a locked file. Shape ids are unique across the file: a shape inserted can't have
/// the id of one on any board.
///
/// Containers (`ShapeContaining`: a frame) hold shapes on their board (`AnyShapeRecord.container`):
/// what a container holds moves with it (`translate`) and is restacked with it, read-only or not,
/// paints above it, and is read-only while it is (a shape in a read-only container changes not at
/// all, and nothing joins or leaves one); deleting a container lets go of what it holds into its own
/// container. `setContainer` puts a shape in one, and `settle` keeps what's put down from sitting
/// across a container's edge (Settling.swift). A place may refuse what comes into it from somewhere
/// else, by a plugin's judge (`registrar.admission`, Admission.swift), as a read-only container does.
///
/// A board is read-only while the shape that owns it is (a locked subboard, one in a locked frame,
/// one on a read-only board: `isBoardReadOnly`, the editor's rule), as a container is: every shape
/// that was on it before the transaction is held as a read-only one is, its own lock included, and
/// nothing goes on it (an insert, a move onto it), which services hear as its owner refused.
///
/// A shape can become another kind under its id (`turn`), so whatever binds or names it goes on
/// doing so.
///
/// The file's own values (`FileProperty`) are read and written here too (`fileValue`,
/// `setFileValue`), whatever board the transaction is on: they are the file's, so no board's lock
/// holds them, and they commit with the rest, in the same undo step (but for one Undo leaves alone, `FileProperty.isUndone`).
@MainActor
public struct Transaction {
    /// Names the step "Add <tool label>" for the kind `record` landed as, when settling made it another than it was put down as
    /// (a placement whose kind is open: a double-click's).
    mutating func nameStepForLanding(of id: ShapeID, putDownAs kind: ShapeKind, tools: [ToolDescriptor]) {
        guard let landed = document[id]?.kind, landed != kind,
              let label = tools.first(where: { $0.id == ToolID(placing: landed) })?.label else { return }
        stepName = "Add \(label)"
    }
    public private(set) var document: CanvasDocument
    /// The board `document` is: the one the editor shows.
    public let board: BoardID
    /// Whether the board can't change: the shape that owns it can't (a rule says so of it, or of a
    /// container it's in), or the board that one's on can't, up to the root (`editor.isBoardReadOnly`
    /// on the board shown). Every shape that was on it before the transaction is held as a read-only
    /// one is (`isReadOnly(_:)`), and nothing goes on it: an insert is dropped, and services hear the
    /// board's owner refused, as a read-only container is when a shape would join it.
    public let isBoardReadOnly: Bool
    /// Whether what this transaction writes may reach the board the editor shows: false in a step on a board that
    /// is not shown (`transact(on:)`), and in what it does on other boards, since a commit that reached the board
    /// shown from there is dropped whole (`CanvasEditor.transact(on:)`). A `willDelete` handler that would write
    /// there must leave that part out when this is false (the core does not do it for the handler), or the whole step is lost.
    public internal(set) var mayReachBoardShown = true
    /// The board the editor shows, in a step on another board (`transact(on:)`): nil in a step on the board shown.
    /// `mayWrite(on:)` asks it.
    public internal(set) var boardShown: BoardID?
    /// Whether this transaction may write on `other`: false for the board the editor shows, from a step on another board
    /// (`mayReachBoardShown`), where a write would drop the whole commit. A writer that reaches shapes on boards it was not
    /// given (`removeParts` and `moveParts` through pills, a `partsMoved` handler) leaves that board's shapes as they are
    /// when this is false.
    public func mayWrite(on other: BoardID) -> Bool { mayReachBoardShown || other != boardShown }
    let registry: Registry
    let camera: Camera
    let keys: StackingKeyGenerator
    /// The rest of the file, read from the editor as it is.
    let file: FileAccess
    /// What the editor lays shapes out with, which `shapes` reads this transaction's file through;
    /// nil where there is no editor to ask (`discardKeptAside`).
    let layout: LayoutSource?
    /// The board as it was when the transaction began: what `makeRoom()` measures a shape's growth from.
    let startDocument: CanvasDocument
    /// For each shape `makeRoom()` has measured, its frame at rest then and the box origin it had: what a later
    /// `makeRoom()` in the same transaction measures growth from, so room is made once for each growth.
    var roomBaselines: [ShapeID: (origin: CGPoint, frame: CGRect)] = [:]
    /// What `makeRoom()` moved so far, by how far (world units): the shapes it pushed, not what they carried.
    public internal(set) var madeRoom: [ShapeID: CGPoint] = [:]
    /// The shapes this step widened to fit what they say, that `makeRoom()` counts a width gained by (`widenedByWords(_:)`);
    /// it takes each as it measures it.
    var widenedToFit: Set<ShapeID> = []
    /// Whether `makeRoom()` makes room at all: off for a body that put every shape where it goes (a program's draw:
    /// `canvas apply` and the digest, whose plan lays each shape out at the size it will have), and for a gesture's steps, which make
    /// it once as it ends (a resize's: `restedAs`).
    public var makesRoom = true
    /// The kinds `makeRoom()` makes room for: those that make room as they grow, and for an agent's step (`byAgent`) the ones that
    /// do when written (`MakesRoomWhenWritten`).
    public var roomMakingKinds: Set<ShapeKind> { byAgent ? registry.writtenRoomMakingKinds : registry.roomMakingKinds }
    /// The shapes a transaction that made this one over another board moved or settled there, before: put where that step
    /// meant, as the shapes this one moved are (`makeRoom()` grows nothing it placed).
    var placedElsewhere: Set<ShapeID> = []
    /// The shapes the body placed against what grew already, laid out as it will be (`canvas draw` places `below "orders"`
    /// under the table's new bottom): `makeRoom()` moves one only by what pushed the shape above it, never again by that
    /// shape's own growth, so the gap the body left is kept.
    public var placedAgainstGrowth: Set<ShapeID> = []

    /// States that this step widens `id` to fit what it says (a line typed that reads longer, a method given its arguments), as
    /// opposed to a width a person gives it with a handle or a key: only the first makes room to its right as it goes
    /// (`makeRoom()`), the second moves no neighbor. Said before the write, which may be on another board.
    public mutating func widenedByWords(_ id: ShapeID) {
        widenedToFit.insert(id)
    }

    /// The shapes this step has make room whatever their kind (`makesRoom(for:)`).
    var roomAsked: Set<ShapeID> = []

    /// States that `id` makes room below it where this step leaves it taller, though shapes of its kind don't by themselves
    /// (`MakesRoomAsItGrows`): one that became another kind, and is as tall as that is now (the GitHub kit's field, once it's a stack's card).
    public mutating func makesRoom(for id: ShapeID) {
        roomAsked.insert(id)
    }

    /// The shapes this step gives a size (`givesSize(_:)`), which no line they come into changes.
    var sizesGiven: Set<ShapeID> = []

    /// States that this step gives `id` its size, as written (a script's `size:`): a line it comes into leaves it that size, where its
    /// kind would have been another there (`FitsLines`). A size a shape had before needs no saying: its kind tells one somebody chose.
    public mutating func givesSize(_ id: ShapeID) {
        sizesGiven.insert(id)
    }

    /// Widens `id`, a shape of the file on any board, to read whole what it holds (`ReadsWhole`) where it's narrower, in this step,
    /// and says it did so (`widenedByWords(_:)`), so room is made beside it: what every write of a shape's rows does that may change
    /// how wide they read. No wider than `most` says of the box (by default, no limit). Whether it widened.
    @discardableResult
    public mutating func widenToReadWhole(_ id: ShapeID, most: (CGRect) -> CGFloat = { _ in .infinity }) -> Bool {
        guard let record = record(inFile: id), let wider = registry.widened(toReadWhole: record, in: shapes, most: most) else { return false }
        widenedByWords(id)
        update(inFile: id) { $0 = wider }
        return true
    }

    /// States that `id` was `frame` tall when this step began, at rest, where the body also changes what it shows with no write (a
    /// fold let go as rows are dropped in: a view the layout reads live, so the step's two readings would both see it unfolded):
    /// `makeRoom()` then measures its growth from that frame, and pushes what's below for all it shows now (review R9). Also as the
    /// gesture that wrote `id` in steps of its own making no room (`makesRoom`) is let go, from its frame as the gesture began: room is
    /// made once, for where it ends, though this transaction writes nothing of it. Of a container that keeps a line, which those steps
    /// made bigger with what it holds, the same.
    public mutating func restedAs(_ frame: CGRect, for id: ShapeID) {
        guard let record = document[id], let box = record.box else { return }
        if registry.contentLine(of: record) != nil {
            grownToHold[id] = Growth(was: frame, now: box, keep: roomKept(belowGrown: record.kind), widens: true)
            return
        }
        roomBaselines[id] = (box.origin, frame)
        roomStated.insert(id)
    }
    /// Grows the container `id` down and to the right, never up or left, until `rect` (world units) is in it with `inset` to spare,
    /// clear of what it keeps its contents out of at the right and foot, as
    /// it grows for what making room moves in it: what's beside or below it moves along (`makeRoom()`). For what a person has made from
    /// a shape in it (the next state of a machine), put down in the room made. Whether it holds it: false, and nothing done, for one that's
    /// read-only, or that `rect` starts left of or over.
    @discardableResult
    public mutating func grow(_ id: ShapeID, toHold rect: CGRect, inset: CGFloat) -> Bool {
        guard let holder = document[id], let edge = holder.box, registry.isContainer(holder), !holds(holder), rect.isFinite, rect.minX >= edge.minX, rect.minY >= edge.minY else { return false }
        let insets = registry.contentInsets(of: holder.kind)
        let right = max(edge.maxX, rect.maxX + inset + insets.right), bottom = max(edge.maxY, rect.maxY + inset + insets.bottom)
        guard right > edge.maxX || bottom > edge.maxY else { return true }
        update(id) { $0.box?.size = CGSize(width: right - edge.minX, height: bottom - edge.minY) }
        guard let now = document[id]?.box, now.contains(rect) else { return false }
        grownToHold[id] = Growth(was: grownToHold[id]?.was ?? edge, now: now, keep: roomKept(belowGrown: holder.kind), widens: true)
        return true
    }
    /// States that shapes of `board` are bigger than they were, each from the size given, though no kind of theirs makes room as it grows
    /// (one that lost its time on a day's hours is its own size again): `makeRoom()` makes room for those in a container, down and to the
    /// right, and the container grows to hold them. One on the board itself is left to who grew it.
    public mutating func grew(_ sizes: [ShapeID: CGSize], on board: BoardID) {
        guard board == self.board else {
            guard var there = transaction(on: board) else { return }
            there.grew(sizes, on: board)
            return take(there)
        }
        let context = shapes, kinds = registry.containingKinds
        for (id, size) in sizes {
            guard let record = document[id], document.container(of: record, containingKinds: kinds) != nil, let frame = context.frame(of: record) else { continue }
            grownToHold[id] = Growth(was: CGRect(origin: frame.origin, size: size), now: frame, widens: true, isHeld: true)
            // Not measured again, if its kind makes room too.
            restedAs(frame, for: id)
        }
    }
    /// The containers whose line is to be stood up again as the step finishes, though nothing in them may have changed (what was let
    /// go in one back where it was): `makeRoom()` takes them, with those it finds this transaction touched (LiningUp.swift).
    var unlined: Set<ShapeID> = []
    /// What a press is carrying (`CanvasEditor.lifted`), which no line moves.
    var lifted: Set<ShapeID> = []

    /// States that a press is about to carry these (the copies a drag with ⌥ takes along): where one goes in a line it has its place there,
    /// and stays where it is put, under the pointer, as what a press carries does.
    public mutating func willCarry(_ ids: some Sequence<ShapeID>) { lifted.formUnion(ids) }
    /// What standing lines up moved so far, by how far (world units), what it carried included: what glides once this commits.
    var linedUp: [ShapeID: CGPoint] = [:]
    /// What `grow(_:toHold:inset:)` and `grew(_:on:)` said grew, that `makeRoom()` has yet to make room for.
    var grownToHold: [ShapeID: Growth] = [:]
    /// The shapes `restedAs` said a frame of, that `makeRoom()` measures whether or not this transaction wrote them.
    var roomStated: Set<ShapeID> = []
    /// What `turnedInPlace(_:isOpen:)` said opened or closed, and whether anything of it is open still, that `makeRoom()` has yet to hear.
    var turned: [ShapeID: Bool] = [:]
    /// What was shut by its kind as it was first opened here (`makeRoom`).
    var openedFromShut: Set<ShapeID> = []
    /// Whether something it moved is off the list of what goes back (`letGoOfPlaced`).
    var hasLetGo = false
    /// Boards going in with the shapes inserted here that own them, and the boards under those: what
    /// the commit adds to the file. Also the boards shapes were moved onto here (`move(_:to:)`), moved
    /// on (`translate(_:by:on:)`) or settled on (`settle(_:on:)`), whole, with what the file holds
    /// there already: what the commit adds, or, if the file held shapes there
    /// (`changes.boardsChanged`; the root always), writes over.
    private(set) var stagedBoards: [BoardID: CanvasDocument] = [:]
    /// Every shape this transaction put in, on whichever board, in order: what `standIns(naming:)` reads beside the editor's
    /// index, which doesn't hold them yet.
    private var inserted: [ShapeID] = []
    /// The shapes inserted or moved onto `stagedBoards` here, each with the board it's on.
    private var stagedIDs: [ShapeID: BoardID] = [:]
    /// The boards shapes were moved onto here, moved on or settled on. None of them goes with a shape
    /// deleted in the same transaction, its owner or one above it (`delete` holds to it): what moved
    /// there would be dropped with the board, and the boards it owns left with no owner. No flow
    /// deletes a shape it has just moved shapes under.
    private var movedOnto: Set<BoardID> = []
    /// Every shape this transaction deleted, on whichever board, whether or not it was ever in the file
    /// (`delete`): none is on a board any more (`board(containing:)`), and `transact(on:)` commits nothing
    /// that deleted an owner on the way to the board shown.
    private(set) var deleted: Set<ShapeID> = []
    /// The kinds, and how many of each, this transaction deleted beyond what it was asked to: what a `willDelete`
    /// handler deleted (a relationship type's end arrows) and what a taking kind's deletion took (`TakesBoundShapes`),
    /// on whichever board, in the order each kind was first met. A shape counts once, as the deletion took it, and
    /// not for what a board's owner takes with it (the shapes on a board under a deleted subboard); empty when
    /// nothing went along. What a step's name is made from ("Delete Note and 2 Arrows": Selection's `DeleteSteps`).
    public private(set) var deletedAlong: [KindCount] = []
    /// The name of the step this transaction commits, once the body sees what it did ("Delete Table and 3 Arrows",
    /// which a delete knows only when it has deleted; "Add Task", for a placement that became another kind:
    /// `nameStepForLanding`): `transact` names the step by it in place of its own `name`. A group the transaction is
    /// in still names the step before either (`undoHistory.group`). Nil leaves the name `transact` was given.
    public var stepName: String?
    /// The owner of the board of the transaction that made this one over another board, and of each board
    /// above it (`delete(_:on:)`): this one deletes none of them, whoever asks, a handler included, as it
    /// passes over one it's asked for.
    private var kept: Set<ShapeID> = []
    /// The shapes whose deletion is under way in the transactions that made this one over another board
    /// (`delete(_:on:)`): a deletion of one of them, from here, is passed over, as one on a board is
    /// while it's under way, so each shape's handlers run once however the boards cross.
    private var enclosing: Set<ShapeID> = []
    /// The shapes `move(_:to:)` took along though they weren't asked for: an arrow bound only to shapes
    /// that moved (`rodeAlong`).
    private var rode: Set<ShapeID> = []
    /// What the moves of this transaction took along though nobody asked for it (`move(_:to:)`: an arrow
    /// bound only to shapes that moved): a caller that moves shapes onto a board and puts them where they
    /// land (`translate(_:by:on:)`) translates these with them, so what is drawn against them (a free
    /// end of an arrow) keeps its place against them. The rule for what rides is the core's, here.
    public var rodeAlong: Set<ShapeID> { rode }
    /// Whether it changed a board: its own, or one it staged. (The file's values aside: `hasChanges`.)
    private(set) var didChange = false
    /// The file's values as it leaves them (`FileProperty`), once it has written one; nil while it
    /// hasn't, and they are the file's (`file.values`).
    private(set) var stagedFileValues: FileValues?
    /// Whether there is anything to commit: a board changed, or one of the file's values.
    var hasChanges: Bool { didChange || !changes.fileValues.isEmpty }
    /// Every write that is not a move, in order, one entry for each time a shape was added, changed other than by
    /// moving it, staged or deleted: what `LayoutReading.isChanged` reads as a set, kept as a log so whoever keeps
    /// an answer over the changed shapes applies only the entries since it last asked (`LayoutReading.changes`).
    /// Append-only; a shape appears as often as it was written.
    private(set) var writes: [ShapeID] = []
    /// The shapes written on other boards (a transaction over another board's writes, taken in): changed as `isChanged` says.
    private var writtenElsewhere: Set<ShapeID> = []
    /// Which transaction's log this is: a number no other transaction has (`LayoutReading.runID`).
    private let run = LayoutSource.nextRun()
    /// What it did so far, record by record: what the commit hands services.
    private(set) var changes = ChangeSet()
    /// What it has done so far, as its commit would hand it to services were it to end now: the shapes of its own
    /// board it added, changed (those it only moved in `moved`) and removed, and, in `elsewhere`, those it wrote on
    /// other boards of the file (and the shapes of a board it takes; the shapes a handler it ran on another board wrote back on this one may be among them too, which a commit's own `elsewhere` never holds). For what says, before a commit,
    /// what the commit would touch: a run that may never commit asks a rule which shapes its writes reach
    /// (Validation's `touches`). A value: taken again after the next write.
    public var pending: ChangeSet {
        var pending = changes
        pending.elsewhere = writtenElsewhere
        // As the commit hands it: every shape of a board the transaction takes goes with it.
        for board in changes.boardsRemoved { pending.elsewhere.formUnion(file.contents(board).shapes.lazy.map(\.id)) }
        return pending
    }
    /// Read-only shapes it was asked to change, restack, move or delete, and didn't (and read-only
    /// containers that wouldn't take a shape: `setContainer`, `settle`; and the owners of read-only
    /// boards that wouldn't: `insert`, `move(_:to:)`).
    var refused: Set<ShapeID> = []
    /// The read-only shapes it was asked to change, restack, move or delete so far, and didn't, and
    /// read-only containers that wouldn't take a shape, and the owners of read-only boards that
    /// wouldn't: what `editor.transactWhole` reads, so work that must change everything or nothing
    /// commits nothing and shakes them.
    public var refusedShapes: Set<ShapeID> { refused }
    /// What the places that refused shapes said of it (`Admission.Verdict.refuses(shaking:saying:)`), in
    /// order: heard (`editor.announce`) with the refusal, once each, and what a caller that reports a
    /// refusal in words of its own (Draw's) says it with.
    public internal(set) var refusalNotes: [String] = []
    /// Shapes a placement put down earlier in the press it settles (`PlacingSession`): new as it settles
    /// them, as those it inserts are, leaving no place for what judges what a place takes.
    var placing: Set<ShapeID> = []
    /// Shapes it puts in that come back to the file rather than being made here (`treatAsMoved`).
    var movedIn: Set<ShapeID> = []
    /// What `move(_:to:)` took onto another board, and what an insert put back moved (`treatAsMoved`, or
    /// deleted earlier in the transaction), that nothing has judged since (`refusal(of:)`, where a settle
    /// puts it down): judged where it is as the transaction ends (`judgeCrossings`).
    var crossing: Set<ShapeID> = []
    /// While true, nothing is asked of what judges what a place takes (`enclose`, which asks once at the
    /// end about where what it holds ends up).
    var holdsAdmission = false
    /// The file as the editor had it when the transaction it was made from began: set on a transaction
    /// over another board (`transaction(on:)`), whose `file` may read through the one that made it.
    private(set) var began: FileAccess?
    /// Shapes whose willDelete handlers have run in this transaction; removed together at the end
    /// of the outermost `delete`.
    private var deleting: Set<ShapeID> = []
    /// A deletion is keeping the board whole (its handlers, and letting go): nothing is refused.
    private var isCascading = false
    /// Shapes moved with a container that moves (`translate`, a drag): read-only or not, they go
    /// with it, as letting go goes through a lock.
    var carrying: Set<ShapeID> = []
    /// Shapes an earlier transaction of the same step made, or made read-only, which this one goes on
    /// writing: read-only or not, it changes them, as it may one it added itself. For a run that writes
    /// what it drew again once all of it is in the file (Draw's, over a type its script locks).
    public var continuing: Set<ShapeID> = []
    /// Whether it writes what something outside the file keeps there (`CanvasEditor.fromOutside(_:)`): shapes
    /// held only themselves (`registrar.readOnlyShapes(leavingBoardsOpen:)`) are its to change, and a locked one
    /// is as closed to it as to anybody.
    var isFromOutside: Bool { changes.fromOutside }
    /// Says whether it is (`isFromOutside`), as it is made.
    mutating func comes(fromOutside: Bool) { changes.fromOutside = fromOutside }
    /// Where each container worked out so far tops out in the stack, itself and what it holds
    /// (`topIndex(of:)`): kept while nothing moves in the stack (anything restacked, inserted or
    /// deleted forgets them all), so shapes joining a container one at a time look at what it holds
    /// once.
    private var tops: [ShapeID: Int] = [:]

    init(document: CanvasDocument, board: BoardID, isBoardReadOnly: Bool, registry: Registry, camera: Camera, keys: StackingKeyGenerator,
         file: FileAccess, layout: LayoutSource?) {
        self.layout = layout
        self.document = document
        startDocument = document
        self.board = board
        self.isBoardReadOnly = isBoardReadOnly
        self.registry = registry
        self.camera = camera
        self.keys = keys
        self.file = file
    }

    /// Whether a shape on this board can't change: a plugin's rule says so of it, or of a container it's
    /// in, at any depth (everything in a locked frame is locked too), or the board can't
    /// (`isBoardReadOnly`). What the transaction holds it to, if it was there before the transaction (a
    /// shape it put in isn't held: a paste moves its locked copies into place). O(the shape's depth).
    public func isReadOnly(_ record: AnyShapeRecord) -> Bool {
        isBoardReadOnly || registry.isReadOnly(record, in: document)
    }

    /// Whether an agent makes the change (the command line's `draw`), not a person at the app: its
    /// commit says so (`ChangeSet.byAgent`), so what acts on a person's edits (a type's sync)
    /// takes what it changed as it is. Saying so changes nothing by itself.
    public var byAgent: Bool {
        get { changes.byAgent }
        set { changes.byAgent = newValue }
    }

    /// Geometry lookups against the document as it is mid-transaction. Layout inputs are read through
    /// it as the transaction leaves the file: a provider is handed what it inserted, changed and moved
    /// (and nothing of what it deleted), and a value set for a shape (`editor.setLayoutInput`) is read
    /// for one it hasn't changed. A shape it didn't touch reads the size the editor has kept for it; one
    /// with none kept is laid out against this transaction's file. The context is a snapshot: read it, use it, and let it go before the
    /// next change, or that change copies the chunk of shapes it writes and the list of chunks (`ShapeStack`).
    public var shapes: ShapeContext {
        guard let layout else { return ShapeContext(document: document, registry: registry, camera: camera) }
        let here = self
        // Only what it reads of the file's values, not another copy of the transaction.
        let staged = stagedFileValues, held = file.values
        let source = LayoutSource(inputs: layout.inputs, sizes: layout.sizes, lend: layout.lend, shape: { here.record(inFile: $0) },
                                  board: { here.board(containing: $0) }, fileValues: { staged ?? held() }, isChanged: { id in
            here.changes.added.contains(id) || (here.changes.changed.contains(id) && !here.changes.moved.contains(id))
                || here.stagedIDs[id] != nil || here.writtenElsewhere.contains(id)
        }, writes: writes, run: run)
        return ShapeContext(document: document, registry: registry, camera: camera, index: nil, layout: source)
    }

    /// A shape on any board of the file as this transaction leaves it (`location(of:)`).
    func record(inFile id: ShapeID) -> AnyShapeRecord? {
        location(of: id).flatMap { contents(of: $0)[id] }
    }

    // MARK: The file's values

    /// The file's values as this transaction leaves them.
    var fileValues: FileValues { stagedFileValues ?? file.values() }

    /// One of the file's own values (`FileProperty`), as this transaction leaves it: what it set,
    /// else what the file holds, else the property's default.
    public func fileValue<P: FileProperty>(_: P.Type) -> P.Value { fileValues[P.self] }

    /// Sets one of the file's own values (`FileProperty`), whatever board the transaction is on. It
    /// commits with the rest of the transaction, as one undo step, and services hear which
    /// (`ChangeSet.fileValues`); a transaction that only does this changes no shape and no board.
    /// Setting the default takes the value off the file. Setting what it already is changes nothing
    /// (alone, it commits nothing and opens no step). Dropped, as a shape's value is for a kind that
    /// doesn't opt in, for a property no installed plugin declares (`registrar.declare(file:)`), and
    /// for one whose value in the file the app can't use and keeps aside (`file.keptFileValues`). No
    /// board's lock holds it: it is the file's.
    public mutating func setFileValue<P: FileProperty>(_: P.Type, to value: P.Value) {
        guard registry.declares(file: P.self) else { return }
        var values = fileValues
        let old = values[P.self]
        values[P.self] = value
        guard values[P.self] != old else { return }
        stagedFileValues = values
        // Set back to what the file holds, it's no change.
        if FileValues.same(values[P.key], file.values()[P.key]) {
            changes.fileValues.remove(P.key)
        } else {
            changes.fileValues.insert(P.key)
        }
    }

    /// Takes in the file's values a transaction over another board wrote (`transaction(on:)`).
    private mutating func takeFileValues(of there: Transaction) {
        guard let values = there.stagedFileValues else { return }
        stagedFileValues = values
        changes.fileValues = values.keysDiffering(from: file.values())
    }

    public mutating func insert<P: ShapeProps>(_ shape: ShapeRecord<P>) { insert(AnyShapeRecord(shape)) }

    /// Adds on top. The shape's kind must be installed, and its id new to the file: on no board,
    /// unless this transaction deleted it, from this board or another. A read-only board (`isBoardReadOnly`) takes
    /// nothing: the shape doesn't go in, and services hear the board's owner refused.
    public mutating func insert(_ record: AnyShapeRecord) { add(record) }

    /// Adds `record` on top, with the board it owns and the boards under that: `contents` holds its
    /// board under its id, and the boards below by their owners' ids (as a copied owner's are).
    /// Every shape in it must be new to the file, of an installed kind. A board in `contents` that
    /// `record` doesn't reach is left out, as is a shape whose frame isn't finite, with its board. If
    /// the insert itself is dropped (its frame isn't finite, or this board is read-only), or `record`
    /// is deleted later in the transaction, its boards go too.
    public mutating func insert(_ record: AnyShapeRecord, contents: [ShapeID: CanvasDocument]) {
        guard add(record) else { return }
        var owners = [record.id], next = 0, ids: Set<ShapeID> = [record.id]
        var fragment: [BoardID: CanvasDocument] = [:]
        while next < owners.count {
            let owner = owners[next]
            next += 1
            guard let board = contents[owner] else { continue }
            var records: [AnyShapeRecord] = [], below: [ShapeID: AnyShapeRecord] = [:]
            for shape in board.shapes {
                precondition(ids.insert(shape.id).inserted && document[shape.id] == nil && isNewToFile(shape.id),
                             "a shape with id \(shape.id) is already in the file")
                precondition(registry.definition(for: shape.kind)?.erasedAccepts(shape) == true,
                             "no installed plugin defines \(shape.kind) shapes with these props")
                guard shape.box?.isFinite ?? true else { continue }
                var record = keptInStep(registry.propertyTable.normalized(shape), before: nil)
                // In a container on its own board below it, as the board it came from had it.
                if let container = record.container, record.box == nil || !(below[container].map(registry.isContainer) ?? false) {
                    record.container = nil
                }
                records.append(record)
                below[record.id] = record
                owners.append(shape.id)
            }
            guard !records.isEmpty else { continue }
            let owned = BoardID(owner: owner)
            fragment[owned] = CanvasDocument(shapes: records)
            for record in records {
                stagedIDs[record.id] = owned
                writes.append(record.id)
                // Brought in by this step like any other: a pill among them is reached by `standIns(naming:)`.
                inserted.append(record.id)
            }
            changes.boardsAdded.insert(owned)
        }
        stagedBoards.merge(fragment) { _, new in new }
    }

    /// A board of the file as this transaction leaves it: `document` for its own; a board going in with
    /// an insert, or that shapes were moved onto or settled on here (`move(_:to:)`, `settle(_:on:)`);
    /// none for a board going with its owner; else the file's.
    public func contents(of board: BoardID) -> CanvasDocument {
        if board == self.board { return document }
        if let staged = stagedBoards[board] { return staged }
        return changes.boardsRemoved.contains(board) ? CanvasDocument() : file.contents(board)
    }

    /// What the board `owner` owns holds, as this transaction leaves it (`contents(of:)`).
    public func contents(ofBoardOwnedBy owner: ShapeID) -> CanvasDocument { contents(of: BoardID(owner: owner)) }

    /// Returns whether it went in.
    @discardableResult
    private mutating func add(_ record: AnyShapeRecord) -> Bool {
        precondition(document[record.id] == nil && isNewToFile(record.id), "a shape with id \(record.id) already exists")
        precondition(registry.definition(for: record.kind)?.erasedAccepts(record) == true,
                     "no installed plugin defines \(record.kind) shapes with these props")
        guard record.box?.isFinite ?? true else { return false }
        // A read-only board takes nothing, as a read-only container doesn't: its owner is heard refused.
        guard !isBoardReadOnly else {
            if let owner = board.owner { refused.insert(owner) }
            return false
        }
        var record = keptInStep(registry.propertyTable.normalized(record), before: nil)
        record.stackingKey = keys.key(between: document.shapes.last?.stackingKey, and: nil)
        // A container it comes with (a paste's copy, `copy(as:container:)`) it's in if that's a
        // container on the board by now that takes it; else it's on the board directly.
        let asked = record.container
        if let container = record.container, !takes(container, record) { record.container = nil }
        // One that comes back moved (not made here), put down where its insert said, is judged again where
        // it is as the transaction ends with what's put in it since (`judgeCrossings`), unless a settle
        // judges it first: its insert's ask carried nothing yet. Not one carried in by a container this
        // transaction puts in too (the container's judged, carrying it), nor one its insert refused.
        if registry.judgesAdmission, record.box != nil, asked == record.container,
           movedIn.contains(record.id) || fileBefore.locate(record.id) != nil,
           !(record.container.map(changes.added.contains) ?? false) {
            crossing.insert(record.id)
        }
        tops = [:]
        document.append(record)
        changes.added.insert(record.id)
        writes.append(record.id)
        changes.reordered = true
        didChange = true
        inserted.append(record.id)
        return true
    }

    /// Whether a shape going in can be in `container`: a box, and a container on this board that takes
    /// it; a read-only one doesn't, and services hear it was refused, nor one whose place refuses it
    /// (`registrar.admission`, asked with no place it leaves), which services hear as its judge says.
    private mutating func takes(_ container: ShapeID, _ record: AnyShapeRecord) -> Bool {
        guard record.box != nil, let holder = document[container], registry.isContainer(holder) else { return false }
        guard !holds(holder) else {
            refused.insert(container)
            return false
        }
        // One put in with a container this transaction puts in too (a paste's) comes with it, into nothing
        // new: the container is judged where it's put down, with what it carries.
        guard registry.judgesAdmission, !holdsAdmission, !changes.added.contains(container) else { return true }
        var put = record
        put.container = container
        // Going in now: new unless the file had it when the transaction began, or it's said to be moved.
        let isNew = !movedIn.contains(record.id) && fileBefore.locate(record.id) == nil
        let arrival = Admission.Arrival(record: put, from: isNew ? nil : origin(of: record.id), to: .container(container), carried: [],
                                        isNew: isNew)
        return refusal(of: [arrival]) == nil
    }

    /// On no board of the file, nor going in with one, unless this transaction deleted it, from this
    /// board or another (it may go back in).
    private func isNewToFile(_ id: ShapeID) -> Bool {
        guard stagedIDs[id] == nil else { return false }
        guard let board = file.locate(id) else { return true }
        return board == self.board && changes.removed.contains(id) || deleted.contains(id)
    }

    /// Changes one shape. Its id, stacking key and container stay as they were, whatever `body`
    /// does (`setContainer` changes a container). A read-only shape keeps the change only if it
    /// leaves the shape no longer read-only, and a shape in a read-only container, or on a read-only
    /// board, keeps none.
    public mutating func update(_ id: ShapeID, _ body: (inout AnyShapeRecord) -> Void) {
        guard let index = document.index(of: id) else { return }
        let old = document.shapes[index]
        var record = old
        body(&record)
        precondition(record.id == id, "a shape's id can't change")
        record.stackingKey = old.stackingKey
        record.containerBits = old.containerBits
        // Values only for what its kind opts into, and what its kind keeps in step with them.
        if record.added != old.added {
            record = keptInStep(registry.propertyTable.normalized(record), before: old)
        } else if registry.stepRules(for: record.kind).contains(where: \.readsProps), record != old {
            record = keptInStep(record, before: old)
        }
        guard record != old, record.box?.isFinite ?? true, !refuses(old, becoming: record) else { return }
        document.replace(at: index, with: record)
        noteChanged(id)
    }

    public mutating func update<P: ShapeProps>(_ id: ShapeID, as _: P.Type, _ body: (inout ShapeRecord<P>) -> Void) {
        update(id) { $0.modify(as: P.self, body) }
    }

    /// `record` with what its kind keeps in step (`keepsInStep`) as it's written: `before` is the shape
    /// as it was, nil for one going in. Its values as its kind has them after, and its id, place in the
    /// stack and container as they were.
    private func keptInStep(_ record: AnyShapeRecord, before: AnyShapeRecord?) -> AnyShapeRecord {
        guard !record.isOpaque else { return record }
        let rules = registry.stepRules(for: record.kind)
        guard !rules.isEmpty else { return record }
        var kept = record
        for rule in rules { rule.rule(before, &kept) { recordInFile($0) } }
        precondition(kept.id == record.id, "a shape's id can't change")
        kept.stackingKey = record.stackingKey
        kept.containerBits = record.containerBits
        return kept.added == record.added ? kept : registry.propertyTable.normalized(kept)
    }

    /// A shape of the file as this transaction leaves it, on whichever board it is: what a kind's rule looks a name up by.
    private func recordInFile(_ id: ShapeID) -> AnyShapeRecord? { document[id] ?? location(of: id).flatMap { contents(of: $0)[id] } }

    /// Whether no read-only rule holds a shape here, nor one that keeps it when it's deleted: this
    /// transaction added it, its step did (`continuing`), or a container that moves carries it.
    private func isOwn(_ id: ShapeID) -> Bool {
        changes.added.contains(id) || (!carrying.isEmpty && carrying.contains(id)) || (!continuing.isEmpty && continuing.contains(id))
    }

    /// Whether this transaction keeps `old` as it is, and notes that it did: the shape isn't its own
    /// (`isOwn`), no deletion is keeping the board whole, and it's read-only: by a rule, and would still
    /// be as `new` (nil: deleted, or moved in the stack, which leaves it as read-only as it was), or in a
    /// read-only container, or on a read-only board, either of which holds it whatever the change.
    /// `deleting`: by a rule that keeps it from being deleted too.
    mutating func refuses(_ old: AnyShapeRecord, becoming new: AnyShapeRecord? = nil, deleting: Bool = false) -> Bool {
        guard !isCascading, registry.hasReadOnlyRules, !isOwn(old.id),
              isBoardReadOnly || isHeldByRule(old, deleting: deleting) && (new.map { isHeldByRule($0) } ?? true)
                || registry.isInsideReadOnlyContainer(old, in: document)
        else { return false }
        refused.insert(old.id)
        return true
    }

    /// Whether a rule holds a shape from this transaction, by the record alone: any does, or, for what comes from
    /// outside the file (`isFromOutside`), one that holds it whole. `deleting`: one of those that keep it from being
    /// deleted too.
    private func isHeldByRule(_ record: AnyShapeRecord, deleting: Bool = false) -> Bool {
        if isFromOutside { return deleting ? registry.isKeptWhole(record) : registry.isReadOnlyWhole(record) }
        return deleting ? registry.isKeptByReadOnly(record) : registry.isReadOnly(record)
    }

    /// The part a shape has at `address` as this step leaves the file, on whichever board the shape is; nil for a shape or a part
    /// it hasn't.
    public func part(at address: PartAddress) -> PartName? {
        guard let part = address.part, let at = location(of: address.shape), let record = contents(of: at)[address.shape] else { return nil }
        return registry.parts(of: record)?.first { $0.id == part }
    }

    /// Whether a shape on any board this step may write is read-only as the step leaves the file (it, a container it's in, or its
    /// board), so a change that only follows another (a pill standing where a row went) leaves it as it was rather than refusing the
    /// step. Another board's through a transaction over it, as `renameNamedParts` asks.
    public func isReadOnly(_ id: ShapeID, on other: BoardID) -> Bool {
        guard let record = contents(of: other)[id] else { return false }
        if other == board { return isReadOnly(record) }
        guard !climb(other).isTaken, let there = transaction(on: other) else { return true }
        return there.isReadOnly(record)
    }

    /// Whether this transaction holds a shape as it is, as `refuses` would, noting nothing: it was in
    /// the document before the transaction, and it, a container it's in, or the board, is read-only.
    func holds(_ record: AnyShapeRecord) -> Bool {
        !isCascading && registry.hasReadOnlyRules && !isOwn(record.id)
            && (isBoardReadOnly || isHeldByRule(record) || registry.isInsideReadOnlyContainer(record, in: document))
    }

    /// Moves shapes by `delta`, in world units, as dragging them that far would: a box by its
    /// frame, a `CustomTranslation` kind by its own rules (every `beginTranslation` first, then the
    /// boxes, then the rest, as a drag event does), anything else not at all. What a container holds
    /// moves with it, at any depth, read-only or not, once however it's asked for. Read-only shapes
    /// stay (and what's in them), and the others move without them.
    public mutating func translate(_ ids: Set<ShapeID>, by delta: CGPoint) { _ = translated(ids, by: delta) }

    /// `translated`, noted as one of the board's own rules moving them (`ChangeSet.displaced`).
    mutating func displaced(_ ids: Set<ShapeID>, by delta: CGPoint) -> [ShapeID] {
        let moved = translated(ids, by: delta)
        for id in moved { changes.displaced[id] = (changes.displaced[id] ?? .zero) + delta }
        return moved
    }

    /// Puts box shapes of `board`, here or elsewhere in the file, where one of the board's own rules has them (`ChangeSet.displaced`:
    /// a day's hours lay out what is planned on them): nobody put them there, so nothing goes by where they are as if someone had.
    /// Each by its box alone, whatever it holds staying; read-only ones stay, as with `update`.
    public mutating func arrange(_ origins: [ShapeID: CGPoint], on board: BoardID) {
        var was: [(id: ShapeID, origin: CGPoint)] = []
        do {
            let there = contents(of: board)
            for id in origins.keys { if let box = there[id]?.box, box.origin != origins[id] { was.append((id, box.origin)) } }
        }
        for (id, from) in was.sorted(by: { $0.id.description < $1.id.description }) {
            let to = origins[id]!
            update(id, on: board) { $0.box?.origin = to }
            if contents(of: board)[id]?.box?.origin == to { changes.displaced[id] = (changes.displaced[id] ?? .zero) + (to - from) }
        }
    }

    /// `translate`, saying what moved: the shapes asked for that aren't held, and what they carry.
    mutating func translated(_ ids: Set<ShapeID>, by delta: CGPoint) -> [ShapeID] {
        let asked = ids.compactMap { document.index(of: $0) }.sorted().map { document.shapes[$0] }
        let (records, carried) = moving(asked)
        let wasCarrying = carrying
        carrying.formUnion(carried)
        defer { carrying = wasCarrying }
        let ids = Set(records.map(\.id))
        var boxes: [ShapeID] = []
        var moves: [@MainActor (CGPoint, inout Transaction) -> Void] = []
        for record in records {
            if let custom = registry.definition(for: record.kind) as? any CustomTranslation {
                if let move = custom.erasedBeginTranslation(of: record, movingWith: ids, in: &self) { moves.append(move) }
            } else if record.box != nil {
                boxes.append(record.id)
            }
        }
        for id in boxes {
            if let box = document[id]?.box { moveBox(id, to: box.origin + delta) }
        }
        for move in moves { move(delta, &self) }
        return records.map(\.id)
    }

    /// Of `asked` (back to front), what moves: those that aren't held, and what the containers among
    /// them hold, at any depth, read-only or not (`carried`), each once, back to front. A shape asked
    /// for inside another asked for is carried by it, or, if that one is held, held with it.
    mutating func moving(_ asked: [AnyShapeRecord]) -> (records: [AnyShapeRecord], carried: Set<ShapeID>) {
        let kinds = registry.containingKinds
        guard !kinds.isEmpty, document.namesContainers else { return (asked.filter { !refuses($0) }, []) }
        let askedIDs = Set(asked.map(\.id)), document = document
        func isInsideAsked(_ record: AnyShapeRecord) -> Bool {
            record.namesContainer && document.containers(of: record.id, containingKinds: kinds).contains(where: askedIDs.contains)
        }
        var roots: [AnyShapeRecord] = []
        for record in asked where !isInsideAsked(record) && !refuses(record) { roots.append(record) }
        var carried: Set<ShapeID> = []
        for root in roots { carried.formUnion(document.descendants(of: root.id, containingKinds: kinds)) }
        // Asked for inside a container that stays: held with it.
        for record in asked where !carried.contains(record.id) && isInsideAsked(record) { _ = refuses(record) }
        guard !carried.isEmpty else { return (roots, []) }
        let ids = Set(roots.map(\.id)).union(carried)
        return (ids.compactMap { document.index(of: $0) }.sorted().map { document.shapes[$0] }, carried)
    }

    /// Puts a box shape's frame at `origin`, its size as it was: a move, as `translate` and a drag
    /// make, which the commit's `ChangeSet` names in `moved` unless something else in the
    /// transaction changes the shape too. A shape without a box stays as it is, and so does a
    /// read-only one, as with `update`.
    public mutating func moveBox(_ id: ShapeID, to origin: CGPoint) {
        // Only moved, if nothing but moves changed it before in this transaction.
        let unchanged = !changes.added.contains(id) && (!changes.changed.contains(id) || changes.moved.contains(id))
        let logged = writes.count
        update(id) { $0.box?.origin = origin }
        if unchanged, changes.changed.contains(id) {
            changes.moved.insert(id)
            // A move is no write: the log has what `isChanged` reads.
            writes.removeSubrange(logged...)
        }
    }

    // Restacking. A container takes what it holds along, at any depth, in its order, just above it
    // (read-only or not, as moving it does), and a shape in a container goes no lower than just
    // above it: a container's contents paint above it.

    /// Paints the shape above every other, what it holds just above it. Does nothing if it's already
    /// on top, or read-only.
    public mutating func bringToFront(_ id: ShapeID) {
        guard let index = document.index(of: id) else { return }
        let block = block(of: id, at: index)
        // The top shape that stays.
        var anchor = document.shapes.count - 1, last = block.count - 1
        while last >= 0, block[last] == anchor {
            anchor -= 1
            last -= 1
        }
        guard last >= 0, !refuses(document.shapes[index]) else { return }
        restack(block, above: anchor)
    }

    /// Paints the shape below every other, what it holds just above it; one in a container, just
    /// above its container. Does nothing if it's there already, or read-only.
    public mutating func sendToBack(_ id: ShapeID) {
        guard let index = document.index(of: id) else { return }
        let block = block(of: id, at: index), floor = floor(of: document.shapes[index])
        guard !Self.isBlock(block, justAbove: floor), !refuses(document.shapes[index]) else { return }
        restack(block, above: floor)
    }

    /// Puts a shape just above another in document order (a step forward, past `other`): a key
    /// between `other`'s and the next shape's; what it holds just above it. One in a container goes
    /// no lower than just above it. Does nothing if it's there already, if `other` is in it, or if
    /// it's read-only.
    public mutating func move(_ id: ShapeID, above other: ShapeID) {
        guard id != other, let from = document.index(of: id), var anchor = document.index(of: other) else { return }
        let block = block(of: id, at: from)
        guard !Self.has(block, anchor) else { return }
        if let floor = floor(of: document.shapes[from]), anchor < floor { anchor = floor }
        guard !Self.isBlock(block, justAbove: anchor), !refuses(document.shapes[from]) else { return }
        restack(block, above: anchor)
    }

    /// Puts a shape just below another in document order (a step back, past `other`): a key
    /// between the previous shape's and `other`'s; what it holds just above it. One in a container
    /// goes no lower than just above it. Does nothing if it's there already, if `other` is in it, or
    /// if it's read-only.
    public mutating func move(_ id: ShapeID, below other: ShapeID) {
        guard id != other, let from = document.index(of: id), let target = document.index(of: other) else { return }
        let block = block(of: id, at: from)
        guard !Self.has(block, target) else { return }
        // Just above the nearest shape below `other` that stays.
        var anchor: Int? = target - 1
        while let below = anchor, below >= 0, Self.has(block, below) { anchor = below - 1 }
        if anchor == -1 { anchor = nil }
        if let floor = floor(of: document.shapes[from]), (anchor ?? -1) < floor { anchor = floor }
        guard !Self.isBlock(block, justAbove: anchor), !refuses(document.shapes[from]) else { return }
        restack(block, above: anchor)
    }

    /// Paints the shapes above every other, keeping their order among themselves, each with what it
    /// holds just above it. A shape that is on top already, or read-only, stays. Each is brought to
    /// the front in turn, as `bringToFront(_:)` brings one, over a replay of the stack, which is
    /// changed once at the end (`StackReplay`).
    public mutating func bringToFront(_ ids: [ShapeID]) {
        var replay = StackReplay(document.shapes)
        for id in backToFront(ids) { bringToFront(id, in: &replay) }
        finish(replay)
    }

    /// Paints the shapes below every other, keeping their order among themselves, each with what it
    /// holds just above it; one in a container, just above its container. A shape that is there
    /// already, or read-only, stays. Each is sent to the back in turn, as `sendToBack(_:)` sends one,
    /// over a replay of the stack.
    public mutating func sendToBack(_ ids: [ShapeID]) {
        var replay = StackReplay(document.shapes)
        for id in backToFront(ids).reversed() { sendToBack(id, in: &replay) }
        finish(replay)
    }

    /// tldraw's Bring Forward: each shape moves just past the nearest shape above it that overlaps
    /// it and isn't moving too, nor held in it (a container's contents go with it); past a shape it
    /// doesn't overlap, a move would change nothing to see. The topmost shape moves first, so the
    /// shapes keep their order among themselves. A shape with nothing to pass stays, as does a
    /// read-only one. Shapes painted by anchor (`PaintOrderAnchored`) don't count. In a container that keeps a line it's one place
    /// toward its first (`stepInLine`).
    public mutating func bringForward(_ ids: [ShapeID]) { step(ids, forward: true) }

    /// tldraw's Send Backward: each shape moves just below the nearest shape under it that overlaps
    /// it and isn't moving too, nor held in it (a container's contents go with it). The lowest
    /// shape moves first, so the shapes keep their order among themselves. A shape with nothing to
    /// pass stays, as does a read-only one. Shapes painted by anchor (`PaintOrderAnchored`) don't
    /// count.
    public mutating func sendBackward(_ ids: [ShapeID]) { step(ids, forward: false) }

    /// Paints each of the shapes that is below `other`, and what it holds, just above them, keeping
    /// their order among themselves, each with what it holds just above it, as `move(_:above:)` puts
    /// one: in front of a container is in front of its contents too, which paint above it. A shape
    /// above them already stays, as do `other` itself, a shape it holds, a shape that holds it and a
    /// read-only one. The topmost goes first, over a replay of the stack.
    public mutating func bring(_ ids: [ShapeID], inFrontOf other: ShapeID) {
        var replay = StackReplay(document.shapes)
        guard let target = replay.place(of: other) else { return }
        // Nothing moves into or out of the block, so its top stays its top.
        let block = block(of: other, at: target, in: replay), top = block.places.last ?? target
        for id in backToFront(ids).reversed() {
            guard let place = replay.place(of: id), !block.has(place), replay.isBelow(place, top) else { continue }
            move(id, above: replay.id(at: top), in: &replay)
        }
        finish(replay)
    }

    /// Paints each of the shapes that is above `other` just below it, keeping their order among
    /// themselves, each with what it holds just above it, as `move(_:below:)` puts one. A shape below
    /// `other` already stays, as do `other` itself, a shape that holds it, a read-only one and one in a
    /// container `other` isn't above (what a container holds paints above it). The lowest goes first,
    /// over a replay of the stack.
    public mutating func send(_ ids: [ShapeID], behind other: ShapeID) {
        var replay = StackReplay(document.shapes)
        guard let target = replay.place(of: other) else { return }
        for id in backToFront(ids) {
            guard let place = replay.place(of: id), replay.isBelow(target, place) else { continue }
            if let floor = floor(of: replay.stack[place], in: replay), !replay.isBelow(floor, target) { continue }
            move(id, below: other, in: &replay)
        }
        finish(replay)
    }

    /// So the shapes keep their order among themselves.
    private func backToFront(_ ids: [ShapeID]) -> [ShapeID] {
        ids.sorted { (document.index(of: $0) ?? 0) < (document.index(of: $1) ?? 0) }
    }

    /// Each shape steps in turn, the topmost first going forward and the lowest going back, over a
    /// replay of the stack (`StackReplay`), changed once at the end.
    private mutating func step(_ ids: [ShapeID], forward: Bool) {
        // In a line, forward is toward the first: a place at a time, as nothing in it overlaps.
        let inLines = registry.liningKinds.isEmpty ? [] : stepInLine(Set(ids), towardFirst: forward)
        let ordered = backToFront(ids.filter { !inLines.contains($0) })
        guard !ordered.isEmpty else { return }
        var replay = StackReplay(document.shapes)
        do {
            var search = StepSearch(stack: replay.stack, context: shapes, registry: registry, moving: Set(ids), forward: forward)
            for id in forward ? ordered.reversed() : ordered {
                guard let place = replay.place(of: id) else { continue }
                let mine = search.bounds(place)
                guard !mine.isNull else { continue }
                // What a container holds goes with it, so it's never the shape it steps past.
                let held = Set(document.descendants(of: id, containingKinds: registry.containingKinds))
                guard let next = search.nearest(to: place, overlapping: mine, holding: held, in: replay) else { continue }
                if forward { move(id, above: replay.id(at: next), in: &replay) } else { move(id, below: replay.id(at: next), in: &replay) }
            }
        }
        finish(replay)
    }

    /// What a step of several shapes looks up, by place in the stack it began with: each shape's bounds and whether it
    /// may be passed, each found once (restacking changes no shape's geometry), and, once a walk up or down the stack from
    /// a shape has gone `walked` shapes without finding one, a grid of the bounds of every shape that may be passed, which
    /// every shape after looks in: a few shapes stepped cost the shapes near them in the stack, and a board's worth the
    /// board, never the board for each.
    @MainActor private struct StepSearch {
        /// How far a walk goes before the grid is made. Debug builds' (the tests') is short, so a few shapes stepped
        /// meet the grid.
        #if DEBUG
        static let walked = 3
        #else
        static let walked = 256
        #endif

        let stack: ShapeStack, context: ShapeContext, registry: Registry, moving: Set<ShapeID>, forward: Bool
        private var known: [Int: CGRect] = [:], anchored: [ShapeKind: Bool] = [:]
        private var extents: [CGRect] = [], grid: SpatialGrid?

        init(stack: ShapeStack, context: ShapeContext, registry: Registry, moving: Set<ShapeID>, forward: Bool) {
            self.stack = stack
            self.context = context
            self.registry = registry
            self.moving = moving
            self.forward = forward
        }

        private mutating func makeGrid() {
            extents = [CGRect](repeating: .null, count: stack.count)
            for place in stack.indices where mayPass(stack[place]) { extents[place] = bounds(place) }
            grid = SpatialGrid(extents: extents)
        }

        mutating func bounds(_ place: Int) -> CGRect {
            if let kept = known[place] { return kept }
            let found = context.geometry(of: stack[place].id)?.bounds ?? .null
            known[place] = found
            return found
        }

        /// Whether a shape may be passed at all: not one moving too, nor one painted by anchor (an arrow).
        private mutating func mayPass(_ record: AnyShapeRecord) -> Bool {
            guard !moving.contains(record.id) else { return false }
            if let kept = anchored[record.kind] { return !kept }
            let isAnchored = registry.definition(for: record.kind) is any PaintOrderAnchored
            anchored[record.kind] = isAnchored
            return !isAnchored
        }

        private mutating func passes(_ other: Int, overlapping mine: CGRect, holding held: Set<ShapeID>) -> Bool {
            let record = stack[other]
            return mayPass(record) && !held.contains(record.id) && bounds(other).intersects(mine)
        }

        /// The nearest shape above the one at `place` (below, going back) as the replay has them that it may pass and
        /// overlaps: the first going up (down) the replay from it, or, past `walked` shapes, of those the grid finds where
        /// it is.
        mutating func nearest(to place: Int, overlapping mine: CGRect, holding held: Set<ShapeID>, in replay: StackReplay) -> Int? {
            if grid == nil {
                var next = forward ? replay.above(place) : replay.below(place), steps = 0
                while let other = next, steps < Self.walked {
                    if passes(other, overlapping: mine, holding: held) { return other }
                    next = forward ? replay.above(other) : replay.below(other)
                    steps += 1
                }
                guard next != nil else { return nil }
                makeGrid()
            }
            if let grid, let block = grid.block(of: mine, most: 1024) {
                var found: [Int32] = []
                if grid.gather(block, touching: nil, extents: extents, into: &found, most: 4096) {
                    var best: Int?
                    for position in found {
                        let other = Int(position)
                        guard forward ? replay.isBelow(place, other) : replay.isBelow(other, place),
                              passes(other, overlapping: mine, holding: held) else { continue }
                        if let kept = best, forward ? !replay.isBelow(other, kept) : !replay.isBelow(kept, other) { continue }
                        best = other
                    }
                    return best
                }
            }
            var next = forward ? replay.above(place) : replay.below(place)
            while let other = next {
                if passes(other, overlapping: mine, holding: held) { return other }
                next = forward ? replay.above(other) : replay.below(other)
            }
            return nil
        }
    }

    // Restacking in a replay (`StackReplay`): each as its namesake does it to the document, over the
    // replay's order, and the document changed once, by `finish`.

    /// A shape and what it holds, at any depth, by their places in a replay, bottom to top: what
    /// restacking it moves.
    private struct ReplayBlock {
        let places: [Int]
        private let members: Set<Int>?

        init(_ places: [Int]) {
            self.places = places
            members = places.count > 16 ? Set(places) : nil
        }

        func has(_ place: Int) -> Bool { members?.contains(place) ?? places.contains(place) }
    }

    private func block(of id: ShapeID, at place: Int, in replay: StackReplay) -> ReplayBlock {
        guard !registry.containingKinds.isEmpty, document.namesContainers, document.shapesNaming(id).isEmpty == false else { return ReplayBlock([place]) }
        let held = document.descendants(of: id, containingKinds: registry.containingKinds).compactMap(replay.place(of:))
        return ReplayBlock(replay.sorted([place] + held))
    }

    /// Where the shape's container is in the replay, which it goes no lower than just above; nil for
    /// a shape on the board directly.
    private func floor(of record: AnyShapeRecord, in replay: StackReplay) -> Int? {
        guard record.namesContainer else { return nil }
        return document.container(of: record, containingKinds: registry.containingKinds).flatMap(replay.place(of:))
    }

    private mutating func bringToFront(_ id: ShapeID, in replay: inout StackReplay) {
        guard let place = replay.place(of: id) else { return }
        let block = block(of: id, at: place, in: replay)
        // The top shape that stays.
        var anchor = replay.top, last = block.places.count - 1
        while last >= 0, let top = anchor, top == block.places[last] {
            anchor = replay.below(top)
            last -= 1
        }
        guard last >= 0, !refuses(replay.stack[place]) else { return }
        restack(block, above: anchor, in: &replay)
    }

    private mutating func sendToBack(_ id: ShapeID, in replay: inout StackReplay) {
        guard let place = replay.place(of: id) else { return }
        let record = replay.stack[place]
        let block = block(of: id, at: place, in: replay), floor = floor(of: record, in: replay)
        guard !replay.isBlock(block.places, justAbove: floor), !refuses(record) else { return }
        restack(block, above: floor, in: &replay)
    }

    private mutating func move(_ id: ShapeID, above other: ShapeID, in replay: inout StackReplay) {
        guard id != other, let from = replay.place(of: id), var anchor = replay.place(of: other) else { return }
        let block = block(of: id, at: from, in: replay)
        guard !block.has(anchor) else { return }
        let record = replay.stack[from]
        if let floor = floor(of: record, in: replay), replay.isBelow(anchor, floor) { anchor = floor }
        guard !replay.isBlock(block.places, justAbove: anchor), !refuses(record) else { return }
        restack(block, above: anchor, in: &replay)
    }

    private mutating func move(_ id: ShapeID, below other: ShapeID, in replay: inout StackReplay) {
        guard id != other, let from = replay.place(of: id), let target = replay.place(of: other) else { return }
        let block = block(of: id, at: from, in: replay)
        guard !block.has(target) else { return }
        // Just above the nearest shape below `other` that stays.
        var anchor = replay.below(target)
        while let below = anchor, block.has(below) { anchor = replay.below(below) }
        let record = replay.stack[from]
        if let floor = floor(of: record, in: replay), anchor.map({ replay.isBelow($0, floor) }) ?? true { anchor = floor }
        guard !replay.isBlock(block.places, justAbove: anchor), !refuses(record) else { return }
        restack(block, above: anchor, in: &replay)
    }

    /// Moves `block` to just above the shape at `anchor`, or to the bottom for nil, with keys between
    /// its key and the next shape's that stays, as `restack(_:above:)` does in the document.
    private mutating func restack(_ block: ReplayBlock, above anchor: Int?, in replay: inout StackReplay) {
        var next: Int? = if let anchor { replay.above(anchor) } else { replay.bottom }
        while let above = next, block.has(above) { next = replay.above(above) }
        let low = anchor.flatMap(replay.key(at:)), high = next.flatMap(replay.key(at:)), count = block.places.count
        replay.move(block.places, above: anchor, keys: count == 1 ? [keys.key(between: low, and: high)] : stackingKeys(count, between: low, and: high))
        for place in block.places { noteChanged(replay.id(at: place), reordering: true) }
    }

    /// The document as the replay left it, in one change.
    private mutating func finish(_ replay: StackReplay) {
        guard !replay.keyed.isEmpty else { return }
        tops = [:]
        document.restack(replay.keyed.map { place, key in
            var record = replay.stack[place]
            record.stackingKey = key
            return record
        })
    }

    /// The shape at `index` and what it holds, at any depth, by their indices, ascending: what
    /// restacking it moves.
    private func block(of id: ShapeID, at index: Int) -> [Int] {
        guard !registry.containingKinds.isEmpty, document.namesContainers, document.shapesNaming(id).isEmpty == false else { return [index] }
        return ([index] + document.descendantIndices(of: id, containingKinds: registry.containingKinds)).sorted()
    }

    /// Where the shape's container is in the stack, which it goes no lower than just above; nil for
    /// a shape on the board directly.
    private func floor(of record: AnyShapeRecord) -> Int? {
        guard record.namesContainer else { return nil }
        return document.container(of: record, containingKinds: registry.containingKinds).flatMap { document.index(of: $0) }
    }

    /// Whether `block` (ascending) has `index`: a binary search, as a container's block may be long.
    private static func has(_ block: [Int], _ index: Int) -> Bool {
        var low = 0, high = block.count
        while low < high {
            let middle = (low + high) / 2
            if block[middle] < index { low = middle + 1 } else { high = middle }
        }
        return low < block.count && block[low] == index
    }

    /// Whether the shapes at `block` are just above `anchor`, one after another (at the bottom, for nil).
    private static func isBlock(_ block: [Int], justAbove anchor: Int?) -> Bool {
        let start = (anchor ?? -1) + 1
        return block.enumerated().allSatisfy { $0.element == start + $0.offset }
    }

    /// Moves the shapes at `block` (ascending indices, none of them `anchor`) to just above the shape
    /// at `anchor`, or to the bottom for nil, in their order, with keys between its key and the
    /// next shape's that stays: a shape alone by one key there, as it always was.
    private mutating func restack(_ block: [Int], above anchor: Int?) {
        tops = [:]
        let shapes = document.shapes
        var next = (anchor ?? -1) + 1
        while next < shapes.count, Self.has(block, next) { next += 1 }
        let low = anchor.map { shapes[$0].stackingKey } ?? nil, high = next < shapes.count ? shapes[next].stackingKey : nil
        let ids = block.map { shapes[$0].id }
        if block.count == 1 {
            let from = block[0]
            document.move(from: from, to: anchor.map { from < $0 ? $0 : $0 + 1 } ?? 0, key: keys.key(between: low, and: high))
        } else {
            document.move(block, above: anchor, keys: stackingKeys(block.count, between: low, and: high))
        }
        for id in ids { noteChanged(id, reordering: true) }
    }

    /// `count` keys rising between `low` and `high`: on top, each above the one before, so they stay
    /// short; between two, by halving, so they grow with the logarithm of how many.
    private func stackingKeys(_ count: Int, between low: StackingKey?, and high: StackingKey?) -> [StackingKey] {
        guard count > 0 else { return [] }
        guard high != nil else {
            var made: [StackingKey] = [], previous = low
            for _ in 0..<count {
                let key = keys.key(between: previous, and: nil)
                made.append(key)
                previous = key
            }
            return made
        }
        let middle = keys.key(between: low, and: high), lower = (count - 1) / 2
        return stackingKeys(lower, between: low, and: middle) + [middle] + stackingKeys(count - 1 - lower, between: middle, and: high)
    }

    // MARK: Containers

    /// Puts a shape in a container on this board (a shape of a `ShapeContaining` kind), or, with nil,
    /// on the board directly: what it holds goes with it. Joining raises it, with what it holds, just
    /// above what the container holds already, if it's below that, so it paints above them; leaving
    /// keeps its place. Only a box shape is put in a container, never in itself or in a shape it
    /// holds, nor in one on another board: those ask for nothing. Read-only, it's refused, and so is
    /// a read-only container it would join (services hear it was the container: nothing joins a
    /// locked frame); a shape in a read-only container is read-only, so nothing leaves one either. A
    /// place that judges what it takes (`registrar.admission`) may refuse it too: then nothing joins,
    /// and services hear what the judge names.
    public mutating func setContainer(_ id: ShapeID, to container: ShapeID?) { setContainer([id], to: container) }

    /// Puts shapes in a container on this board, or on the board directly, as `setContainer(_:to:)`
    /// puts each, in one look at what the container holds: those below it rise together, in their
    /// order. For many shapes at once (a selection grouped), where one at a time would look at what
    /// the container holds for each.
    public mutating func setContainer(_ ids: [ShapeID], to container: ShapeID?) {
        var holder: AnyShapeRecord?
        if let container {
            guard let found = document[container], registry.isContainer(found) else { return }
            holder = found
        }
        var joining: [ShapeID] = [], seen: Set<ShapeID> = []
        for id in ids where seen.insert(id).inserted {
            guard let record = document[id], record.box != nil, record.container != container else { continue }
            if let container, let holder {
                guard !isInside(container, id) else { continue }
                var joined = record
                joined.container = container
                guard !refuses(record, becoming: joined) else { continue }
                guard !holds(holder) else {
                    refused.insert(container)
                    return
                }
            } else {
                guard !refuses(record) else { continue }
            }
            joining.append(id)
        }
        if registry.judgesAdmission {
            let place = container.map(ShapePlace.container) ?? .board(board)
            guard refusal(of: joining.compactMap { document[$0] }.map { ($0, to: place) }) == nil else { return }
        }
        join(joining, container)
    }

    /// Whether `shape` is `ancestor`, or in it at any depth, as the board keeps containers (usable or
    /// not): putting `ancestor` in `shape` would make a loop.
    private func isInside(_ shape: ShapeID, _ ancestor: ShapeID) -> Bool {
        var next: ShapeID? = shape, steps = 0
        while let id = next, steps <= document.shapes.count {
            if id == ancestor { return true }
            next = document[id]?.container
            steps += 1
        }
        return false
    }

    /// `setContainer`, asked nothing, for several shapes at once: what settling does once it's worked
    /// out what goes where. Those that join a container rise as `raise(_:into:)` says, together.
    mutating func join(_ ids: [ShapeID], _ container: ShapeID?) {
        // Where what the container holds tops out before they join it, unless one of them is in it
        // already (then worked out with them left out, as they rise).
        var top: Int?
        if let container, !ids.contains(where: { document.containers(of: $0, containingKinds: registry.containingKinds).contains(container) }) {
            top = topIndex(of: container)
        }
        var joined: [ShapeID] = []
        for id in ids where name(container, for: id) { joined.append(id) }
        if let container, !joined.isEmpty { raise(joined, into: container, above: top) }
    }

    /// Where the topmost of a container and what it holds, at any depth, is in the stack, kept for
    /// the transaction while nothing moves in it (`tops`).
    private mutating func topIndex(of container: ShapeID) -> Int? {
        if let top = tops[container] { return top }
        guard let index = document.index(of: container) else { return nil }
        let top = max(index, document.topIndex(heldBy: container, excluding: [], containingKinds: registry.containingKinds) ?? index)
        tops[container] = top
        return top
    }

    /// Names `container` as the shape's, raising nothing; whether that changed it.
    mutating func name(_ container: ShapeID?, for id: ShapeID) -> Bool {
        guard let index = document.index(of: id), document.shapes[index].container != container else { return false }
        // What the containers it leaves hold may top out lower now.
        if !tops.isEmpty { for left in document.containers(of: id, containingKinds: registry.containingKinds) { tops[left] = nil } }
        var record = document.shapes[index]
        record.container = container
        document.replace(at: index, with: record)
        noteChanged(id)
        return true
    }

    /// Raises shapes that have just joined a container, each with what it holds, to just above what
    /// the container held already (or the container itself; `top`, where that tops out, if it's
    /// known), those that are below that, together, in their order. One look at what the container
    /// holds, however many joined it, and none for one joined after another while the stack stays as
    /// it is.
    mutating func raise(_ ids: [ShapeID], into container: ShapeID, above top: Int? = nil) {
        guard let holder = document.index(of: container) else { return }
        var blocks: [(index: Int, block: [Int])] = []
        for id in ids { if let index = document.index(of: id) { blocks.append((index, block(of: id, at: index))) } }
        let anchor = top ?? max(holder, document.topIndex(heldBy: container, excluding: Set(blocks.lazy.flatMap(\.block)),
                                                          containingKinds: registry.containingKinds) ?? holder)
        let rising = Set(blocks.lazy.filter { $0.index < anchor }.flatMap(\.block)).sorted()
        guard !rising.isEmpty else {
            // Nothing moved in the stack: what the container, and those it's in, hold tops out higher.
            let highest = blocks.lazy.compactMap(\.block.last).max() ?? anchor
            for held in [container] + document.containers(of: container, containingKinds: registry.containingKinds) {
                if let kept = tops[held] { tops[held] = max(kept, highest) }
            }
            return
        }
        restack(rising, above: anchor)
    }

    /// A shape added in this transaction stays added, however it changes after.
    private mutating func noteChanged(_ id: ShapeID, reordering: Bool = false) {
        if !changes.added.contains(id) { changes.changed.insert(id) }
        changes.moved.remove(id)
        writes.append(id)
        if reordering { changes.reordered = true }
        didChange = true
    }

    /// First, while the shapes still exist, every plugin's `willDelete` handlers run, in this
    /// transaction, seeing every shape as it was; then every shape bound to one of them, and
    /// stays, lets go of it, as its kind says (`ShapeReferencing`: an arrow's end stays where it's
    /// drawn). Names of them (`ShapeNaming`, a mention) are never looked at: they stay as they
    /// were. Handlers may delete more shapes (a shape's dependents): each shape's handlers run and
    /// it's let go of once, and everything is removed together when the outermost `delete` returns.
    /// Read-only shapes asked for stay, and the others go without them, and so does a shape a rule
    /// keeps (`registrar.keepsOnDelete`), unless the container it's in goes too; but what the handlers and
    /// letting go do, to keep the board whole, goes through, read-only or not: a read-only dependent
    /// goes with the shape it depends on, as a locked shape in tldraw goes with its deleted parent.
    ///
    /// Each shape deleted takes its board with it, and every board under that (whatever its kind:
    /// the file keeps a board by its owner's id; but not the board of a shape a handler moved off the
    /// boards it was under, which stays with it), with no handlers run on them: nothing outside a
    /// board names a shape inside it. A shape asked for whose board, or a board under it, holds a
    /// read-only shape stays, refused, like a read-only shape. A container deleted lets go of what
    /// it holds, which stays where it is, now in the container's own container (the nearest one up
    /// that isn't deleted too), read-only or not; a shape in a read-only container is read-only, so
    /// it stays, as the container does. A shape can't be deleted in the transaction that moved shapes
    /// onto its board, or a board under it (`move(_:to:)`), or settled shapes there (`settle(_:on:)`).
    public mutating func delete(_ ids: Set<ShapeID>) {
        var ids = ids.filter { id in document[id].map { !refuses($0, deleting: true) && !refusesForContents($0) } ?? false }
            .subtracting(deleting).subtracting(enclosing).subtracting(kept)
        // What a handler or the cascade deletes keeps the board whole, so only what was asked for is kept.
        if !isCascading { ids.subtract(keptByRule(of: ids)) }
        guard !ids.isEmpty else { return }
        precondition(movedOnto.allSatisfy { climb($0).ownerHere.map { !ids.contains($0) } ?? true },
                     "a shape can't be deleted in the transaction that moved shapes onto its board, or onto a board under it")
        let isOutermost = deleting.isEmpty
        // Called from a handler or the cascade, it deletes what nobody asked for.
        if isCascading { noteAlong(ids) }
        deleting.formUnion(ids)
        let wasCascading = isCascading
        isCascading = true
        for handler in registry.willDeleteHandlers { handler(ids, &self) }
        takeBound(by: ids)
        letGo(of: ids)
        isCascading = wasCascading
        guard isOutermost else { return }
        if document.namesContainers { release(from: deleting) }
        tops = [:]
        document.remove(deleting)
        for id in deleting {
            writes.append(id)
            if changes.added.remove(id) == nil {                          // added and removed here: never seen
                changes.changed.remove(id)
                changes.moved.remove(id)
                changes.removed.insert(id)
            } else {
                dropStagedBoards(ownedBy: id)
            }
        }
        deleted.formUnion(deleting)
        // The boards the file has under them, a shape moved here from another board included: it owns
        // its boards wherever it is.
        // But not the board of a shape that left them by now (a handler moved it onto another board).
        changes.boardsRemoved.formUnion(file.subtree(deleting).filter { board in board.owner.map { isUnder(deleting, $0) } ?? false })
        // What a handler wrote on a board that goes with the deletion goes with it (`update(_:on:)`).
        for board in changes.boardsRemoved where stagedBoards[board] != nil && !movedOnto.contains(board) {
            stagedBoards[board] = nil
            changes.boardsChanged.remove(board)
        }
        changes.reordered = true
        deleting = []
        didChange = true
    }

    /// Deletes shapes this step put down that come to nothing (a drag's copies, Escaped): nothing keeps them, read-only
    /// (`continuing`) or of a kind a rule keeps when it's deleted (`registrar.keepsOnDelete`).
    public mutating func takeBack(_ ids: Set<ShapeID>) {
        continuing.formUnion(ids)
        delete(ids)
    }

    /// Those of `ids`, asked to be deleted, that a rule keeps (`registrar.keepsOnDelete`), noted refused with what each
    /// rule says of it. One whose container goes goes with it; one whose container is let go of by another farther out is
    /// asked about, as its container stays, and so is what a kept container holds (the outer are asked first). One this step
    /// made (`isOwn`) isn't kept: taking back what was put down leaves nothing.
    private mutating func keptByRule(of ids: Set<ShapeID>) -> Set<ShapeID> {
        guard registry.hasDeleteRules else { return [] }
        let kinds = registry.containingKinds
        let asked = ids.compactMap { id -> (record: AnyShapeRecord, containers: [ShapeID], index: Int)? in
            guard !isOwn(id), let index = document.index(of: id), !registry.deleteRules(for: document.shapes[index].kind).isEmpty else { return nil }
            return (document.shapes[index], document.containers(of: id, containingKinds: kinds), index)
        }.sorted { ($0.containers.count, $0.index) < ($1.containers.count, $1.index) }
        var stays: Set<ShapeID> = []
        for (record, containers, _) in asked where containers.first.map({ !ids.contains($0) || stays.contains($0) }) ?? true {
            var why: String?
            for rule in registry.deleteRules(for: record.kind) where why == nil { why = rule(record, self) }
            guard let why else { continue }
            stays.insert(record.id)
            refused.insert(record.id)
            if !refusalNotes.contains(why) { refusalNotes.append(why) }
        }
        return stays
    }

    /// `delete(_:)` on any board of the file, over that board as this transaction leaves it
    /// (`transaction(on:readingThrough:)`): the handlers run there, with `tx.board` that board and every
    /// shape as it was (bound, in place, in its container), bindings are let go of and containers
    /// released there, and the boards under what is deleted go (`boardsRemoved`), all in this
    /// transaction's commit, so in the same undo step, services hearing the shapes in `elsewhere`. What a
    /// handler wrote on other boards, this one's too, is taken in. A read-only shape there stays, refused
    /// (`refusedShapes`), unless a deletion is keeping the board whole (`isCascading`). The board is
    /// staged but not reserved (`update(_:on:_:)`), so a deletion in the same transaction of its owner,
    /// or above, is allowed and takes what was deleted with the board. Nothing for a board the editor
    /// couldn't show once this transaction commits, or one that goes with a shape deleted earlier. The
    /// owner of this transaction's board, and of each board above it, stays whoever asks for it, a handler
    /// there included (it would take the board this transaction is on; `transact(on:)` commits nothing
    /// then). A shape this transaction brought onto `board` may be deleted there, with the boards it
    /// owns. A shape whose deletion is under way, here or in a transaction that made this one, isn't
    /// deleted again by a handler there: each shape's handlers run once however the boards cross. On
    /// this transaction's own board it's `delete(_:)`.
    public mutating func delete(_ ids: Set<ShapeID>, on board: BoardID) {
        guard board != self.board else { return delete(ids) }
        guard !climb(board).isTaken, var there = transaction(on: board, readingThrough: true) else { return }
        there.kept = kept.union(owners(above: self.board))
        there.enclosing = enclosing.union(deleting)
        there.isCascading = isCascading
        there.movedOnto = movedOnto
        there.delete(ids)
        absorb(there)
    }

    /// `delete(_:on:)` for shapes on whichever boards they are on (`board(containing:)`): one
    /// `delete(_:on:)` a board, the deepest first (ties by the board's name), so the owner of a board
    /// named beside shapes on it goes after them, whose handlers run: the same call on the same file
    /// gives the same file. Nothing for a shape on none.
    public mutating func delete(inFile ids: Set<ShapeID>) {
        var byBoard: [BoardID: Set<ShapeID>] = [:]
        for id in ids { if let board = location(of: id) { byBoard[board, default: []].insert(id) } }
        // The deepest board first, so a board's owner is deleted after the shapes asked for on it, whose handlers run:
        // the same call gives the same file, whatever order a dictionary holds.
        let order = byBoard.keys.map { (board: $0, depth: depth(of: $0)) }
            .sorted { ($0.depth, $0.board.description) > ($1.depth, $1.board.description) }
        for (board, _) in order { delete(byBoard[board] ?? [], on: board) }
    }

    /// How many owners are above a board, each where this transaction leaves it.
    private func depth(of board: BoardID) -> Int {
        var count = 0, current = board, met: Set<BoardID> = []
        while let owner = current.owner, met.insert(current).inserted {
            count += 1
            guard let at = location(of: owner) else { break }
            current = at
        }
        return count
    }

    /// Whether `owner` is one of `ids` or on a board under one of them, each where this transaction leaves it.
    private func isUnder(_ ids: Set<ShapeID>, _ owner: ShapeID) -> Bool {
        var current = owner, met: Set<ShapeID> = []
        while met.insert(current).inserted {
            if ids.contains(current) { return true }
            guard let at = location(of: current), let up = at.owner else { return false }
            current = up
        }
        return false
    }

    /// The owner of `board`, and of each board above it, where this transaction leaves them.
    private func owners(above board: BoardID) -> Set<ShapeID> {
        var owners: Set<ShapeID> = [], current = board, met: Set<BoardID> = []
        while let owner = current.owner, met.insert(current).inserted {
            owners.insert(owner)
            guard let at = location(of: owner) else { break }
            current = at
        }
        return owners
    }

    /// Takes in what a deletion in a transaction over another board did: that board as it leaves it, if
    /// anything went from it; the boards under what went, which go from this one's too, as `delete`
    /// drops them; and what a handler there wrote on other boards (`take` drops these three): the boards
    /// it staged, this one among them (each shape compared with this board as it was: one that differs is
    /// changed, one gone is removed, one that came, moved on or put in, is added, or changed if this
    /// transaction had taken it off, and it is on no other board; the stack changed if the order of its
    /// shapes is not what it was), and the shapes it moved. What this transaction had
    /// brought onto that board and is gone now, named or not, is on no board and brings no boards in.
    private mutating func absorb(_ there: Transaction) {
        takeRefusals(of: there)
        takeInWrites(of: there)
        deleted.formUnion(there.deleted)
        for count in there.deletedAlong { noteAlong(count.kind, count.count) }
        rode.formUnion(there.rode)
        for id in there.deleted { stagedIDs[id] = nil }
        changes.boardsRemoved.formUnion(there.changes.boardsRemoved)
        for gone in there.changes.boardsRemoved where stagedBoards[gone] != nil && !movedOnto.contains(gone) {
            for record in stagedBoards.removeValue(forKey: gone)?.shapes ?? [] { stagedIDs[record.id] = nil }
            changes.boardsChanged.remove(gone)
        }
        for id in there.deleted { dropStagedBoards(ownedBy: id) }
        for (staged, document) in there.stagedBoards where !changes.boardsRemoved.contains(staged) {
            guard staged == self.board else {
                stage(document, on: staged, reserving: there.movedOnto.contains(staged))
                continue
            }
            // What a handler wrote on this board: shapes changed, left, or come (moved on, or put in), as
            // the board is by now against what it was before; one that came is no longer on another board.
            for record in self.document.shapes {
                guard let now = document[record.id] else {
                    writes.append(record.id)
                    if changes.added.remove(record.id) == nil {
                        changes.changed.remove(record.id)
                        changes.moved.remove(record.id)
                        changes.removed.insert(record.id)
                    }
                    continue
                }
                if now != record { noteChanged(record.id, reordering: now.stackingKey != record.stackingKey) }
            }
            for record in document.shapes where self.document[record.id] == nil {
                if changes.removed.remove(record.id) != nil { changes.changed.insert(record.id) } else { changes.added.insert(record.id) }
                writes.append(record.id)
                stagedIDs[record.id] = nil
            }
            if !document.shapes.lazy.map(\.id).elementsEqual(self.document.shapes.lazy.map(\.id)) { changes.reordered = true }
            self.document = document
            tops = [:]
            didChange = true
        }
        if there.didChange { stage(there.document, on: there.board, reserving: false) }
        for (id, staged) in there.stagedIDs where staged != self.board {
            stagedIDs[id] = staged
            writes.append(id)
        }
    }

    /// Every shape that names one of `deleted` as its container, and stays, goes into the nearest
    /// container above that one that isn't deleted, or onto the board directly: as the board keeps
    /// containers, usable or not, read-only or not, keeping the board whole as letting go does. It
    /// keeps its place in the stack, which is above that container's.
    private mutating func release(from deleted: Set<ShapeID>) {
        for container in deleted {
            let named = document.shapesNaming(container)
            guard !named.isEmpty else { continue }
            var target = document[container]?.container, steps = 0
            while let id = target, deleted.contains(id), steps <= document.shapes.count {
                target = document[id]?.container
                steps += 1
            }
            for id in named where !deleted.contains(id) {
                guard let index = document.index(of: id) else { continue }
                var record = document.shapes[index]
                record.container = target
                document.replace(at: index, with: record)
                noteChanged(id)
            }
        }
    }

    /// Whether this transaction keeps a shape because of what its board holds, and notes that it
    /// did: the file has a board of its own, or under it, that holds a read-only shape (one brought
    /// from another board has its boards still; one put in with this transaction has none). As
    /// `refuses`, not while a deletion is keeping the board whole.
    private mutating func refusesForContents(_ record: AnyShapeRecord) -> Bool {
        guard !isCascading, registry.hasReadOnlyRules else { return false }
        let boards = file.subtree([record.id])
        guard boards.contains(where: { file.contents($0).shapes.contains(where: registry.isKeptWhole) }) else { return false }
        refused.insert(record.id)
        return true
    }

    /// The boards an insert brought with `owner`, and those under them, no longer go in.
    private mutating func dropStagedBoards(ownedBy owner: ShapeID) {
        var owners = [owner], next = 0
        while next < owners.count {
            let owner = owners[next]
            next += 1
            guard let board = stagedBoards.removeValue(forKey: BoardID(owner: owner)) else { continue }
            changes.boardsAdded.remove(BoardID(owner: owner))
            changes.boardsChanged.remove(BoardID(owner: owner))
            for record in board.shapes {
                stagedIDs[record.id] = nil
                owners.append(record.id)
            }
        }
    }

    /// Deletes these shapes as `delete` does, refusing none: what discarding shapes the app keeps
    /// aside does, on each board they're on.
    mutating func discard(_ ids: Set<ShapeID>) {
        let wasCascading = isCascading, along = deletedAlong
        isCascading = true
        delete(ids)
        isCascading = wasCascading
        deletedAlong = along                        // shapes put aside were asked for
    }

    /// Adds `count` shapes of `kind` to what this transaction deleted along.
    private mutating func noteAlong(_ kind: ShapeKind, _ count: Int) {
        if let at = deletedAlong.firstIndex(where: { $0.kind == kind }) {
            deletedAlong[at].count += count
        } else {
            deletedAlong.append(KindCount(kind: kind, count: count))
        }
    }

    /// Counts these shapes, still in the document, as deleted along.
    private mutating func noteAlong(_ ids: Set<ShapeID>) {
        for id in ids { if let kind = document[id]?.kind { noteAlong(kind, 1) } }
    }

    /// Every shape bound to a shape of `ids` whose kind takes bound shapes along (`TakesBoundShapes`) is deleted
    /// with it, but a read-only one (a lock on it, on a container it is in, or on the board), which lets go where
    /// it is drawn below, as a read-only shape does for any kind. Nested in this deletion, so its handlers run, what is
    /// bound to it goes or lets go, and everything is removed together, read-only or not as a cascade has it. The
    /// cheapest test first: a deletion of no such kind costs a set lookup an id. Bindings are on their shape's board,
    /// so only this one's shapes are looked at.
    private mutating func takeBound(by ids: Set<ShapeID>) {
        let taking = registry.takingBoundKinds, kinds = registry.referencingKinds
        guard !taking.isEmpty, !kinds.isEmpty else { return }
        let takers = ids.filter { id in document[id].map { taking.contains($0.kind) } ?? false }
        guard !takers.isEmpty else { return }
        let context = shapes
        var taken: Set<ShapeID> = []
        document.shapes.forEach { record in
            guard kinds.contains(record.kind), !deleting.contains(record.id), !isReadOnly(record),
                  record.boundShapes(in: context).contains(where: takers.contains) else { return }
            taken.insert(record.id)
        }
        delete(taken)
    }

    /// Every shape bound to one of `ids`, and isn't being deleted too, lets go of it, read-only or
    /// not (`delete` runs this cascading): letting go keeps it as it's drawn, and a shape can't stay
    /// bound to one that's gone. One whose kind can't (it's bound to a shape it can't find) is left as
    /// it was. Only the kinds that bind are asked (`referencingKinds`); names (`ShapeNaming`) are
    /// never looked at.
    private mutating func letGo(of ids: Set<ShapeID>) {
        let kinds = registry.referencingKinds
        guard !kinds.isEmpty else { return }
        let context = shapes
        var released: [AnyShapeRecord] = []
        document.shapes.forEach { record in
            guard kinds.contains(record.kind), !deleting.contains(record.id),
                  let letGo = record.remappingReferences({ ids.contains($0) ? nil : $0 }, in: context), letGo != record else { return }
            released.append(letGo)
        }
        for record in released { update(record.id) { $0 = record } }
    }

    // MARK: Parts taken out and moved

    /// The stand-ins whose record names `shape` (a reference pill for a table), with the board each is on as this transaction
    /// leaves the file: the editor's stand-in lookup (`registrar.standInLookup`, Topology's), read as the file was before this
    /// transaction, and the stand-ins this transaction put in earlier that name it (what the lookup says a record names), which the
    /// index doesn't hold yet (a pill a ⌘L pick or a script put down, then a row taken out in the same step). None without a
    /// lookup. In order of id, so the same call on the same file makes the same file (the lookup itself has no order).
    public func standIns(naming shape: ShapeID) -> [(id: ShapeID, board: BoardID)] {
        var found: [(id: ShapeID, board: BoardID)] = file.standIns(shape).compactMap { id in location(of: id).map { (id, $0) } }
        if !inserted.isEmpty, let names = registry.standInNames {
            var seen = Set(found.map(\.id))
            for id in inserted where !seen.contains(id) {
                guard let board = location(of: id), let record = contents(of: board)[id], names(record, registry) == shape else { continue }
                seen.insert(id)
                found.append((id, board))
            }
        }
        return found.sorted { $0.id.description < $1.id.description }
    }

    /// The shapes whose records name `shape` as a value (a note whose text mentions one of its rows), with the board each is on
    /// as this transaction leaves the file: the editor's lookup (`registrar.standInLookup(_:names:namers:)`, Topology's), read as
    /// the file was before this transaction, so what this transaction wrote naming it isn't among them. None without a lookup. In
    /// order of id. What `moveParts` renames a moved part's names in (a mention of a row).
    public func shapesNaming(_ shape: ShapeID) -> [(id: ShapeID, board: BoardID)] {
        file.namers(shape).compactMap { id in location(of: id).map { (id, $0) } }.sorted { $0.id.description < $1.id.description }
    }

    /// The bindings a part reaches through a pill: for each part of `parts`, each stand-in that names its shape, by the board it
    /// is on, as the address a binding through it names (the pill and the part: a key to a column on another board) with the
    /// part's own address.
    private func throughStandIns(_ parts: some Sequence<PartAddress>) -> [BoardID: [PartAddress: PartAddress]] {
        var through: [BoardID: [PartAddress: PartAddress]] = [:]
        var asked: [ShapeID: [(id: ShapeID, board: BoardID)]] = [:]
        for address in parts {
            let pills = asked[address.shape] ?? standIns(naming: address.shape)
            asked[address.shape] = pills
            for pill in pills { through[pill.board, default: [:]][PartAddress(pill.id, part: address.part)] = address }
        }
        return through
    }

    /// The shapes on `board` that bind one of `addresses`, but read-only ones, each with the addresses it binds.
    private func binding(_ addresses: [PartAddress: PartAddress], on board: BoardID) -> [(record: AnyShapeRecord, bound: [PartAddress])] {
        let kinds = registry.referencingKinds, there = contents(of: board), boardIsReadOnly = board == self.board ? isBoardReadOnly : isReadOnly(board: board)
        var found: [(record: AnyShapeRecord, bound: [PartAddress])] = []
        there.shapes.forEach { record in
            guard kinds.contains(record.kind), !deleting.contains(record.id), !boardIsReadOnly, !registry.isReadOnly(record, in: there) else { return }
            let bound = record.boundParts(in: registry).filter { addresses[$0] != nil }
            if !bound.isEmpty { found.append((record, bound)) }
        }
        return found
    }

    /// Parts just taken out of their shapes on this board (rows deleted by the writer that writes them): every shape
    /// bound to one of them goes, counted in `deletedAlong`, when the part's shape is of a kind that takes bound shapes
    /// (`TakesBoundShapes`); else it's bound to that shape as a whole. A read-only one stays as it is, still naming the
    /// part, drawn where the part was. A binding that reaches a part through a pill for its shape (a key to a column on
    /// another board: the pill, with the part on the binding) is reached the same way, on the pill's board, in this step
    /// (`standIns(naming:)`): it goes, or is bound to the pill as a whole. One pass over each board's binding shapes; none
    /// for a list of no parts. The writer of a kind's parts calls it whenever parts go, so nothing is left bound to a part
    /// that's gone. Returns what it deleted, on whichever board.
    @discardableResult
    public mutating func removeParts(_ parts: Set<PartAddress>) -> Set<ShapeID> {
        let parts = parts.filter { $0.part != nil }
        let kinds = registry.referencingKinds
        guard !parts.isEmpty, !kinds.isEmpty else { return [] }
        let taking = registry.takingBoundKinds
        var through = throughStandIns(parts)
        var here = Dictionary(parts.map { ($0, $0) }) { first, _ in first }
        here.merge(through.removeValue(forKey: board) ?? [:]) { first, _ in first }
        // What a binding to `addresses` does: goes with a part of a taking shape, else binds the shape (or the pill) as a whole.
        func plan(_ addresses: [PartAddress: PartAddress], on board: BoardID) -> (taken: Set<ShapeID>, rebound: [AnyShapeRecord]) {
            var taken: Set<ShapeID> = [], rebound: [AnyShapeRecord] = []
            for (record, bound) in binding(addresses, on: board) {
                if bound.contains(where: { address in addresses[address].flatMap { document[$0.shape] }.map { taking.contains($0.kind) } ?? false }) {
                    taken.insert(record.id)
                } else if let whole = record.movingParts(in: registry, { addresses[$0] != nil ? PartAddress($0.shape) : $0 }) {
                    rebound.append(whole)
                }
            }
            return (taken, rebound)
        }
        let local = plan(here, on: board)
        for record in local.rebound { update(record.id) { $0 = record } }
        var gone: Set<ShapeID> = []
        let wasCascading = isCascading
        isCascading = true
        if !local.taken.isEmpty {
            delete(local.taken)
            gone.formUnion(local.taken)
        }
        for (other, addresses) in through.sorted(by: { $0.key.description < $1.key.description }) where mayWrite(on: other) {
            let far = plan(addresses, on: other)
            for record in far.rebound { update(record.id, on: other) { $0 = record } }
            if !far.taken.isEmpty {
                delete(far.taken, on: other)
                gone.formUnion(far.taken)
            }
        }
        isCascading = wasCascading
        return gone
    }

    /// Parts moved to other places on this board (a row into another table, out into a new one): every shape bound to one
    /// is bound to where it went (`moves`: a part of another shape, or a shape as a whole, part nil), but a read-only one,
    /// left as it was; every shape whose values name one (a note's mention of a row: `ShapeNaming.renamingParts`), found by the
    /// editor's lookup (`shapesNaming`), names where it went, on any board it may write, but a read-only one; then every
    /// `partsMoved` handler hears the moves, so what names a part as a value in a way of its own renames it. A part
    /// that moves within its shape keeps its address and needs nothing. A binding that reaches a moved part through a pill
    /// for its shape (`standIns(naming:)`) follows it on the pill's board in this step: to the part moved to, through the same
    /// pill when it stays in that shape, else straight to the shape it went to when that is on the pill's board, else through
    /// a pill there that stands for it; with none of those, it is bound to the pill as a whole (no pill is made here).
    /// A key may be a shape as a whole (part nil): a shape that was all its one row, gone as the row went into another shape
    /// (an endpoint taken out of its API, put back), so a value that names that shape as a whole (a mention of it) names the
    /// row where it went, and the handlers hear it; a binding is to parts alone (`boundParts`), so none is to such a key.
    public mutating func moveParts(_ moves: [PartAddress: PartAddress]) {
        let moves = moves.filter { $0.key != $0.value }
        guard !moves.isEmpty else { return }
        let kinds = registry.referencingKinds
        if !kinds.isEmpty {
            var through = throughStandIns(moves.keys)
            let local = through.removeValue(forKey: board) ?? [:]
            var moved: [AnyShapeRecord] = []
            document.shapes.forEach { record in
                guard kinds.contains(record.kind), !deleting.contains(record.id), !isReadOnly(record),
                      record.boundParts(in: registry).contains(where: { moves[$0] != nil || local[$0] != nil }),
                      let rebound = record.movingParts(in: registry, { address in
                          moves[address] ?? local[address].flatMap { reach(moves[$0], from: address, on: board) } ?? address
                      }) else { return }
                moved.append(rebound)
            }
            for record in moved { update(record.id) { $0 = record } }
            for (other, addresses) in through.sorted(by: { $0.key.description < $1.key.description }) where mayWrite(on: other) {
                for (record, _) in binding(addresses, on: other) {
                    guard let rebound = record.movingParts(in: registry, { address in
                        addresses[address].flatMap { reach(moves[$0], from: address, on: other) } ?? address
                    }) else { continue }
                    update(record.id, on: other) { $0 = rebound }
                }
            }
        }
        renameNamedParts(moves)
        for handler in registry.partsMovedHandlers { handler(moves, &self) }
    }

    /// The names of moved parts in the values of shapes that name their shapes (`shapesNaming`: the editor's index, as the file
    /// was before this step), renamed to where they went, and of a shape moved as a whole (a key with no part) where it went:
    /// on any board this step may write, a read-only shape left as it was.
    private mutating func renameNamedParts(_ moves: [PartAddress: PartAddress]) {
        guard !registry.namingKinds.isEmpty else { return }
        var asked: Set<ShapeID> = [], namers: [(id: ShapeID, board: BoardID)] = [], seen: Set<ShapeID> = []
        for from in moves.keys where asked.insert(from.shape).inserted {
            for namer in shapesNaming(from.shape) where seen.insert(namer.id).inserted { namers.append(namer) }
        }
        for namer in namers.sorted(by: { $0.id.description < $1.id.description }) where mayWrite(on: namer.board) && !deleting.contains(namer.id) {
            guard !climb(namer.board).isTaken, let record = contents(of: namer.board)[namer.id] else { continue }
            if namer.board == board {
                guard !isReadOnly(record) else { continue }
            } else {
                guard let there = transaction(on: namer.board), !there.isReadOnly(record) else { continue }
            }
            guard let renamed = record.renamingNamedParts({ moves[$0] }, in: registry) else { continue }
            update(namer.id, on: namer.board) { $0 = renamed }
        }
    }

    /// Where a binding through the pill at `pill` (its address names the pill and the moved part) goes once the part went to
    /// `moved`, on `board`, the pill's: see `moveParts`.
    private func reach(_ moved: PartAddress?, from pill: PartAddress, on board: BoardID) -> PartAddress {
        guard let moved else { return pill }
        let pills = file.standIns(moved.shape)
        // Still in the shape the pill stands for: through the pill.
        if pills.contains(pill.shape) { return PartAddress(pill.shape, part: moved.part) }
        if location(of: moved.shape) == board { return moved }
        // Of several pills there, the same one every time.
        if let other = pills.filter({ location(of: $0) == board }).min(by: { $0.description < $1.description }) {
            return PartAddress(other, part: moved.part)
        }
        return PartAddress(pill.shape)
    }

    // MARK: Turning, and moving to another board

    /// Turns a shape into another kind: `record`'s kind and props in place of its own, the same shape
    /// otherwise. It keeps its id, so whatever binds or names it still does (an arrow's end, a
    /// mention), its place in the stack, its container and its metadata, and the values of its added
    /// properties that its new kind holds too (a title); `record`'s added values fill in the rest
    /// (defaults, or what a placement set), and its id, stacking key and container are ignored. Only
    /// a box shape is in a container, so one turned into a kind with no box is on the board directly.
    /// The new kind must be installed, and accept `record`'s props. A container (`ShapeContaining`)
    /// turned into a kind that isn't one lets go of what it holds, as deleting it does: those shapes
    /// stay where they are, in its own container. A shape of a kind that owns boards (`BoardOwning`)
    /// whose board holds shapes can only be turned into a kind that owns boards, so no board is left
    /// without an owner: move its shapes out first.
    ///
    /// Returns whether the shape is now as `record` says. It isn't for a shape that isn't on this
    /// board or is kept aside, one whose new frame isn't finite (as `update` drops it), and a read-only
    /// shape (or one in a read-only container, or on a read-only board), refused as `update` refuses
    /// it, which services hear.
    @discardableResult
    public mutating func turn(_ id: ShapeID, into record: AnyShapeRecord) -> Bool {
        precondition(registry.definition(for: record.kind)?.erasedAccepts(record) == true,
                     "no installed plugin defines \(record.kind) shapes with these props")
        guard let index = document.index(of: id), !document.shapes[index].isOpaque else { return false }
        let old = document.shapes[index]
        var new = AnyShapeRecord(id: id, kind: record.kind, props: record.props, stackingKey: old.stackingKey, meta: old.meta)
        new.added = record.added
        new.added.overlay(old.added)
        if new.box != nil { new.containerBits = old.containerBits }
        new = registry.propertyTable.normalized(new)
        if new.added != old.added || new.kind != old.kind { new = keptInStep(new, before: old) }
        guard new.box?.isFinite ?? true else { return false }
        precondition(!registry.ownsShowableBoard(old) || registry.boardOwningKinds.contains(new.kind) || contents(of: BoardID(owner: id)).shapes.isEmpty,
                     "a shape that owns a board with shapes can only be turned into a kind that owns boards: move its shapes out first")
        guard new != old else { return true }
        guard !refuses(old, becoming: new) else { return false }
        if registry.isContainer(old), !registry.isContainer(new) { release(from: [id]) }
        tops = [:]
        document.replace(at: index, with: new)
        noteChanged(id)
        return true
    }

    /// `turn(_:into:)` a shape of `props`' kind, with those props and the defaults of its added
    /// properties.
    @discardableResult
    public mutating func turn<P: ShapeProps>(_ id: ShapeID, into props: P) -> Bool {
        turn(id, into: AnyShapeRecord(ShapeRecord(props)))
    }

    /// Moves shapes on this board onto the board `owner` owns (a shape on this board of a kind that
    /// owns boards, not among them), as `move(_:to:)` moves them. It's false, nothing moving and
    /// nothing refused, for an `owner` that isn't on this board or owns no board (a shape whose turn
    /// into a kind that owns one was refused).
    @discardableResult
    public mutating func move(_ ids: Set<ShapeID>, toBoardOwnedBy owner: ShapeID) -> Bool {
        // An owner that isn't here, or owns no board (a turn into a kind that owns one was refused):
        // nothing to move onto, so nothing moves.
        guard let holder = document[owner], registry.ownsShowableBoard(holder) else { return false }
        return move(ids, to: BoardID(owner: owner))
    }

    /// What a move of `moving` (shapes on this board and what they hold, at any depth) would leave behind,
    /// let go of both ends: the read-only shapes bound to some of them and to nothing else (a locked arrow
    /// between two of them), which `move(_:to:)` doesn't take along. A caller that must leave nothing
    /// read-only behind names them among what it moves, so the move refuses them (Transform's container
    /// channel, `place(_:taking:)`). O(the board).
    public func readOnlyShapes(boundOnlyTo moving: Set<ShapeID>) -> [ShapeID] {
        let referencing = registry.referencingKinds
        guard !referencing.isEmpty, !moving.isEmpty else { return [] }
        let context = shapes
        var found: [ShapeID] = []
        document.shapes.forEach { record in
            guard referencing.contains(record.kind), !moving.contains(record.id), holds(record),
                  record.isBound(onlyTo: moving, in: context) else { return }
            found.append(record.id)
        }
        return found
    }

    /// Moves shapes on this board onto another board of the file, under their ids: on top of what that
    /// board holds as this transaction leaves it (`contents(of:)`), in their order, each with its props,
    /// added values and metadata, and with what it owns (a board goes with its owner wherever that is).
    /// What a container among them holds goes with it, at any depth, and so does a shape that binds
    /// (`ShapeReferencing`: an arrow) to some of what moves and to nothing else, wherever it is on this
    /// board and whether it was named or not, unless it's read-only: a read-only one stays, and lets go
    /// of what moves below. Such a shape is judged against what moves before any of them joined, so one
    /// bound only to another that rides along stays and lets go of it, whatever the order of the stack;
    /// `rodeAlong` names them, for a caller that puts what moved down (`translate(_:by:on:)`) to translate
    /// them too. (tldraw's move between pages takes only the shapes it is given and their
    /// descendants, and an arrow it isn't given stays, unbound.) A shape stays in a container that
    /// moves with it, and is in none there otherwise, until it's put down there (`settle(_:on:)`). Ids
    /// not on this board are passed over. The commit says the board is new to the file (`boardsAdded`),
    /// or changed if it held shapes already (`boardsChanged`; the root always), and what moved removed
    /// from this one; undoing it puts every shape back, in its place in the stack.
    ///
    /// Bindings (`ShapeReferencing`: an arrow's ends) are to shapes on the same board, so those across
    /// the edge are let go of, as deleting the shape would: a shape that stays lets go of what moves
    /// (an arrow's end stays where it's drawn), and one that moves of what stays, read-only or not. An
    /// arrow bound only to shapes that move isn't across the edge: it moves with them.
    /// Names (`ShapeNaming`: a mention) may be of a shape on any board, and stay as they are.
    ///
    /// All or nothing for read-only shapes: if a shape that would move is read-only (or in a read-only
    /// container, or this board is read-only), or the board's owner is (as `setContainer` holds a
    /// container, on its own board as this transaction leaves it, a board up the tree from it being
    /// read-only too: the board itself is), nothing moves, services hear which were refused
    /// (`refusedShapes`), and this returns false. What judges what a place takes (`registrar.admission`)
    /// isn't asked here: what moves whole (each shape no other moving one holds, with what it carries) is
    /// judged where it's put down on that board (`settle(_:on:)`), from where it was when the transaction
    /// began, or, put down nowhere, where it is as the transaction ends, a refusal then committing nothing
    /// (`CanvasEditor.transact`). It's false too, nothing moving and nothing refused, for a board the
    /// editor couldn't show once this transaction commits (`canShow`'s rule, each owner on the way up
    /// where this transaction leaves it: one not in the file, kept aside, or of a kind that owns no
    /// board). Nothing else is asked of a shape that moves (no handlers run). `board` can't be this
    /// one, one going with a shape this transaction deleted, or the board of a shape that moves or one
    /// under it (a loop); and a shape that owns a board shapes were moved onto, or is above one, can't
    /// be deleted in the same transaction.
    @discardableResult
    public mutating func move(_ ids: Set<ShapeID>, to board: BoardID) -> Bool {
        precondition(board != self.board, "shapes can't move onto the board they're on")
        let kinds = registry.containingKinds
        var moving: Set<ShapeID> = []
        for id in ids where document[id] != nil {
            moving.insert(id)
            moving.formUnion(document.descendants(of: id, containingKinds: kinds))
        }
        let way = climb(board)
        precondition(!way.isTaken, "shapes can't move onto a board that goes with a shape deleted in the same transaction")
        precondition(way.ownerHere.map { !moving.contains($0) } ?? true,
                     "a shape can't move onto its own board or one under it, nor onto those of a shape a container that moves holds")
        // A board it couldn't show (an owner kept aside, or of a kind that owns none: a turn into one
        // refused): nothing to move onto, so nothing moves.
        guard way.canShow else { return false }
        guard !moving.isEmpty else { return true }
        // Every shape refused is noted, so each is heard refused.
        var isRefused = false
        if let owner = board.owner, holdsOwner(owner) {
            refused.insert(owner)
            isRefused = true
        }
        for index in moving.compactMap({ document.index(of: $0) }).sorted() where refuses(document.shapes[index]) { isRefused = true }
        guard !isRefused else { return false }
        // Bindings, both ways, while every shape is still here: an arrow lets go of an end where it's
        // drawn. One bound only to shapes that move moves with them, unless it's read-only (it stays,
        // and lets go below, as a lock doesn't stand in the way of a move being whole).
        let referencing = registry.referencingKinds
        if !referencing.isEmpty {
            let context = shapes, movers = moving
            for record in document.shapes where referencing.contains(record.kind) && !movers.contains(record.id) {
                if !holds(record), record.isBound(onlyTo: movers, in: context) {
                    moving.insert(record.id)
                    rode.insert(record.id)
                }
            }
            let wasCascading = isCascading
            isCascading = true
            for record in document.shapes where referencing.contains(record.kind) {
                let isMoving = moving.contains(record.id)
                guard let released = record.remappingReferences({ moving.contains($0) == isMoving ? $0 : nil }, in: context),
                      released != record else { continue }
                update(record.id) { $0 = released }
            }
            isCascading = wasCascading
        }
        // Off this board, as they are by now, back to front, each in the container it's in if that
        // moves too.
        var leaving: [AnyShapeRecord] = []
        for index in moving.compactMap({ document.index(of: $0) }).sorted() {
            var record = document.shapes[index]
            if let container = record.container, !moving.contains(container) { record.container = nil }
            leaving.append(record)
        }
        tops = [:]
        document.remove(moving)
        for id in moving {
            writes.append(id)
            if changes.added.remove(id) == nil {                          // added and moved here: never on this board
                changes.changed.remove(id)
                changes.moved.remove(id)
                changes.removed.insert(id)
            }
        }
        // On the other, above what it holds as this transaction leaves it.
        var target = contents(of: board)
        for var record in leaving {
            record.stackingKey = keys.key(between: target.shapes.last?.stackingKey, and: nil)
            target.append(record)
        }
        stage(target, on: board)
        for id in moving { stagedIDs[id] = board }
        // What moves whole comes into that board, judged where it's put down there (`settle(_:on:)`), or,
        // put down nowhere, where it is as the transaction ends (`judgeCrossings`).
        if registry.judgesAdmission {
            crossing.formUnion(leaving.lazy.filter { $0.box != nil && $0.container == nil }.map(\.id))
        }
        changes.reordered = true
        return true
    }

    /// Moves shapes on any board of the file onto another, as `move(_:to:)` moves this board's: from
    /// `source` as this transaction leaves it, onto `destination` (this board too: on top of what it
    /// holds, the shapes `added` here, or `changed` if they were here before this transaction), with
    /// what a container among them holds and the boards they own, their bindings across the edge let
    /// go both ways, names kept, all or nothing for read-only shapes there and for `destination`'s
    /// owner. The commit says `source` changed (`boardsChanged`, what left it `elsewhere`); undoing it
    /// puts every shape back. False, nothing moving and nothing refused, for a `source` or a
    /// `destination` the editor couldn't show once this transaction commits. On this board it's
    /// `move(_:to:)`; `destination` can't be `source`, nor under a shape that moves (a loop).
    @discardableResult
    public mutating func move(_ ids: Set<ShapeID>, from source: BoardID, to destination: BoardID) -> Bool {
        guard source != board else { return move(ids, to: destination) }
        precondition(destination != source, "shapes can't move onto the board they're on")
        guard var there = transaction(on: source, readingThrough: true) else { return false }
        let moved = there.move(ids, to: destination)
        takeRefusals(of: there)
        takeFileValues(of: there)
        guard moved else { return false }
        // The lines they stood in there close up, as a step on that board would have them.
        there.makeRoom()
        rode.formUnion(there.rode)
        if there.didChange { stage(there.document, on: source) }
        for (staged, document) in there.stagedBoards {
            guard staged == board else {
                stage(document, on: staged)
                continue
            }
            // Onto this board: on top of `document` as it was read, so it's `document` with them on top.
            let arrived = Set(there.stagedIDs.lazy.filter { $0.value == staged }.map(\.key))
            self.document = document
            tops = [:]
            for id in arrived {
                if changes.removed.remove(id) != nil { changes.changed.insert(id) } else { changes.added.insert(id) }
                writes.append(id)
                stagedIDs[id] = nil
            }
            changes.reordered = true
            didChange = true
        }
        for (id, staged) in there.stagedIDs where staged != board {
            stagedIDs[id] = staged
            writes.append(id)
        }
        return true
    }

    /// `move(_:above:)` on another board of the file, over that board as this transaction leaves it,
    /// as `translate(_:by:on:)` moves shapes there: what this transaction brought there isn't held, and
    /// a read-only shape that was there stays, refused. On this transaction's own board it's
    /// `move(_:above:)`; a board the editor couldn't show changes nothing.
    public mutating func move(_ id: ShapeID, above other: ShapeID, on board: BoardID) {
        guard board != self.board else { return move(id, above: other) }
        guard var there = transaction(on: board) else { return }
        there.move(id, above: other)
        take(there)
    }

    /// `move(_:below:)` on another board of the file, as `move(_:above:on:)` restacks there.
    public mutating func move(_ id: ShapeID, below other: ShapeID, on board: BoardID) {
        guard board != self.board else { return move(id, below: other) }
        guard var there = transaction(on: board) else { return }
        there.move(id, below: other)
        take(there)
    }

    /// Moves shapes on another board of the file by `delta` (world units), as `translate` moves them on
    /// this one (what a container holds goes along): over that board as this transaction leaves it
    /// (`contents(of:)`), as `settle(_:on:)` settles there, so what `move(_:to:)` took there goes where
    /// it should there after its bindings across the edge were let go where it was drawn. What this
    /// transaction brought there (moved, or in with its owner) isn't held, as what it adds here isn't;
    /// a read-only shape that was there before stays, refused (`refusedShapes`). On this transaction's
    /// own board it's `translate`; a board the editor couldn't show moves nothing. `board` can't be one
    /// going with a shape this transaction deleted.
    public mutating func translate(_ ids: Set<ShapeID>, by delta: CGPoint, on board: BoardID) {
        guard board != self.board else { return translate(ids, by: delta) }
        guard var there = transaction(on: board) else { return }
        there.translate(ids, by: delta)
        placedElsewhere.formUnion(there.changes.changed)
        take(there)
    }

    // MARK: Writing to other boards

    /// The board a shape is on, as this transaction leaves the file: this one; the one it moved the
    /// shape onto, or brought it in on; else the file's. Nil for a shape on no board of the file, and
    /// for one this transaction deleted or took the board of.
    public func board(containing id: ShapeID) -> BoardID? { location(of: id) }

    /// Changes one shape on any board of the file, as `update(_:_:)` changes one on this board: its id,
    /// stacking key and container stay as they were, and the change lands in this transaction's commit,
    /// so it is in the same undo step as everything else the transaction does, and undo and redo put
    /// the other board's shape back and again exactly, with this board's. The board is read as this
    /// transaction leaves it (`contents(of:)`), so a shape moved onto it, or inserted with it, can be
    /// written there. Services hear it as a commit that changed that board (`ChangeSet.boardsChanged`,
    /// the shape in `elsewhere`), in the same commit as this board's.
    ///
    /// Nothing happens for a shape that isn't on `board`, for a board the editor couldn't show once this
    /// transaction commits (`canShow`'s rule: an owner kept aside, or of a kind that owns no board), or
    /// for one that goes with a shape this transaction deleted. A shape written to in a `willDelete`
    /// handler on a board that goes with the same deletion leaves no trace: the board is gone, and undo
    /// brings it back as it was.
    ///
    /// Read-only shapes and boards are held as on this board: a shape that was there before the
    /// transaction and is read-only (or in a read-only container, or on a read-only board) keeps its
    /// change only if it leaves the shape no longer read-only, and is noted in `refusedShapes`, which
    /// services hear refused once the transaction is done; what this transaction put on that board
    /// isn't held. Inside a deletion keeping the board whole (a `willDelete` handler) nothing is held,
    /// as nothing is on this board: the handler's writes go through a lock, a read-only shape
    /// depending on what's deleted among them, wherever it is.
    ///
    /// On this transaction's own board it's `update(_:_:)`. It can't reach the board shown from a
    /// transaction on another board (`transact(on:)` commits nothing then, as when it moves shapes onto
    /// it).
    public mutating func update(_ id: ShapeID, on board: BoardID, _ body: (inout AnyShapeRecord) -> Void) {
        guard board != self.board else { return update(id, body) }
        guard !climb(board).isTaken, var there = transaction(on: board), there.document[id] != nil else { return }
        there.isCascading = isCascading
        // `there` reads the board as this transaction leaves it, sharing its storage with the copy this one
        // has staged: a write would copy the board's whole array of shapes, again for every shape written
        // (n shapes on a board of m cost n times m). This transaction lets go of its copy while `there`
        // writes, and takes the result back (or the copy, if nothing changed).
        let wasStaged = stagedBoards.removeValue(forKey: board) != nil
        there.update(id, body)
        if there.didChange {
            take(there, reserving: false)
        } else {
            takeRefusals(of: there)
            if wasStaged { stagedBoards[board] = there.document }
        }
    }

    /// `insert(_:)` on another board of the file, over that board as this transaction leaves it: a shape put back where it was
    /// (a key a cut took from a board that holds a pill for the table) is on top of what the board holds there, as an insert
    /// here is, and nothing is held of it. Nothing for an id that is on some board already (unless this transaction deleted it),
    /// for a board the editor couldn't show once this transaction commits, and for a read-only board, whose owner services hear
    /// refused. On this transaction's own board it's `insert(_:)`.
    public mutating func insert(_ record: AnyShapeRecord, on board: BoardID) {
        guard board != self.board else { return insert(record) }
        guard isNewToFile(record.id), !climb(board).isTaken, var there = transaction(on: board) else { return }
        there.isCascading = isCascading
        // `there` reads the board as this transaction leaves it, sharing its storage with the copy this one has staged
        // (`update(_:on:_:)`): this one lets go of its copy while `there` writes, and takes the result back.
        let wasStaged = stagedBoards.removeValue(forKey: board) != nil
        there.insert(record)
        if there.didChange {
            take(there, reserving: false)
            stagedIDs[record.id] = board
            inserted.append(record.id)
        } else {
            takeRefusals(of: there)
            if wasStaged { stagedBoards[board] = there.document }
        }
    }

    /// `update(_:on:_:)`, with the shape's props typed.
    public mutating func update<P: ShapeProps>(_ id: ShapeID, on board: BoardID, as _: P.Type, _ body: (inout ShapeRecord<P>) -> Void) {
        update(id, on: board) { $0.modify(as: P.self, body) }
    }

    /// `update(_:on:_:)` on whichever board the shape is on (`board(containing:)`); nothing for a shape
    /// on none.
    public mutating func update(inFile id: ShapeID, _ body: (inout AnyShapeRecord) -> Void) {
        guard let board = location(of: id) else { return }
        update(id, on: board, body)
    }

    /// `update(inFile:_:)` with the shape's props typed.
    public mutating func update<P: ShapeProps>(inFile id: ShapeID, as _: P.Type, _ body: (inout ShapeRecord<P>) -> Void) {
        update(inFile: id) { $0.modify(as: P.self, body) }
    }

    /// Puts `document` in for another board, as this transaction leaves it: what the commit adds to the
    /// file, or, if the file held shapes there (the root always does), writes over; nothing, if the file
    /// held none and it holds none now. No shape this transaction deletes may take it with it
    /// (`movedOnto`).
    private mutating func stage(_ document: CanvasDocument, on board: BoardID, reserving: Bool = true) {
        if stagedBoards[board] == nil {
            if board.isRoot || (!changes.boardsRemoved.contains(board) && !file.contents(board).shapes.isEmpty) {
                changes.boardsChanged.insert(board)
            } else {
                changes.boardsAdded.insert(board)
            }
        }
        stagedBoards[board] = document
        if reserving { movedOnto.insert(board) }
        // A board the file held none of, and that holds none by now (what moved onto it went again, or was
        // deleted there), was not added.
        if document.shapes.isEmpty, changes.boardsAdded.remove(board) != nil { stagedBoards[board] = nil }
        didChange = true
    }

    /// A board as this transaction leaves the file, climbing its owners, each where this transaction
    /// leaves it (`location(of:)`): whether the editor could show it once this transaction commits
    /// (`canShow`'s rule; above this board the file's path holds, as nothing here moves an owner up
    /// there); whether it goes with a shape this transaction deleted (an owner on the way up was in the
    /// file, and is on no board now); and the owner on the way up that's on this board, if the way
    /// comes through here: no shape moves onto a board under itself, nor is deleted from over one it
    /// moved shapes onto.
    private func climb(_ board: BoardID) -> (canShow: Bool, isTaken: Bool, ownerHere: ShapeID?) {
        var current = board, met: Set<BoardID> = [board], showable = true
        while let owner = current.owner {
            guard let at = location(of: owner) else { return (false, file.locate(owner) != nil, nil) }
            if !(contents(of: at)[owner].map(registry.ownsShowableBoard) ?? false) { showable = false }
            if at == self.board { return (showable && file.canShow(at), false, owner) }
            guard met.insert(at).inserted else { return (false, false, nil) }
            current = at
        }
        return (showable, false, nil)
    }

    /// The board a shape is on as this transaction leaves the file: this one; the one it moved the shape
    /// onto, or brought it in on; else the file's, unless it deleted the shape, on whichever board, or
    /// took its board (nil, as for a shape on no board).
    private func location(of id: ShapeID) -> BoardID? {
        if document[id] != nil { return board }
        if let staged = stagedIDs[id] { return staged }
        guard !deleted.contains(id), let found = file.locate(id), found != board, !changes.boardsRemoved.contains(found) else { return nil }
        return found
    }

    /// Whether this transaction holds the owner of a board shapes would move onto, as `setContainer`
    /// holds a container: whether that board is read-only as this transaction leaves the file
    /// (`isReadOnly(board:)`).
    private func holdsOwner(_ owner: ShapeID) -> Bool { !isCascading && isReadOnly(board: BoardID(owner: owner)) }

    /// Whether a board can't change, as this transaction leaves the file: this one as the transaction
    /// was told (`isBoardReadOnly`); another while the shape that owns it, where this transaction leaves
    /// it (`location(of:)`), is held: on this board, as `holds` says; on another, if it was there before
    /// this transaction (one it brought there isn't held, as one it added here isn't) and it, or a
    /// container it's in there, is read-only; or while the board that shape is on is read-only, up to
    /// the root. The editor's rule (`registry.isReadOnly(board:in:)`), over the file as this transaction
    /// leaves it. O(the board's depth).
    private func isReadOnly(board target: BoardID) -> Bool {
        guard registry.hasReadOnlyRules else { return false }
        var current = target, met: Set<BoardID> = []
        // Every walk up the tree stops at a board it has met: a hand-edited file may hold a loop.
        while let owner = current.owner, met.insert(current).inserted {
            if current == board { return isBoardReadOnly }
            guard let at = location(of: owner) else { return false }
            let there = contents(of: at)
            guard let record = there[owner] else { return false }
            if at == board { return holds(record) && (isBoardReadOnly || registry.closesBoard(record, in: there)) }
            if stagedIDs[owner] == nil, registry.closesBoard(record, in: there) { return true }
            current = at
        }
        return false
    }

    /// A transaction over another board as this one leaves it, to move or settle shapes there
    /// (`translate(_:by:on:)`, `settle(_:on:)`): the same registry, camera, keys and file, read-only
    /// as that board is as this one leaves the file (`isReadOnly(board:)`), and what this one brought
    /// there (moved there, or in with its owner) taken as added there, so it isn't held, as what this
    /// one adds here isn't. Nil for a board the editor couldn't show once this transaction commits.
    /// What it does comes back with `take(_:)`. `readingThrough`: it reads every other board, and
    /// where each shape is, as this one leaves the file too (its own board among them), for a move off
    /// that board (`move(_:from:to:)`), which reads and stages the board it goes onto.
    func transaction(on board: BoardID, readingThrough: Bool = false) -> Transaction? {
        let way = climb(board)
        precondition(!way.isTaken, "shapes can't move or settle on a board that goes with a shape deleted in the same transaction")
        guard way.canShow else { return nil }
        var access = file
        if readingThrough {
            let here = self, file = file
            access = FileAccess(locate: { here.location(of: $0) }, subtree: file.subtree, contents: { here.contents(of: $0) }, canShow: file.canShow,
                                values: file.values, standIns: file.standIns, namers: file.namers)
        }
        var there = Transaction(document: contents(of: board), board: board, isBoardReadOnly: isReadOnly(board: board), registry: registry,
                                camera: camera, keys: keys, file: access, layout: layout)
        for (id, on) in stagedIDs where on == board {
            there.changes.added.insert(id)
            there.writes.append(id)
        }
        there.placedElsewhere = placedElsewhere
        there.continuing = continuing
        there.widenedToFit = widenedToFit
        there.sizesGiven = sizesGiven
        there.makesRoom = makesRoom
        there.mayReachBoardShown = mayReachBoardShown
        there.boardShown = boardShown
        there.comes(fromOutside: isFromOutside)
        there.stagedFileValues = stagedFileValues
        // What judges what a place takes is told the same of a shape there as here.
        there.began = fileBefore
        there.placing = placing
        there.movedIn = movedIn
        there.crossing = crossing
        there.holdsAdmission = holdsAdmission
        return there
    }

    /// The writes a transaction over another board made, in this one's log (`LayoutReading.changes`): its own
    /// writes there (moves are not in it), and the shapes as written elsewhere for `isChanged`.
    private mutating func takeInWrites(of there: Transaction) {
        writes.append(contentsOf: there.writes)
        writtenElsewhere.formUnion(there.writes)
        writtenElsewhere.formUnion(there.writtenElsewhere)
    }

    /// Takes in what a transaction over another board did (`transaction(on:)`): that board as it
    /// leaves it, if it changed anything there, and what it refused.
    mutating func take(_ there: Transaction, reserving: Bool = true) {
        // What it grew there makes room there, as a step on that board would.
        var there = there
        there.makeRoom()
        for (id, delta) in there.madeRoom { madeRoom[id] = (madeRoom[id] ?? .zero) + delta }
        for (id, delta) in there.changes.displaced { changes.displaced[id] = (changes.displaced[id] ?? .zero) + delta }
        placedElsewhere.formUnion(there.placedElsewhere)
        takeRefusals(of: there)
        takeInWrites(of: there)
        takeFileValues(of: there)
        if there.didChange { stage(there.document, on: there.board, reserving: reserving) }
    }
}

/// What a transaction reads of the file beyond its own board: closures over the editor's file as it
/// is, never a copy of it, so a commit (a drag's every event) doesn't copy the whole file's upkeep.
@MainActor
struct FileAccess {
    /// The board a shape is on (`CanvasFile.board(containing:)`).
    let locate: (ShapeID) -> BoardID?
    /// The boards these shapes own, and those under them (`CanvasFile.subtree(ownedBy:)`).
    let subtree: (Set<ShapeID>) -> [BoardID]
    /// A board's shapes (`CanvasFile[board]`).
    let contents: (BoardID) -> CanvasDocument
    /// Whether the editor can show a board (`CanvasEditor.canShow`: the file's rule,
    /// `CanvasFile.canShow(_:boardOwningKinds:)`, with the registry's kinds that own boards).
    let canShow: (BoardID) -> Bool
    /// The file's own values (`FileProperty`), as the file holds them.
    let values: () -> FileValues
    /// The stand-ins whose record names a shape, on any board the editor can show, as the editor's lookup has them before
    /// this transaction (`registrar.standInLookup`, Topology's); none without one.
    let standIns: (ShapeID) -> [ShapeID]
    /// The shapes whose records name a shape as a value, as the editor's lookup has them before this transaction
    /// (`registrar.standInLookup(_:names:namers:)`, Topology's); none without one.
    let namers: (ShapeID) -> [ShapeID]

    /// Over a file of one's own, whose boards `boardOwningKinds` (the registry's) show.
    init(_ file: CanvasFile, boardOwningKinds: Set<ShapeKind>) {
        locate = { file.board(containing: $0) }
        subtree = { file.subtree(ownedBy: $0) }
        contents = { file[$0] }
        canShow = { file.canShow($0, boardOwningKinds: boardOwningKinds) }
        values = { file.fileValues }
        standIns = { _ in [] }
        namers = { _ in [] }
    }

    init(locate: @escaping (ShapeID) -> BoardID?, subtree: @escaping (Set<ShapeID>) -> [BoardID],
         contents: @escaping (BoardID) -> CanvasDocument, canShow: @escaping (BoardID) -> Bool, values: @escaping () -> FileValues,
         standIns: @escaping (ShapeID) -> [ShapeID] = { _ in [] }, namers: @escaping (ShapeID) -> [ShapeID] = { _ in [] }) {
        self.locate = locate
        self.subtree = subtree
        self.contents = contents
        self.canShow = canShow
        self.values = values
        self.standIns = standIns
        self.namers = namers
    }
}

/// How many shapes of a kind: one entry of `Transaction.deletedAlong`.
public struct KindCount: Equatable, Sendable {
    public let kind: ShapeKind
    public var count: Int
    public init(kind: ShapeKind, count: Int) {
        self.kind = kind
        self.count = count
    }
}
