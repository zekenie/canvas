# The editor

What `CanvasEditor`, the headless core, lends every plugin: how a board holds its shapes (a value that costs what a change reaches), labels and symbols,
the default tool, outlines and their standoff, read-only shapes, drawing offsets, the glide, skeleton levels, cards, commands (each declared once by its plugin,
what it acts on and when) and zoom, shapes placed later, keys, the hand and the middle button, the translation adjuster,
service and session hooks and the order services hear a change in, edge scrolling.

Related: [plugins and kinds](plugins-and-kinds.md), [undo](undo.md), [editing](editing.md), [drawing](drawing.md), [keyboard](keyboard.md),
[selection](selection.md), [snapping](snapping.md), [locking](locking.md), [boards in a file](boards-in-a-file.md),
[types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The editor, the document, and drawing](../plugin-system.md#the-editor-the-document-and-drawing),
[Outlines](../plugin-system.md#outlines), [Skeletons](../plugin-system.md#skeletons).

## Architecture

- The document's storage (the core's, `ShapeStack.swift`, `ShapeMap.swift`, `CanvasDocument.swift`;
  [the guide](../plugin-system.md#the-editor-the-document-and-drawing)): a board is a value that costs what a change reaches, never what it holds.
  `document.shapes` is a `ShapeStack`, a `RandomAccessCollection` of `AnyShapeRecord` (`Int` positions, the bottom shape first, `Equatable`, `Sendable`,
  `ExpressibleByArrayLiteral`), held in chunks of 128 records (`ShapeStack.chunkSize`; debug builds', the tests', is 4,
  so a few shapes meet every edge between chunks, as `ShapeMap`'s shards are 4 to 16 entries there) in an array of them,
  each a Swift array that is copied when written to while another copy holds it, with a table of where each shape is (`ShapeMap<Int>`: a dictionary in shards,
  the shard picked by the id's `ShapeID.spread` bits and not by hashing it, a power of two of them, the map spreading over more when it has grown fourfold,
  so a shard holds some 128 to 1,024 entries).
  So a copy shares every chunk and shard with the board it was made from until one of them writes,
  and a write copies the list of chunks (782 references at 100,000 shapes), the one chunk it reaches and the one shard its shape is in:
  a shape changed in place (`replace(at:with:)`: a keystroke, a drag event's moves, undo and redo of those) or put on top (`append`) costs that,
  a shape moved in the stack (`move(from:to:as:)`) the chunks between where it was and is, each passing a record on to the next,
  a block of shapes (a container restacked with what it holds, `move(_:above:as:)`) the chunks from the first place that changes to the last in one pass,
  a removal or an insertion below the top (`remove(_:)`, undo of one, `replaceSubrange(_:with:departing:)`,
  `CanvasDocument.apply`) the stack from the first shape it moves to the top, each shape whose place changed written again in the table (linear in what is above
  it, as an array's removal was), and every chunk below stays shared.
  The cost of a commit is therefore what the commit changes and the list of chunks, never a copy of the board:
  what it holds of the board it began from (`ChangeSet.priors`, which `before(_:)` reads),
  every board an undo step reached whole (`DocumentDelta.boards`) and a transaction's `contents(of:)` are such copies, sharing what the commit did not write,
  and releasing one frees the chunks it alone held.
  `==` on two boards passes over the chunks they share (`CanvasDocument`, and `ChangeSet(from:to:)`, which compares only the chunks two boards do not share,
  `ShapeStack.differences(from:)`), so a board and the one a few commits made from it compare in the chunks those wrote.
  `CanvasFile` keeps which board each shape is on (`locations`) in a `ShapeMap` too, so a commit that adds or removes shapes writes one shard per shape and not
  a table of the whole file, however many copies of the file a query or a save holds.
  Reading: `document[id]` and `index(of:)` are constant time (a shard's lookup and a chunk's);
  `shapes[i]` and walking `shapes` with `for` copy a record out as an array's do (a pass over every shape that reads a field or two of each,
  as the core's settling and letting go of a deleted shape do, goes through `shapes.forEach { … }`, which lends each record in place);
  whatever needs an `Array` makes one (`Array(document.shapes)`, which costs the board, as `sorted` and `filter` do);
  a slice (`shapes[a..<b]`) is a view of the stack, not a copy of it.
  `shapes.sharedChunkCount(with:)` and `chunkCount` (host SPI) say how much two boards share,
  for the tests and benchmarks that hold a commit to what it changed.
  CanvasTests' `ShapeStackTests` hold it: boards from 0 to 41 shapes (the edges between chunks) reading as the lists they were made from,
  a seeded run of 260 commits of every kind (insert, in-place update, delete, every restack, undo and redo in bursts) after which each place,
  each lookup and each way of walking the board agree with a list, and each undo and redo restores the records exactly;
  a board holding what it was while the editor's changes; a commit sharing all but the chunks it wrote with the board before (a shape changed in place,
  three far apart, one put on top, an undo, a shape near the top brought to the front, a deletion),
  a document put in place naming what differs from the one it replaces whether or not the two share shapes, and the file's table following shapes put in,
  deleted and moved between boards; BenchmarkTests' `StorageBenchmarks` hold a commit of a few shapes to `Budget.storageCommit` and to costing no more on ten
  times the shapes.
- Cards (the core's, generic: a plugin's view under a rect of the board; `Cards.swift`, [the guide](../plugin-system.md#cards)).
  `editor.showCard(CanvasCard(id:about:anchor:view:firstResponder:returnsKeyboardTo:stepName:accessibilityLabel:size:ghosts:didClose:))` (`returnsKeyboardTo`:
  what has the keyboard back as it closes, if it had it, when that is still in the window: a row's line in the editing view that opened it,
  ⌘L's picker on a row; else the editing view's first responder, else the canvas) shows one `NSView`,
  a world rect it hangs from and a `size` the host asks for with the room in view points (the core imports AppKit types only,
  as `EditingView` and `popUpMenu` do); `accessibilityLabel:` ("Fields of Checkout") names the box for VoiceOver (`CardView` is a popover element with that
  label, "Card" without one), and a card's view that conforms to `CardAccessibilityLabeling` (`cardAccessibilityLabel`) says its own as it changes while it
  shows, asked as VoiceOver asks, in place of the label it opened with (the command bar's, [slash commands](slash-commands.md), the example);
  `adoptsPress:` (shown inside a press, or any open action, by `showCard` alone: Types' name card for the relationship type a drag between two types makes was
  the first caller, until its name moved into the pill, [types](types.md#a-relationship-type-is-a-pill);
  the field a value or a formula is written in (`FormulaFaces`) does, since a list it opens tries its first row on the board inside the press,
  and a step that closed at the release would put it back; the press's step stays open past the release as the card's, named as the press named it,
  or by the card where the press named nothing, so one Undo after the card closes takes back the press and the card; [undo](undo.md)),
  `claimsPress:`/`pressed:` (a press on the canvas outside the card that its plugin takes: `claimsPress(world)` is asked as it arrives and has no effect,
  the editor's `pointerDown` and the host's press monitor both ask, the card stays up, and `pressed(world)` is the plugin's alone: no tool hears the press;
  the field a formula is written in uses it to write the name of the value clicked, [formulas](formulas.md#suggesting)), `editor.card`, `closeCard()`,
  `moveCard(to:)` (its row moved), `setCardLabel(_:)` (its `accessibilityLabel` changed, as a row's card is named for the row, which can be renamed;
  the host names its box again), `cardDidResize()`, `setCardStep(_:)`.
  One at a time: a second replaces the first, which hears `.replaced` before the new one shows, and the host (`editorCardDidChange`, defaulted) is told once.
  Refused (false, a card showing left as it is) for a shape not on the board shown or drawn as a skeleton (`drawsSkeleton(of:)`:
  the shape being edited is drawn in full, so its card shows at any zoom), and with no shape while `drawsSkeletons`, every card being about what a shape holds,
  which a skeleton shows none of; a card that isn't says so (`showsZoomedOut: true`, after `adoptsPress:`: the command bar,
  which hangs under the selection's bounds and acts on the selection, [slash commands](slash-commands.md)): it shows and stays at any zoom,
  never refused or closed `.skeleton` (still refused for a shape not on the board shown), and closes every other way.
  The editor closes it, each with its reason (`CanvasCardClosing`, heard by `didClose` last, after the host has taken it down and given the keyboard back):
  a press off it and off the rect it hangs from (`pointerDown` and the pans, `.pressedElsewhere`,
  before the press's step opens so a card's step closes at depth 0; a press on that rect is the plugin's to answer),
  `beginEditing` once past its guards (a refused try leaves the card) and `endEditing` first, while the editing view still stands (`.editing`),
  `show` and `replaceFile` (`.board`), `undo` and `redo` once past `canUndo` (`.undo`), the camera or `skeletonZoom` taking its shape to skeletons
  (`.skeleton`), a commit that removes its shape (`.shapeGone`, before services hear), and its rect out of `unobscuredViewport` after a camera change,
  a resize or `moveCard`, judged where the camera is headed (`cameraTarget`, so a card opened on a shape a reveal is gliding to stays through the glide)
  (`.leftView`; an empty viewport closes nothing; asked for while a commit is delivered, as a service settling it moves the card,
  it waits until the delivery is over, `cardFollowAsked`, and runs in `documentDidChange` after the host has heard of shapes that came or went,
  since a card closing writes what it took in, which nothing may do while services hear a change; `.shapeGone` closes inside the delivery,
  and its `didClose` writes nothing then).
  A commit from elsewhere leaves it open.
  The step it holds is [undo](undo.md)'s.
  The host's part (`CanvasView`, `CardView`): `editorCardDidChange` puts the plugin's view in a `CardView` (the white rounded box and its shadow,
  the view clipped to it) over the editing view, the minimap and the zoom and under the popover (the minimap, when it shows after, goes under it),
  and gives `firstResponder` the keyboard (taken down, the keyboard goes back to the editing view's responder, else the canvas, if the card had it,
  after the field it was in ends its edit); a card with `placement: .over(leading:line:)` (its first line laid over the rect, the words it changes:
  a field a value is typed over in; `placement` is asked at each layout, so one whose words grow with the zoom stays on them) has no bubble and no margin,
  the plugin's view being all there is of it, and is kept whole in view; `layoutCard`, on every frame, a camera change and a resize,
  puts any other 4 points under the rect (`camera.toView(card.anchor)`), left edges together, or over it when it doesn't fit below and there is more room above,
  8 points inside `unobscuredViewport`, `card.size` asked with the room (once for how tall it would be, once for the side it goes on,
  never smaller than 44 high), `CardStyle`'s constants and the popover's shadow.
  The box takes the pointer where its bubble is (`PointerPlace.card`: the tool hears it leave, once; the arrow, but where the content sets a cursor of its own),
  its `hitTest` is nil in the shadow's margin, and what the content didn't take stops in it (`keyDown`, `doCommand`, scrolls, pinches, presses,
  the canvas's context menu), its `nextResponder` is the canvas's own (set again whenever the canvas lays it out, since AppKit sets it as the view is added),
  so a menu's action sent to the first responder (Edit › Select All, Delete) never climbs into the canvas while Edit › Undo still reaches the window;
  a modifier change alone goes to the canvas.
  A local monitor for mouse-downs, on while a card shows and the canvas is in a window (`pressBeganInWindow`, which tests call;
  the monitor itself is seen only in the app, and by `NSApp.sendEvent`), closes it `.pressedElsewhere` for a press in this window outside the box and the rect
  it hangs from (the canvas, the editing view, a view the host put over the canvas, the panel), and returns the event,
  so the press goes on to what it landed on; a press in another window (a caret list) or on a menu is not this window's.
  `BoardWindow`'s `seal()` leaves a card's step.
  CanvasUITests' `CardViewTests` hold the host's part, CanvasTests' `CardTests` the rest (a card judged where the camera is headed through every frame of a
  glide, since an animation's own frame keeps its target as the camera's `didSet` stops the motion; the zoomed-out flag:
  shown among skeletons about no shape and about one drawn as a skeleton, staying as the zoom and `skeletonZoom` cross, still closing pressed elsewhere,
  on another board, an undo and out of the view), with CanvasTesting's `CardProbe`; BenchmarkTests' `CardBenchmarks` a pan's frame with one open
  (`Budget.cardFrame`).
  A card is reachable and leavable by keys though its content takes none (P5, P8): Escape (`keyDown`, or `cancelOperation:`,
  so ⌘. too) that reaches the box runs `editor.closeCard(.asked)` and the keyboard goes back as it does for any close, a fallback only,
  since a shipped card handles Escape itself and its behavior is unchanged; Tab and ⇧Tab that reach it walk the content's views that take the keyboard in
  reading order (the content's own view first at a tie), wrapping inside the card; every other key is still swallowed.
  `editor.showsBoardCard` (observed; `card` is not) is true while a card that hangs from no shape shows (the command bar opened with nothing selected):
  host overlays on its row (the board's funnel pill) leave while it does.
  `ghosts` are shapes not on the board drawn while the card shows, over the board's as a drag's are (`Session.ghosts`, at the same opacity),
  laid out with the board's, so one bound to a shape starts at it: the connection a drag let go of,
  which the list it opened may yet finish ([connections](connections.md)); asked each frame, never hit, gone with the card (CanvasTests' `cardTests`).
- Menus from canvas buttons (the core's, generic).
  A plugin's item that runs a closure is `NSMenuItem(title:run:)` (`MenuPopUp.swift`), the target that runs it kept as the item's `representedObject` (an item
  holds its target weakly), which is the target's alone; ContextMenus', Types' (chips, the list at an arrow, a row's choice menu, the relate offer),
  Boards' fold and a mention's menu in text make theirs of it.
  `editor.popUpMenu(_:below:highlighting:)` (a canvas button's click, which is still inside its press's bookkeeping) queues one `NSMenu`, a world rect and,
  if asked for, the one item of the menu to open highlighted, so Return takes it (`@_spi(Host) menuToPopUp`, `menuItemToHighlight`, `menuDidPopUp()`,
  `editorMenuToPopUpDidChange`); `CanvasView` pops it up on the next run-loop turn at the rect's bottom-left (`menuPresenter`, the test seam,
  given the item too) as `menu.popUp(positioning: item, at:in:)`, which AppKit lays out with that item at the point and highlighted (that it highlights the
  positioned item is unchecked until seen in the app: a test sees only that the call reaches the host with the item) and a press that begins (`pointerDown`,
  a pan) or a file put in place drops it.
  CanvasTests' `PopUpMenuTests` (with a stub delegate) and CanvasUITests' `MenuPopUpTests` hold it (a menu's tracking doesn't run in an unshown window:
  the queued menu through `menuPresenter`).
  The host pops a waiting menu with the board at rest where it was headed (a reveal of a shape just made, finished at once): tracking holds the main queue,
  so a glide would stand still under the menu, and the menu hang from where its shape was.
- `CanvasEditor` is the headless brain (document, camera, tools, sessions, input, drawing).
  A session says what it is changing while it runs with the defaulted `Session.touching: Set<ShapeID>` (`[]`; Arrows' arrow handle drag answers its arrow),
  for a service that would count such a shape as it was before the drag, or not at all, until it ends:
  `editor.session` is cleared only when the press ends (`pointerUp`, after `end`), so `editor.session?.touching` still names the shapes when `end` and `cancel`
  run and for the commits they make (a conformer answers it in its extension).
  What it lends plugins generically: what a kind is called and its symbol (`registry.label(of:)`: what the kind declares, `x.label(_:systemImage:)`,
  else its placing tool's label and symbol, else its id), which every place a shape is shown by its kind reads (the panel's header, rows, a board's name,
  mentions' words, undo names, a title's pill that asks for its symbol), and the tint a shape's symbol is listed in (`editor.tint(of:)`:
  a plugin's for the shape, `registrar.shapeTints`, else its kind's; `editor.shapeTintsDidChange()` tells services, `EditorService.shapeTintsDidChange(in:)`,
  that tints changed with no commit: [plugins and kinds](plugins-and-kinds.md)); a default tool (`registrar.defaultTool`,
  else Hand) that Escape and placing return to (placing, unless the tool is locked: the tool lock, below); `registrar.outlines`,
  stroked with the hint in one pass (in the accent, or in `Outlines.color` when every plugin with full outlines names that one: the selection's,
  quieter while the canvas hasn't the keyboard), over the faint ones (`Outlines.faintShapes`) and those over a plugin's tinted groups (`Outlines.tinted`:
  its own colors, a ring a line and a gap further out, 4 view points, for each group a shape is in past the first,
  and one ring further for a shape outlined in full too; an open shape of a kind drawn as a line, `StrokedShape`, covered rather than striped;
  `Outlines` is `Equatable`, so a plugin that keeps what it hands over asks for a frame only when it changed;
  an overlay that decorates outside an outline reads `OverlayContext.tintedOutset(of:)`), culled to the view ([drawing](drawing.md)),
  each closed shape's outline standing off its edge, the same for every kind (`editor.outlineStandoff`, host SPI: `Style.outlineStandoff`, 4 view points,
  divided by the zoom so it's constant on screen; 0 outlines each shape on its own path, as the POC did, and sets the POC goldens' boards drawn so:
  an intended deviation from the POC and from tldraw, whose outlines lie on the edge, made so that no kind's accent line is drawn over a border or shadow of its
  own and every kind reads alike): its `indicatorPath` grown outward by the gap, corners concentric, and the box around several (`Outlines.rects`) the same,
  so it holds their rings, while an open outline (an arrow's, a line's: its kept geometry isn't closed) has no inside and is stroked on its own path.
  A rect or a rounded rect, which every box kind's `indicatorPath` is, is added grown directly,
  a rounded rect of radius plus gap (a plain rect's corners are the gap's radius), costing what the plain outline did:
  the path is read in two passes over its end points with nothing made (`RoundedBox.of`: its straight edges lie on the sides of the box,
  the kept geometry's bounds, and leave the same room at both ends, which is the corner radius, whatever the corners' curves are made of);
  any other closed outline is grown by path arithmetic (`CGPath.grownOutward(by:isClosed:)`, far dearer than a rounded rect,
  and not kept from one frame to the next; debug builds' `outlinesGrownByArithmetic` counts them, and a test holds the shipped kinds to none).
  A plugin that decorates along an outline reads `editor.outlineGap` and `editor.outlinePath(of:)`, never the number (Validation's ring, Ports' targets).
  Zoomed out each shape's outline is its skeleton's, with no standoff (its kind's `CustomSkeletonOutline`, else its kept geometry's; the shape being edited,
  drawn in full, keeps its own, stood off; a shape a few pixels across its bounds), a rect filled as a ring with square corners on the frame,
  since ⌘A there outlines every shape in view and stroking costs far more; read-only shapes (`registrar.readOnlyShapes { record in … }`, `registry.isReadOnly`,
  the rules' alone, over one record; `registry.isReadOnly(_:in:)`, the rules and the containers on a shape's board, is internal, blind to a read-only board,
  so what goes by a shape asks `editor.isReadOnly` (the board shown), `editor.isReadOnly(inFile:)` (any board; `editor.isReadOnly(_:in:)`,
  a record on the board `holding` it, is its shape part alone, for many shapes of one board), `transaction.isReadOnly(_:)` or `BoardReading.isReadOnly(_:)`:
  a shape in a read-only container, at any depth, is read-only too, and changes not at all, its own lock included, while nothing joins or leaves the container;
  a board whose owner is read-only is read-only, and so is every board under it (`editor.isReadOnly(board:)`, `registry.isReadOnly(board:in:)` internal,
  climbing owners to the root: a locked subboard, one in a locked frame), its shapes as a read-only container's are, and nothing goes on it:
  `editor.isBoardReadOnly`, the board shown's, with `editor.readOnlyStart`, where its path turns read-only (`registry.readOnlyStart(ofPathTo:in:)`, one climb,
  so the path's crumbs are told in O(depth), not its square), set from the editor's init (one opened on such a board is read-only at once,
  a placing default tool giving way to the Hand) and as each switch and commit leaves the file (a lock above it can come in `transact(on:)`,
  or a file put in place), each only when it changes, so a view dimming what can't be done there redraws only then,
  a tool left only once the board is shown and heard; a transaction there (`transaction.isBoardReadOnly`, the editor's for its board;
  `transaction(on:)`'s over another board worked out climbing owners as the transaction leaves them, which `move(_:to:)`'s owner check, `holdsOwner`,
  asks too) drops an insert and notes the board's owner in `refusedShapes`, `place` puts nothing down and says so (`refuseChanges(to: [owner])`;
  `place(_:around:)`, all or nothing, hears the shapes it would hold refused, which shake there), and a tool that places shapes (a kind's,
  `registry.placingTools`) isn't enabled (`editor.isToolEnabled(_:)`: `setTool` doesn't take it,
  `switchTool` is the core's own for the default tool coming back as another board is shown,
  then left for the default or the Hand once the board is known read-only, as one in use is when the board becomes read-only); a transaction doesn't change,
  restack, `translate` or delete a shape that was in the document before it and is read-only, unless the change leaves it no longer read-only,
  nor delete one whose board, or a board under it, holds a read-only shape, and what a deletion does to keep the board whole still goes through:
  its `willDelete` handlers' changes (a read-only dependent goes with its shape; on any board of the file, `transaction.update(_:on:_:)`,
  in the delete's own step: [boards in a file](boards-in-a-file.md); a shape deleted on a board not shown, `transaction.delete(_:on:)`,
  runs the same handlers there, once per shape however the boards cross, through the lock in a handler and refused otherwise;
  the owner of the transaction's board and of each board above it is kept whoever asks, and a handler that changes the board shown changes its stack as any
  commit does) and letting go of a deleted shape (`ShapeReferencing`); a rule reads only the record; `TranslatingSession` leaves them out of what moves,
  `beginEditing` refuses them, and services hear each refusal once it's done, `EditorService.didRefuseChanges`, a drag's once past the drag threshold);
  drawing offsets (`editor.setDrawingOffset(_:for:)`, view points: the shape and its outlines draw there, overlays that decorate it (adornments,
  its handles and dots, the validation outline) follow with `context.worldDrawingOffset(of:)`
  (and may grow the rect they cull by with `context.worldDrawingReach`,
  the farthest any shape is drawn from where it is, as adornments do), and nothing else moves: hit testing, the minimap; and the core's glide,
  `editor.glide(_:)`, shapes that just moved, by deltas in world units, eased there from where they were drawn over 250 ms, a little past and back,
  `Style.glideDuration` and `glideOvershoot`, on `editor.scheduler`, ended where it is by a new press, a session starting, a commit that touches the shape,
  or another board shown); skeletons (`docs/plugin-system.md`, "Skeletons": `editor.drawsSkeletons`, the camera's zoom under `skeletonZoom`, host SPI,
  35% by `Style.skeletonZoom`, 0 drawing every shape in full at every zoom and above 1 skeletons at 100%, for tests; `editor.drawsSkeleton(of:)`,
  false for the shape being edited, drawn in full under its editing view; `OverlayContext.drawsSkeletons` and `drawsSkeleton(of:)`, decided once a frame;
  what overlays and hit testing that mirror what a shape shows go by, never a shape's geometry,
  which isn't told the level (`ShapeContext` has no `drawsSkeletons`), so hit testing, the marquee, arrows' ends,
  snapping and the minimap go by each shape as they always did; `EditorService.drawsSkeletonsDidChange(in:)`, only when the level changes: a zoom across it,
  the host moving it across the zoom, a board shown at the other level, after `boardDidChange`, never editing; a kind's `CustomSkeleton`, found once,
  `registry.customSkeletons` (and `CustomSkeletonOutline`, `registry.skeletonOutlines`), else the default, `RenderContext.drawSkeleton(of:color:)`,
  its kept geometry closed filled or open stroked a view point wide, in one gray, by `Silhouettes.form`'s rule for shapes a few device pixels across (under one,
  the whole device pixel its middle is in); `fillSkeletonText(_:)`, any `Sequence<CGRect>` of greeked-text bars in one translucent fill;
  `SkeletonText.columns(of:)`, how long text is greeked, in columns as a terminal counts them (2 for a CJK character or an emoji, 0 for a combining mark,
  a variation selector, a skin tone or a zero-width joiner, nothing for a scalar a joiner joins to the one before, else 1; one pass over its UTF-8),
  which every kind's bars go by); the text selected in the editing view (`editor.editingSelectedText`, while a shape is edited: the host's,
  host API `CanvasEditorDelegate.editorEditingSelectedText`, which `CanvasView` answers from an editing view that's text,
  each attachment in it that adopts `ReadsAsText` (a core protocol, `var readsAs: String`:
  a mention's pill) as what it reads as and any other attachment dropped, `NSAttributedString.readingAttachments(in:)`; nil headless):
  what Find's ⌘F seeds its query with; reads of `document` and `file` that observe nothing (`editor.withoutObservingDocument { … }`:
  for a service reading the file for a view that is drawn again by something else it observes, as Mentions' quote of a mentioner's text,
  which a Connections row shows and draws again as its list's answer says; never keep what it reads,
  since a copy of the file kept past a commit makes the next commit copy the tables it writes:
  a board's shapes and the table of which board each is on are kept in pieces, so that is the pieces it writes, but the file's other tables are copied whole);
  commands (`registrar.command`, `editor.perform`, below: what menu items run, Edit › Delete and Edit › Select All from `CanvasView` and Edit › Cut,
  Copy and Paste from `BoardWindowController`, the commands that answer them, and Edit › Undo and Redo from `BoardWindow`, the core's `.undo` and `.redo`,
  which answer those; every command a plugin places in the menu bar through the controller's one action wherever the keyboard is,
  but in text for one that runs `.whenIdle`; View › Zoom In, Zoom Out, Actual Size and Zoom to Fit, the core's own, placed in View (`ViewMenu.Zoom`,
  the core's section): `.zoomIn` and `.zoomOut` (the next of `Camera.zoomStops`, 10, 25, 50, 100, 200, 400 and 800%, past where the camera's headed,
  around the middle of what shows of the board, `unobscuredViewport`'s, dimmed at the last), `.zoomToActualSize` (dimmed at 100%) and `.zoomToFit` (every shape
  and what is on the board's floor, `editor.boardBounds`,
  with a first visit's inset, `CanvasEditor.firstVisitInset`, host API, which a picture of a board fits with too, as close as the zoom goes;
  dimmed on an empty board), each eased over 320 ms, tldraw's, as every eased camera move is (`animateCamera`:
  each edge of the world rect the view shows in a straight line, tldraw's `_animateViewport`, so the point a zoom is around stays put on every frame;
  CanvasTests' `cameraTests` and ZoomTests hold it frame by frame) (Zoom to Fit pressed again goes back: below), and Selection's `.zoomToSelection` after them;
  the core's paging commands, which have no menu item (a key a menu names that no ⌘ is held with would take it from text,
  where it moves the caret) and Keyboard's keys: `.pageUp` and `.pageDown` (⇞ ⇟, a page, `editor.pan(_:far:)`) and `.scrollToStart` and `.scrollToEnd` (↖ ↘,
  "Start of Board" and "End of Board": `boardBounds`' top left, or bottom right, half a fit's inset in from the view's clear part at the zoom it has,
  centered along a way they fit, eased as the zooms are; while the board has shapes); `editor.pan(_ direction: PanDirection, far:)` (public, with `canPan`,
  the view having a size) moves the view as the Hand would, `Style.panStep` (50) view points, or a page (`Style.panPage`, 0.8 of the clear part along that way),
  eased out over `Style.panDuration` (160 ms) from `cameraTarget`, so a held key's repeats glide on (`animateCamera(to:duration:easing:)`, internal,
  takes the curve; Selection's arrows with nothing selected run it); `editor.placeAtKeyboard()` (public) puts the current placing tool's shape down without the
  pointer (`registry.placement(forTool:)`, its own placement), centered on the pointer while `isPointerOverCanvas`, else on the middle of `unobscuredViewport`,
  as `place(_:at:)` with no press (settled, the default tool back unless locked, an editing placement's shape edited),
  false and nothing done for a tool that places nothing, a session, a shape edited, or no view and no pointer: the core knows no key,
  and Selection's Return asks it; Insert (`CanvasEditor+Inserting.swift`): every tool that places a shape has its item in the core's Insert menu
  (`ShapeRegistrar.tool(placing:)` declares `CanvasCommand.insert(tool)`, titled as the tool, in `InsertMenu.Shapes`, `.whenIdle`, enabled while `canInsert`:
  a placing tool the board shown takes, `isToolEnabled`, with no shapes waiting to be placed, `isPlacingLater`, which putting one down would let go,
  so ⇧↩ then goes on to Return, which puts them down), which runs `editor.insert(tool, beside: subject.shapes)` (public):
  the tool's placement put down without the pointer and with no tool picked, in the frame the insertion spot gives
  (`registrar.insertionSpot { editor, size, beside in CGRect? }`, `CorePoints.InsertionSpots`, at most one claim, the report's `insertion spot`: Draw's,
  [placing](placing.md)), else centered in `unobscuredViewport` (`editor.insertionFrame(of:beside:)`, public,
  for a plugin that puts its own shape down where Insert would: rows taken out into a new table);
  beside exactly one shape made as its kind says (`x.madeBeside { made, neighbor in … }`, `CorePoints.MadeBeside`, one a kind,
  the report's `made beside → kind`: StickyNotes' copies the color); a shape being edited stops being edited once the spot is known (a note's ⇧↩:
  beside a note left empty, which ending its edit takes away, is where it was); then by `place(_:in:)` in an undo group named as the tool's placing ("Add
  Note"), which what's typed into an edited shape joins; false, nothing done, for a tool that places nothing, a board that takes nothing, shapes waiting,
  a press, or no spot and no view (the command, `.whenIdle`, never runs mid-edit).
  Asked for at a point (`CommandSubject.point`, a right-click's: New, [context menus](context-menus.md)), the command puts it there instead
  (`editor.insert(_ tool:, at:)`, public): centered on the point as a click with the tool is, whatever the insertion spot, the selection or `madeBeside` say,
  and in the container the point is in, the innermost it fits in, nudged off its edge (`ContainerRule.kept(_:in:)`):
  judged by area as a drop is, a note made by a click near a frame's corner would be put out of the frame that was clicked.
  What says how small it can be (`Placement.minimumSize`: a frame, a database) is made smaller to lie clear of the innermost's edge:
  a frame made in a database of its own size would cover it, and be beside it rather than in it.
  The one insertion spot is `editor.insert(_ placement:, named:, beside:)` (public, returns the new shape's id; nil, nothing done, for shapes waiting,
  a press under way, nowhere to put it, or a board or container that takes nothing: `place(_:in:)` now returns the id too),
  which `insert(tool, beside:)` calls under "Add (tool's label)".
  Insert beside (`CanvasCommand.insertBeside`, the core's, first in Insert, `.whenIdle`, `runs` `editor.insertBeside(shapes)`):
  the placing tool of the one kind the shapes are (`registry.placingTool(for:)`, the first tool that places it),
  if the file has it on and the board takes it (`canInsert`: a kind of a kit that is off here is passed over),
  else what the kind gives without a tool (`placedWithoutTool`, [plugins and kinds](plugins-and-kinds.md), unless only programs make it;
  `toolBeside` answers nil for it),
  else the tool a plugin claimed (`registrar.insertsBesideByDefault(tool)`, `CorePoints.InsertBesideByDefault`, at most one claim, which must place a shape,
  the report's `insert beside by default tool`: StickyNotes' Note, so nothing selected, an arrow, which no tool places, or mixed kinds still make a note); nil,
  and the command dimmed and its key passing, with neither.
  Insert inside (`CanvasCommand.insertInside`, the core's, after it, `.whenIdle`, `editor.insertInside(shapes)`): the claimed tool's shape, a note,
  first in the container the shapes all are, or are in, that keeps a line ([containers](containers.md)); dimmed, its key passing, for any others.
  It is `insert(tool, at: LineSpot(in: container))`, which puts a tool's shape at any place of a line, as `insert(tool, at: point)` does at a point.
  Titled for what it will do (`insertInsideTitle(_:)`: "New Note in Inbox", "New Shape Inside" where there is none).
  A plugin that makes shapes that belong together, and has no region of its own for them, puts one round them with the tool a plugin claimed
  (`registrar.enclosesByDefault(tool)`, `CorePoints.EncloseByDefault`, at most one claim, which must place a kind that holds shapes,
  the report's `enclose by default tool`: Frames' Frame; read with `registry.enclosesByDefault` and `placement(forTool:)`,
  put down by `editor.place(_:around:)`), naming no other plugin's kind: the engineering kit's Create States does.
  Its menu item is titled for what it will make (`editor.insertBesideTitle(_:)`, its `menuTitle`: "New Table Beside", "New Note" with nothing selected,
  "New Shape Beside" with no tool).
  A key for it is Keyboard's (⇧↩, as it binds ⌘Z), so it is on the canvas in every file, and a note's own ⇧↩ in its words is NoteHops';
  CanvasTests' `insertTests` hold insert over cards and discs with a spot and a selection of the test's own, and at a point
  (centered, edited, in a container and by its corner, refused by one that takes nothing), and `insertBesideTests` the command (one kind,
  mixed kinds, nothing selected, no claim, `madeBeside`, a kit switched off, waiting for idle, the placement insert's id and step name, the claim's refusals);
  a command's rule and moment enable its menu item, and its keys, through `editor.canPerform`); `editor.zoomPercentage` (the zoom where the camera's headed,
  in whole percent, set only when it changes: what the canvas shows above the minimap while it changes, `ZoomIndicator` ([drawing](drawing.md));
  the app has no zoom menu, since pinching and ⌘-scrolling are how it zooms); `editor.unobscuredViewport` (the view less what the host's chrome covers along its
  edges, `coveredEdges`, host API, a `CoveredEdges`: the window's title bar's row along the top and its sidebar and inspector along the sides while they show,
  over a canvas that fills the window, so that showing or hiding one moves nothing on the board; and, under the top's,
  what the host covers of its top on the board shown, `coveredTop`, host API: the path's pill inside a subboard,
  which a board's window tells it from the views plugins gave over the canvas, `registry.hostCoveredTop(on:)`: [host slots](host-slots.md);
  at least a point either way, however much is covered; `editor.hostViewsReach` is that last alone, from the top of the clear part,
  where a view over the canvas that the host places in it goes to stay clear of the others: Jump To's palette), what a fit fits shapes into (a first visit,
  Zoom to Fit, Selection's `reveal`, `canvas draw`'s `--reveal` and its `view`); what the root board is called (`editor.rootName`: the file's name,
  which only the host knows, so a board's window says it as it titles itself, `editor.nameRoot(_:)`, host API; empty until then, and headless;
  observed apart from `document` and set only when it changes, so what shows it redraws on a rename and never on a commit; the editor's, not the file's,
  so `replaceFile` keeps it; every other board is named by the shape that owns it, which is a plugin's to read, Boards' `editor.name(of:)`: [boards](boards.md);
  CanvasTests' EditorTests hold it); the secondary click's menu (`registrar.menuForSecondaryClick`) and the selection's,
  with no click (`registrar.menuForSelection`, host API `editor.menuForSelection(omitting:)`: the commands to leave out, for a menu bar's Shape menu;
  [context menus](context-menus.md)); key strokes (`registrar.keyStrokes`, which Keyboard claims) and their releases (`registrar.keyReleases`, Keyboard's too:
  host API `editor.keyUp`, from `CanvasView.keyUp`, and `keysReleased()`, every key, as the canvas loses the keyboard or its window stops being key or a menu
  begins tracking, where no release would reach it; a key let go with ⌘ held, which NSApplication keeps from the window,
  reaches the canvas through a local monitor); the hand held (`editor.isHandHeld`, Space's: a press pans as the Hand's does, whatever the tool,
  which stays the tool, since `setTool` resets arrow targeting, with the open and closed hand, no hover meanwhile, a pan under way going on to its release;
  held during another press, it waits for that press, whose cursor stays, and at its release the tool hears the pointer leave) and the middle button's pan (host
  API `editor.panPointerDown`, from `CanvasView.otherMouseDown`, the same pan, editing going on; its drags and release through `pointerDragged` and `pointerUp`;
  released over a view the canvas hosts, the pointer leaves the canvas there, as a left press's does;
  a left press during it ends it and is the press from then on); the translation adjuster (`registrar.translationAdjuster { editor, start in … }`,
  which Snapping claims: where a `TranslatingSession` puts what it moves, a `TranslationAdjuster` made as the drag begins, given what moves,
  read-only shapes left out, and the press, and asked on each drag event, and again with the same pointer when held keys change, how far to move them,
  and told the axis ⇧ keeps the drag to, if it does (`TranslationAxis`: the one the pointer has come further along since the press, tldraw's;
  what moves stays where it began across it, whatever the adjuster says, and ⇧ pressed or let go mid-drag takes effect at once, adjuster or not);
  an axis it gives back as it came moves exactly as with none, the POC's `pointer.world − grabOffset`,
  and one it changes moves each box by exactly what it says from where it began; it draws with the session);
  the translation taker (`registrar.translationTaker { editor, start in … }`, which Moving claims: which shape takes what a `TranslatingSession` moves, let go
  over it, a `TranslationTaker` made as the adjuster is, but never for a placement, whose shapes are new;
  past the drag threshold each event asks it for that shape before it asks the adjuster, and with one the shape is lit, `editor.dropTargetID`,
  what moves follows the pointer, the hint is down, and the adjuster is neither asked nor drawn;
  the light is drawn last of all in the world, over what's dragged (`Style.dropTargetWidth`, `dropTargetFillOpacity`);
  the release puts what moved back where it was and then has the taker put it in, `put(into:in:)`, in the press's step, so undo is of the whole drag,
  and one that puts nothing leaves it back, gliding, `endWasRefused`, and no step;
  `editor.refusesDrop` says the opposite, that what's dragged would go back (a locked frame under it, [containers](containers.md)),
  and goes as the session ends;
  a commit that changes the lit shape, or an agent's, which may be to what is dragged, has the taker asked again there and then, the pointer still
  (it may have been locked, or moved off),
  so what is let go always goes by the light;
  `dropTargetID` stays set through the commits of the release, so a service hearing them knows nothing is laid down, and is nil once the session is over,
  however it ends;
  the report's `translation taker`, one claim; CanvasTests' TranslationTakerTests);
  the translation maker (`registrar.translationMaker { editor, start in … }`, which Scheduling claims: what is made of what's dragged, let go where nothing
  takes it, a block on a day's empty hours; a `TranslationMaker`, asked `makes(for:in:)` after the taker has said nothing is there,
  and while it would, `editor.makesOnDrop`, it draws, the hint is down and the adjuster is neither asked nor drawn;
  the release puts what moved back and then has it `make(in:)`, as a taker's, one that makes nothing leaving it back, gliding;
  the report's `translation maker`, one claim; CanvasTests' `translationMakerTests`);
  the pointer of the press under way, till the step it makes has closed, `editor.pressPointer`, nil otherwise: how a service that hears a commit tells what
  a pointer drags, and where it is, from what a key, a command or an agent moved;
  the resize adjuster (`registrar.resizeAdjuster { editor, start in … }`, which Snapping claims too, `ResizeAdjusting.swift`:
  what box a drag that resizes a shape gives it; the core runs no resize, so the plugin that does, Selection's handles, asks for one as the drag begins,
  `editor.resizeAdjuster(for: ResizeStart(id:box:minimum:room:))`, and on each event, and again when held keys change,
  asks `adjust(_:scaling:for:in:)` given the box the pointer gives and how the drag scales it, `ResizeScaling` (the anchor that stays put, which ways change,
  whether in proportion), so Snapping and Selection never know each other; the report's `resize adjuster`, one claim;
  CanvasTests' TranslationAdjusterTests hold the claim); `Tool.cancel`; `EditorService.documentDidChange` (with each commit's `ChangeSet`:
  `edited` is what it added or changed other than by moving, worked out for nothing on a drag, `onlyMoves` whether it did nothing but move shapes on its board,
  `before(_:)` a shape's record as the commit found it, wherever it was (a shape moved onto the board is found as it was on the other;
  nil for one the commit brought into the file), for a service that acts on a change of one value (a lock opened) with no copy of it;
  its `replacedDocument` tells `replaceDocument`, a board read again from disk, from an edit, and `restoredStep` an undo or redo) and `didPlace`;
  `boardWillChange` and `boardDidChange` ([showing a board](boards-in-a-file.md#showing-a-board); a commit and a board shown are delivered, below, then settle:
  `documentDidSettle`, `boardDidSettle`); `Session.hidesOutlines`, `draw(in:)`, `ghosts` (records not on the board the drag shows under the pointer,
  each under an id of its own: drawn opaque at `Style.ghostOpacity`, 1, as one layer, after the shapes waiting to be placed and before the overlays,
  laid out in a context of their own, `shapes.layingOut(with:)` over them, and bare, since no overlay is handed them: LineRows' rows dragged,
  as a card of their own) and `scrollsAtEdges` (tldraw's edge scrolling, `EdgeScrolling.swift`: once the pointer is past the drag threshold from the press,
  within 8 view points of an edge or past it for 200 ms, the camera pans that way a 16 ms frame at a time, eased in over 200 ms,
  up to 25 view points a 60 Hz frame at the edge and past it, 0.612 of that along a side of the view under 1,000 points;
  and the session hears a drag where the pointer is on every camera change, a scroll or pinch mid-drag too, without the velocity being sampled;
  `TranslatingSession`, a placement's, the marquee and a port's connection ask, the Hand and a handle's drag don't; unlike tldraw's,
  every edge scrolls within its 8 points, since a Mac's pointer goes past any window edge).
  `CanvasView` (CanvasUI) only turns NSEvents into editor calls and hosts the editing view, the minimap and the zoom above it.
  Plugins can't import CanvasUI.
  A tool may let a press pass as though it never came (`Tool.ignoresPress`, asked first of every press: the camera goes on moving, editing goes on,
  no session starts), for the rest of a click it has already acted on.
- A rehearsal of an editor (the core's, generic; `CanvasEditor+Rehearsal.swift`, `StoppedScheduler` in `Scheduler.swift`):
  `editor.rehearsal()` is another editor over the same file (`file`, a value, so nothing it commits reaches the first),
  showing the same board through the same view (its size, what the host covers, the camera where it is headed, and the view values kept of it,
  a table's folds among them: a push measured on the copy is the one the person would see) with the root named alike, on a `StoppedScheduler`,
  a clock that never moves and runs nothing it is handed, so every service that waits on `editor.scheduler` (a rule check, a field fill, a sync,
  a retry) never acts and no model is asked.
  Draw's `Rehearsal` draws scripts on one for `canvas rehearse` ([command line](command-line.md#rehearse)).
  A rehearsal tells its services whose it is (`EditorService.rehearsalDidBegin(from:in:)`, by default nothing:
  a service that keeps answers a stopped clock would never fetch, as Constraints' standing queries', reads the source's).
  A rehearsal remembers the editor and the file it was made from (`rehearsed`), and `editor.adopt(_:named:byAgent:)` takes in everything it committed as one
  commit and one undo step ([undo](undo.md)): `canvas apply` draws a whole document on one and takes it in so ([drawings](drawings.md)).
  CanvasTests' `rehearsalTests` and `adoptTests` hold it.
- `editor.answersAtOnce` (the core's; `Scheduler.firesTimers`, true by default, false only for a `StoppedScheduler`):
  true in an editor where nothing that would be done later ever happens: a rehearsal's, Draw's measure scratch editor and `BoardPicture`'s (a picture is drawn
  once, and the previews its cards show are built by drawing again, so nothing waits for its clock; `BoardPicture.answersAtOnce` says so).
  A service that answers later in a window (after a rest, off the main actor, a retry) answers when asked there.
  False for a window's editor and for a test's `ManualScheduler`, which fires when it is run.
  CanvasTests' `rehearsalTests` hold it; the measure's scratch editor has no test of its own.
- What a step does as its body finishes (the core's; `CanvasEditor.transact`, `transact(on:)`): before the commit, while the transaction is still open,
  `transaction.makeRoom()` runs (not while a file is put in place), so a shape of a kind that makes room as it grows (`MakesRoomAsItGrows`) and grew at rest
  pushes what's below it down in the same step, under the step's own name, one Undo ([containers](containers.md), the rule).
  A body that throws skips it with everything else.
- Delivering a change to services (the core's; `CanvasEditor.beginDelivery` and `finishDelivery`, the `EditorService` doc):
  a commit (`documentDidChange`) and another board shown (`boardDidChange`) are told to every service in the order they were made (plugin order,
  a service another's `make` looks up first), each once, in two rounds.
  The editor keeps the revision each has heard (`heardRevisions`, by its place in `serviceOrder`),
  and from the moment `revision` moves a service looked up (`resolveService`: `editor.service`, a layout reading's `service(_:)`,
  a context's) takes the change in first if it hasn't yet, so whatever reads a service as services take a change in reads it as of that change,
  wherever the two are in the list (Validation's rule reading Boards' path index, a layout provider reading the service it answers from,
  a first visit's camera fit laying the board out before the switch is told); the loop then passes it by.
  What a service looked up as it was made (`madeWith`, recorded as `make` runs) takes each change in before it does,
  so a reference kept from a `make` (for a frame's sake: the rows' book's relationships and sync, the check's book, Mentions' Topology,
  Locking's fades) reads as of the change whenever its holder hears, wherever the two are in the list: no service looks another up to bring it up to date.
  A service is busy while its hook runs (`hearing`, a stack; while what it was made with takes the change in first it isn't yet,
  and one of those asking for it tells it then, so it's told once): one looked up then (by itself,
  or by what it read or told) would answer with half of what it's about to know, a mistake that tests and debug builds stop at (`assertionFailure`,
  naming it and those taking the change in; `busyRead`, host SPI in debug builds, is what a test that holds the mistake sets),
  while the app goes on with the service as it is.
  So a service that others follow tells them once it has taken the change in (`editor.onceHeard { … }`: as the hook it's called from returns,
  in the order asked, what those ask for after them, at once outside a delivery, still before the services after it hear: Topology's followers,
  the type index's and the relationship index's observers, the sync's readers of a spot, the colors' handlers, Selection's observers),
  and what asks what a change affected, reads around the file or tells the window waits for the second round: every service settles (`documentDidSettle`,
  `boardDidSettle`, nothing by default), none busy (Validation asks its rules' `affected`, the table of contents its rows' and marks', Find's index follows,
  the cards reload), then what waited for that runs (`editor.onceSettled { … }`, in the order asked, what those ask for after them, at once outside a delivery;
  `editor.onceSettled(key) { … }` once, however many ask under the key before it has run, so nobody reads a busy service to see whether one is due:
  what's told while services take a change in and must read around the file or look at what others laid out:
  the select tool's look for a button under a still pointer, after every commit and whenever `canvasButtonsDidChange()` is told;
  Adornments' look at the leads it was told of, which then has the select tool look again; the cards following what the relationships told;
  the rows' editor following its rows).
  `setNeedsDisplay()` asked during a delivery is the change's own redraw, which a commit and a board shown ask once services have settled;
  `refreshCursor()` asked then reaches the host once it's over.
  A commit that touched shapes holds the records it found (`ChangeSet.priors`, the boards as they were, each with its id,
  which share what the commit did not write, so holding them costs what the commit wrote; `before(_:)` reads a shape's record from them,
  and `board(before:)` the board it was on), asserted as its delivery begins.
  Nothing may change the file while services hear or settle, or what waited for them runs: a transaction (`transact`, `transact(on:)`), a board shown,
  a file put in place or Delete Hidden Shapes then is a precondition failure (undo's `isApplying` was the first such rule), so no commit is heard out of turn;
  a card closed because a commit took its shape (`.shapeGone`) hears `didClose` inside that commit's delivery, under the same rule.
  The other hooks (`didRefuseChanges`, `shapeTintsDidChange`, `editingDidEnd`, `toolDidChange`, `didPlace`, `drawsSkeletonsDidChange`, `boardWillChange`,
  `viewWasKept`) are told in order with no cursor.
  A lookup outside a delivery costs what it did; inside one, an array read more.
  CanvasTests' `deliveryTests` hold it (`Hearer`s that read one another: the order, a read taking the change in first and once, at any depth, a busy read named,
  switches, settling once all have heard with every read allowed, `onceHeard`'s place, `onceSettled`'s,
  a service told before its turn finding what it kept from its `make` up to date, a redraw asked mid-change being the change's own,
  and a seeded run of reads over commits and switches each heard once and in order); `reverseIndexTests` the core's `ReverseIndex` (what each shape names and
  what names each shape, kept both ways: Validation's lookups, the field check's type references, References' path sources; concrete over shape ids,
  since a generic one called from another module runs unspecialized, nothing being `@inlinable`).
- A service is its editor's (the core's; the `EditorService` doc): the editor holds it, and it may hold the editor `unowned`, as most do,
  so nothing else may keep a service past its editor.
  A task a service starts holds it weakly and across no `await`: it checks it between them (`self != nil`, then `self?.…`),
  since a `guard let self` holds it across every wait after it, and it waits for what it handed off in no method of its own,
  since a call holds its `self` until it returns.
  While a call waits, then, its service is there past its editor, and so are the service's own timers, whose `[weak self]` still finds it:
  the wait is put in a closure that holds the editor weakly and the service not at all (`ReachState.asking`),
  or each timer asks whether the editor is still there (`FormulaLooking.editorIfOpen`).
  A `@Sendable` closure handed to what works off the main actor (a model's `events`) is `@MainActor` itself, `{ @MainActor [weak self] event in self?.… }`:
  one that says `await self?.…` takes hold of the service on another thread, then waits for the main one, where the editor can go meanwhile.
  A view can be there for a moment after its window closed (AppKit's autorelease pool has it), its waiting tasks with it, so what it reads its shape through
  holds the editor weakly (`EditContext`, a full page's `FileSurface` and `RunSurface`), and it holds none of the editor's services strongly.
  Kept past its editor, a service reads the editor gone, as References' batch did while what Topology takes of its answers was worked out (ReferencesTests'
  ClosingTests, [references](references.md)).
  What a service keeps from one call to the next holds the editor `unowned` too, or is let go of before the window closes, as an open card is.
  Held strongly, the two keep each other once the window has closed, and the editor goes in the middle of the service's own call, as that lets go of it:
  Highlights' last scene did, and crashed as the next frame began ([highlights](highlights.md)).
- The tool lock, Zoom to Fit back, and whether the pointer is over the canvas (the core's, generic).
  `editor.isToolLocked` (public, observed; Keyboard's Q toggles it, tldraw's `toggle-tool-lock`) is a flag no tool, board or placement changes: while it's on,
  the four place paths (`place(_:at:)` and `place(_:in:)` through `put`, `place(_:around:)` and `place(_:taking:)`) skip `setTool(registry.defaultTool)` after
  putting a shape down (services still hear `didPlace`, an editing placement's shape is still edited,
  a read-only board or container still refuses and leaves the tool), so the next press with the kept tool puts another down; `cancel()` (Escape,
  ⌘.) leaves the tool for the default tool as ever and the lock stays on for the next tool (tldraw's).
  The toolbar shows it ([keyboard](keyboard.md)).
  CanvasTests' `toolLockTests` hold it (a disc tool and a card tool that edits, each press its own step, off again sending the tool back,
  Escape in every state including the press that follows the pointer, every place path including a corral around shapes and a pocket taking them onto its board,
  observed, surviving a board switch and a click with the Hand).
  `.zoomToFit` remembers the camera it left (`editor.cameraBeforeFit`: the camera it was headed for before, `cameraTarget`, and the fit's camera):
  pressed again while `cameraTarget` is still that fit's camera (the fit has landed, or the eased camera is still headed for it,
  so two presses in a row go back at once, easing from wherever the camera is) it eases back to the camera before and forgets it,
  and the press after fits again; the camera before is remembered only when it isn't already at the fit,
  and any other camera change leaves `cameraTarget` elsewhere so the memory no longer applies (a pan, a zoom command,
  a pan that stopped the animation on the way; the next fit replaces it), a fit worked out now must be the one remembered (the view resized,
  the inspector shown, or the board's shapes changed since: it fits again, and remembers the camera it leaves), and `show` clears it,
  so after another board is shown a fit that finds the camera where it left it has nothing to go back to.
  ZoomTests hold it.
  `editor.drawnShapes` (host SPI, not observed; nil by default) limits what's drawn to some of the board shown's shapes, through `paintOrder(in:)`,
  which drawing and every overlay go by: a picture of a selection drawn from the whole file (`BoardPicture(file:registry:board:showing:)`, Copy as Image),
  the rest of the file there to read.
  `editor.isPointerOverCanvas` (public, not observed) is whether the pointer is over the canvas itself,
  so `pointerWorldLocation` is where the person is pointing: the host's calls set it (`pointerMoved`, `pointerDown`,
  `panPointerDown` and `pointerLocated(at:)` say yes, `pointerExited()` no, whatever the tool or session;
  where the editing view or a card goes from under a still pointer, `CanvasView` says yes with `pointerLocated`), false until it has been seen there;
  Clipboard's Paste at Pointer reads it ([clipboard](clipboard.md)); InputTests hold it.
  `editor.modifiersHeld` (public, observed, set only when it changes) is the keys held as the host last heard them, whoever has the keyboard:
  the canvas's `flagsChanged` (`modifiersChanged(held:)`, which the tool and a session hear too),
  a change anywhere in its window (`modifiersChangedInWindow(held:)`, host SPI, from `CanvasView`'s local monitor for `flagsChanged`,
  on while the canvas is in a window, its body `modifiersChangedInWindow(_ event:)`, which tests call; none as the window stops being key),
  and every pointer event's own; let go at once, where `effectiveModifiers` keeps a released key 150 ms for a drag;
  what Neighbors' lights follow ([neighbors](neighbors.md)); CanvasTests' InputTests and CanvasUITests' Pointer suite hold it.
  `editor.hasKeyboard` (public, not observed) is whether the canvas view has the keyboard:
  `CanvasView` says so as it becomes and resigns first responder (`keyboardDidChange(hasKeyboard:)`, host SPI, a frame asked for on a change),
  true for an editor with no view; Selection outlines the selection in a secondary color without it ([selection](selection.md)).
  `editor.isOnScreen` (public, not observed) is whether any of the canvas can be seen: false while a page covers the board ([full page](full-page.md)),
  and while its window is wholly behind others, minimized, hidden
  or in another space, and while the screen is off.
  Each read asks the host (`editor.onScreen`, host SPI), as `CanvasView` answers from its window's occlusion state:
  a window opened behind others is told of by no notice, so nothing kept would say so; true with no view.
  Services hear when it may have changed (`onScreenDidChange()`, host SPI, `EditorService.onScreenDidChange(in:)`),
  so what is shown once waits for the person to look.
  A test sets it with CanvasTesting's `editor.setOnScreen(_:)`.
  `editor.isTyping` (public, not observed) is whether the keys the person types go into a text of this window: a shape being edited, or any field
  (the panel's, Find's), while the window has the keys, as `CanvasView` answers it (`editor.typing`, host SPI);
  false for a text left open in a window behind another app's.
  What moves the view unasked goes by it ([highlights](highlights.md)).
  With no view, whether a shape is being edited.
  CanvasUITests' Pointer suite holds it.
  `editor.fileURL` (public, observed) is where the editor's file is on disk: nil for a board not saved anywhere, while an earlier version of it is browsed,
  and in an editor no host told (a picture, a rehearsal, a test).
  `BoardDocument` says it (`editor.fileLocationDidChange(to:)`, host SPI) as NSDocument sets `fileURL`: a first save, Save As, a move or rename,
  and an open, where the file is put in place (`replaceFile`) before the editor knows where it came from.
  Services hear a change, and only a change (`EditorService.fileLocationDidChange(in:)`): one that keeps something beside the file reads `fileURL`
  as it's made and again there, and writes in answer a turn later.
  CanvasTests' "The file's location" and CompositionTests' board documents hold it.
- Files dragged from the Finder onto the canvas are a plugin's to take (`registrar.fileDrop`, `Canvas/Plugins/FileDrops.swift`; the core knows nothing
  of files).
  An offer is asked with the files and the world point at every move of the drag and again at the release, so it reads no contents and changes nothing;
  the first in plugin order that answers is the one, a kit's gone while the kit is off.
  One that reads them anyway, to say what they'd become, keeps what it read for one drag (`editor.fileDrag`): the next may find other files at those paths.
  It says what the canvas writes by the pointer (`caption`, drawn by the core), what lights (`shape`, `part`: the hint), the step's name and what does it.
  Let go, what was being edited ends first and the offer is asked again, for the shape it named may have gone with it (a new note left empty).
  `perform` runs in one group, so everything it commits is one undo step.
  Nothing is asked on a read-only board, under a page, or during a press, and a read-only shape takes nothing.
  `CanvasView` reads the file URLs off the drag's pasteboard and calls the editor (host SPI: `filesDragged(_:to:)`, `filesDragEnded()`, `dropFiles(_:at:)`);
  the keyboard comes to the canvas before the drop is done, so what it does may take it on (editing what it made).
  The drag is the pointer's way only: a plugin that offers one gives keys another (pasting copied files, `pasteReading`, or a command).
  CanvasTests' "Files dragged in" and CanvasUITests' "Files dragged onto the view" hold it.
- A view kept while the view settles (the core's, generic; `CanvasEditor+Camera.swift`, `KeptView`):
  the inspector comes in over the canvas as a shape is selected, covering its trailing edge,
  so for `Style.viewSettle` (600 ms) after the camera was asked to show something, a change of the view's clear part keeps it shown:
  its size (`viewportDidResize`), or what the host covers of it (`coveredEdges`, whose change also tells the host, `editorCoveredEdgesDidChange`,
  and lets go of a card it covers), the move then eased over `Style.coveredEdgesDuration` (200 ms, as long as a pane takes to come in),
  so the board moves with the pane, and made at once where a pane is only resized, which follows the drag (`CoveredEdges.hasSameSides`);
  a sidebar shown or hidden later, the time being up, moves nothing.
  `editor.animateCamera(toFit:inset:maxZoom:duration:)` (public: Selection's `reveal` and `revealIfOffscreen`) fits its rect again into what is clear then
  (`unobscuredViewport`), once the view leaves part of it out (a view wider again, the inspector sliding back out, moves nothing),
  easing there over `Style.keptViewDuration` while the camera's move is under way, at once after; `editor.keepInViewWhileSettling(_:)` (public;
  Selection's `select`, for the selection as it changes) keeps what of the rect is in view (all of it, or the part the clear view shows of one cut by its edge;
  nothing for one with none in view) and pans by as little as brings that back once the view leaves part of it out,
  `Style.keepInViewMargin` in from the edges (its top-left corner kept for a rect too big; the shift is editing's `keepInView`'s,
  `CanvasEditor.shift(bringing:into:)`), never while a press is under way (a drag under way is never panned under).
  Either is let go once anything else moves the camera (`cameraTarget` no longer where it was left), another board is shown or its time is up,
  and each replaces what was kept, so a caller selects before it reveals (the table of contents, `goTo`); each move it makes is told to services,
  from and to (`EditorService.viewWasKept(from:to:in:)`), the move being no one's: Selection's Back follows it.
  The time is the scheduler's clock (`Scheduler.now`: `TaskScheduler`'s since it was made, a `ManualScheduler`'s as a test moves it),
  so no timer is left pending.
  CanvasTests' `cameraTests` hold it (a fit narrowed mid-move and just after, a camera moved since, its time up; a rect kept and brought back,
  not when it wasn't all in view, the camera moved, a press under way, a fit replacing it);
  SelectionTests' `goToTests` the selection kept and a reveal fitted again; CompositionTests' `inspectorTests` a note by the canvas's right edge as the real
  inspector slides in.
- Painted below an anchor (U1): a `PaintOrderAnchored` kind may say a shape paints just below its anchor rather than above (`paintsBelowAnchor`,
  false by default; the erased anchor is a `PaintAnchor`, its shape and which side): the paint list puts it before its anchor;
  a commit that only adds one (its anchor a plain shape of the list or added with it) splices it in before the anchor,
  shifting the arrays and dropping the grid for the next search to make again, never building the list (every key added to a big board would otherwise cost the
  board); a missing or anchored anchor builds it.
  A change of a shape's container builds it too, where anchored shapes exist (an anchor may follow containment, as a key's does).
  CanvasTests' `Underlay` fixture (`UnderlaysPlugin`) holds the order and the kept list.
  Arrows bound to rows use it ([arrows](arrows.md)).
  One may be painted behind the board's shapes instead, its anchor unasked (`paintsBehind`, nil by default; `ShapeIndex.PaintPlaces`):
  it answers the shapes it joins, and goes just below the first shape in the stack that is no container and isn't anchored,
  looked for above the highest container lower than the higher of them (any container, joined to none), whose surface would hide it.
  That container needn't hold an end: a line between two loose cards crosses frames too, and under a person's note at the bottom it was under all of them.
  With no such shape it is just above that container (or, with none, where its anchor says), and the list is built again when shapes are added
  (`PaintList.waitsForCard`), as the first card goes over it.
  A card lower in the stack than one of those containers is still under it:
  `canvas apply` puts a drawing's containers lowest for that ([drawings](drawings.md)).
  The first shape over a container is looked for once, however many arrows ask.
  ShapeIndexTests' `Strand` holds it.
  Several added in one commit (a paste's keys) are each moved from their own place in the list, in document order, never whatever is last (U4,
  UX walk 2 paste new-1: keys landed under the wrong tables); a case of several under shapes of the list and one the commit adds holds it against the full
  build.
- The shape edited, above what its widening overlaps (U4, UX walk 2 tables new-1 and apis new-1):
  while `editingShapeID`'s shape is laid out wider or taller (its waiting line) than it is at rest (laid out with no value set for it while it's handled,
  as `makeRoom` measures it; never its stored box, whose height a kind laid out by its rows keeps from when it was made: U7, review R25;
  kept per revision of the file and of the layout) and holds no shapes, `paintOrder(in:)` (every frame and overlay) gives it after the rest in the rect,
  and `shape(at:)` hits it first, so a shape put down beside it never covers its rows while the caret is in it; nothing moves,
  and it is back in its place as it stops being larger or edited.
  `editedShapeOverflow` (public) says its id and the room it takes beyond its frame at rest (the strips right of and under it),
  and the adornment overlay leaves out what it would draw for another shape in that room (a pushed table's title pill), so the shape's outline,
  rows and waiting line are drawn over what they overlap, pills included.
  The shapes under it leave a margin round it unpainted, as far as its outline stands off and is stroked (`outlineStandoff` and `Style.indicatorWidth`;
  the frame clips them out of it, never fills it with the canvas's color, which was a grey halo inside a database),
  so no sliver of what it covers shows between its edge and its ring and the surface under shows there as it is; a container,
  and a shape anchored to another (a key bound to it), are left whole (U9, UX walk 3 tables-new-1, review U9-C2).
  LineRowsTests' `roomTests` (wider, taller, the overflow) and CompositionTests' `makingRoomShippedTests` hold it.
- The view as the chrome is headed (U1): the host tells the editor what its chrome will cover once it settles with what the editor shows now
  (`coveredEdgesAhead`, `@_spi(Host)`; BoardChrome reads the inspector's rule for the selection when asked), and `unobscuredViewport` is that part,
  as `cameraTarget` is the camera as headed: fits, reveals, Insert's spot and draw's view (`reading.view`) count an inspector a selection just made before it
  slides in.
  While a service takes a change in, the edges as laid out (the rule's reads may be half taken in).
  What a selection keeps in view as it settles (`keepInViewWhileSettling`) judges the laid-out part (`laidOutViewport`),
  so a shape the inspector is about to cover is still panned clear as it comes.
  `animateCamera(to:duration:along:)` moves the camera along a way of a plugin's own, asked on each frame for where it is some part of the time through:
  by the clock (`scheduler.now`), where the eased moves count frames, so what the plugin draws by the same clock keeps step with it when a frame is late.
  A way that leaves some of the board out (the view goes at once to a place far off, a picture of the one left sliding out over it) says where the view is
  all the way between (`seen:`), which the minimap's frame follows (`cameraOnPictures`, `@_spi(Host)`), so how far it went is still seen there.
  `animateCamera(toShow:margin:duration:)` pans by as little as brings a rect into the clear part, never centering,
  and keeps it while the view settles (Selection's `revealIfOffscreen`).
  An editing view's `keepInView` during a glide is judged where the camera is headed, and sends the glide on rather than stopping it where it is (the cause of
  structure 28's table named under the inspector).
  Asked while a press lasts it does nothing then, since the camera stays under a press, except what the release itself asks:
  the editing view of the shape just put down may have its caret past the window's edge (a subboard placed by the top of the view, a frame drawn past it),
  so that rect is kept (`askedAtRelease`) and brought into view as the press ends, eased over `Style.keptViewDuration` (`keepInViewAfterRelease`),
  and no name is typed blind.
  CanvasTests' `editorTests` hold it.
  A caller that passes `skippingNudges` (LineRows' pick and its step to another line; never a caret typed toward the edge, which every character follows:
  a skipped one would pan the next by twice as much) never nudges a rect that is wholly in the clear view already the margin in by a pan under
  `Style.leastKeepInViewPan` (8 points, either way): nothing it shows was out of sight, and a few points move every shape on the board (UX walk 5
  firstminute-5-2: a key's pick, `customers.id`, widened its line 4 points into the 16-point margin and the board jumped 4 points as the key was drawn);
  a rect cut by the clear view's edge is brought the margin in as before.
  Insert remembers what it put the shape beside while it is placed (`placingBeside`), for the service that reveals it,
  and the core's put announces its step ("Add Table") once, however the shape was put down ([accessibility](accessibility.md)).
- The clear view (U11, UX walk 4 firstminute-4-1; `CoveredEdges.swift`): the host's own views over the canvas may cover a corner of the clear part (the minimap,
  bottom-left), which it tells the editor as it tells its edges (`coveredCorners`, `@_spi(Host)`, a `CoveredCorners` of sizes from each corner, margin included;
  CanvasView sets it as it lays the minimap out, and clears it when the minimap is hidden by View ▸ Hide Minimap).
  A corner is no edge: a fit (a first visit, Zoom to Fit, Selection's `reveal`, the kept fit) fills `unobscuredViewport` as before,
  never smaller for it.
  But where all of a board is fitted (`boardFit`: what a file opens on, a first visit, Zoom to Fit) and a shape would be under a corner,
  the board is moved off it, up or across, by as little as it takes, `Style.keepInViewMargin` clear, if all there is on it, its floor too, stays in view so;
  with no room either way it stays in the middle.
  The minimap comes to its corner after the view has its size, so what a file opens on is fitted again as it does (`isArriving`).
  What keeps one shape in view reads `clearView` instead, a `ClearView` (the clear part's rect and its covered corners, view points;
  `insetBy(_:)` grows the corners as it shrinks the rect; `contains(_:)`; `shift(bringing:)`,
  the least pan into the rect and then out of a corner the shorter way, up or across, that stays in the rect, none where neither does):
  `animateCamera(toShow:margin:duration:)`, an editing view's `keepInView`, a kept view's `.inView`, Selection's `revealIfOffscreen` judging what's in view,
  and Draw's puts (`reading(of:)`'s `covered`, world units), so nothing is put down, revealed or kept under the minimap.
  `ClearView.contains` forgives the half point `shift` does (a rect panned exactly onto an edge is in, whatever floating point left of the pan),
  and a box no pan can take out of a corner (too big to be clear of it anywhere in the rect) is as in as it can be, so a put and a reveal agree on what is seen;
  `rehearsal()` carries `coveredCorners` as it carries the edges.
- Shapes placed later (the core's, generic; `PendingPlacement.swift`): `editor.placeLater(PendingPlacement(records, stepName:arrange:))` hands the core records
  of box kinds, their ids new to the file, and `arrange`, each record's top-left corner from where they go down for the keys held (`modifiersHeld`:
  ⌥ may lay them out another way).
  They wait on the core's own tool, `ToolID.pendingPlacement` (`PendingPlacementTool`, made with the registry's tools and in no toolbar:
  `registry.tools` never lists it, so none is shown picked; not enabled on a board that can't change, `isToolEnabled`),
  drawn faint by the frame (`Style.pendingOpacity`, 0.45, one transparency layer) over the board's shapes and outlines and under the overlays,
  laid out as shapes of the file (`shapes.layingOut(with:)`), each by its kind's render, or its skeleton zoomed out: at the pointer while it is over the canvas,
  else with their bounds in the middle of `unobscuredViewport` (`editor.pendingShapes`, the records where they'd land now,
  empty when none wait or there's nowhere to draw them; `isPlacingLater`); the tool's hover, the pointer leaving and the keys held draw them again.
  A press puts them down at the press (`putPending(pressedAt:)`) in one step named `stepName`, following the pointer while it lasts (`PlacingSession`,
  of several ids, never edited) and settled on the release; Return (`placeAtKeyboard`) puts them where they're drawn,
  settled at once in one `transactWhole` (a read-only container refusing: nothing placed, it shakes, and they still wait);
  either way the default tool comes back whatever `isToolLocked` (they're put down once), and services hear `didPlace` once with every id (a list:
  Selection selects them all; a place tool's shape is a list of one).
  Leaving the tool lets them go (`switchTool`; `letWaitingShapesGo()`): Escape (`cancel()`, the tool keeping none of it), another tool, another board,
  `beginEditing`, an undo or a redo, a card shown (`showCard`: the command bar, a row's card), the board turning read-only (`leaveDisabledTool`);
  `placeLater` ends editing first and is false for no records, a press under way or a board that can't change.
  An overlay that decorates shapes from what they hold draws them too, faint: `OverlayContext.pendingShapes`,
  laid out in `pendingContext` (the frame's own while none wait), drawn inside `drawingPending { … }`, the core's look for them (Adornments' labels,
  laid out and kept for none; Titles' covers zoomed out).
  StickyNotes' `/bulk-create` is the one caller ([slash commands](slash-commands.md)).
  CanvasTests' `placingLaterTests` (`PlacingLaterTests.swift`, over ShadowTests' slabs, which fill) hold it: waiting on the pointer and following it,
  the toolbar listing no such tool, a click putting all three down in one step heard once and undone whole; ⌥'s row and the click taking it;
  Return mid-view with the pointer off the canvas and at the pointer on it; a press and a drag following and settling, Escape mid-press taking them away;
  Escape, another tool, editing and another board letting them go; a corral taking them, a frozen one refusing at Return with them still waiting;
  none for no records, a press, a read-only board; and the faint pixels.
- A placed shape fitted to its place (the core's, generic; `Admission.swift`, beside admission, [containers](containers.md)):
  `registrar.placementFit { fit in AnyShapeRecord? }` (`Registry.placementFits`, in plugin order,
  each handed the record as the last answered it) is handed a shape a person placed (`PlacementFit`: the record, the `ShapePlace` settling put it in,
  `kindIsOpen`, and a `ShapeContext` over the file as the placement's transaction leaves it, with its `reading`) once settling has said where it goes,
  in the placement's own step, and what it answers (nil: nothing) is written in place under the shape's id, its stacking key and container kept (`update`),
  of another kind only while the kind is open, then turned (`turn(_:into:)`) and given exactly the answer's added values;
  an answer of another kind for a closed one is passed over, the next fit handed the shape as it was.
  Shipped user: Constraints, which writes what each constraint reaching the place says a shape is ([constraints](constraints.md)).
  A kind may have a fit of its own (`x.placementFit { shape, fit in … }`, `Registry.kindPlacementFits`, the report's `placement fit → kind`),
  asked after every plugin's whatever the plugins' order, so it sees what they made of the shape: a note's makes one that landed as a card a card's size.
  A fit that makes a shape another size asks where one that size goes, `fit.frame(of:)`: what the placement's caller says
  (`place(_:in:spot:)`, a `PlacementSpot`, frame by size: Insert's is the insertion spot asked again, a mention's its landing), else about its middle,
  as where that spot is out of the container the shape is in, which it is fitted to.
  A shape any answer changed is settled again, since it may be laid out another size, the nudges of both glided (`Transaction.settlePlaced`, internal: settle,
  `fit`, settle; a refusal of either is the answer); a container placed takes in what it lands on only in the second settle (`settle(_:takingIn:)`),
  once fitted, so what it takes in is judged against it as fitted (the Frame tool's drag, Insert and a double-click agree with Create Frame);
  one drawn with a tool (`isDrawn`) takes in what it was drawn round in a container that keeps a line too.
  The paths: `place(_:at:)` and `place(_:in:)` with no press (in their `transactWhole`, so a refusal still gives the placement up),
  a press's release (`PlacingSession.end`, its shapes new there, `Transaction.placing`, as admission is told), `placeAtKeyboard`, Insert (`insert(_:beside:)`,
  its `mapping` keeping the flag), shapes placed later by a press or Return (`putPending`, always closed), and `place(_:around:)`'s new container,
  fitted as it goes in, before it holds anything, so what it takes in comes into it as it will be.
  An editing placement edits the fitted shape (the same id).
  Never asked of a paste, a duplicate, a draw or any insert that isn't a placement, and not at all with no fit (`registry.fitsPlacements`:
  with no `ShapeContaining` kind either, a placement is the one insert it always was).
  `Placement.kindIsOpen` (false; `placement.openingKind()` opens it, and `mapping`, `sized` and `setting` keep it) is a double-click's to set:
  what the canvas makes there may become whatever suits the spot, while a tool keeps its kind;
  Selection hands its double-click claim's placement to `place(_:at:)` as it is, so a claim made with `openingKind()` arrives open (StickyNotes' does:
  `note.createOnDoubleClick(place.openingKind())`, so a double-click inside a place whose constraint names another kind, a frame that accepts subboards,
  makes that kind there, while the Note tool still makes a note).
  PlacementFitTests hold a kind's own fit with a coaster, square as a person puts it down and wide once it's marked: pressed, clicked, and beside another;
  and the rest with a fit that marks what's placed in the corrals it names and widens a disc there to 60, or answers a box for one:
  placed with no press (fitted, hanging over and nudged in, gliding, one step undone and redone whole), with a press (at the release,
  nothing asked while it follows), outside (nothing written, asked on the board's top level), in a rect, at the keyboard and by Insert,
  placed later by a press and by Return, an editing placement edited as fitted, an open kind turned and a closed one kept, the flag kept through `mapping`,
  `sized` and `setting`, a container put down around shapes fitted before it holds them, and an insert settled never fitted,
  and a container a tool places over a disc and a card fitted before it takes them in (the disc refused by the fitted container stays out, the card goes in;
  put down around them instead, refused whole).
- **View values** (`Sources/Canvas/Editor/ViewValues.swift`): what a plugin keeps of how a file is viewed on this Mac, never in the file (LineRows' folds).
  `ViewValueKey<V: Codable & Sendable>` names one; `editor.viewValue(key)` reads it (nil for none,
  and for one that no longer decodes as `V`) and `editor.setViewValue(key, value)` keeps it, nil letting it go: no transaction, no undo step, no revision,
  nothing edited.
  Kept encoded (JSON) by key; the host reads them all (`@_spi(Host) viewValues`) to save with the file's view,
  and hands back what an earlier session saved before the canvas is made (`@_spi(Host) restoreViewValues(_:)`, in place of any kept),
  which every service hears (`EditorService.viewValuesDidChange(in:)`), so one that reads a value lazily reads it again and lays out again what that changes.
  The plugin that owns a key keeps it current and small, and leaves out what names shapes gone (CanvasTests' `viewValueTests`;
  [boards on disk](boards-on-disk.md) for where the host saves them).
- A geometry that reads what no commit changes (the names a rename gave shapes on another board) has the editor lay it out again without one,
  through a layout input (a `LayoutInputKey`) that is either set or provided, one or the other for a key (`editor.setLayoutInput` asserts the key has no
  provider).
  Set: `editor.setLayoutInput(key, value, for: id)` sets what `context.layoutInput(key, for: id)` reads (the plugin that sets it owns it and keeps it up to
  date; kept for the session, written nowhere).
  Provided: `registrar.layoutInput(key) { record, reading in … }` (one provider a key: `CorePoints.LayoutProviders`, a second is a conflict,
  `registry.layoutProviders`) answers `context.layoutInput(key, of: record)` for a shape nothing set a value for, and nil for one with none;
  it is handed the record and a `LayoutReading`: `shape(inFile:)` (any shape of the file as whoever asks sees it),
  `board(containing:)` (the board a shape is on as whoever asks sees it: the editor's `file.board(containing:)`,
  a transaction's `Transaction.board(containing:)`, the board it moved the shape onto, and with records laid in (`layingOut(with:)`) the reading it lays over's,
  nil for a laid-in record the file hasn't and for one removed or deleted; what works out where a written shape is from the reading's records alone,
  Boards' path index among them), `service(_:)` (the editor's services) and `isCommitted` (true for the editor's own reading; false mid-transaction,
  when what a service keeps is of the file before, so answer from `shape(inFile:)`) and `isChanged(id)` (whether the reading's shape differs from the committed
  one: always false when `isCommitted`; else one the reader added, changed other than by moving, laid in (`layingOut(with:)`), or doesn't have,
  deleted mid-transaction, `removing` or never in the file: what a service that keeps the committed file's answers asks before trusting one).
  The writes are also a log, for a service that keeps an answer over the changed shapes: `reading.changes` (`[ShapeID]`, append-only, empty while `isCommitted`;
  `writeCount == changes.count`) has one entry for each time the reader added a shape, changed it other than by moving it,
  put it in or moved it onto another board, wrote it on another board (`update(_:on:)`, `update(inFile:)`, and a deletion there:
  the writes of a transaction over that board are taken into this one's log, and `isChanged` says so of the shape),
  or deleted it (a shape written twice is in it twice; a move of a shape that was not changed is in none), in order,
  and `reading.runID` says which log it is (readings of one transaction, taken as it goes on, have one `runID`,
  and an earlier one's `changes` is the start of a later one's; `layingOut(with:)` has a `runID` of its own and the log of the reader it lays over,
  then its records and the shapes it removes; 0 for the editor's).
  The service keeps a cursor with the `runID` it read and applies `changes[cursor...]` on the next ask,
  so a run of n shapes settled one at a time costs n applications and not n squared; a different `runID` is a log to read from its start.
  The core names no shape and no plugin in it (CanvasTests' `layoutReadingTests`).
  A context hands out the reading it lays out with (`ShapeContext.reading`, nil for a plain context),
  for a rule or a check that must answer as the layout does mid-transaction (Validation's `ValidationContext.reading`).
  A context over another board's shapes keeps that reading and the services (`context.over(document)`:
  lookups in a board of the file other than the one the context is over, `transaction.contents(of:)` mid-way, `editor.contents(of:)` committed),
  and a transaction says what it has done so far as the `ChangeSet` its commit would hand services (`transaction.pending`: its own board's shapes added,
  changed, `moved` and removed, and in `elsewhere` those it wrote on other boards; `changes.restricted(to:)` is the part of one that is about a few shapes),
  for what says before a commit what the commit would touch (a rule's `touches`, which a run of `canvas draw` asks: [validation](validation.md));
  CanvasTests' `layoutReadingTests` hold both.
  Answer from the record and the reading alone, and cheaply; the provider's owner says when its answer changes for a reason other than the shape's own record,
  with `editor.shapesDidChangeLayout(ids)`, which lets go of the kept geometry of those shapes and of what looked them up,
  on the board shown and those kept ready (and the indexes `ShownBoards` keeps, [drawing](drawing.md)), then tells every service,
  in order (`EditorService.shapesDidChangeLayout(_:in:)`, defaulted, outside a delivery's bookkeeping:
  a service that lays shapes out from those shapes' frames on any board says those changed too, References' mirrors),
  moves `editor.layoutRevision` (what keeps something worked out from geometry keys it by this beside `revision`) and redraws;
  the minimap hears it as a commit's damage.
  While a commit's services are being told, `isCommitted` is true and the file is the new one;
  a provider that answers from a service's kept state reads it through `reading.service(_:)`,
  which has the service hear the commit first if it hasn't (delivering a change, above), so it never answers from the file before.
  The owner's announcement, after it hears the commit, must name every shape its change touches, shapes the same commit added or changed included.
  A provider's reads of other shapes are not tracked by the shape index: the owner announces.
  No transaction, no undo step, nothing edited.
  The editor's own contexts (`editor.shapeContext`, `reading(of:)`) and a transaction's `shapes` read inputs (`ShapeContext.layout`, a `LayoutSource`:
  the set values, the editor's services and a lookup of the file); a plain `ShapeContext(document:registry:)` and a board preview's lay nothing out and ask no
  provider.
  A transaction's `shapes` is the file as the transaction leaves it: a provider is handed what it inserted, changed and moved (`record(inFile:)`;
  nil for what it deleted), and a value set for a shape is read for one it has not changed (or only moved),
  so an arrow it only moves is measured as it is on screen, and reads nil for one it added or changed, as the value was made from the record as it was.
  Its users are Mentions' `MentionLayout.names` (set; [mentions](mentions.md), [arrows](arrows.md)), LineRows' `LineRowsLayout.waiting` and `.focused` (set,
  by the session) and `.shown` and `.width` (provided: the lines a folded shape shows, and how wide a shape is while a line typed in it is wider;
  [line rows](line-rows.md)), and Adornments' `AdornmentLead.faces` (provided: how big the pill that leads an open shape's label may be,
  which the geometry leaves room for in `ShapeGeometry.labelLead`, a rect in world units within `label` that the core keeps and reads nothing of;
  [adornments](adornments.md), [arrows](arrows.md)); CanvasTests' `shapeIndexTests` (set) and `laidOutTests` (provided, with `Gauged` and `Spacer`) hold it.
  A box kind may be laid out larger or smaller than it stores (`LaidOutBox`, one requirement, `laidOutSize(of:in:)`,
  answered from the shape's record but for where it is, and from its layout inputs): the laid-out frame has the stored origin and the size the kind answers,
  as it answers it (a size that isn't finite and above zero on both sides counts as the box),
  so it may hold less than the stored box (a relationship type drawn small while it holds nothing) as well as more, and a move never changes it.
  `record.box` is then wrong in both directions for how much room a shape takes: read `context.frame(of:)`.
  A plugin that draws on a board's floor what is no shape says where (`registrar.boardArea { board, editor in rect }`, nil for none;
  `CorePoints.BoardAreas`); `editor.boardBounds` is `shapeBounds` with them, and Home, End, Zoom to Fit, a first visit's camera, `BoardPicture`
  and `canvas draw`'s placing of a shape with nowhere said (`editor.boardArea(of:)`) go by it. The minimap goes by the shapes alone.
  CanvasTests' `boardAreaTests`, AutomationTests' `drawingTests`.
- What something outside the file keeps there is written in `editor.fromOutside { }` ([undo](undo.md)): the rules that hold shapes only
  themselves (`registrar.readOnlyShapes(leavingBoardsOpen: true)`, `registry.isReadOnlyWhole` false) let it through, a locked shape and a
  locked board don't, `Transaction.isFromOutside` says it, and it makes no room.
  `editor.canTakeFromOutside` is `canTransact`, no session and no step under way that a commit would join.
  Such a rule leaves the board the shape owns open (`Registry.closesBoard(_:in:)`: a rule that holds it whole, or a container it's in),
  and doesn't keep a shape above it from being deleted.
  An owner on the way down to the board shown may move to another board in such a commit (`transact(on:)` else commits nothing that takes one
  off its board), and `boardPath` is worked out again from the file (`documentDidChange`), as it is after any commit that reaches another board.
  The kept extent (`ShapeIndex.extent`: what culling, `shapeBounds`, Zoom to Fit, a first visit's camera,
  the minimap's fit and a board picture's size read) is the geometry's, which for a `LaidOutBox` kind is the laid-out frame, never the box it stores;
  a board preview and a plain context still read the stored box (previews ask no provider).
  CanvasTesting's `StretchesPlugin(shrinking: true)` lays a stretch out at exactly its gauge's size,
  smaller than it stores too (the default keeps it no smaller, which most tests rely on).
  `context.frame(of:)` (by id, by record, by typed record; `record.box` is what is stored and what a write changes) is the one read for everything that asks how
  much room a shape takes, and a `LaidOutBox` kind's geometry, indicator path and editing frame default to it,
  so the readers that go through geometry follow with no edit; a container can't be one (the registry refuses `ShapeContaining` and `LaidOutBox` together),
  so a container's edge is always its box.
  The core keeps each laid-out size by shape id for the whole file (`LaidOutSizes`; asked once, when first needed):
  a commit lets go of the sizes of the shapes it added, removed or changed other than by moving (`ChangeSet.moved`;
  a commit that only moved shapes costs one comparison) and of those it names in `elsewhere`, before the index and the services hear it,
  `shapesDidChangeLayout` lets go of those named, and a file put in place of all, so a drag, an undo of a move and a board switch ask no kind and no provider.
  Which contexts lay out: the editor's (the committed file), a transaction's `shapes` (a shape it added or changed, or put on another board,
  is asked afresh with the file as the transaction leaves it and kept by that context alone; one it didn't touch, or only moved,
  reads the size kept before the transaction (one the editor has kept none for, a fresh board's or just after its owner said the layout changed,
  is asked against the transaction's file, and so sees an uncommitted change to its input), so paste, duplicate,
  draw and `/is-a` settle by the laid-out frame before they commit) and `shapes.layingOut(with: records, removing: ids)` (a run's,
  `removing` the shapes it deletes, read as not there; the records are read as shapes of the file and laid out afresh whatever is kept for their ids,
  as is anything the context it is called on reads as changed (a transaction's), and nothing is kept or touched; draw's,
  for a script's shapes and the connections it draws, over the editor's own context; measure's, over the open editor's,
  so a script is laid out by the file's own types and ends and nothing is written); a plain `ShapeContext(document:registry:)` and a board preview's are as
  stored, with nothing asked.
  `editor.frame(inFile:)` is the laid-out frame of a shape on any board the editor can show (a board not shown is laid out without its geometry being worked
  out).
  A context is a snapshot of its transaction: two rules for a loop in one.
  Don't hold a context across a change (it holds the transaction's change sets, so the first change made while it is alive copies them):
  read what the loop needs from one context in a scope of its own, or as a temporary, then change.
  A size doesn't change by moving: a loop that moves shapes as it goes reads each one's laid-out size once, before it starts,
  and puts that size at the record's origin as it is by then.
  `editor.layoutRevision` is what a plugin that keeps something worked out from geometry keys it by, beside `revision` (Selection's kept bounds).
  A layout change is no commit and no step, and nothing is stored.
  `ShapeGeometry.detail` (`(any Sendable)?`) keeps what a definition worked out besides the outline for what draws and hit-tests,
  which the core reads nothing of (an arrow's `ArrowDetail`: its relationship end's line, its connection's look and what it draws: [arrows](arrows.md)).
  `ShapeGeometry.entries` (`[ShapeEntry]`, a point on the shape's edge and the way out of it there, each;
  `ShapeEntry.sides(of:)` a part's two sides) is where a line to the shape as a whole meets it, for a kind that says (a table: its first row),
  kept with the rest so it follows the shape and its parts; empty for every other kind, and the core reads nothing of it (a level arrow does:
  [arrows](arrows.md)).
  `line` is the line of its own a shape of rows has over them, for a kind with one (an API's server): the shape as a whole as a row is its row,
  so an end let go on it is the shape's, and an arrow to the shape as a whole is drawn level to it;
  `ShapeEntry.around(frame, line:)` puts the left and right entries at it.
  Geometry's `Cubic` (point, derivative and tangent, split and trim, flattening, length, distance, polygon crossings refined on the curve,
  tight bounds) and `CubicMeasure` (a curve by length, both ways) are pure; CanvasTests' `cubicTests` hold them against the polynomial written out and the
  chords' length.
  `CGPath.cuttingOut(_:)` is an open path less what of it is in a closed one (an arrow's line less its label's box: [arrows](arrows.md)),
  for Core Graphics' `lineSubtracting(_:)`, which gets open paths wrong; `openPathTests` hold it against the line's own points.
  CanvasTesting's `StretchesPlugin` (a `Stretch` laid out by the `Gauge` it names, with `StretchLog`) stands in for a typed note in tests.
- A transaction turns a shape into another kind (`transaction.turn(_:into:)`, with a record, or props): the record's kind and props in place of its own,
  the same shape otherwise, so whatever binds or names it, its place in the stack, its container,
  its metadata and the added values both kinds hold (a title) stay, and the record's added values (defaults,
  or what a placement set) fill in the rest (a value kept aside goes with it); a kind with no box leaves the container (only a box shape is in one).
  False, and nothing changes, for a shape not on the board or kept aside, a frame that isn't finite,
  and a read-only shape or one in a read-only container (refused as `update` refuses it, so services hear it); the same record is no change.
  A container turned into a kind that holds nothing lets go of what it holds as a deletion does ([containers](containers.md));
  a shape of a kind that owns boards whose board holds shapes can only become a kind that owns boards (a precondition: move its shapes out first,
  `move(_:toBoardOwnedBy:)` in [boards in a file](boards-in-a-file.md)).
  `transaction.refusedShapes` (public) is the read-only shapes the transaction was asked to change, restack, move or delete so far and didn't,
  and the read-only containers that wouldn't take a shape (a settle's refusal included): what `editor.transactWhole(name, coalescing:, shaking:) { … } -> T?`
  (`CanvasEditor+Whole.swift`) reads, the one way work that must happen whole or not at all commits: only when the body returns with nothing refused;
  otherwise nothing commits, no step opens (redo stays), and the refused shake (`refuseChanges(to:)`) with what a thrown `Transaction.Refused(shapes)` names (a
  body's own reason to give up: a read-only shape it found before changing it, a stand-in that won't take a note);
  a body that throws anything else gives up with nothing shaking, as `transact` hears no refusal of a body that throws; given `shaking`, exactly those shake,
  whatever stopped it; nil then, else the body's value.
  Grouping, Colors' file-wide rewrites, Moving, Transform, Clipboard's paste and duplicate, Types' relationship writes (the drag between two types,
  a row's relate and unrelate), Connect and the core's own placements (into a container, around shapes) go through it; CanvasTests' `wholeTests` hold it.
  `registry.referencingKinds` (public) are the kinds whose props bind shapes, the only ones to walk for bindings.
  CanvasTests' TurningTests hold `turn`, with corrals and pockets.
- Kits ([kits](kits.md), the core's): `editor.kits` (observed apart from `document`, set only when it changes: the kits the file has on, `KitsOn`,
  that the registry has), `isOn(_:)`, `isOn(plugin:)`, `turn(kit:on:)` (one step, "Turn On Engineering"),
  and the reads of a point a kit switches (`contributions(to:)`, `(to:for:)`, `(to:reaching:)`).
  An off kit's tool isn't enabled (`isToolEnabled`) and a tool in use whose kit goes off gives way to the default tool (`leaveDisabledTool`,
  after a commit that turns it off and as a file is put in place); an off kit's command isn't claimed in the file (`claims(_:)`, which `perform`, `canPerform`,
  `attempt`, `menuTitle(of:)` and `isChecked(_:)` go through).
  A command may say its item is checked (`registrar.command(…, isChecked:)`, `editor.isChecked(_:)`: File ▸ Kits' items).
- CanvasTests' ReadOnlyBoardTests hold read-only boards with `FreezingPlugin`'s `Frozen` on pockets and corrals (a frozen pocket's board and a pocket's on it,
  a pocket in a frozen corral, never the root): `isReadOnly(board:)`, `isReadOnly(inFile:)`, `BoardReading`'s,
  a transaction there changing nothing that was there and taking nothing (the owner heard), a move onto one refused at any depth,
  nothing placed and placing tools disabled (one in use left as a lock above lands), editing refused and ended, `transact(on:)` one,
  and `isBoardReadOnly` observed apart from `document`.
  The toolbar's picker follows `isToolEnabled` ([keyboard](keyboard.md): `ToolPicker`, CanvasUITests' `ToolPickerTests`).
- Commands (the core's, `Sources/Canvas/Plugins/Commands.swift`; the guide's [Commands](../plugin-system.md#commands)): each thing to do is declared once,
  by the plugin it belongs to, which names it (`extension CanvasCommand { static let group: CanvasCommand = "group" }`: the core's own are undo, redo,
  the four zooms, an Insert for each placing tool and Insert beside, and it knows what a command is, never which commands exist, as it holds kinds and tools),
  and every surface runs that declaration: keys, the menu bar, a context menu's items, a line typed in a shape's text, chips and the panel's buttons.
  `registrar.command(_:title:in:placed:answering:runs:whileCovered:menuTitle:isEnabled:_:)` (`CorePoints.Commands`, one claim each,
  and one command each standard action;
  Keyboard's `command(_:title:…shortcut:…)` gives it its keys in the same call: [keyboard](keyboard.md)): its `title` (`registry.title(of:)`: what its items,
  a button and the Keyboard Shortcuts window call it), its item in the menu bar (`in`, the `MenuBarSection` it's in, which says its menu,
  `"Arrange"` or a submenu, `.submenu("Find", in: EditMenu.FindAndSpelling.self, placed: .first)`, and `placed`, its place among the section's items,
  `.after(.paste)`: [keyboard](keyboard.md), the menu bar), the item of AppKit's that it is on the board (`answering`, a `StandardAction`: Edit's undo, redo,
  cut, copy, paste, delete and selectAll, which text answers first, a trackpad's smartMagnify, and a mouse's goBack and goForward,
  which its window has before anything in it; `registry.command(answering:)`, `editor.perform(answering:)`, `canPerform(answering:)`),
  when a key or the menu bar may run it (`runs`, a `CommandMoment`: `.anytime`, `.betweenPresses`, no press under way,
  or `.whenIdle`, no press and no shape being edited, whose menu bar item is also dimmed while text has the keyboard; `registry.moment(of:)`),
  whether it runs while a page shows in place of the board (`whileCovered`, false by default: `editor.isBoardCovered`, `registry.commandsWhileCovered`,
  [full page](full-page.md)),
  its `menuTitle` (a closure of the editor, for a command named for the step it would take now, Boards' `.enclosingBoard`: Enclosing Group, Enclosing Frame,
  Enclosing Board; `editor.menuTitle(of:)`, nil for a command without one or unclaimed, which the window controller asks as it validates the item, each time,
  so it reads observed state without a cache), its rule (`isEnabled`) and what it does (`run`), both over a `CommandSubject` (`editor`, `shapes`, `point`):
  what it acts on; a command a context menu runs reads the subject's shapes in both, never the editor's selection,
  since a right-click asks the rule of the shapes it is about to select before it selects them.
  From a key or the menu bar that's the selection, with no point (`editor.commandSubject`: the core's `registrar.commandShapes`, at most one,
  which Selection claims, found once with the table of commands; no shapes without it; its `select:` is how an assistive app's press selects,
  `editor.selectForAccessibility`, [accessibility](accessibility.md)), and `editor.perform(_:)` and `canPerform(_:)` ask the moment, then the rule.
  A surface that brings its own shapes brings its own moment and asks the rule alone (`perform(_:on:at:)`, `canPerform(_:on:at:)`:
  a context menu's shapes and click, since it ends editing as it opens and is never asked mid-press, [context menus](context-menus.md));
  a try asks neither (`attempt(_:on:at:)`: a chip's click, a line typed in a shape's text offered by what the surface shows,
  [slash commands](slash-commands.md)), so what the command can't do it refuses, and the refusal shakes.
  Each runs in one undo group, named as what it commits names it.
  The registry's report says a command and where its item is (`command group in GroupingSection`,
  `command pasteAtPointer after paste in EditMenu.CutCopyPaste`).
  CanvasTests' `commandTests` hold the subject, the moments, the surfaces' forms, the standard actions,
  the menu bar's commands and keys and what the registry refuses of their sections and places, and `RegistryTests` the menu title.
- **Escape goes to the services first** (`EditorService.cancelWasPressed(in:)`, in `editor.cancel()`, before the session and the tool are asked):
  a service that shows something only while the pointer rests (the light an answer's rest brings,
  [formulas](formulas.md#resting-on-one)), or keeps something shown over the board (a pin, [neighbors](neighbors.md#the-pin); what an agent points out,
  [highlights](highlights.md)), lets it go and answers true, which uses the key up; every other answers false, as by default.
  They are asked in the plugins' order from the last to the first, as what a later plugin draws lies on top: with a highlight and a pin on,
  Escape takes the highlight, and the next one the pin.
- **A press on the board is heard by the services** (`EditorService.boardWasPressed(in:)`, nothing by default), for what lasts until the person's next act.
  It is told at the end of `pointerDown`, once a tool has taken the press (its session is running, `editor.pressedButton` is the button under it, if any),
  and as a secondary click opens its menu (`menu(for:)`, only where one opens).
  A press that only moves the view isn't one: the Hand's, held with Space or chosen, and the middle button's.
  Nor is one the card over the board takes.
  CanvasTests' `editorTests` hold it.
- **The part being edited** (`editor.editingPart`, a `PartID?`, observed): while a shape is edited, the part of it the keys are on,
  as its editing view says (LineRows' session: the row with the caret, or the one row selected whole; nil on the title, the fixed line, the waiting line,
  or several rows), cleared as editing ends and refused while nothing is edited.
  What a panel takes as its subject, the row and not the shape ([detail panel](detail-panel.md)'s `detailRow`).
