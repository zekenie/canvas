# Boards in a file

A file as a tree of boards (`CanvasFile`): ids unique across it, board revisions, the delete cascade, shapes moved onto any board of it and put down there,
`transact(on:)`; and showing a board, step by step, with what services hear.

Related: [boards](boards.md), [subboards](subboards.md), [boards on disk](boards-on-disk.md), [undo](undo.md), [containers](containers.md), [editor](editor.md),
[drawing](drawing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Boards in a file](../plugin-system.md#boards-in-a-file), [Showing a board](../plugin-system.md#showing-a-board).

## Boards in a file

- Boards in a file (`docs/plugin-system.md`, "Boards in a file"): a file is a tree of boards, `CanvasFile`: the root board, and `children`,
  a board for each shape of a `BoardOwning` kind, keyed by the owner's `ShapeID` (a board is named by a `BoardID`, `.root` or `BoardID(owner:)`,
  written "root" or the id), never in the owner's props (its schema is marked `x-canvas-board`).
  So the tree is a function of where shapes are: a board has one owner, a copy (a new id) has a board of its own,
  and nothing done in the app makes a loop or an orphan (only a file edited by hand, which reading keeps and reports).
  Shape ids are unique across the file (`file.board(containing:)`, `file.record(_:)`: a table of which board each shape is on,
  copied a piece at a time as a board's shapes are, so a commit that adds or removes shapes costs what it adds or removes, whoever holds a copy of the file:
  [editor](editor.md)), and `file.shape(on: board, holding: id)` is the shape on `board` that holds `id`: `id` itself if it's on `board`, else the owner,
  on `board`, of the board `id` is on or of one above it (a subboard's card for what's on its board at any depth;
  nil for a shape on a board above or beside `board`, or not in the file; O(the depth of `id`'s board), a loop of owners ending the walk as `path(to:)`'s does;
  a container is on its contents' board, so the owners are the whole answer), which is where what's on another board is drawn as a card (Neighbors' lights,
  Selection's `hoveredElsewhere`); a board with no shapes isn't kept, so placing an owner makes only the shape;
  each board has a revision (`file.revision(of:)`) that changes with its shapes and never comes back, which is what anything kept about a board (an index, rows,
  issues, locks, a preview) is checked against.
  One editor holds a whole file (`editor.file`) and shows one board of it (`editor.board`) as `document`:
  what's local to a board comes from reading `editor.document`; never list shapes from `editor.file`.
  `editor.contents(of:)` and `editor.owner(of:)` read any board.
  A transaction is on the board shown and reads the file through the editor, never holding a copy;
  deleting a shape takes its board and every board under it in the same commit (the cascade, `ChangeSet.boardsRemoved`, in `Transaction.delete`,
  one undo step that undo puts back whole, every id), unless a read-only shape is on any of them, which keeps the owner from being deleted;
  deleting a shape of a kind that takes bound shapes (`TakesBoundShapes`, [plugins and kinds](plugins-and-kinds.md)) also deletes the shapes bound to it on its
  board, in the same cascade (`takeBound`, after the `willDelete` handlers and before letting go; nested,
  so their handlers run and what is bound to them goes or lets go), but a read-only one, which lets go where it is drawn as it does for any kind;
  and every shape a delete deletes beyond what it was asked to, by a handler or by this, on any board, is counted by kind (`Transaction.deletedAlong`;
  not the shapes on a deleted owner's board, which go with the board), which a body reads to name its step ([undo](undo.md));
  `transaction.insert(_:contents:)` brings a shape in with its boards (a paste, `boardsAdded`);
  `transaction.move(_:to:)` takes shapes of this board onto any other board of the file, up,
  down or across the tree (`move(_:toBoardOwnedBy:)` onto the board a shape on it owns: false for an owner not on it, or of a kind that owns none,
  so a plugin that turns it first moves only if `turn` took), under their ids, in their order,
  on top of what that board holds as the transaction leaves it (`transaction.contents(of:)`, any board: its own `document`, one it staged, none for one it took,
  else the file's), each with its props, added values and metadata, what a container among them holds at any depth (a shape stays in a container that moves with
  it, and is in none there otherwise) and the boards they own (a board goes with its owner wherever that is): the board is new to the file (`boardsAdded`) or,
  if the file held shapes there, changed (`boardsChanged`, the root always, written in place: `writeBoards` sets it, as `insertBoards` wants a new one),
  the shapes are `removed` from this board and `elsewhere`, and a shape added earlier in the same transaction lands there and was never `removed`.
  The transaction stages other boards by `BoardID` (`stagedBoards`) and goes by where each owner is as it leaves the file (an owner it moved is on the board it
  moved it onto): a board the editor couldn't show then (`canShow`'s rule, the file's above the transaction's board, `FileAccess.canShow`) takes nothing,
  and `move` says false, refusing nothing; its own board, a board going with a shape it deleted,
  and the board of a shape that moves or one under it (a loop) are preconditions, and so is deleting, in the same transaction,
  a shape that owns a board it moved shapes onto or settled on, or is above one (that board would go, and the boards the moved shapes own with it;
  no flow does).
  Bindings (`ShapeReferencing`) are to shapes on the same board, so those across the edge are let go of both ways before anything leaves,
  as a deletion's are (an arrow's end stays where it's drawn), read-only shapes' too, while names (mentions) are kept;
  a shape that binds only to shapes that move (`isBound(onlyTo: moving, in:)`: an arrow between two notes moved together,
  named or not) is not across the edge but moves with them, in the same pass, wherever it is on the board, unless it is read-only (`holds`),
  which stays and lets go as the rest do, never a refusal of the move (a caller that must leave nothing read-only behind names such a shape among the movers:
  Transform's container channel does, so a turn is refused for it, and so does `place(_:taking:)`);
  what rides is judged against what was moving before any rider joined, so a shape bound only to one that rides stays, and lets go of it,
  whatever the order of the stack.
  An arrow bound to rows (a key) rides as any arrow does, its parts with it (the rows' ids are their shapes' own);
  one across the edge lets go where it is drawn, at the row's side (through a pill instead, with its row, is K10's).
  `editor.place(_:taking:editing:)` (`Gathering.swift`, the transaction's internal `gather`; Subboards' Create Subboard, which passes `editing: true`,
  so the subboard's name is typed as it lands) puts a new shape of a kind that owns boards down where shapes on the board shown are and moves them onto its
  board, as `place(_:around:)` puts a container down around them ([containers](containers.md)), for the same shapes (`putDown(for:)`, which both read:
  those with a box, less what's in another of them, and the innermost container they're all in): the record at its box's size,
  its top-left corner at the top-left corner of the frames they're laid out in, in that container,
  kept the gap inside its edge where it fits there (`Settlement.kept(_:inside:)`, public, by which Transform keeps a turned shape in its container too:
  the area rule alone would put one mostly outside out), and in the stack where the lowest of them was,
  so it covers nothing beside them that was above them all; then they go onto its board where they are, with what they hold and what's bound to them alone,
  a read-only shape bound to them alone named among the movers so the move refuses it (`transaction.readOnlyShapes(boundOnlyTo:)`, public,
  which Transform's container channel names its own with); then it's settled as a placement is (`settle(_:)`: nudged out of another container it reaches into,
  out of its own when too big for it, gliding).
  One step, "Add" and its kind's label unless a group names it ("Create Subboard"), both boards put back whole by its undo (a shape among them being edited
  stops being edited as it leaves the board), the default tool back unless locked, `didPlace` (the selection selects it); all or nothing:
  a read-only one of them (locked, in a read-only container, on a read-only board), a read-only shape bound to them alone,
  or a read-only container that would take it leaves nothing changed and no step, the refused heard (`refuseChanges`).
  Nil when nothing was put down (none has a box, one was refused, or the record owns no board).
  CanvasTests' `gatheringTests` hold it with pockets and corrals (at its own size at their corner, where the lowest was, one step undone and redone whole;
  the gap inside the container they're all in, from a near edge and the far ones; the shape being edited taken, its editing over and its text kept;
  too big for theirs, out of it and clear; from two containers, on the board and nudged out of the one it reaches;
  a corral among them going whole and one it holds still in it there; a link between two of them along and one across let go; nothing to take, no shapes,
  a kind that owns no board; a frozen one of them, one in a frozen corral, a frozen box a corral among them holds,
  a frozen link between two of them and a frozen pocket's board refusing) and `toolLockTests` the tool kept while locked.
  `transaction.rodeAlong` says what the moves of the transaction took along unasked, so a caller that puts the shapes down there translates those with them
  (Moving's commit does; an arrow's free end goes as far as its note) and writes no rule for it (CanvasTests' `MovingWithArrowsTests`;
  Transform's container channel no longer reads arrows, the core takes them).
  It's all or nothing for read-only shapes: if the board's owner, or any shape that would move, is read-only or in a read-only container,
  or the board it would go onto or leave is read-only (a locked subboard's, or one under it: [editor](editor.md)), nothing moves, it returns false,
  and each is noted in `transaction.refusedShapes` for services to hear (the owner is held as `setContainer` holds a container,
  on its own board as the transaction leaves it, or as its board is read-only, climbing owners as the transaction leaves them, `isReadOnly(board:)`;
  one the transaction brought there isn't held, and the root has no owner).
  Nothing else is asked of a moved shape (no `willDelete` handlers run).
  `transaction.update(_:on:_:)` (typed with `as:`; `update(inFile:_:)`, on the board `transaction.board(containing:)` says,
  as the transaction leaves the file) changes a shape on any board as `update` changes one on this board,
  in a transaction over that board as this one leaves it (`transaction(on:)`, which lets go of this transaction's own staged copy of the board while it writes,
  so a write copies the board's shapes only the first time and not again for each shape written: n shapes on a board of m cost m plus n, not n times m; `take`,
  staged but not reserved: unlike a move, a deletion in the same transaction of the board's owner, or above it, is allowed,
  and takes what was written with the board, `delete` dropping the staged board once `boardsRemoved` is known), so it is in the commit,
  `boardsChanged` with the shape in `elsewhere`, and the same undo step: a `willDelete` handler's way to take back on every board what the deleted shape gave,
  one ⌘Z undoing it all.
  Nothing for a shape not on that board, a board the editor couldn't show (`canShow`'s rule), or one that goes with a shape the transaction deleted earlier.
  Read-only is held as in `translate(_:by:on:)` (refused and noted in `refusedShapes`) except inside a deletion keeping the board whole (`isCascading`:
  a handler's writes there, as on the board shown, go through a lock and a read-only board).
  `transaction.delete(_:on:)` (`delete(inFile:)`, by `board(containing:)`, one `delete(_:on:)` a board, the deepest board first and ties by the board's name,
  so a board's owner named beside the shapes on its board goes after them, their handlers run,
  and the same call on the same file gives the same file) is `delete(_:)` on any board: in a transaction over that board as this one leaves it
  (`transaction(on:readingThrough:)`, which reads every other board, and where each shape is, through this one,
  so a handler there sees the file as this one leaves it), with `isCascading` and `movedOnto` carried in, so `delete`'s own rules hold there unchanged:
  handlers run with `tx.board` that board and every shape as it was, bindings are let go on that board, a container released,
  the boards under what is deleted taken (those of a shape a handler moved off the boards it was under stay with it:
  `delete` keeps a board only while its owner is, where the transaction leaves it, the shape deleted or on a board under one),
  a read-only shape (or one whose boards hold one) refused into `refusedShapes` except inside a handler.
  The transaction made over that board keeps the owner of this transaction's board, and of each board above it (`kept`, `owners(above:)`), whoever asks:
  a handler's `delete` of one there is passed over as a named one is.
  `transact(on:)` commits nothing when `deleted`, every shape this transaction deleted on whichever board, whether or not it had brought it there,
  holds an owner on the way to the board shown, since an empty board is not among `boardsRemoved`;
  nothing happens for a board the editor couldn't show or one that goes with an earlier delete (`board(containing:)` is nil for any shape in `deleted`,
  as for one deleted on this board; `isNewToFile` lets one be put in again, as one deleted here can be).
  `insert(_:on:)` puts a shape on another board of the file over that board as the transaction leaves it (on top; the id new to the file;
  nothing for a board the editor couldn't show, and a read-only board's owner heard refused), as `update(_:on:_:)` writes there:
  LineRows' paste of a cut puts the keys it took from other boards back with it.
  The board is staged but not reserved (as `update(_:on:_:)`: a later delete of its owner takes it with the board), and `absorb` takes in what `take` drops:
  `boardsRemoved` (this transaction's staged copies of those boards dropped as `delete` drops them), the boards a handler there staged (this board's own:
  `document` replaced, each shape compared with the board as it was: one that differs marked changed, one that left removed, one that came,
  however it came (moved on, or put in by an insert or an `add`), added, or changed if this transaction had taken it off, and no longer on another board),
  and `stagedIDs`; what this transaction brought onto the board and is gone now (`there.deleted`,
  named or deleted by a handler) is on no board and brings none in, and takes its boards with it as any deleted owner does:
  `delete` reads the file's boards under every shape it deletes (`file.subtree`, a shape moved there still owns its boards) whether or not the shape was `added`
  on the board, and the boards a shape put in with its own (`insert(_:contents:)`) are dropped here too (`dropStagedBoards`,
  from `boardsAdded` and from `boardsChanged`: a board written to, whose owner was moved onto the board and deleted there, is removed only),
  so such a shape deleted never was; a shape whose deletion is under way in this transaction or those that made `there` (`enclosing`) is passed over by a
  handler there, so each shape's handlers run once however the boards cross.
  The board shown keeps its paint order, unless a handler there changed the order of its shapes:
  `reordered` is true whenever its ids are not as they were (a shape left, arrived or changed place, a restack included).
  A board the file held no shapes on, and `stage` finds empty (what moved onto it was moved off or deleted there), is not `boardsAdded` and is not staged.
  The step is the one that is open.
  A step recorded by `transact(on:)` closes the open step first when that step's builder already holds the board or any board the commit reaches
  (`Builder.holds(_:)` of `changes.boardsReached`: reached whole by a card's kept step, say),
  or the open step's before and after would take in the recorded step.
  Delete Hidden Shapes (`discardKeptAside`) writes what a handler's `delete` there staged, as a commit does (the boards written, those brought, `boardsChanged`,
  `boardsAdded`), reading each board it deletes on from the file as the shapes before it left it.
  CanvasTests' `DeletingAcrossBoardsTests` and `AcrossBoardsCommitTests` hold all this; `CardTests` hold the card's key and the closing.
  From `transact(on:)`, a write to a third board is in that transaction's own step, and one to the board shown commits nothing.
  `transaction.translate(_:by:on:)` moves shapes on another board as `translate` does on this one (what a container holds goes along),
  in a transaction over that board as this one leaves it, as `settle(_:on:)` settles (what this one brought there isn't held;
  a read-only shape that was there stays, refused; on the transaction's own board it's `translate`, and a board the editor couldn't show moves nothing),
  so what `move(_:to:)` took there, letting go of its bindings across the edge where it was drawn, can go somewhere else there (Moving's commands:
  [moving](moving.md)).
  `transaction.move(_:from:to:)` moves shapes off any board onto any other, as `move(_:to:)` moves this board's (on this board it's `move(_:to:)`):
  in a transaction over the source as this one leaves it that reads every other board, and where each shape is,
  as this one leaves the file (`transaction(on:readingThrough:)`), whose source board, and the boards it stages, this one takes in; onto this board,
  on top of `document` (`added`, or `changed` for a shape this transaction had taken off it); false, nothing moving,
  for a source or a destination the editor couldn't show; the source `boardsChanged`, what left it `elsewhere`, a board it empties gone from the file.
  `move(_:above:on:)` and `move(_:below:on:)` restack on another board, in a transaction over it (`transaction(on:)`, `take`),
  as `translate(_:by:on:)` moves there (the table of contents' restack of rows of a board open under its owner's).
  A commit writes every board it changed, its own among them, together (`writeBoards(of:own:)`, `CanvasFile.set` of several:
  each lets go of what leaves it before any takes in what comes), so a shape moved either way between two boards, the board shown among them,
  is on one at a time.
  `transaction.settle(_:on:)` puts down what moved by the in-or-out rule on the board it moved onto ([containers](containers.md)):
  `settle(_:)` in a transaction over that board as this one leaves it (same registry, camera, keys and file; what this one brought there taken as added,
  so it isn't held), whose board is staged if it changed (`boardsChanged`) and whose refusals are this one's (a refusal changes nothing there:
  the caller throws to drop the move); on the transaction's own board it's `settle(_:)`, and a board the editor couldn't show settles nothing.
  One step holds the boards it reached whole, so undo and redo put every shape back (`DocumentDelta.boards`, from `ChangeSet.boardsReached`),
  the step made on the board shown.
  A commit says what it did beyond its board in `ChangeSet.elsewhere` (every shape of the boards it took or brought, each that differs on a board it changed,
  moved onto or settled on, and, for a file put in place over the board shown, those its other boards changed), for what reads shapes anywhere in the file;
  `changes.before(id)` is a shape's record as the commit found it, wherever it was (a shape moved onto a board is found as it was on the other;
  nil for one the commit brought into the file), so a service that keeps what follows from one value of a shape (whether it is locked, private,
  grouped) compares the record now with it rather than keep a copy.
  What reads every board the app can show walks `editor.showableBoards` (`file.showableBoards(boardOwningKinds:)`: the root,
  then down the tree the boards each one's shapes own, in their owners' order, each once, O(the boards)), and what reads the file whole `file.everyBoard`.
  Only `editor.transact(on: board, "Name") { … }` edits a board that isn't shown (what lands late: a sync's answer): its commit changes that board in the file,
  is an undo step of its own made on that board (undoing it shows the board first; a step open on the board shown stays open, after it),
  and services hear it as `boardsChanged` (the board's, and any it moved shapes onto that held some) with its shapes `elsewhere`;
  it can't take the board shown or one above it, nor reach the board shown (moving shapes onto it, or settling there: its `document` would go stale),
  commits nothing then, shakes nothing, and returns nil for a board `canShow` refuses; `transaction.mayReachBoardShown` is false in it and in what it does on
  other boards, so a `willDelete` handler that would write the board shown leaves that part out,
  or the whole step is lost (Types' delete of a relationship type does); on a read-only board (`isReadOnly(board:)`) it changes nothing that was there and puts
  nothing there, shaking nothing; one that locks the owner of the board shown, or a board above,
  makes the board shown read-only as it commits (`isBoardReadOnly`).
  Core and horizontal tests nest boards with CanvasTesting's `PocketsPlugin` (a `pocket` kind that's `BoardOwning`,
  apart from `FixturesPlugin` so the reports tests pin don't change), never with Subboards;
  CanvasTests' `TurningTests` hold `move(_:toBoardOwnedBy:)` (and `turn`) with pockets and corrals, the pattern of a frame turned into a subboard,
  and `MovingAcrossBoardsTests` hold `move(_:to:)`, `translate(_:by:on:)` and `settle(_:on:)` up, down and across the tree,
  and `MovingOffBoardsTests` `move(_:from:to:)` (onto the root shown, across, up, off the board shown and back,
  then moved and settled there) and restacking on another board.
  Moving's `/move-to` and `/move-near` move a shape onto another board with them ([moving](moving.md)).

- File values: a `CanvasFile` also holds what plugins keep on the file as a whole (`FileProperty`, `file[P.self]`, the default for one it doesn't hold;
  [properties and schemas](properties-and-schemas.md), File values), which is no board's: they are part of `==`, have no revision and move none,
  and a transaction on any board reads and sets them (`transaction.fileValue`, `setFileValue`), `transact(on:)` too,
  where one that sets nothing else says no board changed (`boardsChanged` empty, the board not written) and is still a step made on that board.
  `ChangeSet.fileValues` names them; `replaceFile` puts the new file's in place and says which differ (`BoardChange.fileValues` when it switches),
  and `CanvasEditor(registry:file:)` starts with the file's.

## Showing a board

- Showing a board: `editor.showBoard(board)` (true once it's shown; false while a session runs, or for a board `canShow` refuses: one whose owners, root down,
  aren't all in the file, of a `BoardOwning` kind, none kept aside: the file's rule, `file.canShow(_:boardOwningKinds:)`, nonisolated,
  which the editor's calls) makes it `document`, and `editor.board` and `editor.boardPath` (root first) say where the editor is.
  It's not an edit.
  In order: services hear `boardWillChange(from:to:)` while the old board is shown (save what's its: a draft, state in a `BoardStash`), editing ends,
  the default tool comes back, camera motion stops, the old board keeps its camera (`cameraTarget`) and index,
  the new board takes back its `ShapeIndex` if its revision (`file.revision(of:)`) hasn't changed since (the last 8 boards; those on the path are kept longest),
  `revision` bumps once, the camera is the one the board was left with, else the host's `rememberedCameras`, else a first visit's fit (inset 64,
  no closer than 100%, into what the host leaves clear of the view on that board, `coveredTop`), else `Camera()`;
  then services hear `boardDidChange(BoardChange)`, delivered as a commit is, so a service read there has heard it ([editor](editor.md): `from`, `to`,
  `leftCamera`, and `changes`, worked out only if read: by default a service hears nothing of it;
  one that keeps state per shape of the board shown follows it as a commit, `documentDidChange(change.changes, in:)`,
  every shape of one board gone and every shape of the other come, at the cost of both boards' shapes, which no shipped service does;
  one that keeps state per board says what it does instead; the table of contents, Validation and Grouping keep each board's rows,
  issues and grouped shapes in a `BoardStash` (the table of contents and Validation keep nothing when a file put in place comes with the switch),
  Selection makes the board left a step back, Boards makes the path again, Ports lets go of the dots it showed,
  Adornments drops its labels (made again only for what a frame draws), the types' sync keeps every type of the file by id,
  and Topology's index and Mentions' resolutions and catalog are the file's, so no shipped service works out the change set;
  CompositionTests' BoardsTests hold the shipped list to that), and the host `editorBoardDidChange`.
  Arrows stop aiming in `boardWillChange`.
  `replaceFile(with:showing:)` stays on the board shown if the new file can show it, else goes to the nearest board above it, or the root,
  as a switch does (and `CanvasEditor(registry:file:showing:)` opens on one).
  A `BoardStash<State>` is a service's state per board, taken back only while the board's revision is unchanged;
  `BoardChange.isFileReplaced` says a `replaceFile` came with the switch, so what a service keeps across the file by shape id is taken afresh.
  Damage marks are per index (`DamageMark`, host API; `editor.isCurrent(mark)`), so a picture kept for a board (the minimap's) is current only while the editor
  kept that board's index.
  A render may read `context.shapeCount(inBoardOwnedBy:)` and `context.shape(inFile:)` (a shape on any board the editor can show: a mention's pill;
  `editor.shape(inFile:)` elsewhere), and draw `context.drawBoardPreview(ofBoardOwnedBy:in:)` (only on `RenderContext`:
  geometry and hit tests never read another board).
  Going into and out of boards are commands their plugins declare (Selection's `.openSelection`, Boards' `.enclosingBoard` and `.goUpBoard`:
  [editor](editor.md), Commands).
  A switch isn't an undo step: it closes the one under way, and undoing or redoing a step made on another board shows that board first.
  Host SPI: `boardCameras` (every board's camera, for the view memory) and `rememberedCameras`.
