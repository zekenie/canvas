# Moving

Moving: `/move-to` and `/move-near`, slash commands that move the shapes they're typed for (the shape whose text they're typed in, or the shapes selected,
several as one block) into a frame, onto a subboard's board, or beside a shape, on any board of the file; Move To ▸,
and the table of contents' drops that move shapes into a frame, onto a subboard's board or out of frames (`ContentsMoves`); what each takes,
where it lands (`canvas draw`'s placing), the commit, the arrows a move keeps through reference pills, and going where the shapes went;
and a drag on the canvas let go over a card that takes drops (`takesDrops()`: subboards, meetings), which puts what it moves on the card's board.

Related: [placing](placing.md), [slash commands](slash-commands.md), [table of contents](table-of-contents.md), [mentions](mentions.md),
[command line](command-line.md), [containers](containers.md), [boards in a file](boards-in-a-file.md), [transform](transform.md), [locking](locking.md),
[arrows](arrows.md), [references](references.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Moving](../plugin-system.md#moving).

## Architecture

- Moving (platform, an action: no kind opts into its commands, as with Jump To and `Examples/Reordering`, and the cards that take drops opt into those,
  so Subboards and Calendars import it; plugin id `moving`) is two slash commands on the kinds with a box
  ([slash commands](slash-commands.md)), and the table of contents' `ContentsMoves` (below),
  on SlashCommands, ContextMenus, TableOfContents, Draw, Boards (Move To's paths), Selection (going where the shapes went) and Canvas:
  `MovingPlugin` registers them in `registrar.forShapes(adopting: .box) { $0.slashCommands { … } }`,
  on the kinds whose props are `BoxShapeProps` (the kinds a drag moves; the core's capability `.box`, "with a box"; a link, a tag or an arrow offers neither),
  `SlashCommand.together("move-to", argument: "@frame or subboard", kinds: { $0.containingKinds.union($0.boardOwningKinds) }, shapes:, step: "Move", perform:)`
  and `SlashCommand.together("move-near", shapes:, step: "Move", perform:)` (reach `together`, [slash commands](slash-commands.md):
  each is handed every shape it acts on at once, since several are moved as one block, which the one-shape form run on each shape would not do),
  so the report's line is
  `moving /move-to /move-near → every shape with a box · translation taker · key hint ⌘ or ⌃ Drag Over a Card Lay It on the Card
  · CanvasContextMenu → every shape with a box · ContentsMoves`,
  a note's `/` list has `title, lock, private, is-a, color, move-to, move-near`, then `/create-frame` and `/create-subboard` and Reordering's four
  (`MovingPlugin()` is right before `FrameSlashPlugin()`, `SubboardSlashPlugin()` and `ReorderingPlugin()` in the shipped list,
  after every plugin with a command for other kinds), and both steps are "Move", a drag's name (`MovingStyle.stepName`).
  A list with it needs `SlashCommandsPlugin()` and `TableOfContentsPlugin()` (`ownerNotInstalled`).
  Typed in a note's editor, the `@` picker on the line lists what the command takes ([mentions](mentions.md)):
  for `/move-to` only the titled frames and subboards (its `kinds`, members kept as a scope's, so it costs what they are),
  with nothing typed every one it takes on every board (the board shown's nearest first, then the boards it's inside, then the others, the nearest board first),
  for `/move-near` every shape; Return picks, a second Return runs the line.
  Both work across the file's boards, never only the board shown.
  Typed in the command bar for the shapes selected (`/` on the canvas, its field Mentions' text, so `@` names the place there too:
  [slash commands](slash-commands.md)), they act on the selected shapes that have a box, as one block, the `@` picker listing what takes them all,
  nearest their middle first: a selected shape with none (a link, an arrow) is not among them (`1 of 2`),
  nor is a read-only one (neither command is a declared one, so a locked shape in a selection is never offered them, and never moves).
- **What each takes** (the `shapes:` rule, `Moving.swift`, also what the picker lists), given the shapes the command acts on (`owners`:
  the one a text's line is on, or the selected shapes it reaches): `/move-to`'s is `admitsInto(_:for:in:)`, asked only of frames and subboards:
  the target is a place (`movePlace(of:in:)`, which is `contentsPlace(of:on:in:)`, the function Move To ▸ makes its places with too,
  of a shape anywhere in the file the app can show, `editor.shape(inFile:)`, not kept aside: a shape that owns a board is that board,
  else a shape that holds shapes is the inside of it on the board it is on, as draw's `in` prefers a subboard;
  a frame on another board is a place on that board) and `Drop(owners, to: place, in:)` is not nil.
  So the command, Move To ▸ and the table of contents' drops refuse and land alike, for one shape and for several; `Drop`'s refusals are below.
  What `Drop` does that `/move-to` did otherwise for one shape, before it went by this rule: a shape nested in the frame it is moved to leaves the nested one,
  beside it, kept in the frame it is moved to (it used to be put at that frame's top-left, clear of what it holds);
  the subboard whose board is shown takes a shape inside a frame there, out beside the outermost frame (and still none on the board directly);
  the frame's size is asked only of shapes coming in from elsewhere; and a block that the in-or-out rule would leave out of the place,
  put down over a frame nested in it with no room clear of that frame, is not moved at all (it used to end up in the nested frame).
  `/move-near`'s is `admitsNear(_:for:in:)`, which the picker asks of every shape as the person types (no kinds), so it costs next to nothing:
  not one of the shapes and, only for the shapes among them that hold shapes or own a board (`takesAlong`, rare: a note does neither),
  nothing that goes with them (one set of what moves, those shapes and what they hold at any depth, against the target and the file's path to its board:
  `goesWith(_:onto:moving:in:)`); a read-only target is fine (it doesn't change), and whether its board takes shapes is the move's to say.
  Each `perform` asks its rule again (`Move.into` is `Drop`'s own, `Move.near` asks `admitsNear`): a target it no longer takes, or one gone, moves nothing.
  What `/move-to`'s rule costs, asked of every titled frame and subboard a picker ranks: two `Block`s and a few lookups a frame (about 17 µs for one shape and
  100 µs for ten in a debug build), where `/move-near`'s is a set of ids.
- **Where it lands** is [placing](placing.md)'s (Draw's placement for plugins), Moving's solver moved out so any plugin can use it (`Landing.swift` keeps only
  the `Block` glue: `Surroundings(on:moving: block, in:)`, which hands it the block's box size, its shapes as the ones carried and what they hold as `held`).
  `/move-to` asks `inside` (a frame) or `next` (a subboard's board, clear of a day's hours), `/move-near` `near`, the drops all three;
  what each does, and why, is there.
- **Out of a card** (`Drop.Way.outOf`): shapes moved from a card's board, or one under it, onto a board above land beside the card there
  (`Drop.card(on:over:in:)`, from the file's path to where they are), as `near` lands beside a shape, whichever way they are moved,
  since they were in it as far as that board shows.
  Onto the board directly it is the outermost container the card is in that they go beside; into a container the card is in, beside the card, kept in it.
  Never on what the board has on its floor (`near(_:within:clearOf:)`, `editor.boardArea(of:)`: a day's hours, where a shape laid down takes a time):
  beside a card on it they go right, past what is beside it there, which is where the area's own room is, and beside any other card clear of the whole area.
- **Dropping onto a card** (`CardDrop`, `CardDrops.swift`; the guide's [Dropping onto a card](../plugin-system.md#dropping-onto-a-card)):
  Moving claims the core's translation taker ([editor](editor.md)), so a drag whose pointer is over a card that takes drops puts what it moves on its board.
  A kind opts in with `x.takesDrops()` (`registrar.takesDrops(P.self)` for another plugin's), contributed to `DropTakingKinds`, `BoardOwning` kinds alone
  (`RegistryError.invalid` otherwise): said, never read from owning a board, as a pull request's card owns one that something else draws.
  The card is the front-most shape with a box under the pointer of those that stay
  (`editor.shape(at:where:)`, the hit test's index), asked only while the pointer is over a card that takes drops (`near`):
  asking brings the index up to date with all the last event moved, which a drag of thousands of shapes otherwise does once a frame.
  Where those cards are is kept from one event to the next, and read again after a commit that isn't the drag's own, or a zoom.
  It takes them if its kind takes drops and `Drop` onto its board is not nil and takes everything (`takesWhole`: nothing read-only inside what's dragged,
  which the commit would shake at and refuse); whether it does is asked once each time that shape changes or those cards are read again
  (one locked under the drag goes out), and again at the release.
  What was under the press (`pressedOver`) counts only once the pointer has been off it: a shape lying on a card is tidied there.
  ⌘ or ⌃ (`MovingStyle.layDownModifiers`, Snapping's own) lays them down over the card, at once, pressed or let go.
  What goes is what the drag moves: its shapes with boxes, and those with none that nothing staying holds (`Block.loose`: an arrow bound to nothing,
  or only to what goes), moved as far as the box around them all is, that box counting them too, and alone if that is all there is;
  an arrow bound to something that stays is no part of the block, and the commit keeps it through a pill as it does every other.
  `Block.commit(_:then:)` says what is done after: `.follows`, every other move's, or `.stays(on: card)`, a drag's,
  which leaves the person on the board with the card selected, so the next thing is dropped at once and Return opens it (the owner's: filing several).
- **The commit** (`Move.swift`, `Block.commit`): one `editor.transactWhole("Move")` with the core's tools as draw's commit uses them,
  the shape moved by where it lands less where it is (what it holds goes along, read-only or not).
  Landing on the board shown: `translate([id], by:)`, `move(_:above:)` each zone and F that paints above it, then `settle([id])`.
  On another board: the arrows that would cross are kept through pills first (below), then `move([id], to:)`,
  so what's bound to it across the edge and could not be kept lets go where it was drawn (an arrow's end stays where the shape was, as after a cut,
  not where it lands, a spot on the board shown it never reaches), then `translate([id], by:on:)` there (the core's,
  for this) and `settle([id], on:)` of the shapes alone, then `settle` of the new pills on their own,
  so that however many pills a move brings they never change where the shapes belong (a block dropped into a narrow frame stays in it).
  Anything refused (the shape read-only, a read-only container settling would put it in, the read-only owner of the board it goes onto,
  a read-only shape among what a container would take onto another board, which `translate` carries on its board but `move(_:to:)` refuses) gives the whole move
  up (`editor.transactWhole`), so nothing commits and no step opens, and the refused shapes are heard (`editor.refuseChanges(to:)`: they shake),
  as Transform's turns are.
  After a commit on the board shown: a shape being edited that moved is put down (`endEditing(discarding: false)`, as a `canvas draw` that moves it ends it),
  then what moved glides from where it was (`editor.glide`: the shape and what it holds by the translation, plus settle's nudges).
  Onto another board: the shape is gone from the board shown (the core ends its editing), nothing glides, and the step, made on the board shown,
  holds both boards whole, so Undo Move puts them back exactly (undo shows that board first).
  Then the editor goes where the shapes went (below).
  A move that lands where the shape is commits nothing: no step, editing goes on, and the editor goes nowhere (`editor.revision` unchanged).
- **Arrows kept through pills** (`Block.commit` asks Draw's `CrossingArrows`, `Sources/Draw/DrawMoves.swift`, which Clipboard's cut and paste can ask later;
  the owner's decision 13 of the engineering kit, a departure from tldraw: [arrows](arrows.md)):
  a move onto another board lets go of an arrow bound to a shape that moves and one that stays, as tldraw's does, unless it is kept:
  **an arrow goes where its start goes**.
  Only the connector's arrows count (the kind `drawEdges` names, bound at both ends: Moving names no kind),
  judged against what moves with what it carries (`Block.carried`).
  An end at a row keeps it (K10, T6 panel 2): re-pointed to a pill for its shape, the row stays on the binding (`remappingReferences` keeps it;
  a key to a column, through a pill for its table), and a row that stands alone (an endpoint) gets a pill for the row
  (`standIns.make(_:standingFor:row:label:)`, reused only where a pill there stands for the same row);
  an end that was a pill goes straight to the row when the arrow lands on the row's board; so a moved table takes its keys,
  and a staying table's keys reach the moved one through a pill.
  If the start moves, the arrow moves with it and its end becomes a reference pill for the shape that stays (read as what it stands for if it is a pill itself,
  since a pill never stands for a pill), put down beside the start where it lands, right of it, as `canvas draw` and ⌘L's pick put one (`StandInRoute`:
  the landing against the start's planned box, `Surroundings.landing(of:at:planned:avoiding:)`, clear of what moves and of the pills planned already,
  a second pill for the same start in its column below the first); if the end moves, the arrow stays and its end becomes a pill for the shape that moved,
  beside the start on the board it stays on, with the movers left out of what is in the way.
  A pill for the same shape already on the board the arrow ends up on is reused (in the same container the start is in, `Sharing.any`),
  and so is the shape itself if it is there (an end that was a pill for a shape on the destination goes straight to the shape), rather than making another;
  one pill serves every arrow to the same shape in the move.
  A move never makes a shape public (the kind stands for it only as it is): an end no pill may stand for, a read-only arrow,
  a pill that would sit in a read-only frame, or a board shown that cannot take the new pill, lets go as it did before this.
  It is the one "Move" transaction, nothing in the core: `rebind(in:)` writes before the move (the pills in,
  on the board shown and then on the board the arrow is on; the arrow's end re-pointed with `remappingReferences`, which keeps the binding's anchor;
  for an arrow that goes with its start, the pill goes with it, so it is bound only to shapes that move and the core's carry rule moves it, `rodeAlong`),
  and `Rebound.finish(in:)` right after it re-points an arrow that rode on a stand-in to the pill or shape the destination already had, takes the stand-in away,
  and puts the pills that stay on the origin down by the in-or-out rule, with the shapes gone (before the move a container that moves could take one with it,
  and the arrow would let go); the pills made for the destination are in the move's `along` and in `placed`: already where they land,
  so the commit translates none of them and settles them with the shapes.
  Undo Move takes it all back on every board, exactly.
  Moving asks only for a pill's label (Mentions', as ⌘L's pick does).
  The pills are placed as a pick's are (`StandInRoute.spot` and `landing`) but not through `placePill`, which reads the board shown and a start that is on it,
  where a move's pill is for a board the shapes have not reached; a pill made for a shape that moves is fitted to the place the shape has now,
  and the place line, drawn live, folds to the width it has.
  A pill a move leaves with no arrow stays (a hand-made one cannot be told apart).
  U4 (UX walk 2 connect new-1 and new-3): a pill the destination or the origin has already, or one this move made for another arrow,
  is reused only where the line from the start's row (where it will be) to it crosses no shape,
  the moved shapes where they land among them (`Surroundings.joinsClean`); else a fresh pill is put down.
  A fresh pill for a key (a line between rows, the far row on the binding) lands as a key's pill does,
  level with the start's row first (`landing(of:joinedFrom:of:...level:)`); any other in the column beside the start,
  at least the arrow's label width (its channel's pill, read from its geometry) and twice `PlacingStyle.labelEndRoom` (40) out,
  and one under another far enough down that their labels, halfway along, are about `labelSpacing` (16) apart (a little less:
  the lines' ends are not exactly at the pills' middles), so each line shows either side of its pill.
  Each pill's run from the row's end, and the label its arrow will carry (estimated halfway along the straight run, the size it is drawn now,
  its channel's title), keeps clear of the lines and labels already at the start, the arrows the move leaves as they are (each line the arc through its
  outline's start, middle and end, `CrossingArrows.drawn`) and the runs it planned before, the line `PlacingStyle.labelClearance` (6) off the label:
  a pill that would put its label on a calls line goes farther down the column, a label's room at a time, or, below the column's last,
  shifted out a label's room at a time, as far as `pillSteps` each; none clear, where it was (U7, connect new-3 and new-4:
  the reads pill no longer sits on the calls line).
  The labels of the arrows at the start that the move leaves as they are (the crossing ones are re-pointed,
  so theirs are not where they are) are crossed by no pill's line; a frame that moves with the start is a region, not a wall;
  a move's pill need not be in the destination's arrival view.
  CompositionTests' `apiConnectShippedTests` hold the label room and spacing (the API moved to storefront),
  MovingTests the origin side (a walled relay on the origin passed over) and a frame moved with its roster.
  MovingTests' `crossingRowsTests` hold the reuse (a relay walled in by rosters passed over for a fresh one, level, left);
  CompositionTests' `acrossBoardsShippedTests` a key moved onto billing.
- **Shapes that move together** (`Block`, `Move.swift`): on one board the app can show (any, not only the board shown), each with a box and not kept aside,
  back to front, less those another of them holds (it takes them along, `carried`), placed as one by the box around them all (`box`:
  the frames they are laid out in, `editor.frame(inFile:)`, which a shape on a board that isn't shown has too,
  so a note grown by its type is landed with room for what is drawn, and the delta is between origins, which a laid-out frame shares with its stored box),
  so they keep where they are to each other; a command's are the shapes it acts on (`Move`, `Move.swift`: those ids, and a `Block` of them,
  which `/move-near` lands; `/move-to` hands the ids to `Drop`, which makes its own).
  `Surroundings(on:moving:in:)` (Landing.swift) reads the destination with the block's shapes left out on their own board and what they hold carried.
  `Block.commit(_:finish:)` is the commit above for any of them from any board: landing on their own board (shown or not), `translate(_:by:on:)`,
  raised over the zones (`move(_:above:on:)`: when any of them is below one, all of them, together, in their order), `settle(_:on:)`; onto another,
  `move(_:to:)` from the board shown or `move(_:from:to:)` from another, then the same there; `finish` last in the transaction (the table of contents' restack),
  which throws to drop it all; glides only from the board shown onto it; then goes where they went.
  A landing in a line (`Landing.line`: an [inbox](inboxes.md)) is `stand(_:at:on:)` in place of the raise and the settle, the shapes in the order they read,
  down then across: `/move-to` puts them first, `/move-near` right under the shape named, and a drop on a row where the row was.
  Moving passes boxes to `move`, and writes no rule for what rides: an arrow bound only to shapes that move goes with them,
  the core's rule in `move(_:to:)` ([boards in a file](boards-in-a-file.md)), so two related notes moved together keep their arrow;
  the core says what rode (`transaction.rodeAlong`) and the commit translates those with the boxes (`translate(ids.union(transaction.rodeAlong), …)`),
  so an arrow's free end lands as far from its note as it was.
  ArrowsTests' `ArrowMovingOntoBoardsTests` hold it with the real arrow for a move off a board that is not shown, onto the board shown or a third;
  CompositionTests' `movingShippedTests` hold it through `/move-to` (the table of contents' drops share `Block.commit`).
- **The table of contents' drops** (`Dropping.swift`, `Drop`; [table of contents](table-of-contents.md)):
  `registrar.contentsMoves(admits:move:)` with `Drop(shapes, to: place, in:)`, which is nil for shapes not all on one board,
  kept aside or with no box (`Block`), read-only, all in the place already, a place that goes with them (its container or neighbor one of them or in one,
  its board under one of them), a board the editor can't show or that's read-only (a locked subboard's, at any depth: `editor.isReadOnly(board:)`),
  or a container (not opaque, `isContainer`, not read-only) too small for the block coming in from elsewhere (by the block's laid-out frames;
  one that keeps a line never is),
  or a place a plugin's judge refuses them (`registrar.admission`, asked as a try, `editor.admits(_:on:into:)`, for the place on its board,
  a subboard's included: a constrained frame, [constraints](constraints.md), is neither highlighted, listed nor offered, as a locked one isn't,
  and a shape the standing query is asking again is judged by the last answer it had, one it never answered admitted, as a drop admits it; asked last,
  as the dearest).
  `/move-to` is this rule (`Move.into` is `Drop(ids, to: place, in:).commit()`, which says whether it moved them, as `Block.commit` does:
  nothing committed is false), and so is Move To ▸.
  Those not in the place (`block`) land one way (`Way`): **into** the container as `/move-to` puts a shape in a frame (`inside`,
  the container on the place's board), **onto** another board as `/move-to` puts one on a subboard's (`next(clearOf:)`),
  or **beside** the outermost container they leave (`outermostLeft`: going to a container they're in at any depth, or the board, from inside one;
  the first's chain decides for the block) as `/move-near` puts one beside it, kept within the container they go to if they go to one (`near(_:within:)`:
  each side's problem held by it, directly; no side placed there, `inside` it), on their own board;
  then every shape dropped (`dropped`) is restacked where the drop says (`ContentsPlace.restack`), in the same step, Move,
  unless the in-or-out rule left what moved out of the place (no room there clear of what it holds, put down over a frame in it, which takes them):
  then the step throws (`Transaction.Refused`, naming none) and nothing changes.
  `goesWith(_:onto:moving:in:)` is the one check of what goes with a move, the commands' and the drops'.
  Asked as a drag moves over the rows, `Drop.init` lays nothing out; `commit` does.
- **Move To ▸** (`MoveToMenu.swift`): the selection's context menu, which is also the menu bar's Shape menu,
  holds a Move To submenu on every selection of shapes with boxes (`contextMenuForCanvas` under `forShapes(adopting: .box)`, its own group `MoveToMenuGroup`,
  `.before(StateMenuGroup.self)`: after what changes what a shape is, right before Lock and Delete; Moving imports ContextMenus).
  It lists the places `Drop(shapes, to: place, in:)` admits for the selection, the same refusals as a table of contents drop:
  the frames and subboards of the board shown, nearest the selection's middle first, then the boards that enclose the one shown, innermost first,
  at most `MovingStyle.menuLimit` (20); no submenu where none admits it.
  A frame is named as its row is (`tableOfContents.name(of:)`; an untitled one as every path names it, `registry.containerName(of:)`: "Untitled Subboard",
  "Frame", the placeholder its row shows), an enclosing board by its owner (named as a row is, though its owner is on none of the boards shown),
  the root by the file's name; two places called alike (case apart) say their path instead, the names of the shapes each is inside, outermost first,
  then its own name, as every path says them ("Pen 800 › Pen 300": Boards' `ShapePaths`, Topology's containers,
  each named by `registry.containerName(of:)` and joined by `ShapePath.separator`, from the root, never trimmed to the board shown,
  which would leave two places on different levels alike again: a frame in a subboard and the board above it),
  so a frame called Checkout in two frames is two items; without TopologyPlugin they keep their names.
  Choosing one is `Drop.commit()`, the table of contents' own move and landing, one step, Move, several shapes together;
  `/move-to` takes exactly the places the menu lists for the same shapes (the menu caps the list and orders it).
  A plain `NSMenu`, which the keys walk and type to select in (principle 10 of [keyboard navigation](keyboard-navigation.md);
  the submenu's place in the Shape menu is its key).
  Settling on a nudge is not this menu's.
- **Going where the shapes went** (`Block.follow`, Move.swift; the owner's ask, 2026-11-03:
  "being left somewhere after the object you moved is gone is not the right move"): after every move that commits (the commands,
  Move To ▸ and the table of contents' drops alike, since all commit through `Block.commit`), the person is taken to the shapes,
  so they're never left where the shapes were.
  Onto another board, that board is shown with them selected there (`showBoard(_:selecting:)`); on the board shown, they're selected.
  Either way what was selected stays so where it holds them all (an arrow, or a link, that rode along with them too: the selection before the move,
  those of it now on the board they landed on), else they alone are, back to front; then they're brought into view if they aren't in it (`revealIfOffscreen`:
  centered at the zoom the camera has, farther out only where they don't fit, never closer: a move isn't a link followed to read what it names,
  which `goTo` brings to a readable 70%, and a board organized zoomed out stays zoomed out),
  on another board from the camera it was left with (or its first visit's, which a landing `anywhere` is in the middle of).
  It's one step back (`editor.navigate(from:)` of `editor.navigationStart`, taken before the transaction: the board,
  the selection and the camera before the move), so ⌘[ returns to where the move was made,
  and Selection's Back goes back to a place by its camera where only the camera moved ([selection](selection.md)): a move on the board shown that stays in view,
  with nothing more selected, moves nothing and makes no step.
  Without the Selection plugin nothing is selected and there is no step back: their board is shown and they're brought into view.
  Undo Move shows the board the step was made on and leaves the camera, as every undo does.
- Not built: `/move-near` naming the side (`/move-near @X below`).

## Testing

- MoveToMenuTests (`moveToMenuTests`) read the submenu with a secondary click and choose as a click would: the list nearest first and capped,
  a subboard (the window going after the shape, selected there) and an enclosing board, several shapes in one step that undo takes back,
  the places `Drop` refuses left out (a place a fixture judge refuses boxes, `Picky`, on the board and a pocket's, among them),
  places called alike told apart by their paths (frames in two frames, and a frame two subboards deep with the board of the first,
  with Topology and Titles and a contributor that titles corrals and pockets) while the others keep their names,
  and an untitled pocket whose row says nothing called by its board's placeholder (BoardsPlugin's), as a path calls it.
  `/move-to @` and `/move-near @` list shapes in the `@` picker, which says each one's path ([mentions](mentions.md)).
- CrossingRowsTests (`crossingRowsTests`, `CrossingRowsTests.swift`: CanvasTesting's rosters as tables and straps as the connector, bound to a shape or a row,
  relays as the pills) hold row ends kept (K10): the start moving (the strap goes, its end a relay for the roster that stays with the row on the binding;
  one Move, undone and redone exactly on both boards), the end moving (the strap stays, its end a relay for the roster that moved, the row kept),
  and an end at a relay with a row going straight to the row on its roster's board.
  CompositionTests' `acrossBoardsShippedTests` hold T6 panel 2 with tables as shipped (payments and refunds to billing,
  the key through a pill for orders with orders.id on its binding; orders moved, its key to a pill for customers there and payments' key to a pill for orders on
  the root; one Move, both boards exact) and KeyShippedTests a table dropped on a subboard's row keeping its keys.
- CrossingTests (`crossingTests`, `CrossingFixtures.swift`: links as the connector through `drawEdges`, relays as the pills,
  a `Closed` shape no relay stands for; Topology and Draw installed with them) hold what a move does to the arrows that cross: the start moving (the arrow goes,
  its end a relay for the shape that stays, right of the start, centered; one Move; Undo exact on both boards by `BoardCodec` bytes, and Redo),
  the end moving (the arrow stays, a relay on the origin right of its start), a relay already on the destination or the origin reused,
  an end that is a relay going straight to the shape on the destination, a read-only arrow, a closed shape and an arrow that crosses nowhere changing nothing,
  both ends moving (no relay), several arrows to one shape sharing a relay and relays for different shapes clear of each other, a corral's shape carried,
  a drop from the outline of a board that isn't shown, and the table of contents' drop and Move To ▸ leaving what `/move-to` does.
  CompositionTests' `movingShippedTests` hold it with the real arrow and Reference pill, both ways.
  The benchmark is `moveCrossingArrows` ([benchmarks](benchmarks.md)).
- MovingTests use fixtures only (CanvasTesting's boxes, discs and tags, corrals, pockets, links, cards, `FreezingPlugin`,
  with `SlashCommandsPlugin()` and `MovingPlugin()`: `movingHarness`), driven headlessly through `editor.slashCommands` (`h.run(_:on:with:)`,
  a line's one pill as `SlashArguments([.shape(id, label:)])`, and `h.admits(_:on:_:)`, `OfferedSlashCommand.admits`),
  the view given with `viewportDidResize(to:)` where a test needs one: registration (the report's line,
  both offered on every box kind and neither on a link or a tag, none on a frozen shape, the hints, `admittedKinds`, the step names,
  `ownerNotInstalled` without SlashCommands), what each takes (`/move-to`: corrals and pockets here, on a pocket's board and a pocket's pocket,
  not a box or a link, not where it is, the corral above that one taken, the root's from inside a pocket,
  nothing frozen or in a frozen corral or on a frozen pocket's board, nor a corral two boards under one, whose pocket isn't frozen itself, nothing too small,
  nothing on a board a box owns, nothing that goes with a corral or a pocket; `/move-near`: anything but itself and what goes with it,
  frozen targets and other boards' included), `/move-to` (40 in, clear of a box at the corral's top-left, in it, one step, undo and redo exactly, the glide;
  a full corral and one barely bigger; a corral with what it holds; a card being edited put down;
  a pocket's board at the view's middle and then after what's there, the window going there, undo showing the root and undo and redo exactly,
  a card edited there no longer edited; a corral on a pocket's board, and the root's from a pocket's board, the window going to the root;
  a target gone not accepted), `/move-near` (each side in turn, all four taken with the nearest pushed out and a tie to the earlier,
  already beside committing nothing with editing going on, into a corral the target's in, out of the one it was in and beside it, raised above a zone,
  a corral with what it holds, the root from a pocket's board and a pocket's board from the root, settled there,
  a frozen target) and refusals (a frozen corral it would land in, a frozen pocket's board, a pocket's board two under a frozen one,
  whose unfrozen owner is the one heard refused, a corral holding a frozen box moving on its board but not onto another: nothing changes, no step,
  the frozen shape heard; a shape on a read-only board is offered neither command); `Pin` (a fixture kind bound to a shape as an arrow's end is, which, let go,
  keeps where it's drawn) holds that a move onto a pocket's board lets go where the shape was, not where it lands.
  CanvasTests' MovingAcrossBoardsTests hold `translate(_:by:on:)`, and MovingOffBoardsTests `move(_:from:to:)`.
  `DropTests` drop rows through the table of contents (`droppingHarness`, with the keyboard and the selection for several rows; `h.drop(_:on:_:)`,
  `h.admitsDrop(_:on:_:)`): on a corral's row, above and below a row in a corral, out of a corral among the board's rows (beside it) and out of an inner one
  into the outer, on a pocket's row (the window going after it, selected there, Back to the root) and among its board's rows,
  a pocket's board's row onto the root and into a corral there, several at once as a block, several behind a corral dropped on it keeping their order,
  out of a corral nested in another (beside it, kept in the outer one; with no room there, nothing), a corral with what it holds, what isn't taken (too small,
  frozen, into itself, a pocket onto its own board), a frozen shape's row not dragging, and a landing a frozen corral would take refused.
- MovingTests for several shapes run the commands for the shapes selected, as the command bar types for them (`h.run(_:onSelection:with:)`,
  `h.admits(_:onSelection:_:)`: `.selection(ids)` to `editor.slashCommands`), and hold the rule `/move-to` now shares with Move To ▸ and the drops:
  `moveToTests` (three boxes into a corral as one block, 40 in, each where it was to the others,
  one "Move" that undo and redo take back exactly and the shapes glide; the block clear of a box at the corral's top-left; a corral and a box together,
  the corral taking what it holds along; boxes some of which are in the corral already, those staying where they are;
  three boxes onto a pocket's board at the view's middle, both boards back exactly; several into a corral on a pocket's board;
  a shape in an inner corral moved to the outer one, beside the inner one, where a drop on the outer corral's row puts it,
  which is the one expectation of the one-shape tests that changed with the rule; a shape in a corral on a pocket's board and that pocket,
  out of the corral and not a box already on the board; nothing moved, and no step, where the in-or-out rule would put the shape in a corral nested in the one
  it was moved to), `movingTakingTests` (a corral that takes one box but not the box around three, and one just the block's size;
  nothing that goes with any of the shapes selected, which the box alone would take; `/move-near`: not one of them, not a shape a corral among them holds,
  not one on a pocket's board among them, the others and a box beside a corral), `moveToMenuTests` (the command takes exactly the places the menu lists for the
  same shapes, two boxes' and a single box's: a corral too narrow for the two and fine for one, a locked one, the one that holds the box),
  `moveNearTests` (three boxes beside a disc as one block, right of it, one step undone exactly; two boxes where all four sides are taken,
  still 200 apart and clear; into a corral; a corral and a box, the corral taking what it holds along), `movingRegistrationTests` (reach `together`, the hint,
  the kinds and the step as for one; a box and a link `1 of 2` for each command; a link alone offered neither) and `movingRefusalTests` (a frozen box among
  three left out, `2 of 3`, the other two moving as a block with nothing shaken, and none offered once all are frozen).
- A stretch (CanvasTesting's `StretchesPlugin`, a box laid out by the gauge it names) holds the frames:
  `/move-to` takes no corral too small for its laid-out frame, `/move-near` lands it by that frame, and a row dropped on a corral's row,
  from the board shown or from one that isn't, lands clear of what the corral holds and within it.
  CompositionTests' `movingShippedTests` (`MovingShippedTests.swift`, a pasteboard of its own) type into a note's editor in the app's canvas view:
  `/move-to @` lists only the titled frames and subboards (no note, nothing untitled), nearest first; Return picks one and a second runs the line,
  the note lands 40 in from the frame's top-left, in it, its line gone and editing over, and Undo Move takes it back, the typing before it;
  `/move-near @mil` puts it right of Milk, 80 away and centered; `/move-to @pla` moves it onto the subboard's board, the window going there, the note selected,
  editing over, Back returning to the root, and Undo Move bringing it back; on a subboard's board,
  `/move-to @` lists the subboard beside it on the root with nothing typed, and picked and run moves the note onto that one's board,
  the window going to that board, the note selected there; and, headless through `editor.slashCommands` with the notes selected,
  `/move-to` three notes into the frame (one block, 40 in from its top-left, each where it was to the others,
  one Undo Move that puts them all back) and `/move-near` two notes beside Milk (one block, 80 away).
  `slashBarShippedTests` type them in the command bar ([slash commands](slash-commands.md)):
  three notes into a frame (the `@` listing the titled frames and subboards that take all three, not one too small), two beside Milk,
  two onto a subboard's board (the window going after them, both selected there), and two notes with the arrow between them selected (`2 of 3`,
  the arrow going with its ends).
  `slashCommandsShippedTests` and `transformShippedTests` pin the command lists with Moving's two last,
  and ShippedTests' report (and the guide's copy) `moving /move-to /move-near → every shape with a box`.
- `followingTests` (`FollowTests.swift`, `droppingHarness` with the view given): into a corral out of view, the shape selected,
  the camera following it at the zoom it had (50%, not a link's 70%), one Back returning the camera with the shape still selected and Forward going there again;
  into a corral in view gliding with the camera staying and no step; typed in a shape's text with another selected,
  the shape selected where it lands and Back returning to what was; beside a shape out of view; several onto a pocket's board,
  that board shown with all of them selected, a link that rode along too, Back to the root and its camera, Forward to them again;
  into a corral on a pocket's board out of the view that board was left with, brought into view at that view's zoom;
  a row dropped on the row of a corral out of view, followed as the commands are; and a move that lands where the shapes are going nowhere, with no step.
- `cardDropTests` (`CardDropTests.swift`, `droppingHarness` with a contributor that has pockets take drops) drag boxes, corrals and pockets onto pockets:
  one step undone and redone as the file's bytes, the board and the selection after, the next dropped at once; a kind that didn't opt in, and one that can't;
  a frozen box left behind; a frozen pocket, a judge's refusal and a corral holding a frozen box, none lit; the judge asked once while over the card;
  a refusal at the release; ⌘ and ⌃; the pocket under the press; a box lying on the pocket; into, in and out of a corral.
  `movingOutTests`: beside the pocket from the list and Move To ▸ alike, from two boards down, beside the corral it is in or in it, and off a floor.
  CanvasTests' `translationTakerTests` hold the core's part with discs that take shapes, and CompositionTests' `cardDropShippedTests`
  (`CardDropShippedTests.swift`) drop every kind a tool places on a subboard and on a meeting, each clear of the last, a pull request, a frame and a subboard
  with what they hold beside a locked note, the arrows among them, copies with ⌥, and a planned subboard onto a meeting and back to the day.
