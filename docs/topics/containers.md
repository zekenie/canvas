# Containers

Shapes holding shapes on one board (`ShapeContaining`: a frame, the engineering kit's database): membership, paint order, moving and deleting a container,
settling what's put down (the in-or-out rule), making room below a shape that grows (the push), what a place takes in (admission),
and putting a container down around shapes.

Related: [frames](frames.md), [topology](topology.md), [clipboard](clipboard.md), [locking](locking.md), [command line](command-line.md),
[boards in a file](boards-in-a-file.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Containers](../plugin-system.md#containers).

## Architecture

- Containers within a board (the core's; `docs/plugin-system.md`, "Containers"): a shape of a `ShapeContaining` kind (a box kind; frames,
  CanvasTesting's `Corral` in tests, `CorralsPlugin`, apart from `FixturesPlugin`, and its `Paddock`, `PaddocksPlugin`, hit as a frame is,
  only on its edge while it holds any) holds the box shapes on its board that name it (`AnyShapeRecord.container`, public read, compared in `==`, in no schema;
  set only in a transaction: `setContainer(_:to:)`, of one shape or a list (which rise together; one at a time,
  the transaction keeps where each container tops out while the stack stays as it is, so a loop costs as much),
  refused for a read-only shape or into a read-only container, which services hear refused, never a loop, another board or a shape without a box;
  or an insert of a record that comes with one, `copy(as:container:)`, taken only if it's a container on the board by then,
  or below it on a board going in with its owner; a plain `copy(as:)` is in none; `update` never changes one).
  A container that can't hold (kept aside, of a kind not installed or not containing) is kept as written, and the shape counts as on its board directly:
  what the core goes by is `document.container(of:containingKinds:)`, nonisolated, with `contents(of:containingKinds:)` (back to front), `hasContents`,
  `descendants` and `containers(of:)` (nearest first) over the document's index of who names whom (kept by every change and `apply`, costing what they return);
  `ShapeContext` lends `container(of:)`, `contents(of:)` and `hasContents(_:)` (a frame's hit test), `registry.containingKinds`,
  `isContainer(_:)` and `container(of:in:)`; `ShapeContext.containers(of:)` (nearest first) and `nests(_:_:)` (whether one of two shapes holds the other,
  at any depth: what Connections' `mayConnect` keeps a connection from joining).
  Moving a container (`translate`, a drag) moves what it holds, each once, read-only or not (the transaction's `carrying`);
  deleting one lets go of what it holds into its own container (the nearest that stays), read-only or not,
  and so does turning one into a kind that holds nothing (`transaction.turn(_:into:)`: the shape keeps its id, place and container,
  so a corral turned into a pocket is still in the container it was in; one turned into a kind with no box, which can't be in a container,
  is on the board directly; into another container kind it keeps what it holds); members paint above their container (joining raises a shape,
  with what it holds, just above what the container holds if it was below; restacking a container takes its contents along, keys halving between two shapes;
  a member goes no lower than just above its container; a step past a shape it holds does nothing,
  so `bringForward` and `sendBackward` step past the nearest shape a container doesn't hold).
  The core restacks: `bringToFront` and `sendToBack` of a shape or a list (kept in their order among themselves), `move(_:above:)`,
  `move(_:below:)` (and on another board, `move(_:above:on:)`, `move(_:below:on:)`), tldraw's steps `bringForward(_:)` and `sendBackward(_:)`, of a list:
  past the nearest overlapping shape not moving, not held, not painted by anchor (`PaintOrderAnchored`), read-only shapes staying;
  and `bring(_:inFrontOf:)` and `send(_:behind:)`, of a list: each of them below the top of a shape and what it holds goes just above that top (in front of a
  container is in front of its contents), and each above a shape goes just below it, as `move(_:above:)` (`move(_:below:)`) puts one, in their order,
  over the replay, while one there already, the shape itself, one it holds, one that holds it, a read-only one and, going behind,
  one in a container the shape isn't above stays (never below its container); Reordering is only the Arrange menu and four slash commands over them
  ([slash commands](slash-commands.md)), and CanvasTests' `RestackingTests` hold the list forms, the steps (a container's contents going along,
  an anchored kind not counted) and the two relative to a shape (their order kept, those there staying, a corral's contents going along and never below it,
  in front of a corral above what it holds, a frozen box staying and heard).
  A list form restacks each shape in turn as its form of one shape does, over a replay of the stack (`StackReplay`:
  each shape's neighbors and key as the run leaves them, kept apart from the stack it began with, the order of two shapes their keys'),
  and changes the board once at the end (`CanvasDocument.restack(_:)`, the stack made again between the lowest and the highest place a shape leaves or comes
  to), so a board's worth costs the board, where moving each shape in the stack in turn cost each the shapes it passed (2.5 s to bring 10,000 shapes to the
  front, 22 s to send every tenth back a step); a step walks the stack from each shape for what it passes,
  and once a walk has gone `StepSearch.walked` shapes (256, 3 in debug builds) without finding one,
  the shapes after find it in a grid of the bounds of every shape that may be passed (`SpatialGrid`, made then, once),
  so a few shapes stepped cost the shapes near them and a board's worth the board.
  `RestackingTests` holds the list forms to the forms of one shape in turn, keys and refusals included, over seeded boards of heaped boxes,
  corrals holding some (one in another), banners and frozen shapes, and BenchmarkTests' `RestackingBenchmarks` each over every shape of the generated board,
  every other and every tenth ([benchmarks](benchmarks.md)).
  What a shape put down is judged by is its laid-out frame (`context.frame(of:)`, [editor](editor.md):
  a `LaidOutBox` kind's box origin at the size its layout inputs say, larger or smaller; the stored box for any other kind), never its stored box:
  `settle(_:)` reads the frames of what it judges from one `transaction.shapes` before it changes anything (a pasted or drawn shape is laid out as the
  transaction leaves it), `settle(container:)` the frames of the members and of the shapes at its level,
  each kept as a size and put at the shape's origin as it is when its turn comes (a turn before may have moved it),
  and `enclose` the frames of the shapes it goes around (the padding is past them).
  A container's own edge is always its stored box: the registry refuses a kind that holds shapes and is a `LaidOutBox`.
  A shape that grows later, by a layout input changing (a type gaining a field), is not settled again (a kind that makes room as it grows pushes what's below it
  instead, below): it stays where it is, in or out of its container as it was, and may overlap what is beside it or hang over an edge.
  That holds until its container is put down, dragged or resized, which settles its members by their laid-out frames like any others:
  a member whose grown part hangs over the edge is nudged in, and one laid out larger than the container leaves it (the design's section 4:
  moving a frame puts down everything it reaches; droppingTests and resizeSettleTests hold both).
  A nudge by the keys settles as the key is let go, once, and first finishes a crossing it began, the way it went,
  out past the edge ahead or in past the near edge, so a press at a time gets a shape across where the area rule alone would send it back each press
  ([selection](selection.md); nudgeTests).
  `transaction.settle(ids)` is the owner's in-or-out rule for shapes put down (a drop, a placement, a paste, a draw):
  more than half a box's area in a container puts it in (the innermost it fits in), nudged fully in if it hangs over, else out,
  nudged clear of what it reaches the shortest way that keeps it in its container, 16 world units from the edge (`Style.containerGap`,
  `Settlement.gap` for plugins: a resize keeps a shape in a container that far inside its edge);
  grouped by the container each came from and judged by summed area, nudged by one translation (what can't be in a container, an arrow,
  riding along when there's one group), each alone when a group doesn't fit; a shape over all of a container is beside it,
  neither in it nor across it (a frame pasted on its original isn't put in it); read-only shapes stay;
  a shape asked for at a point (a right-click's New) is moved into the container that was clicked before it's judged, so it's in it wherever
  in it the click was ([editor](editor.md), Insert);
  a read-only container put in by the same transaction (a locked frame's pasted copy) takes nothing it lands on; a read-only container refuses,
  changing nothing (`Settlement.refused(by:)`, a set: that container; noted in `refused`), as a place whose judge refuses does (below);
  each container put down then takes in what it lands on, `settle(container:)` (also after a resize: its members hanging over its edge,
  and the shapes at its level it reaches, each alone, read-only ones skipped); both hand back the nudges, what's carried included (`Settlement.nudges`),
  for `editor.glide`.
  A kind may say three things of its own shapes, each defaulting to the above.
  `takesInWhatItLandsOn` false: one put down or resized takes nothing in, so `settle(container:)` judges only what's in it
  and every other shape stays where it is, under or across it (what's put down on it is still judged and goes in).
  `contentInsets` (`ContentInsets`, strips along its sides, none by default): what it keeps its contents out of, a line of buttons along its foot.
  `registry.contentRoom(of:)` is the box less those, and it is what a shape must fit and is nudged into, the gap inside, wherever the box was
  (settling, a drag's outline, an insert at a point or beside a shape, `/move-to`,
  a resize's and a nudge's stop); which container a shape is mostly inside, and how it's
  nudged out, still go by the box.
  `contentSpacing` (`ContentSpacing`, nil by default): nothing put down in it lies on what it holds directly, by the shapes' frames and what stands over
  each (`over`, room for a name); near is clear.
  What does once it's nudged in goes to where it was let go, if only the box's right or foot kept it from there and it's clear; else to the nearest place
  with the spacing round it, in the room or past its right or its foot, where the container grows to it: a short way out is taken over a far one inside
  (`ContainerRule.clearPlace`, `Transaction.cleared`).
  Several put down together go as one, by the box round them.
  Such a container grows, so it takes what's let go on it whatever its size (`Site.grows`, asked of `settle(_:)` and a drag's outline alone): more than
  half of as much of the box as could be over the container at once puts it in, it is never nudged up or left past it, and the container grows down and
  right to hold it.
  Several let go together go in as one by that rule over their summed area; where none holds most of them and it holds some of them, each is judged alone,
  so what was let go on it goes in and nothing far off is pulled after it.
  A resize and `settle(container:)` keep the rule of what fits.
  As it grows, by a drop or by making room, what it pushes below is left `ContentSpacing.below` under its edge (`roomKept(belowGrown:)`), the room a
  name's pill takes, as between two things in it.
  It's asked by every `settle` (a drop, a placement, a paste, a key's nudge, `/move-to`), but with `apart: false`: a duplicate settles on what it's a copy
  of, and is moved off it next.
  A resize and `settle(container:)` don't ask it.
  A container grown, by making room or `grow(_:toHold:inset:)`, keeps the strips clear past what it holds, and one put down around shapes
  (`enclose`) is that much larger on those sides (`ContainerChoicesTests`).
  A nudge over a strip takes the shape the rest of the way out, as one over the edge does.
  `canvas draw`'s own layout of a container's contents does not read the insets: what it puts over a strip is nudged clear of it as it settles, and said.
  A rule may keep a shape when it's deleted alone: `registrar.keepsOnDelete(P.self) { shape, transaction in why }`, asked by `delete` of each
  shape asked for (never of what a handler or the cascade deletes), nil letting it go.
  One whose container is deleted too goes with it unasked, and so does one that goes with a board's owner.
  One in a container that stays is asked about, though a container farther out goes (a frame round it lets go of both).
  One its own transaction made isn't kept, and what takes back what an earlier transaction of the step put down
  (Escape of a drag's copies or of a shape being placed) says `takeBack(_:)`, which nothing keeps from.
  A kept shape is refused as a read-only one is: noted in `refusedShapes`, what the rule says in `refusalNotes`,
  so it shakes, VoiceOver hears why, and the rest asked for go.
  How far either nudged each shape, and making room pushed it (below), is the commit's `ChangeSet.displaced`: past where anyone put it.
  So is where a plugin's own layout writes shapes (`transaction.arrange(_:on:)`: a day's hours, [scheduling](scheduling.md)).
  `transaction.rejoin(ids)` is the rule's in or out alone, for shapes something other than a place put where they are (a time on a day's hours):
  each goes in the container it lies in or in none, nudged nowhere, over an edge or not; read-only containers and judges take nothing, silently.
  `transaction.keep(ids, in: container, on: board)` is for such shapes when their container moved and took them along: they stay in it wherever they lie,
  where settling it would let go of those mostly outside.
  `settle(_:takingIn: false)` settles a container that isn't staying where it is (a duplicate, still over its original): it takes nothing in.
  Nor does one that goes in a line (`contentLine`): it lies where the pointer left it, over what makes way for it, so it is judged by what it holds alone
  (`settle(container:leaving:takingIn:)`; Draw's containers in a line the same), but for one drawn there with a tool, which holds what it was drawn round
  (`settlePlaced(isDrawn:)`).
  A container the size of another isn't put in it, as it would cover it whole: a copy let go a little way off is nudged clear, and takes nothing.
  Where there's no room to clear it, the copy lies over it, and settling the copy leaves the other where it is.
  `transaction.settle(ids, on: board)` is the rule on another board of the file, against that board as the transaction leaves it (`settle(_:)` in a transaction
  over it, staged if it changed): what `move(_:to:)` took there is put down as a drop would put it down on the board shown,
  a container among it taking in what it lands on there (those shapes in `elsewhere` too); what the transaction brought there (moved,
  or in with its owner) isn't held, as what it adds isn't; a refusal changes nothing there, for the caller to throw; its nudges are that board's, never glided;
  on the transaction's own board it's `settle(_:)`, and a board the editor couldn't show settles nothing.
  O(the board) at a gesture's end; a drag's hint finds the containers once and costs what they are each event.
  `editor.place(_:around:padding:minimumSize:editing:)` (`Enclosing.swift`, the transaction's internal `enclose`;
  Frames' Create Frame) puts a new container (a record of a `ShapeContaining` kind, its id new) down around shapes on the board shown, holding them:
  those with a box, less what's in another of them (it goes with that one); its frame theirs,
  and an arrow's among them bound to some of them and to nothing else (`boundShapes(in:)`, as the container channel's `held`), grown by `padding`,
  kept the gap inside the innermost container they're all in (which it goes in) unless what it holds is nearer that edge,
  then grown to `minimumSize` about its middle as far as that room allows, shifted into it,
  and never a far edge an ulp short of one of them (an origin plus a size rounds; `CGRect.contains` would read it hanging over, and settling would nudge it);
  in the stack just below the lowest of them (`move(_:below:)`), so they keep their places and what was under them all (a big note behind them) stays under it;
  what it lands on at its level settled (`settle(container:)`: what comes in rises above what it holds);
  those it took out of a container that it then took in put down again with the others from it (`settle(_:)`), so they go back in rather than lying under it,
  while those from a container it didn't take in (one with no room to move clear) stay in it.
  One step, "Add" and its kind's label (`registry.label(of:)`, unless a group it's in names it), the default tool back, `didPlace`, the nudges glided;
  all or nothing: a read-only one among them (locked, in a read-only container, on a read-only board) throws out of the transaction, no step,
  heard refused (`refuseChanges`).
  A shape among them being edited (only a slash command typed in its text runs this mid-edit: the menu ends editing as it opens,
  and ⇧⌘F waits for none) is put down after the commit, its text kept, the new container being what's selected, as Insert ends editing as it places.
  With `editing: true` the new container is edited once it's down, where it is and unglided, as an editing placement's shape is,
  and what's typed joins the caller's group (Create Frame's name, typed as it lands: [titles](titles.md)).
  Nil when nothing was put down.
  Its sibling for a kind that owns boards, `place(_:taking:)`, reads the same shapes and container (`putDown(for:)`) and takes them onto the new shape's board
  ([boards in a file](boards-in-a-file.md)).
  Without a `ShapeContaining` kind none of it runs, and on a board without containers a drop commits nothing more: the POC transcript and goldens hold.
  CanvasTests' container suites (ContainerTests, SettlingTests) drive drops with a fixture drag tool, since CanvasTests can't use Selection.
  A stretch (`StretchesPlugin`, a box laid out by the gauge it names, [editor](editor.md)) stands for a note grown by its type: SettlingTests,
  droppingTests and EnclosingTests hold that it is judged, hinted and enclosed by its laid-out frame and not by the box it stores,
  and that a gauge that grows later settles nothing.
  TurningTests holds `turn` and `move(_:toBoardOwnedBy:)` with corrals and pockets, MovingAcrossBoardsTests `settle(_:on:)`,
  and EnclosingTests `place(_:around:)` with corrals (a test kind, `Sling`, bound to two shapes and bending below them, for an arrow;
  `didPlace` logged by a test service): padded and just below them, one step undone and redone; the minimum about its middle; in a corral,
  the gap inside its edge but where what it holds is nearer; the minimum within a small corral's room, near its corner;
  a fractional box flush with it held whole, not nudged; a big box under them staying under it; a record naming another container going where they are;
  a corral with what it holds going in whole; what it lands on in, out and gliding, a frozen one staying, above it;
  shapes from a small corral it takes in going back into it, from a big one nudged out, and from tight corrals that can't move clear staying in it,
  one from a corral deeper than it too; near a corral's far corner, the gap inside its far edges and the minimum grown back toward its room; the sling counted,
  one bound outside not; nothing to hold; and a frozen box, one in a frozen corral, and a frozen pocket's board refusing.
- Making room below a shape that grows (`MakingRoom.swift`, U3: the first UX walk's tables growing over the table below, the owner's "a best effort,
  and with complex layouts the person takes over"): the one case where a shape that grows later moves what's beside it.
  A kind opts in by adopting `MakesRoomAsItGrows` (one requirement with a default, `roomKeptBelow`:
  the room a push from its growth leaves clear under its new bottom, 0 by default, the kit's a row and a title's pill, U7, and `roomKeptBeside`:
  the same to the right of its new right edge, 0 by default, the kit's 60, `KitStyle.roomKeptBeside`, room for an arrow to be read; `registry.roomMakingKinds`),
  or `MakesRoomWhenWritten` (a sticky note, which grows to fit what's written into it: it makes room only in an agent's step, `transaction.byAgent`,
  which `canvas draw` sets, never when a person types: `transaction.roomMakingKinds`, `registry.writtenRoomMakingKinds`): the kit's table, enum and API,
  LineRowsTests' `Tally`, CanvasTesting's `Pile` (`PilesPlugin`, apart from `FixturesPlugin`: a box `Pile.layer`, 20, tall a layer, and a set layout input,
  `Piles.waiting`, a layer more, as a waiting line).
  `transaction.makeRoom()` finds the shapes of those kinds the transaction changed (not only moved,
  not added) whose frame at rest reaches lower than it did when the transaction began (or when `makeRoom` last measured it: `roomBaselines`,
  so each growth makes room once), a move of its box aside; at rest is laid out in a context whose source counts every shape changed
  (`restingShapes(over:reading:)`: no value a plugin set, `setLayoutInput`, and none of the editor's kept sizes, so the waiting line,
  the focused row and a drag's fade push nothing; and a provider answers as at rest, `LayoutReading.isResting`: LineRows' width while typing answers nothing,
  and RowFolds folds the shape being edited, which it peels back only in the editing view,
  so a row committed into a folded table pushes by what its fold gains and not by the every row it shows while edited; a fold is the same before and after).
  A step may say that shapes in containers grew, of kinds that make no room themselves (`transaction.grew([id: size], on: board)`, from what size:
  a card that lost its time on a day's hours is its own size again): they count as grown both ways,
  their container grows to hold them though they hung over its edge before,
  and what is on the board itself makes none.
  Then level by level, innermost first: the level's members (a container's contents, or the shapes on the board in none) with a box,
  a frame read once for each (the transaction's `shapes`, a grown one's from its growth); a worklist top to bottom pushes each member whose top was at or under
  a pusher's old bottom, whose top is nearer its new bottom than `Style.roomReach` (twice `Style.containerGap`, 32 world units, whatever the zoom:
  it clears a title's row, 27 view points, at 100% down to 84%, without the core knowing titles; plain overlap left the walk's pill across the rows;
  at 50% a title's row is 54 world units and a gap the person left under that is theirs) and that overlaps it across (the pusher's widest, before and after,
  so a table that grew wider as well pushes what is under its new width), by the pusher's bottom delta (the larger, if two reach it), or,
  from a grown shape whose kind keeps room below it, as far as leaves that room between its new bottom and the member's top where the gap was less (the band it
  reaches is then that room past its new bottom, if more than the reach); a shape the body placed against the growth already (`transaction.placedAgainstGrowth`:
  what `canvas draw` solved against the rooms its records are laid out at, review R11) is moved only by the push of the shape above it,
  never by that shape's growth again, so its gap is kept; a body that also lets go of a view the layout reads live as it writes (rows dropped into a folded
  table unfold it) says what the shape was at rest when it began (`transaction.restedAs(_:for:)`: its `roomBaselines` entry),
  so the push is for all it shows now (U7, review R9).
  Said of a container that keeps a line, it is how big it was before the steps that grew it with what it holds (`grownToHold`): a resize's release says it
  of each such container round what was resized, so what is under an inbox moves clear of it once, as the drag ends.
  The at-rest reading of the board as the step leaves it carries the step's writes (`LayoutReading.changes`),
  so a provider answering from a service of the committed file reads what the step wrote besides (a folded table's marks, a key drawn in the step: review R41).
  The members come, in a container or on a board with no index kept, from one read of the level sorted by top and found by halves;
  on the board shown with the editor's index kept (`LayoutSource.nearby`, `ShapeIndex.ids(touching:)`,
  never building the paint list for it) from the band a pusher reaches, the index's grid finding the shapes there beside those the step wrote,
  so a commit costs what it reaches and never the board.
  A member read-only (`holds`) stays and pushes nothing, which stops its column (asked only of those reached);
  a shape the step put in or moved is pushed as any is when a growth reaches where it put it,
  so a pushed shape never lands on one the step put down (a draw's new table), but it never grows by that put (`placedHere`: added,
  or its box origin not where it began less what `makeRoom` moved it and the containers that carried it, `roomShift(of:)`: it is where the step meant it);
  at most `Style.roomMoves` (200) moved or grown in a step, from the top.
  The pushed are translated (`translate`: a container carries what it holds; arrows bound to them follow).
  The level's container, unless read-only, grows (its stored box's height) to hold the gap under every member that went down from inside it,
  and is a pusher in its own level.
  It returns what it moved, by how far, and adds it to `madeRoom` (public; what `canvas draw`'s report reads).
  `editor.transact` and `transact(on:)` run it after the body (not while a file is put in place),
  `take(_:)` runs it for a step over another board (what the step moved or settled there is `placedElsewhere`, where it meant it, as on the board shown;
  what it pushed there is in `madeRoom` too), and a body may run it first.
  `transaction.makesRoom(for:)` has one shape make room in this step whatever its kind: one that became another kind and is as tall as that is now
  (the GitHub kit's field, once it's a stack's card), where the kind it is now makes none as it grows by itself.
  `Transaction.makesRoom` turns it off for a body that puts every shape where it goes at the size it will have:
  `canvas apply` and the digest (`DrawOptions.makesRoom`), never a draw or a paste.
  Only down and right, only by the growth, never up or left; shrinking pulls nothing back, but as something of the shape closes in place
  (giving room back, next); a fold, an unfold and an editing view's waiting line write nothing, so push nothing.
  The same to the right, one algorithm read along the other axis (`RoomAxis`: where a rect starts and ends along it, and its span across,
  which reaches `Style.roomReach` farther at its start for the right push, the title's room over a card, counted for the pusher and the shape beside it alike,
  so a card a little lower or higher is reached and one clear of that room is not),
  for a shape the step says it widened to fit what it says (`transaction.widenedByWords(id)`, a plain statement made where the width is written;
  `makeRoom` takes the mark as it measures the shape, a width gained without it is a person's, by a handle or by keys, and moves no neighbor;
  but a kind whose height goes by its width, a table whose long rules go over, is taller made narrower, and a resize's drag makes room below it once,
  on the release, from how it was as the drag began (its events' `makesRoom` off, then `restedAs`), so a width passed through pushes nothing):
  each shape in the level whose left edge was at or past the pusher's old right edge, overlapping it up and down,
  and whose left edge its new right edge comes nearer than `Style.roomReach` (or than `roomKeptBeside`, the larger),
  moves right by as much as the right edge went (or as far as leaves `roomKeptBeside` where the gap was less),
  `placedAgainstGrowth` and the read-only rules as below, and pushes what it reaches; a container whose members it takes past its right edge grows wider
  `Style.containerGap` inside and pushes in its own container, innermost first, a container grown both ways by the two being one `Growth`.
  A step that grows a shape both ways works both axes out over the level as it was and moves each shape by both at once (`madeRoom` and what `makeRoom` returns
  are both ways, `roomShift` too), the down pass first when the one budget, `Style.roomMoves`, runs out; no pass along an axis where nothing grew along it.
  Marked by LineRows (a line committed, rows moved into a card), Connections (a row put in by ⌘L, `ConnectPlan.adding`), the kit's key column (Add Key Column),
  `Transaction.widenToReadWhole` (the kind's `ReadsWhole`), Draw (its widening of a shape the file has, a paste of SQL's widening) and nothing else.
  O(what it reaches) on the board shown, O(the level) in a container, a commit's cost only where something that makes room grew.
  CanvasTests' `makingRoomTests` hold it with piles, boxes and corrals (a pile widened with `setWidth`, by its words or by hand;
  a `Keeper` keeps room beside it too): the push and the gap kept, one step named as the commit, what's beside and beyond reach staying,
  the gap closing until the reach, the cascade, Undo exact in the board codec's bytes and Redo, two growths and the larger, shrinking, a set input not counted,
  a corral growing and pushing on the board, another level untouched, a frozen box stopping its column,
  what the step put or moved pushed as any is and never run into, a shape the step moved and grew pushing nothing,
  a pile that grew wider pushing what is under its new width, the same pushes with the editor's index kept and without,
  a carried member grown later making room, the same at any zoom, a push on another board in the step (one Undo) and a pile moved there first pushing nothing,
  the same to the right (the gap kept, a row of three moving along, a gap that stays wide enough left alone, what a kind keeps beside it,
  a title's room above and below, a container growing wider and pushing on the board, a read-only card stopping its row, both ways at once, narrowing,
  one budget for both, Undo exact and Redo, the index kept and not, a width by hand pushing nothing), a container made read-only in the step not growing,
  `makeRoom` asked twice and `madeRoom`, the cap from the top, and a kind that doesn't opt in.
  BenchmarkTests' `roomPush` ([benchmarks](benchmarks.md)).
- Giving room back (`GivingRoom.swift`; the owner's "expand and contract leave shit in weird places": a file's page closed to a line,
  the eight under it left far below in a region as tall as it had been): what a shape pushed as something of it opened goes back up as that closes,
  and what grew to hold it is as short again, so opened and closed, in any order and with the file saved between, everything is where it was.
  A kind says what of a shape is open by `MakesRoomAsItGrows.opened(_:)` (a set of names, none by default: a file's headings and its card,
  a mirror's body); a step that changes it opens or closes something, as does one that says so, `transaction.turnedInPlace(id, isOpen:)`,
  for what's open in no value of the shape (how a prompt's card is looked at), beside `restedAs`, which says how tall it was.
  A shape that gets shorter with neither pulls nothing up: a row taken out of a table, lines out of a page, an answer shorter than the one before.
  The record is the file's, `RoomTaken` (the core's `FileProperty`, `room-taken`, declared once a kind makes room as it grows; read by
  `editor.roomTaken(by:over:)` and `editor.roomMade(for:)`), since a file opened again has nothing else to go by, and Undo takes it back with the step.
  It has, for each open shape, a layer a growth (`TakenRoom.Layer`): how far its foot was under its box's top before and after, what that pushed
  and which containers it grew, each by how far (a container's push shared among what grew in it, by how much each did).
  What's typed in it while it's open is a layer more, and what it grew back into, lines taken out of it and typed again, moves nothing.
  Closing to a height gives back the layers over it (`giveBack(_:over:from:)`), innermost level first, the highest first,
  each up by what it was pushed, then the container shorter by what it grew: it never works a place out from the board,
  so a gap a person left is left.
  What a step put somewhere is off the record from then on (`letGoOfPlaced`, as each step ends, an agent's and one of nobody's too).
  Moved is somewhere else than it was: one its container carried, one dragged together with what pushed it, one that room moved,
  and one that's in another container where it stood (a frame drawn round it) are on it still.
  A step that leaves everything the record names where it was before it, a drag given up with Escape or a nudge there and back, leaves the record
  as it was too (`takeBackLetGo`, as the step closes), and so is no step.
  What comes from outside takes off each kept step's own record what it moved or took (`OutsideNews.taken(into:)`): the record as it is now says
  only what's open now, and a step undone or done again needs the one it had.
  What goes back stops clear of anything that's in its way now and that it wasn't over before, keeping the gap it had to one that stopped as well;
  what's left of its way waits (`waiting`; `tall`, for a container that something in it holds open) for what keeps that in the way to close
  (`TakenRoom.Until`), and has the rest then. Past one put there by hand it never goes: it stays under it.
  One that was open from the start pushed nothing by opening, so closing it moves nothing; the room that leaves is noted, where something is under it
  (`Opened.room`), and it opens into that again; moved somewhere else it has none, and what was put in that room since is moved as anything is.
  What's kept of a shape whose kind says nothing of it was open is from before an app without this closed it, and is dropped as it opens.
  Where one step closes something and opens something else, what closed gives back round the others as tall as they were, and then they push.
  A read-only shape doesn't go back, and neither does what was pushed by an open one that's deleted.
  The engineering kit's folds write nothing and push nothing, so have nothing to give back.
  CanvasTests' `givingRoomTests` hold it with CanvasTesting's `Drawer` (a pile of folds, each open or not): open and closed by the board's bytes, two
  in both orders, spare room under it, spacing kept, what was moved, added and deleted under it, saved and opened again, the containers outside
  and what's under them, Undo and Redo of each, typed in and lines taken out, an agent's step and another board's between, one open from the start,
  what it pushed moved with it or picked up and put back, a container drawn round them, a delete from outside between and each step undone after it,
  and some hundreds of steps at random, twice: back where it began with all of them closed, and nothing over anything wherever that leaves it.
- Containers that keep a line (`ShapeContaining.contentLine`, a `ContentLine`: the gap, the edges, the width and the least height; nil by default;
  `Sources/Canvas/Model/ContentLine.swift`, `LiningUp.swift`): what one holds stands in a column, each at its own size, and it is as big as that.
  A kind says those numbers and its look; the rest is here, so an [inbox](inboxes.md) is no code of the core's and another kind would be none either.
  The order is the stack's, the front-most first, on top: nothing about it is stored, `setContainer` puts what joins first (it is above what is there),
  and reordering is restacking.
  `makeRoom()` lines up, before it pushes, each line a step touched (what joined, left, was made another size, restacked or deleted, or the container itself
  written: `takeUnlined`), innermost first, so nothing that writes a board does it, and what the container grew by makes room round it as any growth does.
  A kind may have another size for a line than anywhere else (`FitsLines`, a capability; StickyNotes' note): `fitArrivals(in:)` asks it just before, once,
  of what the step brought into the line from anywhere else (`origin(of:)`), new or moved, on whatever board, and writes the answer about the middle
  the shape had, so it glides to its place from where it was seen.
  Not of one the step gives a size (`transaction.givesSize(_:)`), one that's read-only or carried by a press, nor in a body that lays everything
  out itself (`makesRoom` off: `canvas apply`); a frame turned into such a container brings nothing in, so what it held keeps its size.
  A copy of what stood in a line is given the size it had there (Clipboard), so a copied inbox is as big as the one it is of.
  `registry.fitted(_:to:)` is that answer for what lays a line out before there is one (Draw).
  What lining up moved is `transaction.linedUp`, which `editor.glideLines` glides, all but what is being edited, what the step put on the board,
  and what the line only put back where it was (one resized by its left side).
  One a step grew itself too (`grow(_:toHold:inset:)`) pushes by all it grew from where it began, though its line then made it smaller.
  What something that opens in place in a line makes the container taller by is kept as what it took (`creditLine`, in the record `RoomTaken` keeps),
  so closed, what the container pushed goes back up (`closeUp`, then the line is stood up): opened and closed, in any order, everything is where it was.
  Nothing in a line is on that record as pushed: where it stands is the line's, so one pushed on the board and then put in a line is let go of
  (`letGoOfPlaced`).
  While a drag goes on what the pointer carries is left to it, a locked container is left as it is, and a locked shape in one slides along.
  What changed meanwhile in a line it carried, or came from, is put right as it's let go or put back (`TranslatingSession`: `lifted` is emptied first).
  What a drag is about to carry is said so by the step that makes it (`transaction.willCarry(_:)`, ⌥'s copies), and stays where it is put.
  What stands over a shape (a title's pill) is kept clear by whoever draws it: `registrar.roomOver { record, context in … }`
  (Adornments', `AdornmentLayout.extent(of:in:)`), read by `Registry.roomOver(_:in:)`, which takes a record not on the board yet.
  It is asked as the step finishes, so who draws something a service only learns from the commit (a constraint's funnel) says so once it knows
  (`editor.roomOverDidChange(for:)`, which `adornmentsDidChange(for:)` calls), and the line is stood up again before the step closes.
  What is let go on one goes in if its middle is over it (several, the middle of them all, some of them over it too),
  or by the area rule of any container, whatever its size, and stands where its middle lies among theirs
  (`StandingLine.place(ofMiddle:)`); a container let go is judged by the area rule alone.
  A drag shows that place with a mark (`TranslatingSession.mark`), and no snapping guides,
  and a tool's click, an insert at a point and a double-click go by it too (`editor.lineSpot(at:)`): what they put down stands there from the
  press, the size it is in the line, and doesn't follow the pointer, which would show it at its size on the board until the release.
  A program says a place by name: `transaction.stand(ids, at: LineSpot(in:after:))` (and `on:` another board), which answers as `settle` does
  (`Settlement`: a read-only container and a place that refuses take nothing), and `stepInLine(_:towardFirst:)`, ↑ and ↓,
  which leaves a read-only shape where it stands, for the rest to pass.
  `context.line(in:)` reads one (`StandingLine`: its ids first to last, their frames), `context.lineHolder(of:)` the container whose line a shape stands in.
  It is no open ground: `registry.isRegion(_:)` is false for it, so what looks for room (Draw's solver and `Surroundings`,
  Connections' new shape beside one, a container grown to hold a place) goes past it as past a card, and only what names it or is dropped on it goes in.
  CanvasTests' `liningUpTests` hold it with `Ladder` (CanvasTesting's `LaddersPlugin`), a kind that keeps a line and no more,
  and `Rung`, one with a size for a line.
- A container grown to hold a place in it (`transaction.grow(_:toHold:inset:)`): down and to the right only, until the rect is in it with `inset` to spare,
  for what a person makes from a shape in it (the next state of a machine: [connections](connections.md)).
  What is beside or below it moves along, and what holds it grows round it, as when making room grows a container
  (`grownToHold`, which `makeRoom()` starts from).
  False, and nothing done, for a read-only one and for a rect that starts left of or over it.
  CanvasTests' `makingRoomTests` hold it.
- What a place takes in (the core's, generic: it knows no rule; `Admission.swift`): a place is `ShapePlace`,
  `.container(id)` (directly in it) or `.board(id)` (a board's top level, in no container),
  and `registrar.admission { admission in … }` judges shapes coming into one from somewhere else, a list in plugin order (`Registry.admissionRules`),
  the first refusal refusing them all.
  The ask (`Admission`) holds each `Arrival` (the record as it would be put, its `container` the place's; `from`, where it was when the transaction began,
  on whichever board it was then (`Transaction.origin(of:)`, read from the file the editor made the transaction over, `fileBefore`,
  which a transaction over another board inherits), never where the transaction has had it on the way,
  nil for a shape new to the file and for one put back into it from where nothing says; `isNew`,
  made here (inserted by this transaction and on no board of the file before it, or a placement's put down earlier in the press that settles it,
  `Transaction.placing`) rather than moved, the shapes a caller says come back under their ids (`transaction.treatAsMoved(_:)`, said before the insert:
  Clipboard's for a cut's paste) moved, from nil; `to`; and `carried`, what it holds on its board at any depth,
  which comes into nothing new itself but into whatever its holder comes into: a rule reaching anywhere inside reads them,
  and what a board it owns holds through `context.reading`), a `ShapeContext` over the file as the transaction leaves it before they come in (the editor's
  committed one for a try), and `isChange` (false for a drag's hint and `editor.admits`, so a judge says only real refusals;
  `editor.admits(_:on:into:)` asks it of shapes on any board of the file, for a place on any board, which Moving's `Drop` does, so the table of contents,
  `/move-to` and Move To ▸ offer no place that would refuse the shapes).
  The verdict admits, or `.refuses(shaking:saying:)`: the shapes that shake (the holder of the rule; none says the arrivals themselves,
  never an empty refusal) and the words VoiceOver hears with the refusal (`editor.announce`, once each, by the transaction's `refusalNotes`,
  through `transact`'s refusals and `transactWhole`'s, unless its caller names what shakes; never for a try or a silent refusal).
  Asked only for box shapes coming in from somewhere else (`Admission.arrivals`, by `Transaction.whence(of:)`): one moved,
  going anywhere but where it was when the transaction began (so a shape that only passes through a place on the way back to its own is never asked about,
  and a drag within a container asks nothing); one new here, onto a board's top level or into a container it isn't already in (the insert that put it in one
  asked), never for what a deletion lets go of into the container above (`release`), for a turn, for an undo or a redo,
  for shapes going in on a board with their owner (`insert(_:contents:)`'s), and not at all with no judge (`registry.judgesAdmission`:
  the transcript and goldens hold, a board without one costs nothing more).
  Where: `settle(_:)` (every plan's members together, after the read-only check: `.refused(by:)` the shapes named, nothing changed;
  `Settlement.refused` holds a set, a read-only container's one id), `settle(container:)` (each shape alone, refused silently: it stays as it is,
  as one a read-only container would take does), `setContainer` (all or nothing for the list, heard refused), an insert that comes with a container (refused,
  it's on the board directly and heard, as into a read-only container; one put in with a container this transaction put in too, a paste's,
  comes with it and isn't asked: the container is judged where it's put down, carrying it; and one an insert puts back moved,
  `treatAsMoved` or deleted earlier in the transaction, that no settle judges after, is judged again where it is as the transaction ends,
  `crossing` and `judgeCrossings`, carrying what was put in it since, so a container inserted before what it holds is never let in on an ask that carried
  nothing), `place(_:around:)` (`enclose`: what it holds goes into the new container unasked, `Transaction.holdsAdmission`,
  since some only pass through it on the way back into the container they left once it takes that in; then what it holds directly is asked about together,
  each from where it began, with what it carries, all or nothing; what it lands on beside them is asked about, alone and silently, as it's taken in),
  `move(_:to:)` (asks nothing itself: the moving roots, what no other moving shape holds, are judged where they're put down on the destination board,
  by `settle(_:on:)` there, from where they began, so a rule on that board's top level never judges one that lands in a container there;
  one put down nowhere is judged where it is as the transaction ends, `Transaction.crossing` and `judgeCrossings`, by `transact`,
  `transact(on:)` and `transactWhole`, a refusal then committing nothing, since a move can't go back alone), and the drag's hint (`TranslatingSession`:
  it judges each group as the release does, shape by shape where a group doesn't fit, `ContainerRule.targets`;
  no outline over a container that would refuse what's dragged, `editor.admits(_:into:)` asked as a try once each time the container under it changes,
  its placed shapes taken as new;
  `editor.refusesDrop` meanwhile, and over a read-only one, for what shows where a drop would lie;
  down while a shape would take what's dragged onto its board, `editor.dropTargetID`, [moving](moving.md)).
  The shipped judge is Constraints' (a move into a constraint's reach refused when its standing query answers no, a cut's paste by what was answered as it left:
  [constraints](constraints.md)).
  A refusal works as a read-only container's: a drop glides back with no step, a key's nudges go back (Selection's `settleNudge`), a placement is taken away,
  and an `editor.transactWhole` caller (paste, Moving, Clipboard, Draw, `place(_:around:)`) commits nothing, what there was to redo kept.
  A caller that reports a refusal in words of its own reads `refusalNotes` (public, read-only): Draw tells a lock from a place's refusal (`cannot_contain`,
  "isn't taken where it would go", the place's words after it, never naming the drawn shape itself).
  AdmissionTests hold it with a judge that refuses discs moved into the corrals it names and onto the boards of the pockets it names (letting new shapes in):
  a drop refused (back, gliding from where it was dropped, no step, the corral heard, its words announced, none for the hint), a box and a disc refused whole,
  the hint gone over a refusing corral and kept over another (tries, asked once a target, then the release as a change),
  a drop out of a corral onto the board allowed, `setContainer` refused (nothing committed, redo kept),
  a move onto a refusing pocket's board refused (the disc itself shaking, redo kept) and one onto another done,
  a corral moved and dropped with what it carries (let in, then refused by a rule reaching inside; moved onto a board and put down nowhere,
  judged as the transaction ends, a refusal committing nothing), a move onto a board settled into a corral there (asked once, from where it was,
  the board's refusing top level taking no part) and one settled on that top level refused,
  Create Frame around a disc in a refusing corral and a box beside (the corral taken in, the disc carried back into it and never asked about;
  a new container refusing discs anywhere inside refuses it whole), a shape put back under its id said to be moved (from nil, not new, refused,
  its insert's own ask too) and the same not said (new, let in), a corral put back moved into a deep-refusing one before the disc it holds, with no settle,
  judged carrying it as the transaction ends (refused whole; with a settle after, asked no more), a corral resized over a refused disc leaving it out silently,
  a shape staying where it is never asked, new shapes asked with no place they leave, and none asked with no judge.
- A drop target (`registrar.dropTarget`, `Canvas/Tools/DropTargets.swift`) is a plugin's say that what's dragged over a part of a shape would be taken by it
  instead of moved: the core names no kind and no part.
  `TranslatingSession` asks at every event past the drag threshold, before the container hint, with `ids` what's dropped (its roots) and the pointer;
  asked with those still on the board, and once more at the release, which goes by that answer (what was lit may have gone since the pointer last moved).
  The first in plugin order that answers is the one (one naming a shape being dragged, or gone, counts as none), a kit's gone while the kit is off.
  The shape is the hint and its part `hintedPart`; no container is outlined meanwhile.
  It's asked before a translation taker (a card that keeps what's dropped on it, [editor](editor.md)): where a part takes what's dragged the taker isn't
  given it, `editor.dropTargetID` is nil, and `editor.refusesDrop` says what's dragged would go back.
  The release puts what was dragged back where it was, gliding, and runs `take` in a transaction of the press's step, named `step`:
  the step holds what `take` changed and nothing of the move, and a `take` that changes nothing leaves no step.
  `take` may delete what it takes.
  A read-only target isn't lit, and takes nothing: released on it, what was dragged goes back, the press leaves no step (`endWasRefused`) and it shakes,
  as a read-only container.
  A shape that won't have what's over it answers `DropTarget.refusing(_:saying:)`: it isn't lit, and let go there what was dragged goes back, shakes,
  and why is heard.
  No snapping guides are drawn while a drop target answers, as what's let go there goes back.
  It runs at every drag event, on every board: it asks the shape index (`shape(at:)`, `paintOrder(in:)`) nothing until it knows a shape of its kind is
  there to find, as the index works out what has moved when asked (Prompts' `KindOnBoard`; the stand-in and query drag benchmarks hold it).
  Escape is a drag's: back where it was.
  Shapes just put down (`PlacingSession`) and copies being dragged (`TranslatingSession(…, takesDrops: false, …)`, Selection's ⌥-drag) only move.
  A drag has no key, so a plugin that takes a drop gives keys another way.
  What's dragged is drawn over a target, or a hinted container, that is painted over it ([drawing](drawing.md), `CarriedOverHint`).
  CanvasTests' "Drop targets" hold it.
- Keys step through containers (Selection's, [selection](selection.md#moving-between-shapes); a container is `registry.isContainer`,
  `registry.container(of:in:)` says what holds a shape): Tab and ⌥⌘ with an arrow go among the shapes in the container all the selected shapes are in (else the
  board's own), never leaving it, ⌘↓ or Return on a container that neither opens (`ShapeOpening`) nor edits (`Editable`), a frame,
  selects the first stop in it in reading order, and ⌘↑ ([boards](boards.md#stepping-out-then-up)) selects the container all the selected shapes are in,
  naming the Go item for its kind (`registry.label(of:)`: Enclosing Frame).
  They name no kind, and CanvasTesting's `Corral` (`CorralsPlugin`) holds them in SelectionTests and BoardsTests.
