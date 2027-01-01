# Scheduling

Scheduling: a shape planned for a time of a day, on a board that shows a day's hours.
Which day it is of is the board's, so a slot says only the times.

Related: [keyboard](keyboard.md), [slash commands](slash-commands.md), [detail panel](detail-panel.md), [selection](selection.md), [GitHub](github.md)
([every topic](../../CLAUDE.md#map)).

## Architecture

- **Modules**: `Scheduling` (platform, a trait) holds `Slot`, `SlotProperty` (`time-slot`, written `10:30-11:30`), `HourScale`, `Hours`, `BoardHours` and
  the plugins: `SchedulingPlugin` (the property, the service and the drag's outline, on the core alone), `SchedulingDrawPlugin` (where
  `canvas draw` puts a new shape with a time and no placement: at it, beside what's there then, `Drawn.swift`), `SchedulingKeysPlugin` (the arrows),
  `SchedulingBlocksPlugin` (a block made on empty hours), `SchedulingCommandsPlugin` (`/schedule`, `/unschedule`) and
  `SchedulingDetailsPlugin` (the panel's line), apart so a list without Selection, the command bar or the panel can still hold hours.
- **Hours**: `registrar.hours { board, editor in … }` says where a board's lane is (`Hours`: where midnight is, the hours drawn, what else is at a time
  there); the first contribution that answers is the board's (`editor.hours(on:)`). Every board has one scale (`HourScale`: an hour 78, the lane 340 wide),
  so a shape in a slot is as big on any board.
- **Opting in**: a kind conforms its definition to `SlotSized` (a `LaidOutBox` and `CustomSizing` that says only `unscheduledSize`) and calls
  `x.schedulable()`: the property, and resize handles down to a quarter hour.
  In a slot it is `HourScale.size(of:)`; without one, `unscheduledSize`.
  A kind whose own size is its box's says that (`shape.frame.size`: a subboard), and `canvas draw`'s `size:` sets it while it has no slot.
  Its stored box keeps its own size, which returns as the slot goes.
- **Giving a time** (`SchedulingService`): commits are only noted (which shapes moved, were added or had their slot written), and worked out as the step
  closes (`undoHistory.finishing`), so a drag writes nothing until it is let go and is one step with what it writes.
  A shape with no time, before or now, on a board with no hours isn't even noted, and a board is asked for its hours once a commit:
  a drag is a commit an event, of every shape it moves.
  - Under a pointer's drag (`editor.pressPointer`), each shape goes by the point of it that the pointer is at in the shape pressed: that one by the
    pointer itself, the others moved with it by as much from where they lie (`grab`).
    One with no time starts on the quarter hour nearest the point; one with a time, on the one its top is nearest.
    The point has to be over the lane or what stands there at that time, or just right of what stands there, as far as the middle of a shape put there
    (`Hours.isBeside`: the gap and half a lane).
    With nothing at that time, only the lane counts.
    One with a time also keeps one while its own middle is there, as it is with Shift down or a hand that drifts to the side.
    One with no time that was just beside as it was pressed takes nothing there until the pointer has left that place, so one parked there (or just
    unscheduled) can be nudged.
  - A move that isn't the pointer's, of one with a time, and a pasted or drawn copy with one, goes by the box: its top says the quarter hour
    (`Hours.slot(at:lasting:beside:)`), from a quarter hour above the first line to the lane's foot, its middle over the lane or what stands there.
    It keeps its length.
    Off the hours it has none.
  - While a card would take what's dragged (`editor.dropTargetID`), or it would go back (over a locked frame, `editor.refusesDrop`), nothing is outlined.
  - A slot written by anything (a command, a resize, the panel, Create Subboard) moves the shape to it; carried to another board with hours it keeps its
    time, to a board without them it loses it.
  - A move that isn't a drag (arranging, `canvas draw`) gives no time to a shape without one; one with a time takes the time where it lands.
    An agent's new shape with a slot goes to the slot; a person's copy takes where it's put.
  - A nudge gives no time; a shape carried by what holds it is given none either.
    One it holds that has a time goes by its own box, as a move that isn't the pointer's does, and is outlined, a copy's too: the pointer is on what
    holds it.
    What carries it does so from the shape's place in it (`Home`, kept in memory from the first time it's carried: `homes`), and not from where it lies,
    which goes by the quarter hour and by what else is at its time: sixteen presses of ⇧↓ on a frame come to what one drag as far would, whatever was
    undone among them.
    A place is kept as each step left it (`homesKept`, a hundred of them), by where the container was then and how high the shape lay, so a step undone or
    redone is back at the one it had there; with none that fits, it's carried from where it lies.
    Putting the shape somewhere, or giving it a time, makes where it lies then its place, the ones before kept for that undone.
    Across, it's judged from where it lies and how far aside the container has gone without it (`Home.lay`, `aside`), as a meeting may have put it beside
    itself and out of its place.
    What carried it keeps it (`Transaction.keep`), though settling that container would let go of what lies mostly out of it, unless another container
    put down later (`shaped`: a frame drawn over it) took it in; and one that loses its time is back at its place in it.
    A locked one goes along like the rest, its time with it (`Transaction.continuing`).
  - A time goes by where a person put the shape, never by where the board's own rules moved it on to: nudged clear of a frame's edge or in from it,
    pushed by what grew above it, or pushed aside by another's time (`ChangeSet.displaced`, how far, which `SchedulingService.landed` takes off; `Pending.put`).
    So what a drag outlined is what its release writes, though the release nudges it, and a card its frame carries goes by where the frame took it.
    One moved by nothing but those rules keeps its time and goes back to its place, whichever frame holds it then.
  - Where its time puts a shape may be out of the frame it was in or let go in, or in another (the arrow keys, `/schedule`, a resize by either edge, a drag
    that goes back to its place): as the step closes, one a person moved or gave a time, and that isn't where it was let go, is in the frame it lies in
    by the in-or-out rule, and moved by none (`Transaction.rejoin`).
    Not one its frame carried, nor one the step put in a frame by saying so (Move To; an agent's script, whose `in` is what says it).
  - What one step moves is judged left to right (`verdicts`, the release's and the drag's outline's): a shape counts beside the others
    once found on the hours, never for a slot it holds where it was dragged or pasted to, and reaches over where one moved with it stands beside it.
  - What comes from outside the file (`editor.fromOutside`) gives no time, and leaves what a step under way put somewhere waiting for its own.
- **How long one new to the hours is** (`Hours.upToNext`): an hour (`Slot.usual`), or till the next thing there, where something starts in that hour.
  One that starts where something is on already lies beside it for its hour, as it may lie beside the next too, and none is under a quarter hour.
  It is the one rule for a tool's click, a drop of what had no time, a block, and a time typed with no end for what had none; what is moved with it
  doesn't count as next, as its time is only being found.
- **Blocks** (`Blocks.swift`): a time set aside, with a board of its own for what goes in it, made where nothing is.
  A kind says it is what a block is, `x.madeOnHours(placement)` (`BlockPlacements`, one claim; the kind owns boards and is `SlotSized`: a subboard).
  - *Drawn* (`DrawingBlock`, begun by Selection's `CanvasPlaces`): a drag from an empty place in the lane, down or up, each end on the quarter hour
    nearest it or on the edge of what is there if that is nearer (`Hours.slot(from:to:beside:)`), a quarter hour at least.
    It is outlined as a drag's slot is, beside whatever it reaches over.
    Let go off to a side (`HourScale.labels` past the lane or what it lies beside), or with Escape, it makes nothing.
    With ⌘ or ⇧ held the drag selects, as one that begins off the lane does, beside a meeting too: the lane alone is where a drag draws.
  - *A double-click* on an empty place in the lane puts one down as the tool's click does (`fit`).
  - *Let go there* (`BlockDrop`, the core's translation maker, [editor](editor.md)): something dragged that can't have a time itself, a note, goes
    in a block at the time a shape with none would take there (`newSlot`), with all that is dragged with it, what could have had a time too (`isForBlock`).
    What can all have a time is planned, as ever.
    Never with a container among them (a frame lies on the hours), over a shape or in a container, with ⌘ or ⌃ held, which lays it down there,
    nor for what lay on the lane as the drag began, till the pointer has been off it,
    nor for what may not leave where it is (`editor.admits`: a skill's `SKILL.md`), which goes back.
    A part of a shape that takes what's dragged (`registrar.dropTarget`) comes first: over a skill's page a note goes to the page.
  - All three write the time as the shape goes in (`makeBlock`, `isTimed`), so nothing judges it again, and are one step with the name typed.
    A block made of what was let go is on the board itself, whatever that was in.
    Escape with no name typed takes back a block that holds nothing (Titles' `NamedAsPlaced.isTakenBack`, `EditContext.endTakingBack`), however it was put
    on the hours, as a stray drag makes one.
- **Put down by a tool** (`SchedulingService.fit`, a `registrar.placementFit`): the time is written as it lands, before its name is typed, so the field
  opens over the card in the lane, and it is set right of all that's at that time; the step's close lays the others out with it.
  It goes by the shape's middle: from the half hour that point is in, or from the end of what ends between that half hour's start and the point
  (a click just under a meeting that ends at 3:45 starts at 3:45), as long as one new to the hours is.
  A click, a press dragged before it's let go (outlined meanwhile), and Return at the pointer count what's just beside as above;
  Insert in the middle of the view gives a time only where the shape lies on the hours, top and middle.
  None off the hours, on a board without them, or in a container.
  Escape while the name is typed leaves nothing.
- **Grown past its slot** (`SchedulingService.free`): a shape may be another size with no time (a pull request, 340 x 76 to 360 x 121).
  Those that lose their time by coming onto a board without hours (a drop, Move To, Create Subboard, a paste), and then lie on something there or on
  each other, are laid in a column by when they started, from where the first landed, each clear of everything on the board (`Transaction.clearGrown`).
  One that lies clear stays, or one that can't change.
  Those a drag lets go off the hours are put down again from where they were let go, at the size they are now: clear of each other, and in the
  container that holds most of them, or none.
  One that came in a container, whose foot or right edge nudged it back in as that landed, goes where it was in it, as the container is to grow.
  One in a container (carried there, or let go in it by the size it had) makes room in it, down and to the right, and the container grows to hold
  them (`Transaction.grew`, [containers](containers.md)).
- **Where each goes**: `Hours.places(of:)` puts every slotted shape at its time, right of what is taken and of those before it (by start, then left to
  right as they lie, then top to bottom). `Transaction.placeScheduled(on:in:)` writes them, as the board's own doing (`Transaction.arrange`);
  read-only shapes stay and count as taken.
  Whoever changes what is taken (a calendar reading its meetings, `editor.fromOutside`) calls it in that commit.
- **While dragged**: an overlay outlines the slot each dragged shape would take, with its times above it, from the same functions the release writes by.
  It takes no `translationAdjuster`, which is Snapping's.
- **Sizing by hand**: the top and foot handles (and the corners) change the times by the quarter hour, the other end staying (`SlotSized.size`).
  Width is the lane's.
  The core keeps what a kind's `size(_:to:giving:in:)` writes to added properties, which is where the slot is.
- **Keys** (`ArrowSteps`, Selection's): on a slotted shape up and down move it a quarter hour (⇧ an hour), left and right take it off the hours
  (`Transaction.unschedule`: right of all at that time, or left of the labels,
  several at once side by side rather than over one another), and ⌥ with up or down shortens or lengthens it, as its handles do.
  A held key is one step.
  One whose frame is moved with it goes as the frame does, by the frame's points.
- **The command bar**: `/schedule 14:30` or `14:30-15:30` (`2pm`, `9`) and `/unschedule`, offered on shapes picked out on a board with hours, of a kind
  that opted in (`/unschedule` where one has a time).
  With one picked out that can't have a time itself, and no container, `/schedule` puts them all in a block at that time.
  A read-only shape is refused (it shakes), and only a time that was written is announced.
  `Slot.typed` reads what was typed; where a day is told in halves, an unpadded hour from one to six is the afternoon's.
- **Panel**: a line with the times, and `Unschedule`, on the kinds that hold the property.
- **Words**: `Slot.times(in:)` writes `2:00 – 3:00` or `14:00 – 15:00`, as the person reads a day.

## Testing

- `SchedulingTests` has a made-up schedulable box (`Chip`), a day's hours on the root with a meeting (`testHours`), and a desk that drags it (`Desk`).
- A test drags an unscheduled `Chip` held just under its top, so the pointer's time is its top's (`Desk.drag`, `down:` to hold it lower).
- Drive a drag by the pointer and the commands by `SlashCommandState.run(_:for:with:)`; no test reads the person's calendar.
- Blocks with frames about them (carried, drawn over, let go across an edge, moved by keys) are CompositionTests' `framedBlocksShippedTests`;
  there an arrow key's step closes only once the key is up (`editor.keyUp`).
- A block's tests have a crate for what one is and a drawer for what can't have a time (`Desk(blocks: true)`: `blockTests`, `blockDropTests`), and
  the shipped board, its name typed, is CompositionTests' `dayBlockShippedTests`.
- A pull request's short card is held in `GitHubTests` (`CardSlotTests`), a subboard's in `SubboardsTests` (`slotCardTests`).
