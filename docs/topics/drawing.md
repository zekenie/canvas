# Drawing

Board previews; shapes drawn in another shape's place, and for the distance they are seen from;
what a frame may cost (the dot grid, culling, skeletons, drawing in batches, what the editor keeps);
the minimap and the zoom above it; the pointer over the views the canvas hosts; and how to test each.

Related: [editor](editor.md), [benchmarks](benchmarks.md), [testing](testing.md), [plugins and kinds](plugins-and-kinds.md), [subboards](subboards.md),
[titles](titles.md), [adornments](adornments.md), [validation](validation.md), [Quick Look](quick-look.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Skeletons](../plugin-system.md#skeletons),
[The core's part: board previews](../plugin-system.md#the-cores-part-board-previews), [Outlines](../plugin-system.md#outlines).

## Board previews

- Board previews (the core's `BoardPreviews`, host API `editor.boardPreviews`; `docs/plugin-system.md` "The core's part: board previews"):
  `context.drawBoardPreview(ofBoardOwnedBy:in:maxScale:)` draws a rough picture of the board a shape owns into a rect,
  fitted (no larger than `maxScale` times its size, if given: a subboard's card passes a tenth, so a board of one note isn't drawn as big as one of hundreds),
  and returns true, or draws nothing and returns false while it isn't built, for an empty board, and for a rect under 16 view points either way on screen.
  Every shape there is a silhouette of its geometry (`Silhouettes`, the core's, host API, which the minimap draws with too; a container's, a frame's,
  its outline stroked, `hollow`, so what it holds shows on it; a shape under 4 device pixels both ways is its bounds, under one its pixel: `Silhouettes.form`,
  which the default skeleton goes by too) in the color it's listed in (`BoardPreviews.tint`, which the editor sets to its `tint(of:)`: a plugin's for the shape,
  Colors' own color's `solid` or the one it's given, a type's, else its kind's tint, a note's system yellow, a subboard's indigo, a frame's gray;
  asked once a shape as the preview is built, each tint made into a color once a build, in the appearance it was asked for in, a run's `NSColor` by identity,
  so a build costs a dictionary lookup a shape for it), quieted toward the muted gray one with none (an arrow with no color,
  a reference) is drawn in (`Style.boardPreview`, the default skeleton's): Palette's `RGB.muted(by:toward:)`, `BoardPreviews.muting` of the way in OKLCH,
  lightness and chroma alike, the hue kept (`Style.previewTintMuting`, 70%: at full strength a symbol's color shouted from a card at a tenth of its board,
  the owner's "colors too bright", and at 45% still did, "even more muted?"; at 80% the warm colors ran into one beige; a test sets 0 to read a tint exactly),
  painted in the board's order a run of shapes of one color at a time (a fill and a stroke a run, either left out where the run has nothing to fill or stroke,
  so what's in front is over what's behind, whatever their colors), no text or fills of their own, into a picture at most 256 pixels on a side,
  premultiplied sRGB, four bytes a pixel (256 KB at most, 64 kept).
  Shown larger than its picture (zoomed in, or on a 2× screen, where a default card at 100% already is), the shapes in view are drawn as paths instead,
  sharp at any zoom (`Preview.draw`: every shape its outline, whatever its size, kept with the picture in cells of a grid over its board,
  at most 16 a side and some 32 shapes to a cell, each cell's shapes in runs of one color in the board's order (`PathRun`,
  its color an index into the preview's own `colors`), so only the cells meeting the clip are drawn, a fill and a stroke a run,
  runs of one color one after another, a cell's last and the next one's first, in one; lines 1.5 device pixels wide, as the picture's are its pixels),
  as long as the frame's shapes drawn so number no more than `pathShapes` (1,000, `Style.previewPathShapes`, reset by `endFrame()`):
  a shape costs a path some 1 to 2 µs, so a 10,000-shape board drawn whole that way costs more than a frame, and past the number the picture is drawn, enlarged,
  until zooming in leaves fewer of its shapes in view.
  A skeleton may ask for one (the subboard's does, as its card does); the core's default skeleton never does.
  A preview is keyed by board and `file.revision(of:)`, so one of a board as it was before an edit or an undo is dropped, never drawn;
  its colors are of a `Look`, the appearance it was asked for in (`NSAppearance.currentDrawing()`'s name) and how many times tints had changed with no commit
  (`tintsDidChange()`, which `editor.shapeTintsDidChange()` calls: the file's colors, a type's color its shapes take),
  and one asked for in another look is drawn as it is and asked for again, built in this one while it's drawn (a build of the same revision already waiting goes
  on in the look it was asked in, and is asked for again once done), so a card never goes back to its count for a change of color or appearance;
  a build that will take a kept preview's place needs no room (`endFrame()`, `keep`, which keeps the place's last frame drawn).
  The 64 drawn last are kept, never evicting one the frame before drew (more owners in view than that: the rest show their count, and nothing thrashes).
  Boards asked for are built at the start of each frame, those asked for longest ago first, a chunk of shapes at a time within 2 ms (`frameBudget`;
  at least 16 shapes), and the editor asks for frames (`editor.scheduler`) while any wait; what the frame just drawn didn't ask for stops waiting (`endFrame()`,
  and a switch of board drops it all).
  Keep them that cheap: `./build.sh bench` holds ten 10,000-shape subboards in view to a frame while they fill.
  A picture of a whole board, which is one frame (the core's `BoardPicture`: what Quick Look shows, Edit › Copy as Image copies and `canvas capture` writes),
  builds all its cards ask for before it's drawn ([Quick Look](quick-look.md)).

## Shapes drawn in another shape's place

- A render draws any shape of the file in its own place with `context.drawShape(inFile:through:standingIn:)` (the core's, `Rendering/ShownShapes.swift`;
  the guide's [Shapes shown in another's place](../plugin-system.md#shapes-shown-in-anothers-place)),
  through a transform from that shape's world units into its own (a scale and a move), clipped as its context is: the shape on any board the editor can show,
  the board shown too, as its own kind draws it, with that board's lookups (a `ShapeContext` over it, unindexed, at the zoom it's drawn at,
  the camera's times the transform's scale, so a kind that reads `context.zoom` reads what shows; the editor's layout source, so a typed note has its rows;
  the frame's previews, services and shadows).
  A container is drawn with what it holds, at any depth, and what's bound only to those and it (`isBound(onlyTo:)`: an arrow between two of a frame's notes),
  in their paint order, culled to the clip's box (grown by `Style.drawingPad`) by the board's index, a shape drawn as part of another (`ShapeGeometry.isHidden`,
  a bundle's member) left out as the board's own draw leaves it out: the editor's own for the board shown,
  else one `ShownBoards` keeps for the board (eight boards, by `file.revision(of:)`, made afresh for a board that changed, told of layout changes;
  what each container holds kept by the same revision, 64 at most), so a mirror of a frame of hundreds costs what's in view.
  Each is its kind's skeleton (custom, else the default, the skeleton ink's pixel divided by the scale) where the canvas draws skeletons or where it would be
  drawn under `skeletonZoom` (the zoom times the scale), but the shape edited through that stand-in (`editingStandIn`), drawn in full with `isEditing`.
  Overlays aren't drawn for it (a title's pill, chips, rings).
  Every render drawn so has the stand-in as `context.shownThrough`, and `drawShape` from one draws nothing and returns false, so nothing is drawn through two;
  it also returns false for a shape on no board the editor can show, kept aside, of a kind not installed,
  or a transform that doesn't scale by a finite amount above zero.
  The stand-in edited through is drawn in full itself (`drawsSkeleton(of:)` false, its outline its own, `context.isEditedThrough` true).
  A kind that shows a shape so says what and where with `ShowingShapes` ([plugins and kinds](plugins-and-kinds.md)).
  CanvasTests' `shownShapesTests` hold it over CanvasTesting's `Lens` (a box that shows the shape it names, scaled into its box,
  its origin at the lens's corner; `LensLog` hears what each lens drew): a box on a pocket's board and one on the board shown drawn through a lens;
  a corral with what it holds and not what's beside it; a lens a shown corral holds drawn plainly; nothing shown for a shape gone;
  the skeleton under the zoom times the scale and where the canvas draws skeletons; placement and `shownShape(at:in:)`;
  and editing through ([editing](editing.md)).

## Shapes drawn for the distance

- A plugin may draw one thing for several shapes, for the distance they are seen from: `registrar.mergesShapes { editor in (any ShapeMerging)? }`
  (`MergedShapes.swift`; at most one plugin's, the report's `merges shapes`; Arrows' is a line for twelve arrows,
  [arrows](arrows.md#arrows-seen-from-afar-and-in-a-crowd)).
  Which shapes aren't drawn as themselves with the camera where it is, and what is drawn for them, is the plugin's: the core knows no kind here.
  It is asked several times a frame, so it answers from what it keeps, and with nil while every shape is drawn as itself, when a frame costs nothing more.
- A shape it leaves out (`leavesOut`) is in neither `paintOrder(in:)` nor `forEachShape(in:)`, so the draw loop, the overlays,
  the marquee and VoiceOver's shapes in view never see it, and `shape(at:)` doesn't hit it.
  `editor.everyShape(in:)` has it all the same, for what shows the board apart from the canvas's own zoom (the minimap) and for the plugin itself.
  This follows the camera and lays no shape out again; a shape drawn as part of another wherever it is seen from says so in its geometry instead
  (`ShapeGeometry.isHidden`, below).
- **A marked shape is drawn as itself**, whatever the plugin says (`editor.isMarked`): one outlined in full, faintly, as the hint or in a tinted group,
  one a dim keeps, one edited, and one the session under way touches (`Session.touching`), a session that hides outlines or not.
  A plugin that draws something of its own on shapes marks them, `registrar.marksShapes { editor, shape in Bool }` (the report's `marks shapes`:
  Validation's rings, Find's hits), a lookup and no more: it is asked of each shape left out in view once a frame, and of each that fades.
  A plugin may ask what is drawn (`paintOrder(in:)`) to say what it outlines, paints on or raises (a marker's loop keeps to the room round its card):
  it is answered as if nothing were marked, as what is marked is what it is being asked (`askingMarks`).
  A marked shape left out is hit after every other, though it may be painted over them: lit by the card under the pointer,
  it would take the pointer from the card.
- What is drawn for several is a `MergedShapes`: the shapes, back to front, its way (a path, world units), its width (view points) and its title.
  `editor.mergedShapes(at:)`, `mergedShapes(in:)` and `mergedShapes(for:)` read them:
  Selection hovers, clicks and brushes one ([selection](selection.md#groups-selected-as-one)), and VoiceOver hears one ([accessibility](accessibility.md)).
  `Outlines.faintMerged` outlines one, covering its way as a tint covers an open shape's line, and marks none of the shapes it stands for.
- A container may be seen as what it holds (`shapesSeen(as:)`, `editor.shapesSeen(as:)`: the shapes in it, at any depth),
  while what joins those to the rest of the board is drawn at its border: what is shown of the shape under the pointer is then shown of them too
  ([neighbors](neighbors.md)), and what is done to it (a click, a drag) is done to it alone.
- It is drawn in the board's own order (`draw(over:in:opacity:)`): before every shape, what runs over no container;
  then, as each container has been painted, what runs over that one, so whatever the board paints over the container covers it.
  Under a dim it is as quiet as the shapes the dim doesn't keep.
- A shape drawn as itself may fade (`opacity(of:at:)`: an arrow that leads out of a crowded view): its kind draws it so,
  and what an overlay draws for it goes with it where it is (`OverlayContext.opacity(of:at:)`, 1 for a marked one: Adornments' chips).
- A picture of some of a board's shapes (`drawnShapes`) merges none, and a board preview, the minimap and a mirror draw every shape.
- CanvasTests' `mergingTests` hold it over CanvasTesting's `MergesPlugin`, which merges what a test says, with no arrow.
- A skeleton's constants sit beside its kind's full look's, in the module's style enum (`NoteStyle.skeletonFill`, `SubboardStyle.skeletonBorderWidth`,
  `ReferenceStyle.skeletonFill`, `ArrowStyle.skeletonLineWidth`).
  The core's are internal (`Style.skeletonZoom`, `Style.skeleton`, `Style.skeletonText`, `Style.drawingPad`): a plugin goes by `editor.drawsSkeletons`,
  never the number, and one that simplifies further farther out reads `context.zoom`.

## What a frame costs

- The kept geometry is let go of by a commit's `ChangeSet` and by `editor.shapesDidChangeLayout` (a layout input changed, [editor](editor.md)):
  `ShapeIndex.layoutDidChange` forgets the entries of the shapes named that have one, and what looked them up, and notes the damage as a commit does,
  so a rename lays out the arrows that mention it and a frame still costs what changed.
- Finding shapes by where they are (the core's `SpatialGrid`, kept with the paint list in `ShapeIndex`):
  `editor.paintOrder(in:)` (what drawing and every overlay go by), `editor.shape(at:where:)` and `ShapeContext.shapes(mayHit:)` (the shapes a point may hit,
  front-most first in the document's order, which Arrows' `Connectables` asks) cost the cells a rect or a point reaches and the shapes in them,
  never the board's shapes: a view's rect or a point takes some 3 µs of the thread's CPU at 1,000, 10,000 and 100,000 shapes alike (`./build.sh bench`,
  "Spatial index benchmarks": held to 3 times the 1,000-shape board's and 10 µs over, since a pass over every extent costs ten times as much at ten times the
  shapes), where a hover's several searches took 2 to 5 ms of input at 100,000, and a drag from a note's dot 21.
  Each shape is filed under its paint position in every cell its extent covers (a cell is one and a half times the middle of a sample of the board's longer
  sides, at least 32 world units; the cells are in a table keyed by their coordinates, so the board has no edge and a shape dragged far away costs a cell).
  A search asks each shape it finds the same `CGRect.touches` and `ShapeIndex.mayHit` a pass over every extent asks of every one,
  so the grid only narrows which, and what it finds is what that pass finds, in paint order, each once (CanvasTests' SpatialIndexTests,
  over seeded runs of adds, moves, resizes, deletes, restacks, undos, redos and zooms, against the same search through every extent,
  debug builds' `editor.scansEveryShape`, and against an editor made afresh from the same shapes; an edge or a corner of a rect on an extent counts,
  as `touches` has it, whatever the rect's size or sign).
  A point is searched out to the greatest hit margin any kind of the registry declares (its view points divided by the zoom) and a cell more all round,
  against rounding.
  Many found are put in order by marking them in a bitmap of the paint list and reading its words, a few by sorting.
  A shape whose extent can't be filed by cell is on a short list every search reads: one with no bounds to cull it by (infinite, or not a number:
  a shape with no outline), one past a billion world units, and one that covers more cells than a shape is filed in (`SpatialGrid.mostCells`, 64:
  a frame round a neighborhood); a null extent (a shape kept aside) is in no cell.
  A rect with no bounds, or that covers more cells than a quarter of the board's shapes number, or finds more shapes than that (zoomed out as far as it goes,
  on a board of thousands), is a pass over every extent, as it was, and so is any search of a list of under 64 shapes,
  or of one with an eighth of its shapes on the short list.
  The grid is made by the first search after the paint list is built (some 9 to 12 ms at 100,000 shapes),
  filed again as a commit's stale extents are worked out (a shape that stays in the cells it was in costs two comparisons),
  let go when a commit changes the extents of more than an eighth of the board's shapes (a drag of all of it:
  made again by the next search) and when the paint list is built again, and made again when far more shapes are wide than when it was made.
  A commit that only adds shapes at the top of the stack doesn't build the paint list again (`ShapeIndex.appendAdded`):
  its plain shapes are put at the end of it, and an anchored shape (an arrow) above the last plain one, which is last too,
  and their extents are worked out and filed by the next search (some 0.03 ms at 100,000, where building the list took 40 ms, and the grid 9 more).
  Shapes that come anywhere else in the stack, any that go or move in it, an undo or a redo (anything may refer to a shape it brings back:
  an arrow bound to it is painted above it then), a shape from another board, an anchored shape above a plain shape that isn't the last,
  anything painted on top (an anchored shape with nothing to be above), and a plain shape added while some shape is on top, build it again.
- A shape whose kept geometry is hidden (`ShapeGeometry.isHidden`, K17: a bundle's member arrow,
  drawn by its lead) is left out of `paintOrder(in:)` and `forEachShape(in:)`, so the draw loop, the overlays,
  the marquee and VoiceOver's shapes in view never see it, and `shape(at:)` never hits it.
  The shape index keeps the hidden ones as a set as their entries are worked out and forgotten (`ShapeIndex.hidden`),
  so a board with none pays a test of an empty set; asking each shape's geometry instead cost a frame of 4,000 tables in view a third more
  ([benchmarks](benchmarks.md)).
  Its outline is kept, never empty (an empty one would reach everywhere).
- A `LaidOutBox` shape costs a frame one lookup in a dictionary by id when its geometry is worked out again (a kept size, nothing erased),
  and its kind's arithmetic once, the first time it is asked (a board first shown asks every shape of such kinds once;
  `./build.sh bench` holds what 10,000 stretches by a hundred gauges add to their board's first frame, and a gauge they all name changed,
  its commit and the frame after, which works out every geometry again as any commit that changes them all does: [benchmarks](benchmarks.md)).
  A drag asks no kind and no provider: the kept size holds across a move.
  A skeleton asks no provider: its paper is the kept frame (`context.shapes.frame(of:)`).
  A board preview is as stored (a plain context lays nothing out): a shape laid out smaller than it stores is drawn in its card's preview at the box it stores,
  and arrows in the preview stop at that edge, as one laid out larger is (the preview asks no provider, 2 ms a frame); the minimap's silhouettes,
  the board's bounds (Zoom to Fit, a first visit, the minimap's fit) and a Quick Look picture's size follow the laid-out frame through the kept extent:
  [editor](editor.md).
- The container that would take what's dragged (`RenderContext.isTaking`): true as the hinted shape draws, while a drag would drop into it,
  for a kind that shows it in its own look (an [inbox](inboxes.md)'s well and lip turn the accent); the core's outline is drawn over it either way.
- The hinted part (`editor.hintedPart`, set after `hintedShapeID`, which clears it whenever the hint changes):
  the hinted shape's part (a row a connection would end on, T3's lit row) is stroked in the hint's color,
  its rect from the shape's kept geometry (`ShapeGeometry.parts`), as the hint outlines the shape (`Style.hintedPart…` constants,
  `drawPart` in CanvasEditor+Drawing.swift); drawn only while the geometry lists the part, and nothing when there is no hint.
  A host or plugin that lights a row sets the shape first, then the part ([connections](connections.md) lights the row under a key being drawn).
- A frame costs what's in view and what changed, never the whole board (`./build.sh bench` holds 10,000 shapes to 16 ms, zoomed out as far as 10% goes too,
  but for the first frame zoomed out, 20 (`Budget.firstZoomedOut`),
  and 10,000 all out of view, selected or not, to 1 ms over an empty board; an outline standing off a closed shape adds to each outlined shape in view two reads
  of its path's end points and a rounded rect in place of the path, grown directly, and zoomed out, where ⌘A outlines thousands, none:
  the rings are on the frames as before).
  The dot grid under the shapes (`DotGrid`, the core's) is drawn from tiles of dots filled once, copied at whole device pixels,
  into a bitmap through a clip of the pixels the dots touch (a bitmap composites a copy's clear pixels as dearly as its dots) and into any other context
  unclipped (AppKit's context for a view's `draw(_:)` records a display list, which Core Animation renders on the GPU while the window is on screen,
  making a clip of a rect per dot into a region again for every copy: some 400 ms a frame),
  in the context's own pixel layout and space (sRGB for one no 8-bit bitmap takes, an extended range's):
  pixel for pixel the path of an ellipse per dot it replaced wherever a whole number of dots spans whole pixels (100%, and the POC's goldens at 60% and 15%,
  which hold it), and elsewhere each copy within an eighth of a pixel (a tile for each quarter-pixel step its copies need); kept while the camera doesn't move,
  some 1 to 1.5 ms of a frame at 1200 × 800 on Retina (the path took 3 to 7), CanvasTests' GridTests against that path (CanvasTesting's `drawGridAsEllipses`,
  which the benchmark reports beside it) and unclipped against clipped byte for byte (debug builds' `editor.gridClipOverride`,
  and `gridFramesClipped` and `gridFramesUnclipped` for which a frame did; CanvasUITests' Display suite holds a canvas the window displays to the unclipped
  one).
  How far apart its dots are is `CanvasEditor.dotSpacing`, for a plugin that lays two views of the board side by side and folds away a whole number of
  them between ([highlights](highlights.md)), so the canvas runs on across the seam.
  A shape's shadow (`RenderContext.fillWithShadow`: 6 world units of blur, `Style.shapeShadowBlur`,
  scaled by the zoom by hand) is left out where its fill hides it (the core's `ShapeShadows`): an opaque color, no pattern,
  the context's alpha and blend mode left as the fresh state has them (neither can be read back), and a path holding all the context draws into (its clip's box,
  a device pixel more for an edge's antialiasing; a comparison of rects first, so only a shape bigger than the view does path arithmetic, `CGPath.subtracting`),
  as a shape zoomed in past the view's edges does; the blur cost what the shape covers on screen, some 24 ms a frame at 800% on a 2× bitmap,
  where on screen the GPU blurs it (measured on screen, 1200 × 800 at 800%: 60 fps, none dropped, some 0.7 ms of the process's CPU a frame,
  with an edge or a corner in view too).
  One with an edge in view still blurs on the CPU (some 8 to 15 ms at 800%, reported); drawing it in tiles, or clipping its path to the view,
  cut that but cost more on screen (0.5 to 0.7 ms more of the main thread, or 2 to 2.7 ms of the process's CPU a frame),
  and capping the blur would change the look.
  Shapes more than 40 world units out of view (`Style.drawingPad`, for a shadow at the edge, grown by the farthest drawing offset, `worldDrawingReach`,
  for a shape shaken into view) don't draw, and outlines are asked for and stroked only for shapes whose kept extent meets that area (a plugin's rects too),
  so ⌘A costs what's in view in strokes whatever the board holds: a list of shapes outlined (the selection, the faint ones,
  a tinted group) of 32 shapes or fewer, or with half or more of them in view, is looked at shape by shape for its kept extent (nothing copied or allocated);
  a longer one with fewer in view is outlined by asking each shape in view, found in the grid, whether it is in the list (`OutlineMembers`:
  a set of the list's ids made once and kept while the list is the same, found by comparing the lists,
  which for the one a frame is handed again is a comparison of the storage they share, as many kept as the frame has lists, the selection's,
  the faint group's and one for each tinted group, and never fewer than four, so a frame of many large tinted groups, a reach's,
  finds each every frame instead of making them all again, each kept as the storage last asked with,
  so a list made afresh each frame costs one comparison a frame, never one a lookup; `editor.outlines` hands Selection's list over as it is,
  and the hint is stroked beside it, not appended, so a selection of every shape is never copied for a frame), so a shape out of view costs nothing,
  selected or not: 100,000 selected, all out of view, add nothing measurable to an empty board's frame (16 ms before),
  and a pan's frame with all of them selected at 100% costs 10 ms where nothing selected costs 8 to 9 (49 before).
  A pan works the selection's box out again only while some kind's geometry reads the camera (`editor.geometriesReadCamera`, none of the shipped kinds':
  [selection](selection.md)).
  Tinted groups (`Outlines.tinted`, a plugin's own colors: Neighbors' lights; `TintedOutlines`: a color, shapes and a `ring`;
  `Outlines` and `TintedOutlines` are `Equatable`, so a plugin that keeps what it hands over asks for a frame only when it changed) cost the same,
  each group a pass of its own, stroked first, under the faint and the full outlines (so a selected shape's accent line shows over its tint) and appended by
  `editor.outlines` in the order the plugins gave them: `Style.tintedIndicatorWidth` (2 view points,
  opaque) centered where the selection's line stands (`outlineStandoff` off a closed shape, so a quarter of a point of tint either side of the selection's 1.5),
  each ring past the first `Style.tintedRingGap` (2) and a line further out (`strokeOutlines`' `outset`, in view points, divided by the zoom,
  part of the standoff the area reaches: the rings' centers are 4, 8 and 12 off a closed shape, whole pixels at 1× and 2×),
  a skeleton's ring on its frame grown by the same (a closed outline that isn't a rect is a ring on its frame once it's past the first ring,
  since growing it costs far more), an open shape on its own path whatever the ring.
  A shape that's outlined in full too (selected, or the hint) has its tint one ring further out, clear of the selection's line, which lies over most of ring 0,
  zoomed out too: looked up only for the shapes that meet the area, a few outlined in full compared one by one (as `faint(_:leavingOut:)` does) and many through
  one set made when first asked, and nothing at all while no group or no full outline is there (`TintedRings`, made once a frame that has a group,
  and what `OverlayContext` carries; the map of every shape the groups name to its outermost ring, which an overlay's `tintedOutset(of:)` asks,
  is kept by `OutlineMembers` while the groups are the same, so a frame with a reach lit and an issue in view doesn't pass over every lit id).
  An open shape of a kind drawn as a line (`StrokedShape`, found once by the registry as `skeletonOutlines` is: an arrow, `ArrowStyle.strokeWidth`) is covered,
  not outlined along its middle: in full its tinted outline is stroked `max(tintedIndicatorWidth, width × zoom + tintedCoverPad (1))` view points wide, round,
  over its line and its heads (its `indicatorPath` holds them) rather than a stripe inside a thick line at 200% and wider than a thin one at 50%; zoomed out,
  where its skeleton is a line a point wide, the plain width; the selection's and a hover's stay thin.
  A faint outline beside tinted ones is the shape they're about, and is `Style.tintedFaintIndicatorOpacity` (0.85) instead of `faintIndicatorOpacity` (0.6) so
  it reads above them.
  `OverlayContext.tintedOutset(of:)` is how far the outermost tinted ring round a closed shape stands beyond ring 0 this frame,
  in view points (a ring is `tintedRingPitch`, 4, counting the one further out of a selected shape's tint; none for a shape with one ring or none,
  or an open one), worked out the first time any shape is asked, one pass over what's tinted,
  so an overlay that decorates outside the outline stands outside them (Validation's ring: [validation](validation.md)),
  and `greatestTintedOutset` is the most it could be, one pass over the groups, for culling;
  10,000 lit shapes out of view add some 0.35 ms to a frame and in view at 10% some 7 ms, ⌘A's rings' cost.
  Below 35% every shape but the one being edited is its skeleton (`CustomSkeleton`, else the default): a few fills, no text, shadows or pictures of its own,
  reading nothing that parses or lays out text, since a frame there draws thousands (what skeletons saved, as measured: `docs/plugin-system.md`, "Skeletons").
  Shipped: a note's frame in its color's paper (`context.colors(of:)?.paper`, the one lookup a shape; yellow without a color;
  a type's note in its white paper whatever its color, resolved once for the appearance drawn,
  and in the light a hairline just inside its edge standing for the shadow, which parted its white from a frame's:
  [types](types.md)) with its text greeked by the core's `SkeletonTextBars` (paragraphs' lines counted, never laid out, by any kind's text:
  0.52 em a column as `SkeletonText` counts them, calibrated once against string drawing, `SkeletonTextMetrics`;
  runs of text and inline runs a number of columns wide, `SkeletonTextRun`, which a kind's own runs say they are, `SkeletonTextRunConvertible`:
  a mention as wide as its pill by its stored label, Mentions' `MentionRun`, in columns, read only as far as a pill grows;
  blank or all-space paragraphs blank lines, CR, LF or CR LF ending one, a paragraph read only until it fills the lines left once something in it shows,
  text typed in the app (bridged UTF-16) read 64 code units at a time on the stack, at most the box's lines (clamped to 100,000,
  so any height counts in an `Int`), each bar over its line's x-height, 6.5 to 15 of 19), a subboard's fills and preview,
  an arrow's arc ([arrows follow tldraw](arrows.md)).
  Draw what's per shape zoomed out in batches of rects or lines, in paint order a run of one look at a time:
  Core Graphics fills those in one path for a fraction of each alone, while many curves in one path, or rounded rects stroked together,
  cost more than each alone (Validation and the core fill rings).
  The editor keeps each shape's geometry and extent, and the paint order (`ShapeIndex`), and redoes them for what each commit's `ChangeSet` names;
  it keeps the board's bounds too, and where each commit moved or reshaped shapes (damage: where the shapes it touched, and those whose geometry followed them,
  were and are), for pictures of the board kept from frame to frame (host API: `shapeBounds`, `damageMark`, `damage(since:)`).
  A render may also read the editor's services (`RenderContext.service(_:)`, as `EditContext.service(_:)` lends an editing view's; made once per frame, `lend`),
  and nothing observes a render, so a lending service calls `editor.setNeedsDisplay()` when what it lends changes (CanvasTests' RenderLendTests).
  So a definition looks at other shapes only through its `ShapeContext` (`shape(_:)`, `geometry(of:)`, `hitTest(_:shape:)`: they're tracked,
  all of `document` or `camera` isn't); a `hitTest` that reaches past the outline declares `hitMargin`;
  a paint anchor follows from its shape's props and the document's order;
  per-frame code goes through `editor.paintOrder(in:)` (an overlay through its context's) with `context.visibleRect`;
  and a service keeps per-shape state and redoes the shapes a change set names, as `ValidationEngine`, `ContentsState` and `AdornmentState` do.
- **A dim can take the chips along.**
  `Outlines.dim` is about the shapes alone unless it says `dimsAdornments` (off by default, so a hover's reach leaves the board's chips as they were):
  then the frame hands overlays the opacity each shape is drawn at (`OverlayContext.dimmedOpacity(of:)`: 1 where there is no dim, or it doesn't ask,
  or the camera is moving; else the core's for a shape that isn't kept, or the band its strength is in) and Adornments draws a shape's chips in one layer at it.
  An overlay that draws something faint over a line of its shape's paints the canvas's ground under it first (`OverlayContext.fillGround(_:)`: a frame's tab).
  Several plugins' dims are one, and one that asks makes the union ask.
  What lights what an answer came from (`formulaFaces`, [formulas](formulas.md#resting-on-one)) is the one that asks.

- **A plugin may draw on what shapes lie on** (`OverlaySpace.floor`, `Rendering/Overlay.swift`): ink on the board, under every card.
  Such an overlay is asked first, before every shape, for the board itself, then for each container as it has been painted (`OverlayContext.floor`: its id, nil
  for the board), so what it draws there is over the container's surface and under what the container holds and all that is painted over it.
  It draws each mark once, on the floor its shape lies on (`ShapeContext.container(of:)`); a mark isn't clipped to its container.
  It comes before what is drawn for several shapes over the same floor (`ShapeMerging.draw(over:in:opacity:)`), so a line stays readable over it.
  A dim doesn't quiet it, as it doesn't any overlay: under one it is asked for the board, then for every container once they are all painted.
  With no such overlay a frame does nothing more than it did, and with one it costs a call a container in view.
  CanvasTests' `floorTests` hold it.
- **A plugin may paint on a shape where the shape is painted** (`registrar.shapePaint`, `ShapePaint`, `Rendering/ShapePaint.swift`): ink over one of a
  card's rows, its paper lighter.
  It says once a frame which shapes it paints on (`painted(in:)`) and paints on each just after it is drawn (`paint(_:in:)`),
  so it lies over the shape's words and under what the board paints over the shape, where an overlay is over everything.
  It goes with the shape: drawn aside, dimmed, and marked (`editor.isMarked`), so what is left out for the distance is drawn as itself.
  A frame with nothing painted costs one question a plugin.
  CanvasTests' `shapePaintTests` hold it.
- **A plugin may raise shapes off the board** (`registrar.raisesShapes`, `ShapeRaising`, `Rendering/RaisedShapes.swift`):
  drawn up over everything on it for a while, with nothing of them changed (a highlight's lift, [highlights](highlights.md)).
  It says once a frame which are up, each through a transform of its own (`RaisedShape`).
  The frame draws the board without them, then their shadows (`drawShadows(of:in:)`), then each with what goes with it:
  what plugins paint on it, its outline, and what overlays draw on it.
  An overlay that draws on shapes says `followsRaisedShapes`, and draws once for the board and once for each shape that is up, through that one's transform.
  It finds its shapes with `OverlayContext.paintOrder(in:)`, or asks `draws(_:)` of one it knows, which tells the two apart:
  `editor.paintOrder(in:)` is for asking what is on the board, and an overlay that went by it would draw for every shape each time.
  What it draws once a frame, on no shape, it draws while `isForBoard`.
  One that doesn't say so has what it draws on a shape left lying under it, so the registry's report tells them apart
  (`overlay HandlesOverlay with raised shapes`), and a new one is seen where the shipped report is pinned.
  One that holds shapes comes up as the paper under them: what lies on it, and every line over its edge, is drawn over it again where it lies.
  A part of a shape may be up alone (`RaisedShape.part`: an arrow's words), its plugin drawing the rest (`drawUnder(_:in:)`); its outline stays on the board.
  One that shows in part (`opacity`) is drawn where it lies too, as it fades in up there with less motion asked for.
  What of a raised shape is in front of its own selection, it says too (`RaisedShape.front`: a question hung off a card): its outlines are drawn
  round that (`CGContext.clip(outside:)`), and Selection shows no handle there and presses none (`editor.frontOfSelection(of:)`).
  The shape being edited isn't raised, as its editing view lies on the board, and one two plugins raise is drawn for the first.
  Its `front` still counts: the board's outlines are drawn round that too.
  Hits, what is bound to it and pictures of the board go by where it lies.
  A render that draws up to a shape's edge asks how far up that one is (`RenderContext.raised(_:)`: an arrow's head, [arrows](arrows.md)),
  and a paint is told by `isForBoard` whether it paints on the shape where it lies or up there.
  The core raises one kind itself (`CarriedOverHint`): what a drag would put in a shape painted over it, which would hide it.
  It is whole over a container and half there over any other shape, so the row it would go in shows through.
  A frame with nothing raised costs one question a plugin.
  CanvasTests' `raisedShapeTests` hold it.
- **What is painted can be read back** (`Rendering/ViewPicture.swift`), once, as something begins, never each frame.
  `editor.pictureOfView()` is the view as it is now, in the display's pixels and colors (`viewDisplay`, which the canvas view gives):
  for a plugin that shows another place at once and slides or fades the one left out over it.
  It costs one frame, and there is none with no view.
  `editor.paper(of:in:)` is the color most of a part of a shape is painted in, words left aside: what ink over a row's words goes by, since papers are light
  or dark whatever the appearance (a subboard's card is dark in the dark one, a table's light).
  The shape is drawn alone into a few pixels.
  `editor.cornerRadius(of:)` is how round its outline is.
  CanvasTests' `viewPictureTests` hold them.
- A shape painted just below its anchor (`PaintOrderAnchored.paintsBelowAnchor`: a key, under the cards it joins) has its tinted outline (a hover's light,
  `Outlines.tinted`) stroked where it is painted, just after it in the draw loop, not with the other outlines over everything,
  so the cards above it cover its light as they cover it and the light never strikes through their words (U9, UX walk 2 structure-4);
  its plugin draws what is covered faint over them (Arrows' `ArrowUnderCardsOverlay`, [arrows](arrows.md)).
  So has one painted behind the board's shapes (`paintsBehind`, [editor](editor.md)), which the list keeps with them.
  The paint list keeps the shapes painted below their anchor (`PaintList.belowAnchor`), read once a frame,
  never once a lit shape (`ShapeIndex.belowAnchor(in:)`, brought up to date first, so the frame's first answer after a commit that dropped the list is the new
  list's: review U9-C5), nothing walked on a board with none, and `editor.shapesPaintedBelowAnchor(in:)` lists those in a rect at the cost of a look at what is
  there, none at all on a board with none (what `ArrowUnderCardsOverlay` asks each frame).
  A kind whose anchor follows containment names the shapes it follows (`paintAnchorFollowsContainment`, none by default; an arrow with a row end, its ends):
  the paint list keeps who follows whom (`follows`, `followed`) and is built again only for a commit that puts one of those, or a container holding one,
  into or out of a container (review R26: every anchored shape counted, so a note dropped into a frame on a board with one plain arrow built the list and the
  grid again).

## The minimap

- The minimap (CanvasUI's `MinimapView`, which `CanvasView.showsMinimap` hosts in the bottom-left corner of the part of the canvas the host's chrome leaves
  clear (`editor.coveredEdges`: beside the sidebar while it shows, gliding to the window's corner with it as it goes, `editorCoveredEdgesDidChange`;
  `MinimapStyle.frame(in:)`), floating as the window's chrome does (`ChromeStyle`: its frame the chrome's surface, a float's corners,
  a hairline and the float's shadow, the board drawn in a well of the canvas's own color 3 points in, its corners concentric; `MinimapStyle.boardArea(in:)`,
  the well less 3 points of padding, is what the board is fitted to: 6 points in from the minimap's edge, as before the well,
  since a kept picture is held pixel for pixel to a fresh one at that fit); View › Show Minimap, ⌃⌘M,
  remembered per board in `BoardViewState` and `BoardViewMemory`; hidden, its corner the canvas's, while the board has nothing to show, `shapeBounds` null,
  and faded in with the first shape, once the press that placed it under the minimap, or its editing, is done, at once on another board) works as tldraw's:
  the board and the viewport fitted together; a click beside the viewport eases the camera there over 320 ms, a drag moves it within tldraw's clamp,
  a double-click centers exactly.
  It draws every shape as a rough silhouette of its geometry in one color (the core's `Silhouettes`; a container, a frame, its outline, so what it holds shows),
  never its render (no text, no colors), into a bitmap of tiles kept from frame to frame (`MinimapPicture`): damage makes tiles stale,
  and each frame draws again those stale longest, within its budget (4 ms, and a tile at least),
  so a frame spends at most that on the picture however big the board, and whatever goes stale every frame, every tile has its turn.
  A plugin draws a mark of its own over it with `registrar.minimapOverlay` (`MinimapOverlay`, asked each time it draws, over the shapes and the veil,
  clipped to the picture; `MinimapContext.toMinimap` says where a place on the board is), where an outline, which fills a shape, doesn't say it.
  The selection shows in the accent color, and a hover's faint outline lighter, through `editor.outlines` (host API),
  and what a plugin outlines in colors of its own (`Outlines.tinted`) in those, each group's silhouettes first, under both, in the order they came,
  so what's lit off screen shows there.
  While any group is drawn the rest recedes and what's lit stands out: the minimap's background is laid over the picture at 40% (`MinimapStyle.litDim`),
  and what's outlined (tinted, faint and selected) is drawn after the viewport's veil, not under it, so a lit fill off screen isn't dimmed by the veil;
  with nothing tinted, neither (the picture and the order are as they were, pixel for pixel).
  A shape in several groups shows each, as the canvas draws a ring for each: every group's fill for it is inset a step further than the one before,
  a step `MinimapStyle.litInset` (1.6 minimap points) and never more than `litInsetMost` (30%) of its smaller side on a side,
  so one both pointed to and pointing back is a frame of one color round a block of the other (a tinted group's steps are its ring;
  a selected or hovered shape's, one more than the outermost ring that tints it, as the canvas draws its tint one ring out, so its accent shows inside its tint;
  a closed outline is scaled in about the middle of its bounds, so a disc stays a disc; an open shape is a line,
  and the later group's is over the earlier's) (10,000 lit add some 4 ms to the minimap's drawing, as 10,000 selected do,
  and some 8 when all 10,000 are selected too, each one's accent inset inside its tint: a set of the selected and a smaller fill for each,
  reported by the benchmark, not budgeted).
  On another board it starts afresh, never from the old board's picture, and keeps up to 8 boards' pictures (those on the path longest,
  as the editor keeps their indexes), taken back while `editor.isCurrent` says their marks are.
  Keep it that cheap.
- The zoom above it (CanvasUI's `ZoomIndicator`, `CanvasView.zoomIndicator`, always hosted, hidden at rest): "44%",
  `editor.zoomPercentage` (where the camera's headed, so a zoom command's target from its first frame), in the look of the minimap's frame (a capsule,
  as short as it is), 8 points above the minimap with their left edges in line, or in its corner while it's off or hidden.
  A change of zoom on the board shown shows it at once (a pinch, a ⌘-scroll, a zoom command, a fit, a reveal); it stays while the zoom goes on changing,
  fades out over 300 ms a second after the last change (on `editor.scheduler`), and is hidden once faded, so a snapshot of the canvas leaves it out.
  A pan doesn't show it, nor another board shown (it hides at once), nor a change before the canvas has a size,
  nor a window opening at its remembered zoom (`BoardDocument` sets the camera before the window makes its canvas,
  which takes the zoom it's made at as no change).
  It's placed again on every redraw while it shows, so it follows the minimap showing or hiding.
  When it begins to fade, VoiceOver hears the zoom it came to ("Zoom 44%"), once.
  It takes no clicks (`hitTest` is nil).
  There's no zoom menu: zooming is the gestures, and View's items and their keys.
  The canvas asks it with every redraw (`zoomMayHaveChanged`, a comparison).

## The views the canvas hosts

- The views `CanvasView` hosts, the minimap and the editing view, have the pointer where they are: over one the pointer isn't over the canvas,
  though AppKit tells the canvas it moved (its tracking area covers them), so the tool hears it leave (`pointerExited`), once,
  as it moves or is released there (the press that began editing), and nothing more until it's back on the canvas.
  So the select tool hovers no shape under a note's text (`editor.hovered` is only what another plugin sets there), `editor.pointerOverCanvas` is nil there,
  and the canvas leaves the view's cursor alone.
  Once editing ends, where the editing view was is the canvas again.
  So do the views a host puts over the canvas (the path's pill and a crumb's menu): the canvas asks the window what's at the pointer (`hitTest`),
  and where that isn't the canvas or a view it hosts the pointer is off it, under the arrow cursor, and back on the canvas the tool's cursor is set again.
  The canvas's tooltip (the tool's help, `editor.pointerHelp`, [selection](selection.md)) goes the same way:
  cleared over a hosted or covering view and when the pointer leaves, set again back on the canvas.

## Testing

- For the minimap, CanvasUITests put a `CanvasView` with `showsMinimap` in an unshown window, send `canvas.minimap` mouse events, and hold its picture,
  kept through edits, to a fresh `MinimapView`'s, pixel for pixel.
  A shape outlined in a color of its own is filled in that color, wherever it is, under the faint and selected ones, one in several groups showing each,
  inside the one before (the Minimap suite's tinted tests: the dim to 40% of the background while anything is lit and none otherwise,
  a lit fill off screen whole and a selected one over the veil only while something is lit, and the insets by 1.6 points a step, the accent inside a tint,
  and the cap on a few points across).
  Their Zoom indicator suite sets `editor.camera` and reads `canvas.zoomIndicator` (`isShowing`, `title`, `isHidden`,
  its frame and the layer's opacity animation), the fade on `h.wait`.
  A test of a canvas's subviews with nothing open expects `[canvas.zoomIndicator]`, and ParityTests hide it, since the POC had none.
- For board previews, drive a `BoardPreviews` over a `CanvasFile` (`preview(of:in:)`, `build(in:until:)` with a deadline already past for one chunk,
  far off for all; `waiting`, `keptKeys`, the picture's pixels, read back through an sRGB context of the test's own; CanvasTests' PreviewTests),
  or render twice with `renderBitmap`: the first frame asks, and with `editor.boardPreviews.frameBudget` lengthened,
  the next (after `h.wait(0)`) draws them (SubboardsTests).
  Paths against the picture: draw a preview into a gray sheet at 8 points a world unit and read an edge's blur and a line's width across it,
  `pathShapes` 0 (or `draw(…pathShapes:)` with none) drawing the picture for the control, with `tint` set to black so a pixel says how much a silhouette covers
  (PreviewTests: at 1× and 2×; the frame's number, cells out of view not counted, the picture past it, paths again after `endFrame()`);
  SubboardsTests' card at 8 pixels a point the same.
  Colors (PreviewTests, pinned to an appearance with `performAsCurrentDrawingAppearance`, colors given in sRGB and `muting` 0 so the picture holds them exactly;
  and, by default, a red tint quieted toward the gray, still red, less strong, the gray as it is): a plugin's tint for a shape over its kind's, the kind's,
  the gray with neither, a container's line in its own; three boxes red, blue, red stacked, each where it's in front, in the picture,
  as paths and as the picture enlarged; one built in the light asked for in the dark (drawn as it was, asked for again, built in the dark's colors,
  in its own place); tints changed through `editor.shapeTintsDidChange()` (the frame after drawing it as it was, the owner drawing a preview every frame,
  then the new color, no frame asked after); and two kept at a capacity of two, both drawn, both built again.
  SubboardsTests: a nested subboard in its indigo, a green one in green's `solid`, a box gray; a file's color given another value (`setColorValue`,
  no commit to the card's board) drawn as it was the frame after, never its count, then in the new value.
- A plain note's skeleton is its paper and its words' bars, at about the size its letters are drawn in, counted (`NoteLetters.greeked`, [editing](editing.md)).
- A typed note's skeleton (StickyNotes' `NoteSkeleton`): its paper (a type's white, edged in the light) and its words' bars, and,
  from `TypesStyle.skeletonRowsZoom` (14%, where a row is three pixels tall) up, its rows' bars (`context.showsTypeRowBars` is asked first,
  so below it a skeleton is what it was and no lookup is added): one bar a row (8 points, as wide as the name's columns, never laid out;
  a note that is one adds a second, `skeletonValueShare` of the value column, for each row that holds a value, red where the check marks it wrong),
  three dots for a fold, the reading state's three bars, one bar for `No fields` and for a reason, all in the text-bar fill in one `fillSkeletonText`;
  the words' bars stop above the rows (`NoteLayout.words`).
  It costs the note's `NoteLayout` (the provider's lookups and its words' kept height) and a template lookup ([types](types.md), [benchmarks](benchmarks.md)).
- For skeletons, render under 35% against the same editor with `skeletonZoom = 0` (host SPI), which draws in full at that zoom,
  as the control (StickyNotesTests' Note skeleton: bars within the text's ink rows at 30%, as long as their columns, a Japanese paragraph on the render's lines,
  a pill's width against its label as text, typed (bridged) text drawing what native text does (`isBridged`),
  a million-character paragraph drawing and costing as one that fills the box, notes 1e21 tall or wide; ArrowsTests' Arrow skeletons: the arc,
  not the chord or the two segments, its outline's heads (a triangle at each end it has one, along the arc when bent, none without), and LabelTests' drawn test:
  a labelled arrow's body whole and the picture the same as without the label; SchemasTests' render tests, which went with the schema card:
  an edit and its undo, cards 1e21 tall or wide, and drawing reading no schema); a test module without Geometry can't make a `Camera`,
  so it draws skeletons at 100% with `skeletonZoom` just over 1, where world units are view points (SubboardsTests' The card zoomed out);
  a test of what's drawn in full far out sets it to 0 (MentionsTests' memo at 20%, PreviewTests' preview too small on screen, the POC's renders).
  CanvasTests' Skeletons hold the core (a custom skeleton against the render either side of 35%, the default's gray and forms at 1× and 2×,
  a shape under a pixel the one device pixel its middle is in, even on a pixel's corner, the shape being edited in full, the switch, a drawing offset,
  previews asked only in full, outlines culled, outlines of skeletons and rings, `CustomSkeletonOutline`,
  `drawsSkeletonsDidChange` once each way) and its Skeleton text `SkeletonText` (scalars, joiners, a substring and a bridged string, fuzzed),
  SelectionTests' Skeletons faces off on skeletons, a face pressed in full not clicked once its shape is a skeleton by the release,
  the hover looked at again as the level flips (from the camera and from `skeletonZoom`) and the kept selection bounds (`selectionBoundsWorkedOut`),
  and CompositionTests' `skeletonsShippedTests` the shipped pieces together (every shipped shape, a subboard, notes, an arrow, a locked note, a type note,
  saying nothing at 30% but the titles on the shapes, with no pill and no lock, and all in full at 35%, the note being edited in full,
  a mention's pill no face at 30% in the app's canvas view).
  `renderBitmap` at a scale other than 1 reads pixels with `pixel(_:at:scale:)`; `changedPixels` reads one pixel a point, so it holds only at 1×.
- For shadows, CanvasTests' Shadows draw a kind of their own (`Slab`: a rounded rect or an L, at an opacity) at 800%, at 1× and 2×,
  and compare each frame byte for byte with the same frame with every shadow drawn (debug builds' `editor.shadowsAlwaysDrawn`),
  counting what was left out (`editor.shadowsSkipped`): left out with the view inside the shape, and drawn with its edge on the view's edge, an edge in view,
  a translucent fill, an L whose bounds hold the view but whose notch is in it, and a shape shaken onto the view;
  and a frame clipped to a rect inside the shape leaves it out though its edge is in view (what's drawn into decides, as AppKit's dirty rect clips:
  `renderBitmap`'s `clip`).
- Outlines' strokes (the core's, `strokeOutlines`): the closed shapes' outlines of a group share one path, and each open shape's line,
  and its cover (a `StrokedShape`'s, tinted), has a path of its own (`LinePaths`), stroked one after another,
  also zoomed out (a skeleton's line) and for a selected arrow's: Core Graphics strokes one path of thousands of overlapping round-capped lines super-linearly
  (2,561 lit arrows at 10% added 1.9 s a frame, 8,700 added 58 s), and a path each costs a few microseconds a shape however many cross.
  A translucent color stroked as several paths goes into one transparency layer, so overlaps aren't doubled.
  `OutlineBenchmarks.swift` (`Budget.litArrow`, 15 µs a lit shape, and `litArrowGrowth`, a shape's cost at 8,000 lit within twice its cost at 2,500; some 9 µs,
  and 164 and 2,963 µs a shape before) holds it.
- A tinted group's line width (`TintedOutlines.width`, view points; nil is `Style.tintedIndicatorWidth`, 2): the line is that wide at every zoom,
  centered where the core's is, a ring's place the ring's (`tintedRingPitch` is the core's width and gap, whatever the width),
  an open shape's cover never narrower than it, a skeleton's ring that wide; the minimap ignores it.
  CanvasTests' OutlineStrokeTests hold it.
- A dashed tinted group (`TintedOutlines.dashed`, part of what makes two groups equal; `DashedStroke` in `Rendering/`):
  the same path in the same ring as its full line, stroked with `Style.dashOn` on and `Style.dashOff` off, view points at every zoom, butt-capped.
  Each closed subpath's dash is stretched so a whole number goes round it, so no dash is cut where it starts; an open shape's is the dash as it is.
  An arrow's stand in for its line, which the frame leaves out (`clipOutLine`: the line by itself, `StrokedShape.linePath`,
  so its words and their frame are drawn as they are); zoomed out the ring on the frame is the rect stroked in dashes in place of the filled ring.
  A group that is not dashed takes none of this path.
  `TintedOutlines.linesAlone` (an answer's light, [formulas](formulas.md)) covers an open shape along `linePath` in place of its `indicatorPath`:
  an arrow lit to be followed has no frame round its words, where a hover's light ([neighbors](neighbors.md)) outlines the arrow whole.
  CanvasTests' OutlineStrokeTests hold it (gaps, at 1x, in and out, none in a full line).
- Rows lit in a tinted group's color (`TintedOutlines.parts`, `PartAddress`es, whether or not the group outlines their shapes):
  each row's rect from its shape's kept geometry, drawn after the group's rings by `drawPart(_:of:in:width:fill:context:shapes:)`, the hinted part's own code:
  as far inside (`Style.hintedPartInset`) and as round, stroked `Style.tintedPartWidth` (1.5 view points at every zoom, where the hinted one's is 2,
  since several may be lit at once) and filled with `tintedPartFillOpacity` (0.12) of the color, over the shape's words,
  which read as they did (judged from renders at 100% in both appearances).
  Only a row the shape shows (`PartFrame.isShown`), of a shape in view (its kept extent) drawn in full, never a skeleton; the minimap ignores them,
  and a group that lights none costs an empty loop.
  A few rows (32) are each looked up; of more, those of the shapes in view are, each shape asked for its rows among them (`OutlineMembers.rows(of:)`,
  kept while the list is the same, as a long list of shapes' members are), so a request of thousands of rows costs a frame the shapes in view (the second figure
  of `Budget.tintedGroupsFrame`, [benchmarks](benchmarks.md)).
  A row lies on its shape's paper, light on the dark canvas too, so a group that fades its rows gives a translucent color: one mixed toward the dark canvas,
  as Neighbors' rings are, is darkest on the paper where it should be faintest.
  CanvasTests' `litRowTests` (`LitRowTests.swift`) hold it by pixels, many lit the same as few.
- The dim (`Outlines.dim: Dimming?`, `Dimming(focus: [ShapeID: CGFloat])`, in `Rendering/Overlay.swift`; `docs/plugin-system.md` "The rest dimmed"):
  the shapes kept, each at a strength 0…1 (one that isn't a number, or is infinite, is 0: set in `init` and `joined(with:)`,
  and read as 0 by the frame whatever a plugin writes to `focus` later); `rest` says how far the others are from the dimmed opacity (0, the default, is at it,
  1 as they are: a dim on its way in or out), and `editor.boardDim` is the one dim every plugin's come to, for a light that takes over from another's;
  the rest of the board in view drawn at the core's opacity (`Style.dimmedOpacityLight` 0.45, `dimmedOpacityDark` 0.30: never a plugin's number,
  read from the appearance drawn in), a kept shape under 1 between in ten bands (`Style.dimBands`, alpha = dim + (1 − dim) × (band + ½) / 10;
  0.995 and over is full).
  `outlinesAndHint` joins plugins' dims (`Dimming.joined`: the union, each shape at its strongest, `rest` at its least;
  the first plugin's is taken as it is) and a session that hides outlines has none.
  `Outlines.undimmed` names shapes drawn as they are under whatever dim there is, and asks for none itself: what a plugin that lights part of a shape by its
  own drawing hands over (a page whose words are the hovered note's), so another plugin's dim doesn't fade what it lit.
  `draw(in:)` with a dim goes through `drawDimmed`, over the shapes in view with their kept extents (`forEachShape(in:)`, the rule `paintOrder(in:)` is),
  in paint order: first every container (`registry.isContainer`: a kind that holds shapes on a board, kept or not) in one pass,
  each at its own opacity (a kept one at its band's alpha, or as it is at full; one that isn't kept at the dimmed opacity),
  consecutive ones of the same opacity in one transparency layer, so a lit frame inside a dimmed one stays over it and what a frame holds is drawn over it;
  then every other shape not kept in one layer; the other kept shapes under 1, a layer per band in use, faintest first; the kept at full.
  Each layer is clipped to the union of its shapes' extents (grown by `drawingPad` and the farthest drawing offset) within what the frame draws,
  so a layer costs what it holds, not the view: 48 kept frames at alternating strengths, each a layer,
  add some 12 ms where a layer of the whole view each would be some 170.
  Nothing is drawn twice, and the grid, outlines and overlays are not dimmed; the minimap doesn't draw it.
  A full-view layer costs some 3.5 ms over a 1,200 × 800 view whatever it holds, so a dim costs one layer plus one per strength band in use (`dimFrame100` 14
  ms, `dimFrame10` 18 ms, held for one layer and three bands; ten bands 31 and 35 ms, reported; `dimFrames` 25 ms, 48 kept frames;
  the on-screen cost is for the frame probe).
  While the camera moves the dim is left out (`Style.dimCameraRest`, 150 ms): every camera change goes through `camera`'s didSet, which,
  when the camera really changed (a camera set to the value it has is no motion), notes when (`cameraLastMoved`, a read of `scheduler`'s clock, no timer:
  a camera that moves with nothing dimmed costs nothing); a frame with a dim drawn less than 150 ms after the last change draws the paint order as it does with
  none, the tinted rings and every other outline exactly as ever, and records that it left a dim out (`dimLeftOut`) and, if none is set,
  sets the timer (`drawDimWhenCameraRests`) for what is left of the wait, which asks again if the camera moved meanwhile and, once it has rested,
  asks the canvas to draw (`setNeedsDisplay`) only if a frame left a dim out: a pan with nothing dimmed costs no extra frame.
  Why: an on-screen probe found a pan or pinch with the reach's dim shown dropping frames (about 41 a second around the Queries card with ⌥ held,
  where a hover alone held 59), most of it Core Animation rendering the dim's layers (Metal flushed some five times as often), not the canvas's recording;
  a board in motion isn't read for what it dims.
  The plugin's side is untouched (it keeps offering its dim), a drag still hides outlines as it did, and the minimap draws no dim.
  A board picture (`BoardPicture`) sets its camera and draws at once, so one with a dim would leave it out: none has, a picture's outlines come from no hover;
  an editor on a stopped clock (a rehearsal's copy) never rests, so it would too.
  What counts as moving is the camera's changes, whoever makes them: a scroll, a pinch, a hand drag, a slide and an animation,
  but also the moves the editor makes of its own (the caret kept in view, the view kept when the inspector slides in or a shape is revealed),
  each dropping the dim and bringing it back 150 ms after; a window resize that moves no camera isn't motion, and its frames keep the dim.
  A notched mouse wheel, its events spaced as the person turns it, blinks the dim out and back between notches (`Style.dimCameraRest`'s comment).
  The hover is not looked at again when the camera rests: a scroll under a still pointer leaves the dim for the shape last hovered, as it did before.
  CanvasTests' DimTests hold it (a lit frame inside an unlit one, read at its edge, at full and faded; a strength that isn't a number or is infinite; and,
  on the manual scheduler, a pan leaving the dim out with a ring still drawn and the canvas asked to draw once 150 ms after,
  changes 100 ms apart keeping it out until 150 ms after the last, a camera set to its own value no motion, no frame asked for with no dim,
  an animation of the camera, a dim let go while the camera moved asking for no frame, and one that first shows while it moves).
  `ReachBenchmarks` hold the frame while the camera moves (`reachFrameMoving100`, `reachFrameMoving10`: [benchmarks](benchmarks.md)).
- Many large tinted groups (OutlineStrokeTests): twelve groups of 40 shapes with one in view each make a set each once,
  kept through frames and a pan in any order they're drawn, and one map of rings for them all,
  made again only when a group changes (debug builds' `outlineSetsMade` and `tintedRingMapsMade`);
  BenchmarkTests' twenty groups of 2,000 on 20,000 boxes (`Budget.tintedGroupsFrame`).
- For outlines, `EditorHarness` draws them on the shapes' edges (`editor.outlineStandoff = 0`, host SPI, as the POC's goldens are drawn),
  so the pixel tests written before outlines stood off, which read the selection, a hover and the hint at an edge, hold for whatever kind they draw;
  a test of the standoff sets it to what ships (`Style.outlineStandoff`, 4), and an editor made another way (`ShippedPlugins.makeEditor` in CompositionTests)
  has it already.
  CanvasTests' Outlines hold the core: a box's outline 4 view points off each side at 100% and 200% (constant on screen, never over the shape),
  corners concentric (a rounded rect's grow by the gap, a plain rect's are the gap's radius: single pixels on the diagonal),
  a hover's faint outline and the hint where the selection's is, a diamond grown by path arithmetic, an open shape stroked on its own path,
  a tinted group's line in its color 2 points wide, 4 off the edge at 100% and 200% with a second ring 4 further out (corners concentric,
  a gap of 2 whole pixels), under the selection's and a hover's line, a selected shape's tint a ring further out (8 off, the hint too, a hover not,
  with a few selected and many, zoomed out too), a hover's faint outline stronger beside tints (0.85, and 0.6 once there are none),
  and as faint as alone beside tints that ring what they're about themselves (`Outlines.outlinesSubject`),
  a skeleton's ring and its grown second one, an open shape on its path whatever the ring and, of a kind drawn as a line (CanvasTesting's `Cable`, 6 wide),
  covered at 50%, 100% and 200% (as many view points of tint across it as the line and one more, none of the line left,
  round past its end) and the plain 2 points zoomed out, the selection's and a hover's as thin as ever,
  what `tintedOutset(of:)` tells an overlay (`OutsetProbe`: none, one ring, rings, the selected shift, an open shape, any zoom) and `greatestTintedOutset`,
  none while a session hides outlines, and `editor.outlines.tinted` merged from two plugins in order, none with a standoff of 0,
  the skeleton's ring zoomed out unchanged by it, the box around several off the same distance, a shape drawn away from where it is,
  and `outlinePath(of:)` and `outlineGap` (debug builds' `outlinesGrownByArithmetic`: a rect and a rounded rect none, a diamond one,
  which also tells whether `RoundedBox.of` reads the paths `CGPath(roundedRect:)` makes); SubboardsTests' The card and Skeletons hold a subboard to the core's
  rule (4 off its border and never over the card; zoomed out, on its frame); ValidationTests the ring 7 out of a closed shape's edge at 100% and 200%,
  clear of the outline's line, 3 out of an open shape's, and following the standoff, and outside the tinted rings (4 further out for a shape in two lights or
  selected and lit, 3 + 4 out of the frame zoomed out, an open shape's where it was, grown again when the tint changes and a ring just out of view reaching in);
  CompositionTests' ShippedTests the same ring on a note, and `outlinesShippedTests` every shipped box kind in the app's own editors (4 off the edge,
  corners concentric with each kind's radius, none grown by arithmetic, an arrow's on its line), and an arrow's ring once round a pill, words or both in its
  line, red and orange, at 30%, 100% and 200% (CanvasTests' Outlines hold the growing: once round a closed piece of an open path, both sides of a loop of line).
  ParityTests set `outlineStandoff = 0` beside `skeletonZoom`.
- For the grid, CanvasTests' SpatialIndexTests drive editors over seeded random boards (boxes, discs, wires hit within a margin, tags with no outline,
  links and markers that follow other shapes, boxes wider than any cell, boxes of no size,
  badges that read the zoom) through a run of changes (a few shapes moved, one far, most of them, resized, added, deleted, brought to the front,
  sent to the back, put above another, undone, redone, the zoom changed), and after each ask random rects and points (small to board-sized,
  a few with a negative size) of the editor with the grid, of the same editor with `scansEveryShape` (debug builds),
  and of an editor made afresh from the same document (which also holds the paint order and the extents it kept): the same shapes in the same order.
  Also rects whose edges are the extents' (an edge or a corner counts), rects with no bounds, not a number or far off the board, shapes kept aside (no extent),
  hit margins at four zooms, a board of wide shapes only, a cluster with outliers a hundred million units off,
  and one of overlapping boxes found many times over (the bitmap against the sort); when the paint list and the grid are made (debug builds' `paintListsBuilt`
  and `spatialGridsMade`: shapes added on top, in one commit or several, an anchored shape above the last plain one, and the plain shape after it,
  build neither; a tag above the middle of the stack, one on top and a plain shape under it, a deletion, a restack,
  an addition with a restack or a deletion in the commit, an undo, a redo build the list again; five shapes moved at a time are filed again in the one grid,
  three quarters of the board make another), a tag whose target comes later painted above it, `shapes(mayHit:)` against `hitTest` over every shape,
  in the document's order, and every shape in a transaction's context, and the outlines (a long list with few shapes in view drawn byte for byte as
  `scansEveryShape` draws it, the set made once for the list and again for another, the hint and a faint group over it, a tinted group at 100% and 20%:
  `outlineSetsMade`).
  SelectionTests' Skeletons hold the selection's bounds kept through a pan and a zoom while no geometry reads the camera.
- For the pointer over the views the canvas hosts, CanvasUITests' Pointer suite sends a `CanvasView` editing a card (CanvasTesting) moves and releases,
  and reads what a probe tool heard (`PointerLog`); CanvasUITests' HelpTests checks the tooltip over the same views; CanvasUITests can't import Selection,
  so CompositionTests' canvas view tests check `editor.hovered` over a note being edited.
