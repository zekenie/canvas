# Selection

Selection: the selection and the select tool, the marquee, handles and resizing, opening, Back, canvas buttons, decorations, going to shapes, faces,
the shake a refused change gives, groups selected as one, items selected inside a shape (its rows), moving between shapes (Tab, ⌥⌘ with an arrow,
going into and out of groups and containers), walking shapes (`ShapeWalk`: a client's rows and stops gone through one at a time, across boards,
as one step back), and a shape's parts (⌥Tab into what it draws, Return and Space to press one).

Related: [locking](locking.md), [grouping](grouping.md), [containers](containers.md), [keyboard](keyboard.md), [editor](editor.md), [editing](editing.md),
[adornments](adornments.md), [connections](connections.md), [mentions](mentions.md), [table of contents](table-of-contents.md), [boards](boards.md),
[jump to](jump-to.md), [neighbors](neighbors.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Selection](../plugin-system.md#selection), [Resizing](../plugin-system.md#resizing),
[Canvas buttons](../plugin-system.md#canvas-buttons), [Drawn for a shape: DecorationHits](../plugin-system.md#drawn-for-a-shape-decorationhits),
[Faces: clickable parts of a shape](../plugin-system.md#faces-clickable-parts-of-a-shape),
[Spots: the part of a shape the pointer is on](../plugin-system.md#spots-the-part-of-a-shape-the-pointer-is-on),
[Refusing a change: the shake](../plugin-system.md#refusing-a-change-the-shake), [Groups selected as one](../plugin-system.md#groups-selected-as-one),
[Moving between shapes](../plugin-system.md#moving-between-shapes), [Walking shapes](../plugin-system.md#walking-shapes),
[Parts of a shape](../plugin-system.md#parts-of-a-shape).

## The selection, opening, resizing and Back

- Selection (platform, a surface, after Keyboard in the shipped list) is built on those hooks alone: the selection state (a service,
  read as `editor.selectedShapeIDs` and `editor.selection`, the only selected shape, as tldraw's onlySelectedShape), the Select tool (the default) and marquee,
  handles (a kind's own, `HandleProviding`, and a resizable kind's, below), Delete/Return/⌘A/Back (Selection's own commands, each declared once with its key:
  `.delete` and `.selectAll`, which answer AppKit's Edit › Delete and Select All, `.goBack`, `.goForward` (`placed: .after(.goBack)`) and `.openSelection`,
  in Go (`NavigationSection`, Selection's, which Boards' Enclosing Board joins right after Forward and Mentions' commands after Open Selection),
  `.zoomToSelection`, in View, and `.smartMagnify`, which answers a trackpad's smart zoom; Delete enabled while it has shapes, a locked shape too, which shakes,
  ⌘A while the board has shapes; and Selection says what a command run from a key or the menu bar acts on, the selection, `registrar.commandShapes(_:select:)`,
  which also selects for VoiceOver's press on a shape, bringing it into view if it's off it, as Tab does: [editor](editor.md), Commands;
  [accessibility](accessibility.md)), and tells the core each time the selection changes (`editor.accessibilityFocusDidChange()`, from `tellObservers`:
  the selection is VoiceOver's focus), the arrow keys' nudge (1 world unit, 10 with ⇧, `nudgeSelection(by:)`, a `translate` in one "Move", no snapping,
  what a plugin takes of the step (`ArrowSteps`, before the translate: a shape in a time slot, [scheduling](scheduling.md)) left out of it,
  the selection first brought into view if it is not (`revealIfOffscreen`, as Delete does too, so a key's effect shows: P7), again and again while held,
  one undo step, while something's selected and nothing's under way or edited; a locked shape stays, refused, and shakes; as that step closes,
  the key let go (`undoHistory.finishing`, [undo](undo.md); never between repeats), what the nudges moved settles in its last commit
  (`SelectionState.settleNudge`, gliding there): first what they took partway across a container's edge goes the rest of the way, the way it went (`crossing`:
  out past the edge ahead of the container it was in, or in past the near edge of the innermost it came into and fits, to `Settlement.gap`,
  measured by the frames they're laid out in (`context.frame(of:)`: a note grown by its type), as the settle after it judges them;
  shapes from different containers aren't pushed; what a container pushed holds glides with it, there and back),
  since the drop's area rule alone would send a shape a press at a time back each time and a keyboard without repeat could never get one in or out;
  then `Transaction.settle` as a drop; a read-only container refusing sends them back where the nudges began, gliding, as a refused drop.
  What stands in a container that keeps a line ([containers](containers.md)) isn't nudged: ↑ and ↓ move it a place along (ten with ⇧), ← and → do nothing
  (`stepInLines(_:by:)`, before the translate, one "Move" a key held).
  A nudge partway into such a container goes the gap inside it whatever its size, as it makes room for anything, and the settle stands it in the line.
  With nothing selected the same keys pan (the core's `editor.pan(_:far:)`: a step, ⇧ a page, `canPanByKeys`, no session or editing and a view with a size),
  one shortcut a chord, "Nudge, Pan or Step Rows" (`SelectionStyle.nudgePanOrStep`), `arrowKey(_:large:)` choosing,
  items selected inside the shape first ([below](#items-inside-a-shape)); SelectionTests' `nudgeTests` hold the pan,
  the settling and the crossing a unit a press, a stretch's laid-out frame crossing, and a container's contents gliding with it), Zoom to Selection (⇧2,
  `reveal` of the selection) and a trackpad's smart zoom (`.smartMagnify`, a two-finger double-tap: `reveal` of the shape under the pointer,
  where the gesture was, `editor.pointerLocated(at:)` (host API), since a window that isn't key hears no moves; and the next, while the camera's still there,
  back), and the double-click claim (`createOnDoubleClick`, the `DoubleClickPlacement` point, which a kit switches, read through the editor,
  so while the claimant's kit is off in the file a double-click there places nothing, [kits](kits.md): what a double-click on empty canvas places,
  and on a shape it would neither open nor edit (`canOpen`), pressed on the shape itself, as tldraw's double-click on a shape that can't be edited:
  an empty frame, hit anywhere inside, takes the note in; never on what `DecorationHits` draws for one, a frame's tab;
  SelectionTests' `editorTests` hold it over a `Corral`).
  A plugin may give empty canvas a meaning at some places (`registrar.pressesOnCanvas(doubleClick:drag:)`, the `CanvasPlaces` point: a day's hours, where
  Scheduling makes blocks, [scheduling](scheduling.md)): a double-click there places what it says before the claimed kind, and a drag begins the session
  it gives instead of a marquee, unless ⇧ or ⌘ is held or the press was on what is drawn for several shapes or in the selection's bounds.
  Nil for a place leaves both as they are anywhere; SelectionTests' `canvasPlaceTests` hold it.
  Where a new shape can go is `editor.isEmptySpace(at:)` (public): where the select tool finds no shape, inside a hollow container or the box of what's selected
  too, or only a container that holds nothing, hit on itself (not its tab, not its edge once it holds something) and not read-only;
  what a right-click offers to make shapes by ([context menus](context-menus.md), New); SelectionTests' `emptySpaceTests` hold it.
  Opening a shape is Selection's too: `x.opens("Open") { shape, editor in … }` (the `ShapeOpening` point;
  `registrar.opens(Kind.self, …)` for another plugin's kind) says what opening a kind's shape does (a board-owning kind shows its board);
  a double-click on a shape, Return, Enter and ⌘↓ (`.openSelection`, enabled while `editor.canOpen` the only selected shape,
  or the selection is a group selected whole or a container that neither opens nor edits, which they go into instead ([below](#moving-between-shapes)),
  and nothing is being edited, as ⌘↓ is then the text's; Return and Enter always take the key;
  Boards' Open in a board-owning shape's context menu runs it on the menu's shapes, [boards](boards.md); Return and Enter (`returnKey()`, and ⌥↩, Return with ⌥,
  which a placement reads as what lays waiting shapes out: `editor.placeLater`) first press a focused part, then, with a placing tool picked (N, F),
  put its shape down at the pointer or the view's middle and edit it, or put shapes waiting to be placed down where they're drawn,
  `editor.placeAtKeyboard()` ([editor](editor.md)), and only then open; CompositionTests' `keyboardCreationShippedTests` hold it,
  ⇧↩'s shape (Insert › New (kind) Beside, a note for nothing or mixed kinds: beside the selection, in its color beside one,
  or in the middle of the view with none), Insert › Frame, and the first minute by keys against its clicks) run `editor.open(id)` (a double-click's
  `open(id, at:clickCount:)`, from where it's pressed): the kind's opener, else `beginEditing` for an `Editable` one opened so (`opensByEditing`:
  not one edited only as it's put down, a frame named as it lands; [editing](editing.md)) (a read-only one counts as openable, so its refusal shakes;
  an opener runs whatever the lock).
  An opener may open only some of its kind's shapes (`opens("Open", where: { shape, editor in … })`, `ShapeOpener.opens`):
  a shape it says no to is opened as a kind with no opener is (edited in place, and `canOpen` follows); Arrows' end of a relationship type,
  which opens the type's card, is the first ([arrows](arrows.md)); OpeningTests holds it.
  A kind that stands for something elsewhere says that a double-click goes there rather than open the shape:
  `x.goesByDoubleClick(where: { shape, point, editor in … }) { shape, editor in … }` (the `GoingByDoubleClick` point, at most one a kind; References' pills
  are the first, [references](references.md)).
  `editor.doubleClick(id, at:)` is what a double-click does, the select tool's and a row's of the table of contents: it goes where `where` says yes
  of the shape and the point pressed (nil for a row, which has none, and whose shape may be on another board), a read-only shape's too, else it opens the shape;
  `editor.goesByDoubleClick(_:at:)` and `editor.canDoubleClick(_:at:)` are its rules.
  Return and ⌘↓ still open such a shape, and a click on the only one selected never edits one, whatever `where` says:
  it may be the first half of a double-click, and the second would land in the text.
  Presses after one that went are its own until one with a click count of 1 (`clickWentElsewhere`, kept across the switch to another board);
  a canvas button that goes, a reference's leading symbol, says so of its click with `editor.clickGoesElsewhere()`, now or on a later turn.
  The first click selects, and so may bring a handle under the second (a small mirror's pill, zoomed out): where the double-click goes,
  that press is the shape's (`selectionGoesByDoubleClick(at:)`), and off the shape, or where it would only open, the handle's.
  OpeningTests holds it with a signpost, and MirrorShippedTests all along a shipped pill, with its handles and ports, at five zooms.
  Resizing is Selection's too, a first for the app: a box kind opts in with `x.resizable(minimumSize:)` (the `ShapeResizing` point, one per kind,
  its minimum above zero and finite; `registrar.resizable(K.self, minimumSize:)` for another plugin's kind), and the only selected shape of such a kind,
  unless it's read-only (`editor.isReadOnly`) or being edited, has eight handles (`ResizeHandle`: its box's corners and the middles of its sides,
  on the box itself, drawn over its outline, which stands off the edge 4 points: the line runs under them, as it does the kind's own,
  and nothing about them moved with the standoff; after its kind's own), in the handles' look, size and hit radius, hovered (`hoveredHandle`)
  and pressed as any, none on a box under 24 view points either way and a side's only on a side at least 48 long (`SelectionStyle.resizeHandleRoom`),
  so the shape keeps room to be pressed; and none at a side's middle on a kind that gives only its width by hand (`CustomSizing.resizedAxes`, the core's:
  a table, an API, a class, whose height is their rows'), resized by its corners alone, so no handle sits on a key's mark where a row's line ends (U9,
  UX walk 3 tables-3; ⌥Tab's handles are the same), a corner's cursor then a side's (left or right, `ResizeHandle.cursor(axes:)`) and ⇧ keeping no proportions,
  since the drag gives only the width (review U9-E7); a side whose handle shows is also pressed anywhere along it, as tldraw's edges are (`ResizeHandle.side`,
  which `handle(atViewPoint:)` asks after every handle's disc: a point between the side's ends from `SelectionStyle.resizeSideReach`, 6 view points,
  inside it to as far past the outline drawn `outlineGap` off it), hovered, haloed and pressed as that side's handle;
  what is drawn for the shape over its side (`DecorationHits`: a frame's tab, on its top side) is pressed itself, before the side,
  so a selected frame is dragged by its tab, and a side's disc whose place lies under it isn't shown (the side is pressed past the tab's end,
  and is a part by ⌥Tab as ever); a part of it (a value in the tab), and a face of the shape itself (the line that adds a value at a note's foot),
  is pressed within a handle's reach too, up to its disc, and over a side from the disc's 4 points in; past the drag threshold,
  `ResizingSession` moves that corner or side with the pointer from where it was pressed, the opposite one staying put,
  a transaction a drag event and the release (its `end`), the press one undo step, "Resize";
  ⇧ keeps the proportions the box had (a corner by the side that grows the most, a side's across it about the middle), ⌥ keeps its center,
  both taking effect as they're pressed or let go; never below the kind's minimum, and never inside out (a side dragged past the opposite one stops there);
  the box is the core's resize adjuster's to change (`editor.resizeAdjuster(for:)`, asked as the drag begins with a `ResizeStart`,
  and each event with the box the pointer gives and `ResizeHandle.scaling(of:keepingProportions:fromCenter:)`, again when held keys change;
  Snapping's snaps the sides that move, [snapping](snapping.md)), kept in the room whatever it says, and it draws with the session;
  the translation adjuster is a move's, never a resize's; Escape puts the box back, leaving no step.
  A kind that gives only its height has no left or right side handle, and keeps the top, foot and corner ones.
  A keyboard resize (⌥ and an arrow) is offered to `ArrowSteps` first, as a nudge is: what a plugin takes there, Selection doesn't resize.
  The frame resized is the one the shape is laid out in (`resizeFrame(of:)`: `context.frame(of:)`, its box for most kinds), and its handles are on it:
  a kind laid out past its box (`LaidOutBox`) resizes only if it takes a frame its own way (`CustomSizing`, [plugins and kinds](plugins-and-kinds.md):
  the note), and then only the shapes its `isResizable` says (not a relationship type's pill).
  Each frame the pointer or a key gives goes through `registry.sized`, with the ways the handle gives (`Transaction.resize`: a side's one,
  a corner's and a side's with ⇧ both), and where the kind lays the shape out at another size than that (a note its words keep taller) the shape is moved,
  along each way that changes, so the scaling's anchor is where it was across the frame (the side opposite, or the middle),
  so a side dragged past what the shape needs stops there and the side opposite stays put;
  along a way that doesn't change it grows as its kind lays it out (a note narrowed by its side grows down from its top).
  A key whose resize leaves the frame as it was (a note at its words' height) commits nothing and leaves no step.
  Escape puts back such a kind's shape as it was (its size is in its props as it keeps it),
  unless something else wrote it during the drag (a model's answer landing, which stays: then its box), any other's box.
  SelectionTests' `sizedResizeTests` hold it over a fixture `Sheet` (handles on the laid-out frame, the ways given,
  stopping from the top and the bottom and from the center, Escape, ⌥ and an arrow, a shape that says no).
  By the keys (P10): ⌥ and an arrow ("Resize or Move Rows", `SelectionStyle.resizeOrMove`: with items selected inside the shape the chord is theirs,
  [below](#items-inside-a-shape); repeating, `keyResizable`: the only selected shape of a kind that resizes, no session, not edited;
  else the key passes) resize it from its top left, → and ↓ growing, ← and ↑ shrinking, a world unit, ten with ⇧ (`resizeSelection`, `resize(_:moving:by:)`,
  the right or bottom handle moved as its drag would, through `ResizeHandle.resizing`, the room a container leaves, `ResizingSession.room`, kept),
  one "Resize" a held key, settled as its step closes as the release settles (`settle(container:)`, gliding); a read-only one is refused and shakes,
  and at the minimum nothing changes and no step is left.
  Each resize handle is also a part of its shape (`ResizeHandle.parts`, contributed to `ShapeParts` for the kind by the `resizable` sugar itself,
  so scoped to the opt-in; "parts resize handles → <kind>" in the report): those shown, `.handle`, named "Top Left Corner", "Top Edge" and so on,
  none on a shape not selected alone, read-only or edited; ⌥Tab reaches them in reading order with the shape's other parts,
  an arrow along the way one moves moves it as its drag does (an arrow across it nudges the shape), and Return does nothing, as a click on one doesn't;
  a held arrow that shrinks the box past showing its handle stops there (`resizeTests`, and `resizeSettleTests` for a container).
  Over a resize handle, and while it's pressed and dragged, the cursor is its `CanvasCursor.resize(_:)` (the core's, by place on the box),
  which the app shows as macOS 15's frame-resize cursor, before it the left-right and up-down arrows on a side and the crosshair on a corner;
  the open hand stays over a kind's own handles.
  `editor.goBack()` is VS Code's Go Back (⌃-) over data-canvas's selection history (the owner's ask, 2026-10-30:
  following a pill to its source and looking around there buried the way back under every click): a stack of the places the person went from, each its board,
  what was selected there and the camera they had (`editor.cameraTarget`, where it was headed if it was gliding; 50 places;
  `canGoBack` only when going back would change the selection, the board or the view: a place a way around left (`navigate(from:)`:
  the entry carries its start's serial, and so does its counterpart on the way forward) whose selection is the one now is gone back to by its camera,
  where that's elsewhere, so a way around that moved only the camera, a move the camera followed or Find's walk closed where it went, is gone back from;
  any other place is a selection, passed over once its shapes are selected again; and two such places in a row with one selection are two places unless their
  cameras match, where any other repeat of the top is dropped (`SelectionHistory.add`)).
  A place is left by going somewhere: a link followed or a row of the table of contents picked (`goTo`, `goInto`, `navigate(_:)`,
  the one-call form any plugin wraps what it selects and reveals in, and `navigate(from:_:)`, a session's, and a move's,
  which goes where the shapes went ([moving](moving.md)); always one step however near: VS Code's jump, as its outline's pick is), another board shown,
  or a selection none of whose shapes' bounds meet the view the person had where they were (`SelectionState.isAway`, against `place`:
  VS Code's selection more than 10 lines away), after a pan or zoom of their own, or a key stepping out of view; a selection in view (a click, the marquee, Tab,
  Escape, a deletion, an undo, `didPlace`) is no step and only moves where the person is, as VS Code replaces its current entry,
  so after following a link and looking around where it led one Back returns to where it was followed from.
  `navigate(returning:_:)` is for someone in the middle of something, typing: what it's given is done once Back is there again, and takes it up
  (the caret put back where it was). Left at one place twice, the last is the one. The way forward does nothing of the kind.
  Where the person is (`SelectionState.place`: the board and the camera where it was headed) settles (`settle()`) with every change of the selection,
  with Selection's `reveal` and `revealIfOffscreen` of what's selected (a row's zoom, Tab's, a part's; a reveal of shapes not selected, a Find hit's,
  moves the camera as a pan does), as a one-step way around ends and as Back or Forward arrives, never with a pan or zoom of the person's own,
  which is what makes a selection after one away and the place left keep the view they had there;
  it follows the camera when the core keeps that view as the inspector slides in (`viewWasKept`: a fit fitted again, the selection brought back into view,
  from the place's own camera only); a jump's place keeps the camera as it is when followed; on a board just shown nothing has settled,
  and the view as it is stands in; with no view size nothing is away.
  A select-tool press and its drag are one step at most, back to what was selected where the press began,
  taken by the first of its changes that's away (`Press.left`); showing another board is a step too, even with nothing selected (Selection's `boardDidChange`:
  nothing is selected on arrival, not a step of its own, and the press, hover, handle and canvas buttons are let go), but not a file put in place,
  which no one took (`BoardChange.isFileReplaced`: a file opened on the board left open, a revert), and going back to a step on another board shows it,
  selects there and sets the camera (not animated), skipping a board that can't be shown any more;
  `editor.showBoard(_:selecting:)` switches and selects as one step (on the board shown, it only selects, a step only when away);
  the detail panel's header has the back button, and Go › Back (⌘[, and ⌃-, its second key, which the menu bar answers through a hidden item:
  [keyboard](keyboard.md)) works whatever has the keyboard, text being typed included.
  Go › Forward (⌘] and ⌃⇧-, which types ⌃_ and is registered so, `.goForward`, `editor.goForward()`, `canGoForward`) undoes Back as a browser's does:
  going back puts where it was on the way forward (`SelectionHistory.ahead`), going forward puts it back on the stack,
  a selection in view after Back keeps the way forward and a new place lets it go.
  A mouse's Back and Forward buttons (its fourth and fifth, `buttonNumber` 3 and 4) run the same two commands, which answer them
  (`StandardAction.goBack`, `.goForward`), and so does a swipe between pages, left for Back and right for Forward:
  a trackpad's with three fingers, where System Settings has it so, and what a mouse's own software may send for its buttons.
  `BoardWindow.sendEvent` takes them before anything under the pointer does (the minimap and a card keep other buttons from the canvas),
  so they work anywhere in the window and whatever has the keyboard, as ⌃- does: once, as the button goes down, VS Code's way,
  the release taken with it, and not while a sheet is up, under which AppKit would still deliver them.
  A place may be more than a board, a selection and a camera: `registrar.navigationPlace(current:leave:)` (`NavigationPlaces`, at most one)
  has Back and Forward go to and from places a plugin keeps, a shape opened to fill the window ([full page](full-page.md)).
  `current` says the `NavigationPlace` the person is at (its `id`, whether it can still be gone to, and how), read as they go from it,
  so it can note where in it they were; `leave` puts them back on the board.
  Two places with one id are one, so moving about in it is no step; one that isn't there any more is passed over (`placeTests`).
  SelectionTests' `historyTests` (in view and away, a pan's and a zoom's place,
  a reveal settling, a jump mid-glide, a press, no view, 50 places, gone shapes, Forward kept and dropped,
  a way around that moved only the camera gone back from by it, a way around's start that looks just like a place left earlier still pushed, the keys),
  `boardHistoryTests` and `steppingTests`, and CompositionTests' `steppingShippedTests` and `goingBackShippedTests` (a pill followed to another board,
  a click and typing there, one ⌃- back from the note being typed in and ⌃⇧- forward through the app's menus; the keys on the canvas;
  a mouse's buttons from a note being typed in, over the sidebar and in the middle of a drag) hold it, and CanvasUITests' `boardWindowTests` the window's part.
  A drag of the selection with ⌥ held carries copies where a plugin claims `registrar.copiesOnDrag` (the `DragCopies` point; Clipboard's):
  `editor.translationSession(from:pointer:)` (the select tool's drag, from a shape or from empty space in the selection's bounds, `editor.isInSelectionBounds`,
  tldraw's: the box around several shapes, or the one selected shape's if it has a box, so a selected frame's empty inside or a disc's box's corner,
  never an arrow's; a press on a shape keeps the selection only inside several shapes' box, `isInSelectionBox`,
  so a note in a selected frame is pressed as itself) puts them down in place in the press's step, selects them and drags them (`CopyDraggingSession`:
  Escape deletes them and reselects what was selected; none made for a selection with a read-only shape, which the drag refuses as ever);
  a lone box pressed with ⌥ waits for the drag threshold instead of following the pointer at once, where a plugin claims it and the shape isn't read-only;
  the copies of a container's content go with it on Escape, and so do those of read-only shapes that came along (an arrow at what is copied).
  SelectionTests' `CopyDragTests` hold the point with a plugin of its own (copies in place of the shapes, one step with the drag, Escape, none made, no ⌥).
  Every kind is selectable unless it opts out (`x.unselectable()`, or `x.selectable { ... }` per shape); the select tool sees through such shapes,
  nothing else does.
  A `LabeledShape` (Selection's capability, an `Editable` kind with text on part of it, `labelFrame(of:in:)`:
  an arrow's label) is edited by a click on the only selected shape only on its label, and a drag from its label, past the threshold,
  is its `labelDragSession`'s (the shape selected alone, ⇧ adding it), not the selection's; a read-only shape's is the selection's, refused.
  The shape being edited shows no handles (its editing view is over them, as tldraw's), and neither does the stand-in a shape is edited through
  (`editor.editingStandIn`, a mirror: [editing](editing.md)), which lists no parts then either.
  A read-only shape (a locked one) is selected, hovered and outlined as any other, but shows no handles, so a press there presses the shape.
  A plugin can put buttons on the canvas (the `CanvasButtons` point: where they are, in view points, and what they do),
  clicked (`registrar.canvasButtons(at:click:)`, Adornments' clickable adornments: the lock chip) or dragged (`registrar.canvasButtons(at:drag:)`, Ports' dots):
  in the select tool only, they win over handles and shapes (the later plugin's first, as its overlay draws on top;
  Ports' dot answers only where it is nearer the pointer than a kind's own handle (`handleHit(atViewPoint:)`), [connections](connections.md));
  a press and a release on a clicked one click it (dragged off, nothing), with the pointing hand over one (`CanvasCursor.pointingHand`); a dragged one's press,
  past the drag threshold, hands the drag to the session `drag` returns (given the button and where it was pressed, world units; nil ends the press),
  and released without a drag does nothing, with the open hand over one and the closed hand while it's pressed; Escape lets go of either.
  `editor.hoveredButton` and `editor.pressedButton` say what to draw hovered and pressed (both cleared as a drag hands over),
  a plugin whose buttons change without a commit calls `editor.canvasButtonsDidChange()` (the select tool looks again under the pointer once every service has
  settled the change being delivered, if one is, `editor.onceSettled` under a key, so asked again before then it looks once; every commit asks it),
  and `editor.pointerOverCanvas` is where the pointer is over the canvas in the select tool (view points, as it last moved with nothing under way;
  nil once it's left the canvas or gone over the minimap or the editing view, another tool is current, or Escape let go of a dragged button's press,
  until it moves again), for buttons that show only while it's near (a port's dots);
  `editor.observedPointerOverCanvas` is the same, observed, for what waits for the pointer to move, and read only while it waits, as every move tells it.
  Something drawn for a shape outside it (`registrar.decorationHits`, the `DecorationHits` point: every adornment) is that shape for the select tool (a press,
  a drag, the release, a double-click), hover and the context menu: `editor.selectableShape(at:)` asks it first, the last plugin's first,
  with `isSelectable` as its `include`, so an unselectable shape's is seen through; buttons still come before it, and the core's `shape(at:)`,
  the marquee and an arrow's end never see it.
  Unlike tldraw (and the POC), the selection stays outlined while it moves.
  The selection's outline is in the accent while the canvas has the keyboard (`editor.hasKeyboard`) or its shape is being edited,
  and in `SelectionStyle.secondary` (macOS's secondary label gray, `Outlines.color`) while another view has it, as a list's selected rows go gray:
  there is no edge hairline, the outline says it (P7); `editor.selectionOutlineColor` is that color,
  which a plugin outlining shapes with the selection names too (Types' relationship end arrows),
  since the core strokes every plugin's full outlines in one color and falls back to the accent when they differ;
  CompositionTests' `steppingShippedTests` check it in a bitmap.
  `editor.hovered` is the shape the pointer is over, set by the select tool on the canvas or by any plugin where it shows shapes (the table of contents' rows),
  in any tool; changing tools clears it.
  `editor.hoveredElsewhere` is the shape the pointer is on where a plugin shows a shape the canvas doesn't (the table of contents' row of a board nested under
  its owner's: [table of contents](table-of-contents.md)): any plugin may set it, and it's observed whole (`SelectionState.hoveredElsewhereID`);
  a shape on the board shown isn't one (that's `hovered`) and one that isn't in the file isn't there, so setting either drops it;
  changing tools and showing another board let go of it, and each commit looks again (a shape that left the file, or came onto the board shown, drops it,
  as `hovered` drops shapes that go); it's outlined faintly as the hover is, at once, not while a session runs and not on a selected shape:
  the shape on the board shown that holds it (`file.shape(on:holding:)` in [boards in a file](boards-in-a-file.md):
  a subboard's card for a shape on its board at any depth, none for a shape on a board above), unless `hovered` is a shape,
  which alone is outlined (`hoverOutlines`).
  SelectionTests' HoverElsewhereTests hold it.
  Neighbors watches both, to outline what's connected to the shape ([neighbors](neighbors.md)).
  `editor.isHovered(id)` is observed per shape (a key path per shape), so a view of one shape hears only that shape's hover change.
  Its outline is faint: wider and lighter than the selection's (2.5 points, the accent at 60%, at 85% while any tinted outline is drawn,
  Neighbors' lights but a pin's,
  so the shape they're about reads above them), unlike tldraw's, which strokes a hover like the selection,
  and stands off a closed shape's edge as the selection's does (`outlineStandoff`), so the two are one line in one place.
  As the canvas starts or stops drawing skeletons (`drawsSkeletonsDidChange`), Selection looks again where a still pointer rests,
  in the select tool with nothing under way, by the lookup a move uses (`SelectionState.hover(atViewPoint:)`: a canvas button, else a handle,
  else the shape or the shape a face names), buttons first, so a canvas button that comes or goes with the level (a lock chip,
  shown only in full) takes or gives up the hover, and no plugin calls `canvasButtonsDidChange()` for the level.
  `editor.selectionBounds` is kept, by the selection's revision, `editor.revision`, `editor.layoutRevision` (shapes laid out again with no commit:
  a note whose type gained a field, [editor](editor.md)) and the camera, if a kind's geometry read it (`editor.geometriesReadCamera`;
  none of the shipped kinds' does, so a pan or a zoom costs the selection nothing; any commit or layout change works it out again,
  since geometry may follow unselected shapes), which saves each read of ⌘A's box (the canvas's frame, the minimap's,
  a hover's `isInSelectionBox`) a pass over the selection, and the selected shapes' outlines go through the shapes in view when the selection outnumbers them,
  not every selected one each frame ([drawing](drawing.md)) (`selectionBoundsWorkedOut`, debug builds).
  Code that reads the selection imports Selection; without its plugin, the selection is empty.
  `didPlace` selects what was placed and, with no press held, brings it into view if it is not (`revealIfOffscreen`):
  ⇧↩ and Insert put a shape beside the selection wherever there is room, which at the view's edge is outside it;
  the shape it was put beside is kept in view with it when both fit (`editor.placingBeside`).
- A canvas button's help (`registrar.canvasButtons(at:click:help:)`, `(at:drag:help:)`; `CanvasButtonSource.help`, `Sources/Selection/Buttons.swift`):
  text a button says it is, shown as the system tooltip while the pointer rests on it, asked of the one button hovered (`editor.hoveredButtonHelp`,
  kept in `SelectionState.hoveredHelp`), so it may read the document and be per shape (a funnel chip lists that shape's constraints).
  The core carries it without knowing a button: `Tool.help(in:)` (nil by default; the select tool answers with `hoveredButtonHelp`),
  `CanvasEditor.pointerHelp` (`@_spi(Host)`: the current tool's, nil while a press runs or the hand is held),
  and `CanvasView` sets its `toolTip` from it whenever the cursor is set (`editorCursorDidChange`: the hover changing is `refreshCursor`),
  and clears it under a view the canvas hosts and when the pointer leaves.
  While the pointer rests on the same button, `findHoveredButton` (after every commit, and `canvasButtonsDidChange`) asks for the help again and sets the cursor
  again only when it changed, so the tooltip follows what the commit changed; `PressingButtonSession.end` lets go of the session before it runs the click
  (what a click runs may wait for an idle board: `openPage`, a command that runs `.whenIdle`), and asks for the help again after it (`askHoveredHelpAgain`).
  `pointerHelp` is nil off the canvas because a tool clears its hover on `pointerExited` (the select tool does).
  Blank help is none; no `help` is none, as before.
  A tool's tooltip in the toolbar (the host's slot, [host slots](host-slots.md)) is another thing.
  Adornments gives a chip's: [adornments](adornments.md).
  Testing: ButtonTests (a bell with help: the hover, a plugin with none, a press, a commit, a click's own commit, another tool, the hand held);
  CanvasUITests' HelpTests (`CanvasView.toolTip` follows a fixture tool's help, goes when the pointer leaves or a press runs, and under a covering view).

## Items inside a shape

- What is selected inside a shape (Selection's `ShapeItems`, `Sources/Selection/Items.swift`, K8;
  the guide's [Items inside a shape](../plugin-system.md#items-inside-a-shape)): its items,
  `editor.selectedItems` is observed (`SelectionState.itemsVersion` is bumped as the items change), so a view that reads it redraws as the rows are selected,
  K15: the detail panel's row as its subject follows ↑ ↓ between the rows of one shape; one level in from it as a group's parts are (a table's rows:
  LineRows lists every kind written as lines, [line rows](line-rows.md)).
  A list point, `.scoped`, filled through `scope.shapeItems(named:_:at:actions:)` or a kind's own `shape.shapeItems`,
  the first for a kind the kind's ("items rows → table"): `items` lists a shape's `ShapeItem`s top to bottom as laid out now (an id,
  a title worked out when asked, a rect in world units, an `ItemOutline` for one that hides others, `.open` or `.closed`,
  and the items it `stands` for while they're hidden), `at` the item under a world point, and `ShapeItemActions` what the keys and the pointer do (`delete`,
  `move` by -1 or +1, `open` from a point, `setOpen`, `drag` past the threshold, a `lead` pressed before faces: `ItemLead`, its click,
  told whether the shape was the only one selected before the press, which itself selects the shape,
  so a click that goes a level at a time goes on to the item only then; LineRows gives the drag, `RowDragSession`, and the leads of every kind written as lines,
  K9, [line rows](line-rows.md#architecture); ItemsTests holds both over the fixture kind; `noun`, what the kind calls the items given (`ItemNoun`: "Method",
  "Methods"), which a menu that acts on them says in the items of the commands `ItemCommands` names (`registrar.actsOnItems(.delete)`; Selection's Delete,
  Clipboard's Cut and Copy): `editor.itemTitle("Delete", for:)` is "Delete Method" or "Delete 3 Methods";
  a `ShapeItem`'s `isRow` is false for a line that is none of its own (a fold's "+N ›"), `editor.rowItem(at:of:)` the item under a point that is one,
  which a secondary click on a shape goes by ([context menus](context-menus.md)); `selectedWords`, what VoiceOver hears as a run is drawn out,
  grown or toggled by key or click, from the items there are now (a kind may call them by which they are): "3 columns selected",
  said when more than one is selected or fewer than before, never for a step from one item to one other, whose focus change says it).
  `editor.shapeItems(of:)` (none for the shape being edited), `editor.item(at:of:)`, `editor.selectedItems` (an `ItemSelection`: the shape,
  the ids as the shape lists them, the anchor, and `acting`, what the keys delete, move, cut and copy: the items selected, and,
  for a line standing for selected items a fold hides, those items rather than the line; a held id hidden since shows as the item standing for it,
  and comes back as itself as it shows again; kept by the board's revision, its layout, what's held and what's edited, so the keys,
  the outline and VoiceOver read it once between changes; nil with none) and `editor.selectItems(_:of:anchor:)` (the shape alone selected,
  the items among those it lists, its part's focus let go; what's selected already lists nothing).
  The selection holds them (`SelectionState.items`, `HeldItems`: the ids as selected), and lets them go with any other change of the selection, a part focused,
  another tool or board, the shape's editing ending, and a commit that takes their shape away;
  a commit that takes some away leaves them held (what shows is what the shape lists, and none listed is none selected:
  the shape's own outline and handles come back, `visibleHandles` and `selectionOutlines` read the shown items, `resizeSide` too,
  so a press along a side of a shape whose items are selected is the shape's).
  Undo restores them with the selection (the snapshot is the shapes and the items: `SelectionSnapshot`).
- The ladder, as groups do it (the select tool): a press on an item of a shape not selected is the shape's (selected, a drag moves it);
  on the only selected shape, a plain, ⇧ or ⌘ press on an item waits for the threshold (`PointingItemSession`),
  a press on one not selected while others are selecting it at once, and its release selects it (⇧ the run from the anchor to it, ⌘ it toggled), or,
  the only one selected, opens it from where it was released (a row edited there; a locked shape's only selected, as a click on a locked note isn't a try);
  past the threshold a press on a selected item drags them (`drag`, else the shape moves); a press anywhere else on the shape (its title pill,
  below its rows) or off it drops them, and a double-click is the shape's as ever (a row edited where it's pressed).
- A kind whose items open by leaving the shape opts in with `ShapeItemActions.opensByDoubleClick` (false for every kind that edits its items in place).
  A double-click on an item then selects it and runs `open` (`doubleClickItem`, on a shape selected or not, after a face's double-click);
  a click only ever selects, the only selected item too (`opensByClick`), so nothing opens twice;
  and ⌘↓ (`.openSelection`, from a menu too) is the selected item's (`opensSelectedItem(for:)`), as Return is for every kind.
  Opening isn't a change, so a read-only shape's items open too: the kind's `open` refuses what it must.
  A lead is pressed before faces, on the shape selected or not (`PointingLeadSession`: released, its click,
  told whether the shape was the only one selected before the press; dragged, its item selected and dragged at once).
  Faces still come first.
  Every drag has its keys: an item's drag is the kind's move, which ⌥↑ ⌥↓ make within the shape, ⌘X then ⌘V into another or out on their own,
  and the selection's menu's take-out as one step (LineRows' rows: [line rows](line-rows.md)).
- A press on an item's lead (`ItemLead`, `PointingLeadSession`) selects nothing until it turns out to be a click: released,
  what the press would have selected is selected, then the lead's click runs; dragged, a row of a shape not selected goes without the shape or its row being
  selected (the inspector neither slides in nor out over the drop target mid-drag; one of the selected shape shows its row selected as it goes);
  a drag that moves the shape (read-only, or a kind with no item drag) selects it first, as a press on it would.
- The keys, Selection's chords handing over (each chord one owner): ↑ ↓ the item above or below (from several, past the run's end, Finder's),
  ⇧↑ ⇧↓ the run from the anchor drawn out or back, stopping at the ends, the last brought into view; ⌥↑ ⌥↓ the kind's move, one step a held key (the kind's),
  where with none the chord resizes (`line-option-arrows`: an item has no box); ← → open and close an item that hides others (`setOpen`),
  and are taken doing nothing on one that doesn't, as ⌥← ⌥→ are; Space toggles one that hides others (`pressFocused`, after a focused part),
  and on one that hides nothing presses its lead where the kind's lead does something (`pressLead`: an endpoint's chip, its method menu;
  taken doing nothing otherwise as before; and on a shape selected whole that is its one item, `pressWhole`: an endpoint of its own's);
  ⌫ ⌦ and Edit › Delete delete them (`deleteItems(for:)`: a key, the menu bar or a right-click on the items' shape, whatever the click's point:
  the shape's own outline is hidden while its items are the selection, so the menu means them as the keys do),
  never while a part is focused (focusing one lets the items go); Return the first opened (after a focused part and a placing tool, `returnKey`);
  ⌘A every item of the shape; Escape back to the shape, still selected, after a focused part and before the group ladder (`escape()`),
  and ⌘↑ (Boards' `.enclosingBoard`, "Enclosing Table" then) the same one level first (`stepOutOfItems`), never the shape's container or board at once (U8, R7).
  The way in by keys is ⌥Tab: a shape's items are the first stop of its ⌥Tab ring, one stop as a panel's list is (its first item; ↑ ↓ walk them),
  its parts after them; ⌥Tab from the items goes on to the first part and keeps them (`itemsLeft`),
  so ⌥⇧Tab (or ⌥Tab round from the last part) comes back to the item left; Escape forgets it (U8, W-evolve-3).
  Tab, ⇧Tab and ⌥⌘ arrows from an item keep it in their step (`StepTrail.Step.beforeItems`), so the opposite key lands on the item again (R6).
  An item that heads others (a header) says which (`ShapeItem.heads`, its rows open or closed),
  read with `editor.itemsHeaded(by:of:)` while the shape is edited too: what a row's panel lists for a header ([neighbors](neighbors.md)). ⌘C ⌘X ⌘V are
  Clipboard's, which checks `selectedItems` before the shapes ([clipboard](clipboard.md)).
- Drawn (`ItemsOverlay`, world space): a rounded outline in the selection's color (`selectionOutlineColor`,
  the accent while the canvas has the keyboard) inside the shape, `SelectionStyle.itemInset` 2 view points in from its sides, `itemOutlineWidth` 2,
  `itemRadius` 5, around each run of items selected one after another, carried with the shape's drawing offset, never while it's edited;
  a ⌘ press on an item is still the brush when it is dragged (the key hint "⌘ Drag: Select Shapes Wholly in the Box") and toggles the item when it is released;
  the shape's own outline gives way to it (`selectionOutlines` leaves it out).
  E6 panel 1's row.
- VoiceOver: Selection's `accessibleParts` claim gives a shape's items first, each an `AccessiblePart` with the core's `.row` role and `isSelected` (CanvasUI
  says it, `NSAccessibility.Role.row`), keyed apart from parts (`ItemKey`), pressed selecting it,
  and after an item whose lead does something a `.menuButton` the kind names (`leadTitles`: "Method, PATCH", keyed `ItemLeadKey`),
  pressed selecting the item and pressing its lead as Space does; then its ⌥Tab parts.
  An item's title is the kind's: a closed one says so with what it hides ("/orders, path prefix, 4 endpoints, closed": the count said once,
  where the kind's words count already, LineRows').
  The focus is the first selected item while the keys are theirs (`canStepItems`), else the focused part.
  A shape's Delete says what went ("Delete API and 4 Arrows", `deleteShapes`), as a row's does, the step itself still plain "Delete" where nothing went along.

## Refusing a change

- `RefusalShake` (a public `EditorService` of `SelectionPlugin`, `Sources/Selection/RefusalShake.swift`) answers the core's one refusal signal,
  `didRefuseChanges` (`editor.refuseChanges(to:)`, which a transaction, a drag and editing send for read-only shapes), whoever's rule made them read-only:
  it shakes each shape tried through `editor.setDrawingOffset` (`SelectionStyle.shakeAmplitude` 5 view points side to side,
  `shakeCycles` 3 over `shakeDuration` 360 ms, dying away, `shakeFrame` 16 ms on `editor.scheduler`; `RefusalShake.offset(at:)` is the curve,
  `isShaking` says whether any shape is).
  A try while a shape shakes doesn't start it over; every refused shape on the board shown shakes (a shape whose board holds a refused shape,
  which isn't deleted either, is the one tried), and a container shakes with what it holds, at any depth (`document.descendants(of:containingKinds:)`),
  as it moves with it.
  Only shapes on the board shown shake: a refusal also names the owner of a read-only board something tried to put a shape on (a locked subboard's,
  or one under it: an insert, a placement, a move onto it), a placement on the board shown naming its own owner, which is on the board above, so nothing shakes,
  while a move onto a locked subboard's board from the board its card is on names the card, which does.
  Another board shown stops what's under way (it isn't kept per board), and a deleted shape stops shaking.
  A plugin whose rule makes shapes read-only (Locking's lock, Publishing's hold) installs nothing for the shake; a plugin list with `SelectionPlugin` has it.
  VoiceOver hears it too: a refusal naming shapes that can't change (`editor.isReadOnly`: locked,
  on the shipped list) announces "Locked" or "N shapes locked" (`SelectionStyle.refused`, `editor.announce`),
  once while tries of the same shapes keep coming (a held arrow key's refused nudges: each try puts off `refusalQuiet`, 1 s, and only a try of other shapes,
  or one after the quiet, is said again); a refusal of shapes that can change (a held public shape's Make Private) says nothing, its plugin's to explain.
  RefusalShakeTests (SelectionTests, on CanvasTesting's `FreezingPlugin` and `Frozen`, never Locking) hold the timing and curve,
  that any refusal shakes (a drag, a plugin's own `refuseChanges`) but a click doesn't, not starting over, containers,
  the owner of a read-only board (the card shaking when a move onto its board was refused from the board it's on,
  nothing when a placement on its own board was), and the board change and deletion, and what's announced ("Locked", "2 shapes locked",
  nothing for a shape that can change, a held arrow's refused nudges said once and again after a quiet second).

## Going to shapes

- Going to shapes is Selection's, one way for every plugin: `editor.reveal(ids)` only moves the camera (centers the shapes' bounds in `unobscuredViewport`,
  below the path over a subboard's canvas, fitted with 100 points of margin, no closer than 120%, over 200 ms: `SelectionStyle.reveal*`,
  data-canvas's zoomToBounds; through the core's `animateCamera(toFit:…)`, so the fit is kept while the view settles, the inspector sliding in:
  [editor](editor.md)), and is what selecting table-of-contents rows does.
  What of a selection is in view as it changes (all of it, or the part a shape cut by the canvas's edge shows) is kept in view the same way
  (`SelectionState.select` → `editor.keepInViewWhileSettling`, with the selection's kept bounds; not before the view has a size),
  so a shape selected by the canvas's edge isn't left under the inspector; a reveal after the select replaces it.
  `editor.goTo(ids)` is following a link (a mention): it ends editing, selects the selectable ones (a Back step only when that changes the selection,
  however near they are, as one step, `asOneStep`; to what's selected already, or to unselectable shapes, it only moves the camera),
  and reveals unless they're all in view, where the camera is headed (`cameraTarget`), at a readable zoom: `SelectionStyle.readableZoom` (70%:
  a note's 16-point text reads at 11.2 points there, just over `NSFont.smallSystemFontSize`), or a kind's own, closer,
  for text set smaller (`x.readableZoom(_:)`, `registrar.readableZoom(K.self, _:)`, Selection's `ReadableZoom` point, above zero and at most 120%,
  `ReadableZoom.maximum`, as close as `reveal` brings shapes, `editor.readableZoom(of:)`: 11-point text reads at 100%; no shipped kind says one;
  the closest of the shapes' kinds counts), or as close as fitting them would bring them (a shape too big for 70% that's all in view stays put).
  The shapes may be on any board of the file: it goes to the board of the first of them on a board it can show, and to those of them there,
  showing that board and selecting them as one Back step (`showBoard(_:selecting:)`), then revealing them.
  `reveal` is the board shown's alone.
  With `centering`, `goTo` brings them to the middle whether or not they are in view (`editor.revealCentered(_:)`: at the zoom the camera has
  where they read at it, else to 100% or what their kind reads at, and farther out only where they don't fit): a hop by number's
  ([neighbors](neighbors.md#the-numbers)), where one follows another and the zoom should hold.
  Nothing mid-gesture, or when none of the shapes is on a board it can show.
  `editor.goInto(id)` is following a link into what it names (a mention of a subboard): `goTo`, then `open` there (`canOpen`),
  as one Back step to where it was followed from, whatever boards it went through (`SelectionState.asOneStep`: nothing inside records a step of its own);
  nothing for a shape whose own board is shown.
  A way around that takes many calls (Find's stepping, board to board) is one Back step too: `editor.navigationStart` (a `NavigationStart`: the board,
  the selection and the camera where it's headed) taken as it begins, and each move inside `editor.navigate(from:_:)`, which records nothing of its own;
  the first call that moves the board, the selection or the camera puts the start on the history, once (`SelectionState.asOneStep(from:_:)`;
  a later call finds it on the stack and adds none, even after a click or a pan between; a call that moves nothing adds none).
  It finds it by the start's serial (`NavigationStart.serial`, `SelectionState.takeStart()`, carried by the entry it pushes, `SelectionHistory.Entry.start`),
  so a place left earlier with the same board, selection and camera is never taken for it: before the serial,
  a start that looked like a place lower in the stack was never pushed, and Back went past it.
- Bringing into view only what isn't (U1, from the first UX walk): `editor.revealIfOffscreen(ids, keeping:zoomingOut:)` judges the shapes with the row above
  their top (`SelectionStyle.revealRowAbove`, 28 points: a title's pill) against `unobscuredViewport` as the chrome is headed (the inspector a selection just
  made counted before it slides in, [editor](editor.md)), where the camera is headed, and moves it by the least pan that brings them in,
  `SelectionStyle.revealMargin` (40 points) in from the edges (`animateCamera(toShow:margin:duration:)`, the core's), never centering them,
  so what was beside them stays in view; `keeping` (the shape a new one was put down beside: `editor.placingBeside`,
  a paste's or a take-out's `.beside`) is kept in view with them when the two fit; only what can't fit at the zoom it has is fitted farther out (`zoomingOut`
  false pans to its top-left instead).
  With `zoomingIn` (a paste's, [clipboard](clipboard.md)), a view so far out it draws skeletons (`drawsSkeletons`) zooms in to fit them (with `keeping` where
  that fits closer than the view is, never farther out than it is: a fit that is falls to the ordinary reveal),
  no closer than 100% (`SelectionStyle.readableFitMaxZoom`; UX walk 5 paste-5-2: a schema pasted after an undo left the view at 10% landed as a sketch).
  `revealIfOffscreen(_:keepingFirstOf:)` keeps the first of several rects that fits with them (a new type's: an API and the types its line names, else the API,
  else a card's row), and `revealTakesAway(_:bringing:keepingFirstOf:)` says how many of some rects wholly in the clear view the pan it would make takes out of
  it, so a caller ranks spots before putting a shape down ([placing](placing.md)); all three go through one reckoning (`revealedRect`),
  so the pan weighed is the pan made.
  A part's rect (`revealIfOffscreen(rect:)`, Walking's and parts' stops) counts no row above.
  Stepping (Tab, ⇧Tab, ⌥⌘ arrows), a nudge, Delete, a placement and a landing all go through it.
  `revealEnclosure` (Escape and ⌘↑ to a group or container) moves nothing while any of what was climbed to is in view, and otherwise pans,
  never zooms (structure 15: Escape from a table no longer zooms out to its 1500-point database).

## Faces

- `SelectionObservers` (`registrar.selectionChanged { editor, left, now in … }`) tells a plugin each time the selection changes,
  after it has (`SelectionState.select`, and the clearing a board switch makes), with the shapes it left and the ones it holds now: Types' `RelationshipOffers`,
  which shows the dashed pill on the only selected plain arrow.
  Keep it cheap; SelectionTests hold nothing of it beyond what the offer's tests do ([types](types.md)).
- Faces (Selection's `ShapeFaces` point, `registrar.shapeFaces(at:click:doubleClick:hovering:)`) are parts of a shape's content that answer a click without
  taking the shape's press: a mention's pill in a note, a link, a checkbox on a card.
  `at` is asked only for a plain press (no ⇧, ⌘ or ⌥, not a Control-click) on the shape the select tool would press, selected or not,
  at a world point on that shape itself (a point on what `DecorationHits` draws for a shape is no face's), after canvas buttons and handles,
  and looks at that one shape; the last plugin's first.
  Never on a shape drawn as a skeleton (`editor.drawsSkeleton(of:)`, zoomed out), which shows none of its content: there a click,
  a double-click (which edits an `Editable` one from where it's pressed, then drawn in full,
  and is a refused edit on a read-only one) and the pointer are the shape's, and a lone box follows the pointer at once; as the level changes,
  Selection's `drawsSkeletonsDidChange` looks again under a still pointer, so a face's hovered target gives way to its shape;
  a face pressed in full whose shape is a skeleton by the release (a pinch past 35% mid-press) isn't clicked: the release is the shape's,
  as a canvas button gone by the release isn't clicked (`PointingShapeSession.end` checks `drawsSkeleton(of:)` again).
  The press is the shape's: it selects the shape as any press does and, past the drag threshold, moves the selection from the press;
  on a lone box it waits for the threshold too (an intended deviation from the lone box's press, pinned in SelectionTests).
  Released within the threshold, the shape is selected alone and `click` runs; Escape lets go first.
  A double-click whose press lands on one selects the shape alone and runs `doubleClick` in place of editing it, a read-only shape's too; without `doubleClick`,
  a double-click there edits an `Editable` shape and is otherwise one more click.
  The pointer over one hovers the shape `hovering` names (`editor.hovered`, so hover keeps one path), or its own shape when it names none,
  or one that isn't there or can't be selected; hover asks whatever keys are held, and the cursor stays the arrow.
  `click` runs once the press is over, so it may `goTo` or go back, and where it goes is a Back step of its own; it isn't given the press,
  so a face that needs a point carries it in its value (a pill edits its note from there, `editor.beginEditing(id, at:)`),
  and a click that begins editing leaves the pointer over the editing view, which ends the hover.
  `editor.face(atViewPoint:)` is the select tool's own lookup, public for the reach census ([testing](testing.md#key-walks)):
  the face a plain press there clicks and the shape it is on, canvas buttons and handles not counted,
  as `button(atViewPoint:)` and `handle(atViewPoint:)` are theirs.
  CompositionTests' canvas view tests hold these pieces together with `pillsPlugin`, a pill-like face in a note: edited from the pill on a click,
  not hovered under its text, and gone to (`goTo`) from a locked note's double-click; Mentions' pills are faces built on them.
  A face whose click starts nothing on its own still gives a `doubleClick` that does the same (Types' rows: `›` and an options list),
  or the second press of a fast pair begins editing an `Editable` shape.
  A face that only selects (Types' field name on a note that is one: its `click` does nothing, so the press's selection is all a click does,
  also on the only selected note, where a click elsewhere on it would edit it) gives a `doubleClick` that opens the shape itself
  (`editor.open(_:at:clickCount:)`), which is what a double-click does without a face.
  Types' offer is a face that answers a click on a pill in a type's words that names a type it is not yet related to,
  with a menu (`Relate to Layer`) in place of editing, and so gives its own `doubleClick` (begin editing at the pill,
  or follow it on a type that cannot be edited: read-only, or of a kind with no editing view) and `hovering`, or Mentions' pill there would lose both:
  only the single click changes ([relationships](relationships.md#relating-from-the-words-the-offer)).
  A face that edits its shape checks `editor.isReadOnly` first (as `pillsPlugin` does): a refused edit is a try, which Selection shakes,
  and a click on a locked shape isn't one (it opens one only where it's read: `editor.opensToRead`, [editing](editing.md)).
  A click on a face that goes somewhere (it changes the selection or moves the camera: a link's `goTo`) makes the rest of its double-click its own:
  the select tool ignores each press after it with a click count of 2 or more, until one of 1 (`ignoresPress`),
  so the camera goes on to where the click sent it and nothing is placed, edited or pressed where it has got to;
  a click that goes nowhere (a pill's) leaves the double-click to `doubleClick`.
- **Parts of what is drawn for a shape** (`DecorationHit`: the shape and a `part`, any value its plugin knows it by; `registrar.decorationHits(withParts:)`,
  where `decorationHits(_:)` gives the shape alone): a point on a part (a value on a tab or in a pill) is the shape's as any decoration is (the press selects
  it, a drag moves it, hover hovers it).
  The part is `editor.hoveredPart`, which the plugin that draws it draws it by; it is a spot of the shape only where something answers there (`ShapeSpots`
  sources are asked at a point on a part as at one on the shape), so a part nothing answers for hides no light;
  and it is a face where the plugin says so (`registrar.shapeFaces(atPart:click:)`: asked the part, as the plugin gave it, and the shape;
  a release within the drag threshold clicks it, once the shape is selected, as for a face in content).
  Never on a skeleton (`SelectableHit.part`; Adornments gives its labels' parts, [adornments](adornments.md)).
  A part that reaches into the room a handle of the only selected shape is pressed in, or lies along a side it is resized by (a frame's tab does),
  comes before it, but on the handle itself (`handle(atViewPoint:)`); a plugin's own button beside shapes asks `editor.drawnPart(at:)` and gives way to one (a
  port's dot, [connections](connections.md)); and a drag from a face on a label (`LabeledShape`: a value in an arrow's pill) moves the label.
  DecorationPartTests (`decorationPartTests`) hold it: the part and its id, the spot only where something answers,
  a press that clicks the face and one that is no face, a drag that moves the shape and clicks nothing, the handles, only a plain press, none on a skeleton.
  A double-click on what's drawn for a shape outside it may mean something of its own (Selection's `DecorationDoubleClicks` point,
  `decorationDoubleClick` of a kind or a scope, a kind's own asked first: the first that answers true has taken it, before the shape is opened).
  Titles takes one on a title's pill or tab, to type the name ([titles](titles.md)).
- Spots (Selection's `ShapeSpots` point, `registrar.shapeSpots(at:)`, Spots.swift) are parts of a shape something on the board answers to while the pointer is
  on them, with no click of their own: a worked-out value, which lights what it came from ([formulas](formulas.md)).
  `editor.hoveredSpot` (a `ShapeSpot`: the shape and the plugin's own id for the part) is observed, and found as a popover's part is:
  as the pointer moves with nothing under way, on the shape the select tool would press, on the shape itself, under no canvas button or handle,
  never where a face there names another shape, never on a skeleton.
  It goes with the hover (the pointer leaves, a press begins, another plugin sets `hovered`, the tool or the board changes),
  is looked for again under a still pointer after each commit, and when a plugin's parts moved with no commit (`editor.shapeSpotsDidChange()`:
  an answer landed).
  Whoever shows something for a part because the pointer is on it holds the hover for it (`editor.heldSpot`, a `ShapeSpot`, observed;
  set as it shows and taken back as it lets go; dropped with its shape): while the pointer is on that shape no faint outline stands round the whole of it
  (`hoverOutlines`) and no port shows but one the pointer is on ([connections](connections.md)).
  Its setter is for a view that stands over part of the board and has the pointer instead of the canvas (a note's rows while it is edited:
  [drawing](drawing.md)), which takes it back; a commit leaves such a spot alone unless its shape went, and the end of that shape's editing drops it.
  `editor.isHoverHeld` (observed) says that what is shown is the only light on the board, as it is while a formula is written;
  Neighbors shows no light while it is set.
  `spotTests` hold the spots.
- The row the pointer is on (`editor.hoveredRow`, a `PartAddress`, observed, read only; `rowHit(on:at:)` in Spots.swift,
  the guide's "The row the pointer is on") is the row of the shape hovered, where it stands alone (`registry.standsAlone(part:of:)`: an API's endpoint),
  so what is shown for the hover is that row's (its lights: [neighbors](neighbors.md)).
  It is found with the spot, as the pointer moves (`hover(atViewPoint:)`), from the hovered shape's kept geometry (`PartFrames.shownFrame(atY:)`,
  a few looks down a long list), only where the point is on the shape itself: nil on a row read with its shape (a column), on a kind that is all its one row,
  on the shape's own line and on one that stands for rows folded away (neither is a part's), on a row that is no end (a path's prefix), on a skeleton,
  and where a face names another shape.
  It goes with the hover (`hover(_:)` drops it), and is looked for again with the spot under a still pointer after a commit,
  and when the hovered shape is laid out again (`shapesDidChangeLayout`: a fold opened or closed).
  SelectionTests' `hoveredRowTests` (`HoveredRowTests.swift`, over dockets and rosters) hold it.

## Groups selected as one

- `SelectionGroups` (Selection's, `Groups.swift`, at most one: `registrar.selectionGroups { editor in source }`, a `SelectionGroupSource`,
  asked for the first time the selection needs it and again while it gives none, a service made after Selection's; Grouping's `GroupIndex`,
  [grouping](grouping.md)) says which shapes are selected as one on the board shown: `groups(of:)` (outermost first,
  any `AnyHashable` that tells them apart) and `shapes(in:)` (at any depth, back to front).
  Selection knows no group otherwise, and does tldraw's with them: `SelectionState.focus`, the groups the selection is inside (tldraw's focused group,
  as a path; `editor.selectionFocus`), worked out from each non-empty selection (the groups its shapes share, less those it holds whole:
  `Sequence.groupsInside(holdsWhole:)`, public, which Grouping's Group goes by too, so a new group goes where the selection is drawn inside),
  kept by an empty one, emptied by another board shown, a press on empty canvas outside the innermost one's box (`leaveFocus(unlessInside:)`, on the press,
  so a marquee from there takes groups whole), and Escape with nothing selected; worked out again when the source says its groups changed
  (`editor.selectionGroupsDidChange()`, an empty selection keeping the groups still there), since Selection hears a commit before the source does.
  What a click on a shape selects (`unit(of:within:)`, public as `editor.selectionUnit(of:)`, which ContextMenus' right-click selects):
  the outermost group it's in past those it shares with the focus, whole, else the shape.
  The press selects that (⇧ adds it; it's kept, unselected on the press, when it's all selected already, with ⌘, or inside the box around several);
  a release without a drag on a shape of a group that's all selected selects the part one level in (`unit(inside:within:)`;
  with ⇧ or ⌘ that part in the group's place), as tldraw's PointingShape does, and on canvas or in the box toggles or selects the unit (`canvasRelease`);
  a double-click on a shape whose unit is a group selects the part one level in (or the unit, if it wasn't selected) rather than opening it,
  before faces' double-clicks, and once the shape is directly inside the focus a double-click opens it;
  Escape with something selected inside a group selects that group whole, focus a level out (`escape()`),
  and with none left the container its shapes are in (below).
  The marquee maps what it reaches to units as the focus was when it began (`BrushingSession.focus`), each once,
  and with ⌘ keeps a group only if it holds every shape of it.
  The hover on the canvas outlines what a click there would select (`unit(of:within:)`; `hoversCanvas`,
  set by the select tool's hover on the shape under the pointer and cleared by the public `hovered` setter, so a row's hover,
  and a face's that names another shape (a pill's), outline the shape alone); a selected shape has no faint outline, so nothing shows over a selected group.
  `GroupFocusOverlay` (world space, the select tool only) dashes the box around the innermost group the selection is inside (`focusBox`),
  `SelectionStyle.groupFocusStandoff` (10 view points) out, the accent at 70%, 1 view point, dashes 4 and 3.
  Without a source every rule is as it was (`unit` is the shape).
  SelectionTests' `groupSelectionTests` hold it over `GroupsFixture` (paths a test sets, telling the editor): a click and a drag,
  a part selected and Escape out, a lone part following the pointer, a double-click going in then opening a card, groups in groups, a click outside the group,
  ⇧, the marquee and ⌘, a marquee inside the box and a press outside it, the hover, `selectionUnit`, groups changing under the selection,
  and another board shown.
- `SelectionUnits` (Selection's, `Groups.swift`, K17, a list point: `registrar.selectionUnits { editor, id in [ShapeID]? }`,
  the first plugin that names a unit of two or more for a shape saying it) are shapes selected as one before any group is asked:
  `unit(of:within:)` and `unit(inside:within:)` take a plugin's unit whole (it has no inside: a click on it selected selects it again, whole),
  and so do the marquee (with ⌘, a unit counts as held where every shape of it the marquee can reach is held,
  hidden ones counting as held) and everything that reads `selectionUnit(of:)` (a right-click, ⌥Tab's arrows).
  LineRows names a bundle of arrows ([line rows](line-rows.md)), so a press on its line selects every arrow it draws for.
  `editor.shapesDrawnByOthers` is each shape of the board shown that is drawn as part of another, with the one drawn for it, by the same units (empty,
  asking no plugin, where the core's `editor.hiddenShapes` is): what a plugin that lights shapes lights instead ([neighbors](neighbors.md)).
  Delete names shapes asked for that weren't seen (a hidden geometry, `ShapeGeometry.isHidden`:
  a bundle's members) though nothing went along (`DeleteSteps.name(…namesAsked:)`: "Delete 9 Arrows"), so Undo says what comes back;
  the marquee's hits leave hidden shapes out (`paintOrder(in:)` does).
  SelectionTests' `groupSelectionTests` (a fixture's unit: a click, a click again, the marquee, Delete) and `deleteStepsTests` hold it.
  A shape drawn as part of another that a pick names (`select(_:)`: the table of contents' row of an arrow under a fold,
  a fold that bundles a selected arrow) is selected with its plugin's unit (`holdingUnitsOfMembers`), as a press on its lead selects it,
  so the selection is never something nothing shows.

- **What is drawn for several shapes** (the core's `MergedShapes`: a line for twelve arrows, seen from afar,
  [drawing](drawing.md#shapes-drawn-for-the-distance)) is hit under every shape
  (`selectableHit(at:)`, whose `merged` are the ones it stands for that can be selected),
  and by a point on one of them drawn as itself along it, so the pointer going along a line it lights stays on the line.
  Hovered, it is outlined faintly itself (`Outlines.faintMerged`); `editor.hovered` is the first of its shapes and `editor.hoveredShapes` all of them,
  observed as `hovered` is: what a plugin that shows something of the hover goes by ([neighbors](neighbors.md)).
  A click selects them all, each with its unit, as it is let go; ⇧ or ⌘ adds them, or takes them.
  The press selects nothing, unlike one on a shape, since a drag from it brushes: moving arrows whole would take each off what it joins, unseen from there.
  Only where the selection holds something else too does a drag inside its box move that.
  `editor.selectionUnit(at:)` is what a click at a point would select, whichever is there: a right-click's menu is for that.
  A marquee that meets its way takes them all, with ⌘ one that holds the whole of it, and never a shape left out on its own.
  What it has taken is selected, so drawn as itself, and stays taken while the marquee covers it, though the view has scrolled on since.
  SelectionTests' `mergedSelectionTests` hold it.

## Moving between shapes

- Moving between shapes (Selection's, `Stepping.swift`; tldraw's `selectAdjacentShape`, `_getShapesInReadingOrder`, `getNearestAdjacentShape`,
  `selectParentShape` and `selectFirstChildShape`, v5.5.2; the guide's [Moving between shapes](../plugin-system.md#moving-between-shapes)).
  `editor.selectAdjacentShape(_:adding:)` (`AdjacentDirection`: `.next`, `.previous`, `.left`, `.right`, `.up`, `.down`; `canStepSelection`:
  nothing under way or edited) is what Selection's shortcuts run: Tab and ⇧Tab ("Next Shape", "Previous Shape"),
  ⌥⌘ with an arrow ("Select Nearest Shape") and ⌥⇧⌘ with an arrow ("Add Nearest Shape to Selection"),
  each repeating while held and taking the key when there is nothing to step to (they pass only while a gesture runs or a shape is edited).
  A stop is what a click there selects (`unit(of:within:)` at the selection's focus: a group whole,
  else the shape) at the middle of its shapes' bounds (`shapeContext.bounds(of:)`, the selection box's), a `Stop`; a shape needs a box (`AnyShapeRecord.box`,
  so an arrow is never one; a group is one if any of its shapes has) and has to be selectable (a locked shape is: an intended deviation,
  tldraw skips locked shapes).
  Siblings only (`stepScope`): the shapes in the container all the selected shapes are in (`registry.container(of:in:)`), else the board's own (no container);
  of those, with the selection inside a group (`focus`), only the shapes whose groups start with it, so stepping goes round a group; with nothing selected,
  the board's own, or any shape of the group the kept focus is.
  Reading order (`StopOrder.reading`) is tldraw's with its numbers in `SelectionStyle` (`readingRowRange` 100 world units,
  `readingSwapCloseness` 0.9 of the squared distance, `readingSwapAngle` 20 degrees; a stable sort, so stops level with one another stay in board order);
  next and previous start from the first stop in reading order that holds a selected shape and wrap,
  going from nothing selected to the first (an intended deviation: tldraw needs a selection) and ⇧Tab to the last,
  and from a selection that holds no stop (an arrow) from where its bounds' middle reads among the stops (a stop of no shapes put in reading order with them:
  Tab the one after it, ⇧Tab the one before), never from an end.
  A direction (`StopOrder.nearest`) scores the stops in its wedge as tldraw does (`stepWedge` 2, `stepAcrossWeight` 2, `stepDiagonalWeight` 1.5,
  `stepAngleWeight` 0.5, the angle off the direction taken both ways round), starting from the stop selected last (tldraw's:
  the first in reading order of those selected), the first of equal scores winning; none that way, or nothing selected,
  does nothing (tldraw's re-selects the current shape alone, which would collapse a selection),
  and with `adding` the stops selected already are left out and the stop found is appended to the selection, so the one you started from stays first.
  Not in tldraw: ⇧⌥⌘ and an arrow.
  The way back is exact (P4): each step goes on `SelectionState.trail` (`StepTrail`: before, after, direction, adding; 50 at most),
  and the opposite key pressed while the selection is still where a step left it restores what it was before (`step(_:adding:)`):
  ⇧Tab after Tab from several shapes or an arrow selects them again, ← after → comes back where tldraw's nearest would not,
  and the ⇧ step's opposite takes off what it added; any other change of the selection (`select`, another board) lets the trail go,
  and so does a step back to shapes gone since or no longer selectable (a deletion, an undo, an agent's draw), the key then stepping as with none;
  tldraw's scoring is unchanged.
  The keys are ⌥⌘ and an arrow where tldraw's are ⌘ and an arrow, since ⌘↑ and ⌘↓ are Boards' and Open Selection's here.
  Each stop selected out of the view the person had is a step back (in view, none), and `editor.revealIfOffscreen(_:)` (`GoingTo.swift`:
  tldraw's `zoomToSelectionIfOffscreen`) brings it into view only if its bounds (and its title's row above them) are not all in what the host leaves clear
  (`unobscuredViewport`, as the chrome is headed, where the camera is headed): the camera moves over 200 ms by the least pan that brings them in,
  `revealMargin` points from the edges, at the zoom it has, farther out (fitted) only where they do not fit, never closer (`reveal`, which goes to 120%,
  would zoom in on every small shape); nothing before the view has a size.
  The cost is the siblings' (every Tab sorts them: about 40 ms in a debug build at 10,000 shapes on one board).
- What's nearest, for a plugin that offers several at once (Neighbors' numbers, [neighbors](neighbors.md#the-numbers)):
  `editor.nearestStops(_:)` is up to that many stops, each the shapes a click there selects, over the siblings stepping goes among:
  the nearest each of the four ways first (`StopOrder.nearest`, so what ⌥⌘ and an arrow select is always one), wherever it is, then the nearest in view;
  a shape alone in its container has the container's siblings; with nothing selected, those in view nearest its middle, or with none in view the nearest that.
  `editor.inReadingOrder(_:shapes:)` puts anything that names shapes in the order Tab reads them.
- For another plugin, `editor.shape(_:from:among:)` (`.next` or `.previous`; nil for a direction) is the same reading order over the shapes `among` takes in
  `id`'s container (`registry.container(of:in:)`, the board's own in none), each a stop of its own at the middle of its bounds (no group taken whole,
  no selection read or changed), wrapping, nil when no other is taken or `id` has no box: what Tab in a note's editor goes to (StickyNotes' `NoteHops`).
  `steppingTests` hold it (a shape not taken passed over, a container's own, wrapping, alone).
- Going into a group or a container is `.openSelection` (Selection's: ⌘↓, and Return and Enter through `perform`; Boards' Open,
  a board-owning shape's context-menu item, runs it too), generic over groups and containers and asked of the shapes it is given,
  the selection or a menu's (a right-click asks of the shapes it will select before it selects them):
  `editor.canOpenSelection(_:)` (`SelectionState.canStepInto(_:)`, or a shape alone that `canOpen`; never several that are no group) is its `isEnabled`,
  and `editor.openSelection(_:)` runs `shapesInside(_:)` before it opens a shape alone (named apart from `canOpen(_:)` and `open(_:at:clickCount:)`,
  which open one shape and never go into a container).
  The shapes are one group whole (`wholeGroup`: `unit(of:within:)` of the first, within the groups they are all inside as `select` works them out for a
  selection, `focus(of:selected:)`, is every one of them, more than one): the group's parts one level in (`unit(inside:within:)` of each of its shapes,
  each once) as stops, and the first in reading order is selected (a part with no box counts only when no part has one;
  tldraw's Enter on a group selects all the children of the groups: an intended deviation), the same part a click on a selected group selects.
  Or they are one container alone (`registry.isContainer`) whose kind neither opens (`ShapeOpening`) nor is opened by editing (`Editable.opensByEditing`:
  `!canOpen`), which a frame is, though its name is typed as it lands: the first stop in it, in reading order (a group in it is a stop, selected whole),
  nothing if it holds none (then ⌘↓ passes and Return takes the key).
  A container that opens or edits is opened as ever, and a double-click is unchanged.
  What is selected is brought into view if it is not.
  SelectionTests' `steppingTests` hold the order (rows, the row threshold and its chain, the swap and the steep case, wrapping, siblings in a container,
  groups as stops and inside a group, nested groups, no arrows or ghosts, the guards and a held key, the camera staying, moving,
  partly in view and zooming out), the direction score (straight ahead over a nearer diagonal, the wedge, the angle both ways round,
  a start from the one selected last, nothing that way) and adding, and `enteringTests` ⌘↓ and Return into groups and frames, a container that opens,
  the command asked of shapes that aren't the selection (a group whole, a container alone, never several), the camera, and the enclosure;
  CompositionTests' `steppingShippedTests` the keys as the keyboard sends them (⇧Tab types the back-tab character, which `KeyStroke(event)` makes Tab with ⇧),
  through the shipped group, frame and subboards, and the Go item's titles.
- Stepping out is `editor.selectionEnclosure` (`SelectionEnclosure`: `.group`, or `.container(id)`;
  nil with nothing selected) and `editor.selectEnclosure()` (brings what it selects into view if it is not),
  which [Boards](boards.md) runs for ⌘↑ before it goes up a board: with the selection inside a group (`focus` not empty,
  and the group has parts that can be selected), the innermost group selected whole, as `escape()` selects it (focus a level out;
  with nothing selected the kept focus gives no group: ⌘↑ goes up); else, with the selected shapes all in one container (`commonContainer()`), that container,
  if it can be selected.
  A group is stepped out of before the container it is in, one level at a time. tldraw's `selectParentShape` takes the only selected shape's parent;
  several shapes in one container step out here.
  Escape (`SelectionState.escape()`, the select tool's) climbs the same ladder, one level a press (P5): a focused part back to its shape,
  then `selectEnclosure()`, brought into view, so a frame's child selects the frame (it used to deselect), and only with no enclosure,
  at the board's own shapes, nothing; it never leaves a board, where ⌘↑ goes on up.
  SelectionTests' `groupSelectionTests` and CompositionTests' `steppingShippedTests` walk it from a note in a group in a frame, ⌘↑ beside it.

## Walking shapes

- `ShapeWalk` (Selection's, `Sources/Selection/Walking.swift`; `@MainActor @Observable`, made by its client with `ShapeWalk(editor:arrival:)`;
  the guide's [Walking shapes](../plugin-system.md#walking-shapes)) is the one walker the app has: Find's stepping lifted out,
  so a walk through anything else (the issue walk, Validation's: [validation](validation.md)) is made once.
  It knows no kind and no reason a shape is listed.
  The client is its `source` (`ShapeWalkSource`, weak; a pull protocol: `walkRowCount`, `walkRow(at:)` a `WalkRow` of key, shape, board, `stops` and `rank`,
  `walkPlace(ofKey:)`, `walkStops(before:)`, and, defaulted, `walkFocus(of:)`, `walkPlace(of:forward:)` and `walkDidMove()`),
  so a client with 100,000 rows copies none, and says when its rows change (`rowsDidChange(keeping:)`).
  A row has any number of stops, none included (a row that stays in the walk but counts for nothing).
- The place is `current` (a `WalkPosition`: row and ordinal), `number` (`walkStops(before:)` + ordinal + 1), `stepCount` (+1 for every move: a step,
  a `move(by:)`, a `moveBoard(by:)`, a `pick(row:)`, a `begin(at:)` that went somewhere; never `land(at:)`,
  which puts the walk at a stop for the client's own landing, with `arriving: true` going there too, for Find's typing, and unguarded:
  a landing is the client's own and drops nothing; nor `land(stepping:)`, the stop after or before the current one as such a landing,
  which Find's ⇧⌘G opening on the hit before the first is while shapes wait to be placed and a step is refused:
  it arrives only when that stop is on the board shown, else the stop is current and not shown, since showing another board would let the waiting shapes go;
  nothing mid-gesture).
  `step(forward:)` wraps and passes rows with no stops (none with a stop: nothing); with no current stop it goes to the first, or the last going back;
  `move(by:)` and `pick(row:)` reach any row, a row with none too; `moveBoard(by:)` goes to the first row of the board `by` runs on (`boardRuns()`:
  rows of one board are contiguous, worked out in one pass).
  `kept` and `rowsDidChange(keeping:)` are Find's remap: the row of the same key, its ordinal clamped to its stops,
  else the first row whose rank is at or after the old one (binary search: ranks only grow down the rows), else the first; no rows, no place;
  without `keeping` only a place past the rows goes.
- Every move guards `editor.session == nil` and `!editor.isPlacingLater` (a step would drop or misplace shapes waiting to be placed, or move under a gesture):
  it does nothing, and `finish` and `begin(at:)` with an entry return false.
  `begin(at:)` is also `isRunning`, and takes `editor.navigationStart`; every move is made inside `editor.navigate(from:)` of that start, never a new one,
  so the whole walk is one Back step and ⌘] returns to the last stop.
  A person's own click or pan between moves is Back's to judge, as for any way around (a click in view is no step;
  a selection away from the view they had is a place of its own), and the walk's moves add none.
  Without a begun walk the moves record what they do.
  `end()` leaves the editor and `current` where they are; `finish(closing:)` ends the walk, runs `closing` (Find closes,
  so its highlights go before the editor moves, Find's order), then `goTo`s the current row's shape inside the same navigation.
- Arrival (`WalkArrival`).
  `.shows`, Find's: shows the stop's board (`editor.showBoard`: a board that can't be shown ends the move there; the selection is emptied,
  as every switch does), then brings the stop's focus rect (`walkFocus(of:)`, asked after the board is shown, since it is that board's shape's;
  else the shape's bounds) into view with `editor.reveal` only if it is not in the view.
  `.selects`: `editor.goTo([shape])` (selects it if it can be; reveals unless it is readably in view), then, only if the walk is now on the stop's board,
  `revealIfOffscreen(rect:)` for a focus rect; it never assumes the shape was selected, so a shape that can't be and a board that can't be shown leave the stop
  current and the walk moves on past it (SelectionTests' `walkTests`).
- `begin(at:)` with an entry (`WalkEntry`) goes to a first stop: `.first`, `.last`, `.shape(id)` (the shape's first row with a stop),
  or `.afterSelection(forward:)`, the first stop after (before) the last (first) selected shape in the walk's order,
  so with several selected (a placement selects them all) it goes on from the last of them; the place comes from `walkPlace(of:forward:)`,
  whose default reads the rows for a selected shape and answers nil with none (the first stop going forward, the last going back),
  and which a client that can order shapes it lists no row of overrides (Validation's, by Topology's order key; Selection imports nothing of it).
- Find is the first client (`FindState: ShapeWalkSource`, [find](find.md)): its results are the rows (a shape, its hit count as stops), `current`,
  `currentNumber`, `step`, `select`, `move`, `finish` and `stepCount` forward with their signatures and guards, and its search, landing,
  pending step and labels stay its own.
- Testing: SelectionTests' `walkTests` (a `Rows` source a test sets, a pocket tree with a ghost that can't be selected, a shape on a board that can't be shown):
  stepping with ordinals, numbers and wrapping, rows with no stops (passed by a step, reached by a move and a pick, a step on from one, none with a stop),
  moves by rows and boards (`boardRuns`), both arrivals and the camera (in view stays, out of view comes, a focus rect not the shape's),
  a stop that can't be selected or shown, one Back step through several boards with a pan between and Forward,
  a walk that moved only the camera on the board shown gone back from by it, a person's click in view between moves adding no step,
  and a selection away from the view they had being one place of its own (the walk's start put on the history once),
  `finish` (the order of the walk's end and the client's closing, one step back), rows that change (the same row, a clamped ordinal, a gone row's rank,
  past every rank, none, inserted rows with the stop current), `land`, `land(stepping:)` (round the stops while shapes wait, no step counted,
  arriving only on the board shown, nothing mid-gesture), every entry of `begin(at:)` (a selection of several, none,
  a row-less selection answered by the client), and nothing moving mid-gesture or while shapes wait to be placed.

## Parts of a shape

- What a shape draws that a click acts on, as the keys reach it (Selection's `ShapeParts`, `Sources/Selection/Parts.swift`;
  [keyboard navigation](keyboard-navigation.md)'s principles 1 to 5; the guide's [Parts of a shape](../plugin-system.md#parts-of-a-shape)).
  A list point, `.scoped` (a list for every shape with no scope is refused; the report says "parts <name> → <scope>"),
  filled through `scope.shapeParts(order:named:) { editor, shape in [ShapePart] }`, a kind's own `shape.shapeParts`, or `registrar.shapeParts(on:)`;
  Adornments fills it for every clickable adornment ([adornments](adornments.md)).
  A `ShapePart` is an id stable across listings (an `AdornmentButton`, a handle), a title (VoiceOver's), a `PartRole` (`.button`, `.menuButton`, `.link`,
  `.checkbox`, `.handle`, `.connection`), its rect in world units, `press` (the click) and an optional `adjust` (`PartStep`: a unit direction, `isLarge` with ⇧,
  `offset` a nudge's 1 or 10, `toNearest` with ⌥⌘ and `adjacentDirection` its way as stepping names it; true when it took the step).
  `editor.shapeParts(of:)` lists the shape's own parts first (chips, pills, buttons, handles) and its arrows (`.connection`) after them,
  each by `StopOrder.reading` over the rects' middles (now generic over anything with a middle; stops call it as before),
  a row being parts whose middles are within half the shortest part's height (`rowRange`; shapes' 100 would read a note's rows, a field apart, as one row,
  left to right), level ones by `order` then plugin order, one per id, a part with `follows` (another's id) put right after that one, where its rect would not,
  and gone back to by Escape before the shape is (the pill that says an answer's formula: [formulas](formulas.md)); none for the shape being edited.
  So ⌥⇧Tab from a selected shape reaches its last arrow at once and ⌥Tab still starts at its first chip (keyboard navigation's principle 3; T7 panel 4:
  one ⌥⇧Tab from orders is its key, where reading order put the resize handles' bottom corners after it).
  Listed only when a key asks, and for the ring when its kept rect is stale (`SelectionState.focusedPartOutline`: kept against `revision`,
  `layoutRevision` and the zoom, since an adornment's size and place are in view points and only its plugin knows them):
  so while the zoom changes under a focused part (a pinch, a zoom's glide) the one focused shape's parts are listed each frame,
  that shape's cost alone (its rows, chips and own arrows), never the board's; a ring scaled from the last listing would stand off its chip mid-pinch.
- A part as wide as its shape says so (`ShapePart.isStretch`: a turn of a prompt's thread): it's lit whole, its ring inside its rect
  (`SelectionStyle.partStretchInset`), where a ring stood off it would lie over the shape's edge and the parts beside it.
- A part may stand for shapes (`ShapePart.lights`): while it has the focus they're outlined with the selection, in its color,
  besides the part's ring (`selectionOutlines` adds them; the ring keeps them, `PartRing.lights`).
  `editor.focusedPartLights` is them, kept from frame to frame: what draws what the pointer is on reads it beside `hoveredShapes`, so the keys light the same.
  A connection's part lights its arrow, so ⌥Tab to a key shows the whole key lit (T7 panel 4).
  A plugin's own key puts the focus on a part with `editor.focusPart(id, of: shape)`, the shape selected first and the part brought into view,
  false and nothing changed where there's no such part, or while something is under way or edited (`partsTests`).
- Delete (`SelectionState.deleteShapes`, `.delete`) names its step for what went along (`DeleteSteps.name(_:asked:along:in:)`, public, Selection's:
  the kinds of the shapes asked for that went, then those `Transaction.deletedAlong` counts, each kind once with its count, the most of a kind first,
  as the registry calls it with an "s" for the plural: "Delete Note and 2 Arrows", "Delete 2 Tables and 5 Arrows"),
  and is plain "Delete" when nothing went along, so no other step changes.
  App-wide: a relationship type's delete is "Delete Note and 2 Arrows" ([relationships](relationships.md)); Clipboard's Cut says the same with "Cut".
  SelectionTests' `deleteStepsTests` hold it over CanvasTesting's ledgers and links.
- The focus is `SelectionState.partFocus` (`PartFocus`: shape and part id; `editor.focusedPart` lists to find it, and so does `hasFocusedPart`:
  a part gone with no commit, a handle or chip the zoom leaves out, has no focus, draws no ring and takes no key, and Escape lets it go and goes on out).
  It goes with any change of `selectedIDs` (`select`), a press of the select tool (the pointer takes over from the keys, on the selected shape too: Space,
  Return and Delete after it are the shape's), another tool or board, `editingDidEnd` (and an edited shape lists none, so it is gone while editing),
  Escape (`escape()` lets it go first, one level, the shape still selected), and, in `documentDidSettle` (once every service has the commit,
  so Adornments' kept labels are new), a commit after which the shape lists no part of its id (a lock chip whose shape was unlocked:
  the open lock fades and is no part).
  A press that pops a menu or opens a card commits nothing, so the focus stays and Escape out of the menu lands back on the part.
- The keys, Selection's, one shortcut a chord: ⌥Tab "Next Part" and ⌥⇧Tab "Previous Part" (`canFocusParts`: one shape selected, no session, not editing;
  else they pass), repeating, `focusAdjacentPart(.next / .previous)`: with none focused, a shape with items (its rows) first goes into them as one stop (its
  first row selected: ↑ ↓ walk them; ⌥Tab goes on to the first part, remembering the rows left in `itemsLeft`,
  and ⌥⇧Tab from the first part comes back to them), else the first or last part; then the next or previous, wrapping;
  a shape with no parts takes the key and focuses none; the part is brought into view (`revealIfOffscreen(rect:)`, the ids' version now calls it).
  Return and Enter run `pressFocusedPart()` before `.openSelection`; Space is Keyboard's, through Selection's claim of `registrar.pressFocused`
  ([keyboard](keyboard.md)); the nudge arrows run `arrowKey(_:large:)` and with a selection `arrow(_:large:)`: the focused part's `adjust`, else the nudge,
  a held key keeping what it did (once it has adjusted a part in its step, its repeats adjust or do nothing: a handle the key shrinks the box past showing goes,
  and the shape stays put); ⌥⌘ and an arrow ("Select Nearest Shape") offer the focused part a `toNearest` step first,
  else step to the nearest shape (an arrow's focused end binds to that shape, and with nothing that way stays where it is: Arrows' `ArrowParts`,
  [arrows](arrows.md#an-arrow-by-the-keys)).
  `editor.nearestShape(to:toward:among:)` is that rule (`StopOrder.nearest`) for any plugin, from a point, among the shapes with a box `among` takes,
  in any container, each its own stop.
  Delete's command is disabled while a part has the keyboard where it is asked (`!hasFocusedPart(for:)` in its `isEnabled`: a key or the menu bar, no point,
  on the part's shape), so Delete there changes nothing (P8) and Edit › Delete is dimmed; a context menu's Delete, which brings its shapes and its click,
  is never the part's.
  Tab stays the shapes' (landed), and from a part goes to the next shape as from the shape.
- The ring is `PartFocusOverlay` (world space, after `HandlesOverlay`): `SelectionStyle.accent`,
  `partRingWidth` 2 and `partRingStandoff` 3 view points over the zoom, corners half the ring's height, drawn where its shape is (`worldDrawingOffset`),
  so a shake or a glide carries it with the chip.
- PartsTests (SelectionTests, a `CanvasView` in an unshown window with CanvasTesting's boxes and a fixture plugin listing three parts out of order: two chips,
  one popping a menu and one shown only on a box 150 wide, and a handle that takes ← → but not ↑ ↓) walk it with `KeyWalk`:
  the reading order and the cycle with its exact inverse, the parts shown, Return, Enter and Space pressing (Space holding no Hand then,
  and the Hand again with none focused), adjust and the nudge, the Escape ladder, `expectInert` at every part (Delete included) by ⌥Tab, the ring (pixels,
  and carried with its shape's drawing offset) and the reveal, the focus going with a selection, a commit that removes the part, a tool and a pointer press,
  Delete kept from the part's shape only for a key or the menu bar, and nothing with none or several selected,
  and the report's scope and the Keyboard Shortcuts rows.
  PartsShippedTests (CompositionTests) walk a locked private note's two chips and unlock it with Return.
- ItemsTests (SelectionTests, `itemTests`, a fixture plugin giving every box four rows, the last a closed line standing for a hidden one,
  logging what the keys ask, its Delete changing the box) hold the ladder (the shape first, then the item, ⇧ the run, ⌘ toggled, a click on one of several,
  the only one opened from the click's point, a press off them and another shape dropping them), the keys and their exact way back by `KeyWalk` (↑ ↓ the axis,
  ⇧↓ ⇧↑ drawn out and back and past the anchor, ⌥↓ ⌥↑ asking the move and resizing nothing, ⌘A, → ← and Space, Return, the Escape ladder),
  Delete going to the items and never to a focused part and Undo restoring them, an item hidden behind another and given back,
  the outline in a bitmap (inside the box, the box's own gone, a ring not a fill), and VoiceOver's children and focus,
  a drag of the selected items asking the kind for a session (else the shape is dragged), ⌘ held a brush, a lead's click and drag,
  rows another writer took out leaving the handles and outline back, and the count said for a run.
- VoiceOver (`Sources/Selection/Accessibility.swift`, one line in `SelectionPlugin.register`; [accessibility](accessibility.md)):
  Selection fills the core's two claims, `registrar.accessibleOrder` with Tab's order (`readingOrder`: the stops where the selection is, `StopOrder.reading`,
  each stop's shapes in turn) and `registrar.accessibleParts` with a shape's items ([above](#items-inside-a-shape)) and then ⌥Tab's parts (`ShapeParts`,
  as `AccessiblePart`s, the `PartRole` its role; the focused one `partFocus`).
  A part's press selects its shape alone, focuses the part (the ring) and presses it, as ⌥Tab and Return would;
  `partFocus` calls `editor.accessibilityFocusDidChange()` as it changes, so VoiceOver's focus follows ⌥Tab.
  The stops in reading order are kept (`keptReadingOrder`, `ReadingOrderKey`: the board, its revision and layout,
  the step scope and the group the selection is inside), so Tab and VoiceOver work them out once between commits,
  and a step to a sibling or a pan finds them kept.
- **What follows the keys and the pointer can observe them.**
  The part that has the keyboard (`editor.focusedPart`, ⌥Tab) and the canvas button the pointer is over (`editor.hoveredButton`,
  set only as it changes) are observed like the hover and the spot: a service that lights what a part or a button is about (Formulas' resting on an answer,
  `FormulaLooking`) follows them with `withObservationTracking`, as Neighbors follows the hover.
