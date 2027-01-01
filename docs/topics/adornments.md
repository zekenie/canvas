# Adornments

Adornments, the small things shown on a shape (Titles' pill and tab, Locking's chip): placing one, its places, layout,
the tab on the top edge and how tabs give way across shapes, drawing, pointing, reaching a clickable one with the keys, and cost, and how to test them.

Related: [titles](titles.md), [locking](locking.md), [selection](selection.md), [keyboard navigation](keyboard-navigation.md), [drawing](drawing.md),
[validation](validation.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Adornments](../plugin-system.md#adornments).

## Architecture

- Adornments (platform, a surface, on Selection) lays out and draws the small things shown on a shape, just outside it or on its corner,
  from what the shape knows: Titles' pill (`TitlePill`) and Locking's lock (`LockChip`) are adornments.
  An adornment is a type (`Adornment`: its `placement` and its `order`, an `Order` as a tab's is ([plugins and kinds](plugins-and-kinds.md)):
  where it first appears in its place by default, a kind's own first, then every kind's in plugin order; `.last` for a state that comes and goes, farthest out,
  so the rest keep their places (Locking's lock, Publishing's crossed eye, after it in plugin order);
  one that goes with another right after it (Types' chips `.after(TitlePill.self)`); the report says it, `adornment LockChip last → every shape holding locked`,
  and the registry refuses adornments placed beside each other in a circle), never a record.
  Any plugin places one, on kinds it defines or not: `x.adornment(A.self) { shape in … }` for a kind's own (a horizontal's opt-in sugar may call it,
  so opting in brings the adornment), `registrar.adornment(A.self, on: Kind.self) { … }` for another plugin's kind,
  and `scope.adornment(A.self) { shape, context in … }` on the kinds a scope reaches
  (`registrar.forShapes(holding: LockedProperty.self) { lock in lock.adornment(LockChip.self) { … } }`: Locking's lock goes only on kinds that can be locked;
  `forShapes(adopting: .titlePill)`, Titles' pill on the kinds whose title shows one; [plugins and kinds](plugins-and-kinds.md)),
  which the registry resolves once a kind (`ShapeAdornments` takes scopes: one for every kind with none is refused).
  A kind's own takes the place of a scoped one of the same type, and one adornment twice on a kind is a conflict (`ShapeAdornments` is keyed).
  A label is an `AdornmentLabel` (one line of text, after a small SF Symbol if it names one, `AdornmentLabel(title, systemImage:)`,
  in a place as wide as the text is tall, a little softer than the text unless the label says `brightSymbol()` (as white as the text,
  for a symbol that is itself the news); or an SF Symbol alone in a disc; `tone: .success` is green; `counted(_:)`, a number after its text, and `line(_:ink:)`,
  plain text with no capsule: **Plain text and a number** below; `opacity(_:)`, `compact(_:)`:
  a narrower face the label takes at the row's right end when the full one would leave the left end's text, a title's pill,
  cut short or out and the narrower one gives it more room, below), or nil for none on that shape, and every plugin's looks alike.
  It reads only its shape, the registry, and services that call `editor.adornmentsDidChange(for:)` when what they keep changes (`ChipFade`'s fading chips).
  Places (`AdornmentPlacement`; a fourth, a label's lead, is **A label's lead** below): the row 9 points above the top edge (13 over a tab on it, `tabRowLift`,
  below), 18 tall, from its left end (`aboveTopLeft`: text gives way to what's at the other end, ending in "…", and needs 30 points,
  and its symbol's place more) and from its right end (`aboveTopRight`: whole); the top-right corner (`onTopRightCorner`: 16 tall, centered on the top edge,
  from 6 points past the right edge).
  `ChipFade` (a public service of `AdornmentsPlugin`, per editor) is the linger-and-fade state every chip that shows a moment shares (Locking's open lock;
  Publishing's open eye): a plugin `show`s a chip on a shape (`fade.show(A.self, on: id)`: in full for 1500 ms,
  re-looked at every 500 ms while the pointer's on it, then 300 ms of fading in 16 ms frames on `editor.scheduler`, each frame `adornmentsDidChange`),
  reads `opacity(of:on:)` from its label (nil when not showing), and `hide`s it (returns whether it was showing) or asks `isShowing`;
  keyed by chip (its type's identity, so asking makes no `AdornmentID`) and shape, so two chips on one shape fade apart,
  every ask a dictionary hit and nothing while no chip shows (a commit asks about each shape it deletes, a frame about each in view;
  Locking and Publishing find the service once), `show` on a showing chip starts its linger over,
  a deleted shape's chips go (told once) and another board shown stops all; the caller tells Adornments for what `show` and `hide` do,
  once for all it changes (`AdornmentStyle` holds the times).
  The compact face is the layout's (`AdornmentLayout.Item.compact`, pure): after the row is laid out in full,
  if some left-end text isn't whole (cut short or out), the right end's items that have a compact face take it, nearest the edge first:
  the fewest that give the left-end texts as much width in all as every one of them does (so one already whole goes no farther),
  and every one when even that shows no text; if the full faces show every text whole, or the row has no text at its left end, none is.
  So as a shape widens, however narrow it starts, the faces change once: compact, until the full faces and the whole text fit together, then full,
  where the earlier rules flipped the chip full, compact and full again; only `aboveTopRight` items take one, an item without one costs nothing,
  the compact face is made with the label (`LaidOutAdornments.compactFaces`, counted by `adornmentFacesMade`),
  is the label `adornmentFrames(of:)` reports where taken, and fades with the label (`opacity(_:)` sets both).
  Each place is a run, 4 points apart, so on one shape none overlap, by construction (`AdornmentLayout`, pure);
  the row's right end and the corner reach no more than 200 points (what would is left out), and its left end stays within the shape's width,
  or runs on past its right edge, with nothing at the right end, over the free board (**A title running on**, below), which bound culling and hit testing;
  sizes are view points, constant down to 25% (a tab's at every zoom: **The tab on the top edge**, below).
  Below 35% a shape drawn as a skeleton (`editor.drawsSkeleton(of:)`) shows no adornments but its tab: nothing else is made, laid out,
  drawn or pointed at for it, and a shape whose kind has no tab has nothing made at all (`laidOut(_:tabsOnly:)`; what a title says is said on the shape instead,
  Titles' cover, or its tab); the shape being edited, drawn in full, keeps its own, in full, text and all.
  Drawing, hit testing and `adornmentFrames(of:)` all go by `drawsSkeleton(of:)` (the overlay reads the shape being edited once a frame,
  and returns at once with nothing to draw), so what's hit is what's drawn (a lock can't be clicked on a skeleton, and the edited shape's pill is hit in full).
  `AdornmentState` keeps each shape's labels with their faces (text set and measured, symbols' images), made together for what's drawn or pointed at,
  and drops them for what each commit's `ChangeSet` names but for the shapes that only moved (labels are laid out against the shape's bounds when asked,
  never kept at a place, so a drag of thousands makes none again; CacheTests), a group's "+N" faces made once for each text and place (the same on every shape);
  read as services hear a commit, it has heard it (looking it up has it hear the commit first: [editor](editor.md));
  what `adornmentsDidChange` is told has its leads looked at once every service has settled the change being delivered, if one is (`editor.onceSettled`),
  and when a pill's room moved the select tool then looks again under the pointer; on `drawsSkeletonsDidChange` it lets everything kept go as skeletons start or
  stop (the edited shape's are made again as it's drawn; a skeleton's kept labels are its tab's alone, `LaidOutAdornments.tabsOnly`), and nothing more:
  Selection hears it too and looks again under a still pointer, buttons first, for a button come or gone.
  `AdornmentOverlay` draws them in one pass over `context.paintOrder(in:)` (and, after it, those of the shapes waiting to be placed,
  `editor.placeLater` ([editor](editor.md)): `OverlayContext.pendingShapes`, each laid out afresh against `pendingContext` and kept for none
  (`laidOut(_:keeping: false)`), drawn faint inside `drawingPending`, never hovered or pressed, and none zoomed out,
  as a skeleton shows none) (the view grown by `context.worldDrawingReach` too, so a shape shaken into view shows them), above every shape,
  where the shape is drawn (a shake moves them), never in the minimap; once labels are kept,
  a frame allocates nothing per adorned shape (one slots buffer a frame, `AdornmentLayout.slots(of:width:into:)`,
  and the hovered and pressed buttons read once and compared field by field, never boxed).
  A `ClickableAdornment` (the lock) is a canvas button, whose `click(_:in:)` gets an `AdornmentClick` (the shape, the label's `AdornmentTag`,
  the chip's rect in world units, `isOverflow`), and its shape's only for the context menu; any other adornment is its shape for the select tool,
  hover and a double-click, and every adornment, the lock too, for the context menu (Selection's `DecorationHits`).
  `editor.adornmentFrames(of:)` is where each of a shape's is, in world units.
  `editor.adornmentExtent(of:)` is how far above its top edge a shape reaches with the adornments it would show at 100% zoom (`AdornmentLayout.extent(of:in:)`,
  pure: 27 view points for the row, 31 for it over a tab, 8 for the corner, 0 for none, text left out for want of room counting for nothing),
  asked of any record, on a board or not, and keeping nothing for it (`AdornmentState.laidOut(_:keeping:)`):
  `canvas measure`'s `above` ([command line](command-line.md)).
  The same number is what Adornments gives a container that keeps a line (`registrar.roomOver`, [containers](containers.md)),
  so a title's pill is clear of what stands over it there.
  `adornmentsDidChange(for:)` has that room looked at again (`roomOverDidChange`), as a constraint's funnel is known only once its step is committed.
  Debug builds count the shapes whose labels are kept (`adornmentsKept`, those with none too), those that show something,
  their faces made (`adornmentFacesKept`), and the faces made (`adornmentFacesMade`).

**The tab on the top edge.**
`AdornmentPlacement.onTopEdge` is a tab on a closed shape's top edge, half above it and half below (`AdornmentLayout.tabHeight`, 18),
from `tabInset` (10) in from its left end, as long as its text and no longer than the edge leaves it (`tabEndGap`, 4, short of its right end),
ending in "…" and needing `minTextRoom` and its lead, as text in the row does (a symbol its width);
a shape must reach `tabLeastDepth` (12) past the edge for the tab's inner half to lie on it.
On a shape at least twice as tall as it is wide, it turns down the left edge, reading downward, where that shows more of its text (`Tab.isTurned`;
flat wherever flat shows it whole, and while the shape is edited, `TabRequest.staysFlat`, since its name may be typed over it, on a line: [titles](titles.md)).
It is the one place shown zoomed out, on a skeleton, and the same size on screen at every zoom (`Slot.tabUnit`, 1 / zoom,
where the rest shrink below `fullSizeZoom`): what names a shape that holds others (Titles' `TitleTab`, a frame's title).
On a shape with a tab the row above is lifted `tabRowLift` (`spacing`, 4) to clear it and its left end starts at `tabInset`, where the tab does,
so a frame's type chips sit over its title's tab as a note's follow its pill; the row reaches `rowReach` (`rowGap` + `rowHeight` + `tabRowLift`, 31) above the
edge, which `area(showing:scale:)` and `reach(ofClosed:)` go by, and the header says y −31 … 8 (−27 … 8 with no tab).
A placeholder's isn't shown zoomed out (it names nothing).
One whose type says `standsByTab` (what's said beside a name: a note's "used in …") stands on a flat tab's line instead, `spacing` after it,
so a frame's reads as a note's does beside its pill. The tab's text is cut to leave it that room (`TabRequest.trailing`, `trailing(of:)`),
and tabs on other shapes give way to the two together; where the edge has no room for both, or the tab is turned or left out, it's in the row.
On the line it lies over the shape's edge, so it's drawn on paper (`Slot.isByTab`), and a light tint doesn't let the edge through.
Tabs on different shapes give way to each other: `AdornmentLayout.tabs(_:)` (pure) places them in the order given,
each slid along its edge past the tabs placed before it that it would come within `spacing` of, and left out where its edge has no room left;
`AdornmentState.tabs(in:)` asks its two halves (`textTabs`, then `grown` by what each says after its text,
the tabs giving way to rows in between) for the shapes with a tab in a region (the view, and `tabMargin`, 240 view points, past it,
so a tab just outside pushes as it would with the view moved a little) in rank: every title before any placeholder (a word that names nothing never pushes a
name along), then the outermost first (fewest containers, `CanvasDocument.containers(of:containingKinds:)`), then the larger, the higher, the farther left,
then paint order.
What it places is kept (`PlacedTabs`, the last four placings) while the region, the zoom, the shape being edited and `generation` are as they were;
`generation` moves only for what changes where a tab goes (a shape with a tab, or one placed last, added, changed, removed or its labels forgotten;
a board shown; the level of detail), and a shape in a container (the tabs give way to its row), so a fading chip places none again.
The overlay places for the view it draws (`drawnTabs(in:)`), and pointing and `adornmentFrames(of:)` for that same region where what's asked about meets it
(`tabRegion(around:)`; else the view the editor has, `viewportSize` through the camera; else what's asked about alone), so what's hit is what's drawn;
a tab is hit as its rounded rect is drawn (`AdornmentLayout.distance(from:to:radius:)`).
Zoomed out the overlay draws the shapes it placed tabs for, in paint order, and the shape being edited in full; a press on a tab is on its shape,
zoomed out too.
Drawn with a tab's corners (`tabRadius`, 5) where everything else is a capsule, turned a quarter where it's turned (`AdornmentStyle.draw(…turned:)`),
in its label's tint, whose `edge` (`AdornmentTint.edge`) is the line inside it in place of a light tint's.
`AdornmentLayout.extent(of:in:height:)` counts a tab that lies flat on the shape as reaching 9 above (none for a shape too short for one,
or one whose tab turns).
One to a shape, the first contribution there that shows anything.
Cost: a look at each shape in the region (a kind's lookup) and a sort of those with a tab, once a frame; skeletons with no tab nothing.

**A title running on.**
A row with text at its left end and nothing at its right end, on a closed shape, runs on past the shape's right edge as far as its texts need and the board is
free, instead of being cut at the edge: `AdornmentLayout.wantedRun(of:width:)` (pure: the ungrouped left items' widths with their gaps,
from the tab's inset over a tab, and the "+N" of a group after them, less the width; 0 with anything at the right end or no text;
`maxRun` at most) is what it asks, `AdornmentState.clearRun(of:over:)` what the board leaves it (the row's band right of the shape:
stopping `spacing` short of the first other closed shape whose body, or whose row over it as far as `rowReach`, is in it;
one starting at or left of the band's start leaves none, as before; a shape holding this one, and an open shape, are not in the way),
`slots` and `frames(of:width:slant:run:tabTop:)` the run it is given.
Every pill starts at its own shape's left edge and stops before the next shape, so no order or state is shared.
It costs a grid lookup (`paintOrder`) for each title that would be cut, nothing for the rest; `reach(ofClosed:)` reaches `maxRun` right of the shape.
`canvas measure` and draw's fitting read `extent` and `leastWidth`, which take no run, so no shape drawn changes size.

**Clear of a container's tab.**
A container's tab gives way to the rows of the shapes in it, at every zoom, and a row never moves off its shape (a tab keeps its size on screen and a shape's
inset doesn't, so zoomed out a note at a frame's top-left would have its pill under the frame's tab; a tab names something large,
a pill something small right under it).
`AdornmentState.giveWay(to:placed:starts:values:unit:)`, in placing the tabs (`tabs(in:)`, asked whenever any kind has a tab),
gathers every closed shape in a container in the region (`document.containers(of:containingKinds:)`) and, for each container's placed tab,
tests the tab's rect (grown by `spacing` and by one lift upward) against the shape's widest row first,
so a row is laid out (`laidOut(record)` with `slots(of:…, tabs: nil)`, the row's slots but its tab; drawn as a skeleton,
the `RowZoomedOut` contribution's rect) only for a shape a tab can meet.
Containers go deepest first; a container's own tab inside another counts as a row of the outer tab.
A tab that rises does it from where it would be alone (`starts`), not from where it was slid past the tab of a container around it,
and so does one under which a tab inside its container rose: so nested tabs stand one over the next, each over its own container's corner,
and none rises onto the edge of a container whose own tab is elsewhere, where it would read as that one's title.
A flat tab goes up off its edge, its bottom `spacing` above the highest row it meets, a turned one left of them,
and then is looked at again against all the container's rows, a lifted tab being able to meet a higher one, three times at most.
Where the lifted place lies on another shape or tab, it goes left of the container's edge if that is clear, else up anyway (review U13-C1, E3).
A shape's own row over its tab rides on it (`AdornmentLayout.frames(of:width:slant:tabTop:)`: 4 above the tab's top wherever that is,
so a frame's type chips and lock are over a lifted tab too), and `liftedReach` bounds how far above its edge a container's row can then be
(`area(showing:scale:)`).
The overlay, hit testing and `adornmentFrames(of:)` all go by the placed tabs, so what's hit is what's drawn (a shape is found by its tab's place,
which may be well off its edge).
Where a shape keeps something in its row zoomed out (`RowZoomedOut`, the point `ShapeRowsZoomedOut`, `scope.rowZoomedOut { shape, context in … }`, scoped:
Titles' bar, on the shapes with a pill, nil for a kind with none) the tab gives way to it as to a pill.
The placed tabs are kept while nothing they're placed by changes: a commit to a shape with a tab, or in a container, or removing one (`rowShapesPlaced`,
as `tabShapesPlaced`), places them again, once a frame, as any commit does while one has risen (`tabRose`: a shape in no container may come where it rose).
It names no kind: any pill in any container with a tab.

**Plain text and a number.**
`AdornmentLabel.line(_:ink:)` is plain text with no capsule (`lineInk`, `isLine`), in the 11-point system font,
in `.primary` (the canvas's label color) or `.secondary` (the softer one), set once in each appearance
(`AdornmentStyle.Face.line(light:dark:size:ascent:width:)`, two Core Text lines chosen by `NSAppearance.currentDrawing()` when drawn,
`CTLineDraw` at the baseline a string drawn at the frame's top sets, a whole `ascent` below it: pixel for pixel what string drawing drew,
which typeset the text again each draw), laid out in the row as a chip of its width is and drawn with no look for hover or press:
Types' `from` and `to` above an end's arrow ([types](types.md)).
`AdornmentLabel.counted(_:)` (`count`) puts a number after a chip's text, `AdornmentStyle.countGap` (4) past it, in the text's ink at `countStrength` (60%):
the chip is wider by the gap and the number (`AdornmentStyle.countRoom(of:in:)`), and the row's layout counts that room with the text's lead
(`ShownAdornment.lead`), so where the text gives way it is cut and the number stays whole at the capsule's right end.
It is part of what makes two labels equal, none for a symbol alone or a negative number, and its copies keep it (`wrong()`, `tinted(_:)`, `tagged(_:)`,
`opacity(_:)`).
Types' relationship chip on an arrow says with it how many fields the arrow's relationship type gives it ([types](types.md)).
Nothing here knows a relationship.

**A label's lead.**
`AdornmentPlacement.inLabelLead` is the pill at the start of an open shape's label (an arrow's, for a relationship: Types' `RelationshipPill`),
in the line's cut, with the label's words after it.
It is the one place not laid out against the shape's anchor: the shape's geometry keeps room for it (`ShapeGeometry.labelLead`,
a rect in world units within `label`, the core's, which knows nothing of what is drawn in it) and the layout puts the slot there (`AdornmentState.placeLeads`:
a `Slot` with `lead` set, its frame that rect's size at the origin, and `unit` 1: one world unit to a point, so it follows the zoom as the words do,
where every other place keeps its size on screen down to 25%; `AdornmentOverlay` draws it from the rect, a shake included; `hit` reads it in world units;
`adornmentFrames(of:)` says its rect), and nothing where the geometry kept none.
The geometry asks how wide the pill is through a layout input Adornments provides (`AdornmentLead.faces`, `registrar.layoutInput` in `AdornmentsPlugin`,
answered by `AdornmentState.leadFaces(of:recording:)` from the first of the kind's contributions at `inLabelLead` whose label shows something,
which is the one placed there: any other is left out): the size of each face the label may take, widest first, and its tint (`AdornmentLead.Faces`);
the faces are the label (`AdornmentStyle.face(of:in:)`, its width cut at `leadMaxWidth`, 240) and `AdornmentLabel.narrowing(to:)` (the narrower faces:
the name without its note, a dot), measured once for each label (512 kept).
The geometry takes the first that fits (Arrows': [arrows](arrows.md)) and gives the rect that size;
Adornments draws the face whose size the rect is (`Slot.lead.face`, `LaidOutAdornments.look(of:in:)`).
What the pill says changing with no commit to the shape (`adornmentsDidChange(for:)`, which a rename,
a check and a change of a type's fields already call) compares the answer the geometry last read (kept per shape, `leadAnswered`,
only for a kind that has a lead and only as the editor's own reading: a transaction's is not what is on the board;
one from before a commit that changed the shape is void) and lays the shapes out again (`editor.shapesDidChangeLayout`) where it moved, never when it did not;
no commit, nothing stored.
A mark is a label with no text (`AdornmentLabel.mark(.dot)`: a disc `dotSize` (10) across, in the tint's color at 70% (85% hovered,
solid pressed) with the light line, `.ghost`: a dashed capsule, `ghostWidth` (30) by a row, in the canvas's label colors, as a missing chip's dashes),
and a note (`noted(_:)`) is a word after the text in the number's ink, after a `·` (`noteMark`), kept whole where the text gives way, as a number is.
Nothing here knows a relationship or an arrow.
A pill is a canvas button (`ClickableAdornment`): the lead is hovered and pressed as any chip.
Zoomed out nothing is drawn by Adornments (a skeleton shows none): the shape's own skeleton draws a capsule where the rect is,
from `AdornmentLead.faces`' tint (Arrows').

**Parts of a label.**
A label may say values after its text, each a part of its own (`AdornmentPart`: an `AdornmentPartID`, which any `Hashable & Sendable` value makes,
its words (`Word`: its text, an ink (`.name` 56% of the label's ink, `.mark` 65%, `.value` in full, `.struck` 50% and struck through, `.missing` amber,
`.wrong` red), the room before it, and an id of its own for a word that is a place apart: a name, an answer struck out),
the room before the part and what VoiceOver calls it).
`label.following(AdornmentValues(parts, more:, unseen:))` puts them after a tab's or a pill's text,
`AdornmentLabel.saying(_:)` is a label of them alone (an arrow's pill of no relationship: its first value, and `+2 ›` always for the `unseen` others),
`noted(_:part:spoken:)` makes the note of a pill (a relationship's first value) a part of its own,
and `standing(for:spoken:)` a label with no text (the dot a pill narrows to) a part that stands for its values.
`label.after("+")` puts a sign before a label's text and its narrower faces' (a connection's, `ConnectionSigns`).
Adornments knows no value: a part is words, inks and an id (Types makes them from a shape's values; Titles passes a plugin's through a point,
`titleTabFollowers`, [titles](titles.md)).
They are made with the label, so they are kept with it and made again when a commit names the shape or `adornmentsDidChange(for:)` says so;
a skeleton's tab says its text alone, and so does a tab turned down its edge.
**How many show** is the layout's (`AdornmentLayout.PartsRoom`, `partsShown(_:in:)`, pure): the tabs of an edge are placed by their texts alone,
as if nothing followed them, and rise off it by their texts alone (`textTabs`, then `giveWay`),
and each is then made longer by the parts that fit before the next one, the row of a shape it holds, another shape where it rose off its edge,
or the end of the edge (`grown(_:of:beside:)`), so no tab moves, is cut or is left out for another's values, or for its own; all of them show where all fit;
else a part shows if it and `partsRestRoom` (26 points, or the room `+n ›` takes if more) more fit; the first that doesn't ends them, and the rest,
the part `+n ›` (`more`, its id the plugin's: a press on it opens the panel's values), shows where there is room for it.
A text that is cut has none after it.
They never count in `AdornmentLayout.leastWidth(of:)`, so a tab never makes its frame's least width more.
A pill is as long as its parts, however long.
**Set, placed and drawn** by one type, `AdornmentPartsLine` (AdornmentPartStyle.swift: words measured once in inks that follow the appearance,
`placed(from:around:in:)`, `draw(_:hovered:look:in:)`), in a setting (`AdornmentPartsSetting`: the type, the box's height, padding and corner;
`.label` is a label's), which a plugin that draws a line of values on a shape itself uses too (the foot of a card, Types').
A part that is lit or pointed at is in a box round its `=` and value: the pointer on one lights it lighter (`partHoverStrength`, 15% of the ink;
`editor.hoveredPart`, read once a frame), and whoever lights one says how (`registrar.adornmentPartLooks { editor, shape, part, onDark in AdornmentPartLook? }`:
a fill, a line, the ink of its value and of the quiet words in the box, a name staying as it is since it stands outside it;
`onDark()` whether the label is a dark ground, worked out only if asked; asked per part per frame, so a lookup: Types gives a value its mark's look,
[types](types.md)) with no commit and no label made again.
**Found and pressed**: `adornmentFrames(of:)` says each part (`AdornmentFrame.Part`: id, what VoiceOver calls it, its box in world units, `isMore`,
how large its words are, each word's box, and an id for one that is a place of its own) and where the text alone is (`textRect`);
a point on a part is the part of what is drawn for its shape (`DecorationHit.part`, [selection](selection.md)), so `editor.hoveredPart` is it,
a press on it is a face's where its plugin says so (a click opens it, a drag is the shape's, or its label's),
and in a pill that is a button (a relationship's) it is pressed before the button (`button(atViewPoint:)` has none where a part is).
PartsTests (`partsLayoutTests`: what fits, the tab's length, tabs that meet, a tab turned, the least width; `partsTests`:
the parts of a tab and their words and boxes, `+n ›`, the title alone zoomed out, a tab keeping its size on screen, a long pill,
a dot that stands for its values, a lit part's pixels on both grounds, the pointer on a part, a note pressed before its button).

**Slanted open shapes.**
(On a point anchor the row is centred first, **Anchors**, and the slide starts from there: the limits below are the same,
the row moves only as far as it must from where centring put it, and the row is continuous in the slope, centring being constant in it.)
The row above an open shape's anchor never sits across the shape's own body: it slides along the anchor, toward the side the body leaves clear,
only as far as it must (`AdornmentLayout`, pure; `Slant.slope` is the chord's dy / dx, y down,
read where `AdornmentState.anchored(of:in:zoom:)` reads the anchor, for an open shape only: a closed shape's is nil and nothing of it is read).
With `h` half the anchor's height and `margin` (4) the clear space, a slot grown by `margin` on every side is not crossed by the body's centre line through the
anchor's middle.
The row (bottom `h + rowGap` above the middle) moves whole, its right end and the corner with its left end, so each keeps its own packing:
where the body falls to the right (slope > 0) its leftmost point is no farther left than `-(h + rowGap - margin) / slope + margin` from the middle,
where it rises (slope < 0) its rightmost no farther right than `(h + rowGap - margin) / |slope| - margin` (an upright chord counts as falling);
the slide is at most `maxSlide` (200 world units, or what a 120-point anchor needs if that is more: `slideLimit(atScale:)`),
which bounds the reach of an anchor as wide as an arrow's label.
The tally on the corner rides along and is not held clear.
A level chord (slope 0) slides nothing: its row is laid out as centring puts it on a point anchor, and as it was on a labelled or closed shape.
A turn of the arrow moves each slot continuously.
The layout slides the slots against the anchor `AdornmentState.anchored(of:in:zoom:)` gives (the middle of the outline, widened), which does not move,
so the layout stays pure; `editor.adornmentAnchor(of:)` is that anchor moved along by the row's centring and slide (`AdornmentState.rowAnchor(of:)`:
the layout run, its shift in world units; the plain anchor when nothing is shown, or the shape is closed), so what hangs from it (an arrow's card,
the list at an arrow, the name card) hangs from where the row is: at the chip's left edge, on a level arrow with one chip too (the card,
the list and the name card open at that edge, which is now half a chip left of the arrow's middle, not 60 points);
a click's rect and `adornmentFrames(of:)` are the slid slots.
**What holds, and what does not**: the slide reasons from the chord, the line from the outline's first point to its last,
which is parallel to the tangent of a bent arrow's arc at its middle, so the slots are clear of the tangent line through the anchor on any arrow;
a straight arrow's body is that line, so a straight arrow's chip is never crossed.
A bent arrow's arc leaves the tangent across the anchor's 120 points, so on a bent arrow (a second arrow between two notes is stored bent apart from the first)
a chip may still be crossed by the arc, more as the bend grows; a level bent arrow always was.
Not fixed: the slide would need the arc itself, not the chord.
Measured against the arc itself (the drawn body flattened; `Geometry.outline` is only start, middle and end and cannot see a bow), with no words,
Employment's chip, at 150, 250 and 400 long and level or 10, 20 and 35 degrees either way: at a -34 bend the chip is clear everywhere,
and at +34 the arc touches it at 150 long rising 10 degrees and comes nearer than the margin at a few others (the pinned cells are in `centreBentArrowTests`).
Nothing is kept: the slope is read each frame from the geometry the editor keeps, so a bound note's move that turns the arrow lays the slots out again as it
already did.
A turn of the arrow through the vertical moves the row from one side of the body to the other (some 126 to 130 points for a chip), the one jump,
which no layout that keeps the row clear on both sides can avoid.
Culling's area grows left by `max(2 * maxRun, maxSlide + cornerOverhang)` and right by `max(2 * maxRun, maxSlide + maxRun)` (view points scaled,
the `maxSlide` terms in world units).

**The wrong look.**
`AdornmentLabel.wrong()` (`isWrong`) is a chip's look for something that is wrong: a light tint in the system red (`AdornmentLabel.wrongColor`: red at 14%,
22% hovered and 30% pressed, text and symbol red, following the appearance, as `tinted(_:)` does) without the 1-point line inside the edge,
and under the text a wavy line, `waveWidth` (1) wide, a corner every `waveStep` (2) up and down `waveHeight` (1) from the text's baseline,
stroked in the overlay with the chip (`AdornmentStyle.paintWave`: nothing is made for it).
It wins over a tint, whichever is set first (`tinted(_:)` leaves a wrong label's red), a missing label stays missing (no fill, no wave),
and a symbol alone is a red disc without the wave.
Equal only to a wrong label, so a label whose wrongness changes lays the row out again.
It is the look and nothing more: which chip is wrong is for the plugin that places it.

**Groups.**
Types' `TypeChips` (`.after(TitlePill.self)`) is the shipped group: one chip per type a shape is, light in the type's color, each tagged by its type's id,
`.missing()` for one that is gone, clickable (a menu below the chip's rect, `editor.popUpMenu`), on an arrow above its label ([types](types.md)).
One contribution may show several labels (`x.adornments(A.self) { shape in [...] }`, `registrar.adornments(A.self, on:)`, `scope.adornments(A.self)`;
the single-label sugar is a group of one that isn't marked one).
`ShapeAdornments.check` refuses a group anywhere but `aboveTopLeft` (`RegistryError.invalid`, naming the adornment and the plugin):
at the right end a run is cut at `maxRun` with everything after it (the lock), and the corner is a tally's.
`AdornmentState` flattens each contribution's labels into one `ShownAdornment` each (blank labels left out first),
carrying its `AdornmentTag` (`label.tagged(_:)`), its group (the contribution's index) and, for a group, its "+N" label and face (`overflowFaces`,
made and counted with the label's; "+N" is `AdornmentStyle.overflowPrefix` and the count of labels from this one on).
In `AdornmentLayout` (pure) an `Item` has `group` and `overflowWidth`: in the row's left end, a group's item is whole or folded, but for the group's last,
which may be cut short like any text (30 points at least, else it folds into "+1"); the first that isn't whole, and the rest of its group,
are one slot (`isOverflow`, at that item's index, the rest nil), which always shows: when the "+N" doesn't fit whole after the chips shown before it,
they fold into it, the later first, until it does (the "+N" then counts more), and when not even the group's first chip's "+N" fits none of the group is shown
and the run ends (a chip shown with some left out and no "+N" would hide them silently).
Text before a group at the left end (a title's pill) leaves the first group item's `overflowWidth` and a gap (`reservation`),
but never under the 30 points it needs: so a long title can't hide every chip, "+N" included (pinned in GroupTests).
A group's chips are not title text: the compact-face rule counts only items with no group.
A button is `AdornmentButton(A.self, on:, tag:)`, the "+N" `AdornmentButton.overflow(of:on:)` (tag nil, `isOverflow`),
and hover and pressed compare tag and overflow, so only the chip under the pointer lights.
`AdornmentFrame` has `tag` and `isOverflow` (its `label` is the "+N" label for the fold).
`AdornmentLabel.tinted(_:)` (an `AdornmentTint`: a color and an ink, either of which may follow the appearance (`NSColor(swatch.solid)`), `.solid` or `.light`;
the ink is white for a solid tint and the color itself for a light one when not given) draws the capsule in a color in place of the tone's:
solid is the color (hover 15% toward white, pressed 20% toward black) with its text and symbol in the ink (Types' pill: the color's `onSolid`,
black on yellow and orange; a placeholder's at 55%); light is the color at 14% (22%, 30%) with a 1-point line of it at 35%,
the text and symbol its ink (a placeholder's at 60%); a tinted label's symbol is made again for the appearance drawn;
the fills are made once a tint and appearance (`AdornmentStyle.fills(of:)`, a dictionary keyed by the tint and whether the appearance drawn is dark,
its color resolved to what it is in that appearance, so a tint whose color follows the appearance has a fill for each and nothing is made per frame for a label
that did not change; the appearance's darkness is asked once an appearance, not a label; 1,024 are kept, then the lot is let go),
and a dynamic color is equal to itself only, so a caller that makes tints again and again for one color keeps the tint it made (Types' `TypeColors` keeps one
`TypeLook` a swatch) or the dictionary grows; a tint wins over the tone, a missing label ignores it, `opacity(_:)`, `tagged(_:)` and `brightSymbol()` keep it,
a compact face and the group's "+N" are tinted only if whoever made them did (the "+N" never), and the tint is part of `==`,
so a changed tint lays the row out again.
`AdornmentLabel.missing()` is the look of a name that is gone: no fill, a dashed stroke (`AdornmentStyle.missingStroke`, `missingDash`,
as Mentions' missing pills), text in italic (`missingText`) in the canvas's dynamic label colors, no symbol before the text (white),
a dashed ring for a symbol alone, a faint fill hovered or pressed.
`missing(in:)` is the same in a color of its own, its stroke stronger (`missingInkStroke`):
a chip for what's still to be filled in, which was never there to be lost (a page's blanks).

**Anchors.**
`editor.adornmentAnchor(of:)` (public) is where a shape's adornment row is anchored, in world units at the zoom now,
nil for a shape that is not there or has no outline: what something that hangs from the same place goes by (a menu under an arrow's label,
a card at a shape's pill), so it hangs where the row does, moved along with it where the row slid (**Slanted open shapes**) (AdornmentsTests' `anchorTests`:
a note's top-left, above an arrow's label or the middle of its outline, widened, at 50%; `laidOutAdornmentTests`: a shape laid out smaller than it stores).
A shape's adornments are laid out from `AdornmentState.anchor(of:in:zoom:)`: a closed shape's bounds (its geometry's,
so a box laid out larger or smaller than it stores, a `LaidOutBox`, has its chip row at its laid-out right edge, and it follows a layout change with no commit,
since nothing is kept); an open shape's (`geometry.isClosed == false`) `geometry.label` if it has one,
else a zero-size rect at its outline's middle point (`outline[count / 2]`); either widened about its center to `AdornmentLayout.minAnchorWidth` (120 view
points, so `120 * scale` world units; it lives on the pure layout, which can't read the main-actor style enum).
So an arrow's lock, title pill and chips sit above its label, or its middle.
**A point anchor's row is centred**: for an open shape with no label (`Anchored.isPoint`, given to the layout as `Slant.centersRow`) the row is not packed from
the widened rect's left edge (it has no left edge of its own: that 60 points left of the middle put an arrow's chip off its middle,
and an end's `from` over the note a short arrow starts from) but moved whole, in `slideRow`,
so the middle of its extent (the left end's run and the right end's items together, the corner riding along,
as the slide's extent is read) is the anchor's middle; a chip of one is centred above the middle, a chip and a lock, or text and a flag,
fill the 120 points and stay, and a chip wider than the anchor reaches past it either side.
A labelled shape keeps its row from the label's left edge and a closed shape's reads nothing of it (no `Slant`, or one with `centersRow` false).
It is the layout's, pure, with nothing kept.
The area still holds every slot: a centred run is at most 200 points wide (the right end reaches `maxRun` from the right edge,
the left end stays within the width), so it lies within 100 points of the middle, from -40 to 160 of a 120-point anchor,
inside the 400 the area grows by either side for a slid row, and the corner moves with it (AdornmentsTests' CentreTests hold the area over every row at three
scales).
`AdornmentLayout.area(showing:scale:)` grows left by `cornerOverhang + minAnchorWidth / 2` (66, not the bare 6) for the row:
an anchor reaches 60 points past a label's center, and the corner 6 more, so a line just left of the view whose chips reach in is found by `paintOrder(in:)`,
drawn and hit.
A slanted shape's slid row widens both sides (**Slanted open shapes**): left by 400 and right by 400 in view points (a centred run and a slide of up to 264),
with a world-unit term for an anchor as wide as a label.
The click's rect is the slot's world rect against the anchor.
**What a frame makes and draws is less than the area.**
The area is the widest reach any shape has, and 400 points either way is a few columns of notes more than a view holds:
a note's first frame at 35% made the labels of 87 notes more than it shows, and drew a symbol (some 170 µs a draw,
the cost of an adornment with a symbol) for each whose chip was out of the view.
So `AdornmentState.mayShow` (the overlay's and `hit`'s) lets a closed shape through only if its own reach,
`AdornmentLayout.reach(ofClosed:scale:)` (the row's right end and the corner up to `maxRun` leftward of the right edge, the left end in the width,
the corner 6 past; held to the layout's property check in LayoutTests), meets the view, and an open shape stays as the area has it;
and the overlay draws a slot only if its frame, grown by `slotMargin` (4 points: a dash, a descender, a wave), meets the view.
Nothing is drawn that was visible, and a gallery of the states is byte for byte what it was (`./build.sh bench`: a pan's frame of 10,000 shapes 8.7 ms to 6.6,
its first frame at 35% 43.8 to 30.8).

**From the keyboard.**
Every clickable adornment is a part of its shape (Selection's `ShapeParts`, [selection](selection.md#parts-of-a-shape)),
with no code in the plugin that places it: each sugar (`x.adornment`, `x.adornments`, `registrar.adornment(_:on:)`, `adornments(_:on:)`, `scope.adornment`,
`scope.adornments`) also lists, for an `A` that is a `ClickableAdornment`, the parts of `A` in the same target (`AdornmentParts`, `AdornmentState.swift`,
named "parts <A>" in the report), so a kind out of the adornment's scope has none.
A part is each of the shape's `adornmentFrames(of:)` of `A` (so none on a skeleton, none left out for want of room, a group's chips each and its "+N"),
its id the `AdornmentButton` (adornment, shape, tag, overflow), its rect the frame's, its title the label's text, else `ClickableAdornment.partTitle` (default:
the type's name in words, `AdornmentID.spokenName`, "Lock Chip"; Locking's is "Locked"), its role `partRole` (`.button`; Types' `TypeChips`,
`RelationshipPill` and `RelationshipOfferPill` say `.menuButton`), and its press `AdornmentState.click(_:)`, the click a pointer makes,
at the rect laid out now.
A chip `ChipFade` is showing on the shape (the open lock, Publishing's open eye) is left out: what its click does has a command,
and a part that vanishes as it fades would leave the focus nowhere.
A kind's own adornment and a scoped one of the same type both list; `shapeParts(of:)` keeps one per id.
**Help.**
A clickable adornment may say what it is: `ClickableAdornment.help(for:in:)` (nil by default; given the `AdornmentClick`, its shape, tag and rect,
so a group's chips each have their own, and the editor, so it may read the shape's document),
which Adornments passes to Selection's canvas buttons as their `help`, so the canvas shows it as the system tooltip while the pointer rests on the chip
([selection](selection.md)).
It is asked of the one hovered chip only, when the hover begins and after a commit while it lasts.
VoiceOver is unchanged (a part's title is its label's text, as before).
The shipped chips (the lock, Private, the type chips, relationship pills) give none; Constraints' funnel does.
HelpTests (`helpTests`, fixtures `Tip` and `TaggedTips`): the help of a hovered chip with its click, none for a chip that says nothing or has no help,
a group's by tag, asked again after a commit (and on `canvasButtonsDidChange`).
**Spoken.**
A label's text or its adornment's `partTitle` names its part to VoiceOver; `AdornmentLabel.spoken(_:)` names it otherwise (on one line, blank is none),
for a chip that says more than it shows: Constraints' funnel with its count is "Constraints, 2 not accepted" ([constraints](constraints.md)),
the chip that gives `help`.

**In content.**
A label is also drawn inside a shape, as a chip in a row of fields (Types' rows): `label.contentSize` (the row's 18 points tall,
its face's width) and `label.draw(at:in:)` (top-left at the point, in the context's units, so in a shape's render in world units,
scaling with the zoom as the shape's text does), `AdornmentContent.swift`.
It is the same face and the same drawing as the row above a shape (`AdornmentStyle.face(of:in: .aboveTopLeft)`, `draw` at scale 1), the face kept by label (512,
then the lot is let go; debug builds count them, `AdornmentContentCounts.facesMade`), and always drawn as in the light appearance:
a shape's body is the same in both, so a tint's colors (which follow the canvas) and a missing chip's dashes and italic (the canvas's label color,
readable on a dark canvas and not on a note's paper) are resolved light.
Adornments learns nothing of the caller: Types builds the label with its own chips.
**Typed in.**
A field laid over a pill, or over a tab (`as: .onTopEdge`, whose corners it draws) (Titles' `TitleField`) draws the pill's chip with no text,
`drawChip(width:at:scale:as:in:)` (its capsule and symbol, in its tint, `width` view points wide, at `scale` of the context's units a point,
in the appearance drawn, as the row above a shape is), and sets its text where the pill's goes: `AdornmentLabel.rowFont`,
`textStart` (the padding and the symbol's lead), `textEnd` and `textInk`.
- **Under a dim that asks for it** (`Dimming.dimsAdornments`, [drawing](drawing.md#what-a-frame-costs)) a shape's chips and pills are drawn in one layer at the
  opacity the shape is drawn at (`OverlayContext.dimmedOpacity(of:)`), so what sinks sinks whole; a tab lies across its shape's top edge,
  so under a faint one the canvas's own ground is painted first (`OverlayContext.fillGround(_:)`), or the edge would run through its words; under any other dim,
  and with none, as they were.
  They go with a shape that fades out of the view too, as strong as it is where they are (`OverlayContext.opacity(of:at:)`: an arrow's,
  [arrows](arrows.md#arrows-seen-from-afar-and-in-a-crowd)).
  The layer is clipped to the shape's own chips: one the size of the view is some milliseconds whatever it holds, and a crowd of faint arrows is hundreds.
  A type's chip carries the type's id as its tag (`AdornmentTag`), which is how the formula's pill finds the chip it stands after
  (`editor.adornmentFrames(of:)`).

## Testing

- The give-way: AdornmentsTests' `tabLayoutTests` (a row's left start: from it, the right end kept, cut, left out),
  `rowGiveWayTests` (among them what a tab says after its text: it rises with it and moves it nowhere, and ends before another shape there,
  or on the edge before a row the text doesn't meet), EngineeringTests' `tabTests` (a table at a database's top-left at 30%, its bar past the tab,
  light and dark, and its pill clear at 100%; far out the tab up off its edge for a bar it would cover,
  on its edge at 100% and with no bar under it) and CompositionTests' `tabGiveWayShippedTests` (a note at its frame's top-left at 60% and 100%, light and dark,
  and one lower kept at its edge).
- TabTests (`tabLayoutTests`, pure: on the edge, 10 in, half above; cut 4 short of the end, 30 points or none, a symbol its width; too short a shape none;
  turned on a column where that shows more, flat where flat is whole; sliding past a tab placed before it, cut, left out, clear by 4, a turned one sliding down;
  a seeded property check that no two come within 4 and each lies on its edge; the extent, and the row over a tab (lifted 4, its left end from the inset,
  the same row with no tab as it was).
  `tabTests`, on a board with the fixture `Banner`: drawn in its frame and nowhere else, 10 in and 9 above, 18 tall at 100%, 35%, 30%, 10% and 2%;
  zoomed out only the tab, at 35% everything; a placeholder's none zoomed out; a press on it its shape at 100%, 30% and 5%, and past it nothing;
  two shapes' tabs giving way, the larger's first, and a column's turned; zoomed out, labels made only for the shapes with a tab).
- LeadTests (`leadTests`, over the tether, an open shape of the target's own that does what an arrow does: its label is the lead's room):
  the slot is the rect the geometry kept at every zoom and is that rect in world units; the faces (widest first, the tint, a dot 10 across);
  the face the room is the size of (the whole, the name alone, a dot, each tagged alike); nothing for a geometry that kept none or a kind that has no lead;
  a canvas button (a click in the rect, not in the padding or off it, at 100% and 50%, hovered); drawn in its rect and nowhere else, at 100% and 200%;
  a dot and a ghost drawn; what it says changing with no commit laying the shape out again once and only if its size moved; the label's `noted`,
  `narrowing(to:)` and marks.

- KeyboardReachTests (`keyboardReachTests`, on `Pin`, `Chips` and `Ghost`, with no key code of their own: principle 2;
  a spoken label names its part in place of its text) reach a clickable adornment with ⌥Tab and click it with Return and Space at its laid-out rect,
  hold it to its scope (none on a kind it isn't on), name a group's chips by their text, leave out a chip `ChipFade` shows and every chip on a skeleton,
  and find "parts Pin → every shape" in the report.
  LockingTests and PublishingTests reach the lock and the private chip from the keys and click them;
  CompositionTests' PartsShippedTests walk both on a locked private note.
- PendingTests (`pendingAdornmentTests`) hold a box waiting to be placed: its caption drawn in the frame a placed box's would have, fainter than that one's,
  nowhere past it, and gone with Escape.
- ChipFadeTests hold the fade on fixture chips (`Ghost`, `Echo`: the timings, hover, restart, hide, two chips apart, a deleted shape, another board);
  CompactTests the compact face, pure on fixture items (`AdornmentLayout.frames`: kept in full with room, taken to give a title the most width they can (whole,
  or cut short where it would have vanished or been cut shorter) with the fewest that do, all of them where no title shows even then, nearest the edge first,
  only the right end, one change of face across a sweep of widths from the narrowest, a seeded property check) and through a board (frames,
  a title the full chip pushes out drawn cut short beside the disc at 100% and at 50%, pixels, opacity).
- For adornments, `AdornmentLayout.frames(of:width:)` is pure (AdornmentsTests' layout tests and their seeded property check),
  as `AdornmentLayout.extent(of:in:)` is, and `editor.adornmentFrames(of:)` gives a shape's headlessly, in world units,
  where it is (not where a shake draws it).
  Pixels go through `renderBitmap` and `changedPixels`; a clickable one's identity, as `editor.hoveredButton` holds it, is `AdornmentButton(A.self, on: id)`.
  AdornmentsTests use fixtures only, with adornments of their own (declare a test's adornment types internal, not private,
  so a conflict key names one as `Module.Name`).
  Any plugin list with Titles or Locking needs `KeyboardPlugin()`, `SelectionPlugin()` and `AdornmentsPlugin()` (and one with either `SlashCommandsPlugin()`,
  for their `/title` and `/lock`); put `AdornmentsPlugin()` where the shipped list has it,
  after Validation (so adornments draw over its outline) and before the plugins that place them.
  Zoomed out, AdornmentsTests' "Adornments zoomed out" hold that below 35% no adornment is drawn, laid out,
  made or kept for a shape (and that at 35% each is drawn in its frame), flip the level under a still pointer with `skeletonZoom` (a button let go and found
  again: Selection's look alone), hold a point where an adornment would be to being no adornment's,
  zooming out to making and keeping no faces (`adornmentFacesMade`, `adornmentFacesKept`), and the edited card's caption and stamp laid out,
  drawn (pixel for pixel as in full) and hovered in full at 30% while another card's aren't shown; TitlesTests hold no pill at 30% and the pill in full at 35%,
  and `CoverTests` the cover (the title as plain text inside the shape and nowhere else, centered, or at a container's top left; its ink by the kind's surface;
  its size the shape's, equal for equal shapes, 9 to 28 points; no word broken, one line truncated where a word can't fit;
  none for an untitled or too small shape, or a kind with no pill; a title cut to 120 characters ending in an ellipsis,
  and a long one in a small shape held inside it; a short card still has one; a shake moves it), LockingTests no chip on a skeleton, and none to click,
  ValidationTests the rings (square, hollow, in paint order, grown from no outline, and none on the shape being edited) and crossing rings in full against an
  in-test copy of the stroke from before the line width and join were set once a frame (each ring is still stroked alone in full), pixel for pixel.
- SlantTests (AdornmentsTests, pure on fixture items: no slot grown by `margin` crossed by the body at slopes of 0, 3, 10, 20, 35,
  45 and 60 degrees and upright, each falling and rising, for one chip, three, a chip wider than the anchor, and text with a flag and a tally,
  with and without a label's height; level and nearly level laid out as they were; only as far as it must; the tally riding with the row; the cap;
  continuity in the slope; the row's one jump through the vertical, the area holding every slot at 25%,
  100% and 800% and for anchors as wide as a label) and ArrowsTests' `slantArrowTests` (real arrows between two notes at those slopes with a type's chip:
  clear of the outline at three zooms, level as it was, the anchor moved along with the row and the chip's left edge its left edge,
  a click finding the chip where it is drawn; a sweep every ten degrees over a type's one chip, three and a chip wider than the anchor and a lock,
  with no words, short words and long ones, both ways, at three zooms; a bent arrow's slots clear of the tangent line;
  a slid chip found by the area of a view that shows only it; a turn by a bound note's move making no more labels than a move that does not turn);
  the gallery's `Rel3-p6-slant`.
  CentreTests (AdornmentsTests, pure: a point anchor's row centred for one chip, three, a chip wider than the anchor,
  a chip and a lock and text with a flag (nothing moves), the corner riding along, a labelled and a closed shape exactly as they were,
  centred then slid only as far as it must, never crossed at the slopes SlantTests uses, continuous in the slope, the area holding every slot at three scales);
  ArrowsTests' `slantArrowTests` for a level arrow with no words (the chip's middle the arrow's,
  the anchor's left edge the chip's) and `centreBentArrowTests` (what holds of a bent arrow's arc itself once the row is centred: for each cell of the grid,
  touched, nearer than the margin, or clear; listed in the test's comment) and the first character typed into an arrow with no words (the row moves from centred
  to the label's anchor's left edge, and above the label); AnchorTests' lone adornment (centred on a shape with no label,
  from the left edge on a labelled or closed one); CompositionTests' `relationshipSelfShippedTests` an end's `from` within its arrow's own extent on arrows of
  40 and 80 world units at 50%, 100% and 200% and of 20 at 100% and 200%.
  **A limit**: the layout does not read the arrow's length, so on an arrow shorter than the word (20 world units at 50%,
  where the word is about 50 across) the word is centred and wider than the arrow, over the notes at both ends; the test pins it.
  The existing tests that pin a frame on a slanted strand (AnchorTests, the area's numbers,
  CacheTests' count of shapes in the area) were moved to the slid numbers, each saying why.
- CountTests (`countTests`: the number on a label and on its copies, part of equality, none for a symbol alone or a negative number;
  the chip wider by the gap and one figure, the figure drawn in its room and nowhere else; a chip cut to its box keeping its number whole at the right end;
  the number in the dark appearance on a light tint; none on a plain line; a plain line drawn with no capsule, the secondary ink softer than the primary,
  in both appearances).
  WrongLookTests (`wrongLookTests`: the flag and its copies, a compact face plain unless its maker made it wrong,
  the fill at 14% in both appearances with no line inside the edge, red text, the wave under the text and none under a red chip without it,
  as far as the text goes, a red symbol, hovered and pressed stronger, a disc, missing winning, laid out as any chip and drawn nowhere else).
  LayoutTests' property check covers every place.
- GroupTests: the group's layout, pure on `Item`s (order, whole or "+N", the last cut short, "+N" only whole,
  the title reserving the "+N" so a long title can't hide every chip and keeping its 30 points,
  a "+N" that doesn't fit after the chips shown folding the later ones into it (a sticky note's four types at 200 and 230 wide),
  a group's chips not making the compact faces, a seeded property check: no overlaps, a fold the last of its group and the last shown of a group with chips left
  out, only the last cut), and on a board (labels in order with tags in `adornmentFrames`, "+N" frames, hover and pressed per tag and for "+N", a click's shape,
  tag and world rect at 50%, 100% and 200%, the registry refusing a group at the right end and the corner, a kind's own group over a scoped one,
  `adornmentsDidChange` remaking a renamed chip, pixels in each frame and nowhere else, the hovered chip lighter alone, none made zoomed out).
  MissingTests: the label's `tagged`/`missing`, pixels (no fill, the dash share along an edge, far less ink than a fill, a ring).
  AnchorTests: a short label widened to 120 with the caption at its left and the flag at its right, a wide label as it is,
  an unlabelled open shape at its middle, 240 world units at 50%, closed shapes unchanged,
  an open shape just left of the view whose anchor reaches in drawn and hit.
  The tests' open shape is the local `Strand`; the kind's real arrows are held by ArrowsTests and LockingTests.
  TintTests hold the tint (the fills in both appearances, a tint whose color and ink follow the appearance, hover and press in order, tone and missing,
  the symbol in the ink after a frame in the other appearance, no new layout across appearances, a solid tint's ink and its symbol, equality, the "+N" gray).
  TypesTests' `chipTests` hold the shipped group over memos (one chip per type in order after the title's pill, tinted, live titles and renames,
  a deleted type dashed with its last title and whole again on undo, "+N" with the menu of every type, a click's menu below the chip, none at 30%).
- A missing chip's text is resolved to a concrete color when drawn (`resolvedMissing`), under the drawing's appearance, as its dashes are:
  the face is laid out before that is known, and the dynamic label color it was made with drew black in dark.
- ContentLabelTests hold a label drawn in content: its capsule at the point and `contentSize` big with nothing outside it, twice the size at twice the scale,
  a missing label's dashes and no fill, one face for the same label twice, a light-tinted and a missing label pixel for pixel the same under the dark appearance
  as the light, and the tinted ink at 4.5 to 1 on white and on a note's yellow in either.

- A note that is `AdornmentLabel.dotNote` stands after the text with no mark before it, a part like any note (its id is the plugin's, lit and pressed by it);
  a plugin inks it by `adornmentPartLooks` (`ink` of the look, whether the part is lit or not): Types' dot of a color a formula gave,
  on a type's chip and a title's pill.
  A chip in a row has no room for values after its text (`following`), only for a note.
