# Arrows

Arrows, which mirror tldraw's arc arrows: the intended deviations, labels, moving them, what an end may bind to, a port's drag,
one line for several seen from afar, and the proof-of-concept parity tests.

Related: [connections](connections.md), [mentions](mentions.md), [slash commands](slash-commands.md), [find](find.md), [drawing](drawing.md),
[editing](editing.md), [selection](selection.md), [palette](palette.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The connector: arrows](../plugin-system.md#the-connector-arrows),
[A shape without a frame](../plugin-system.md#a-shape-without-a-frame).

## Architecture

- Arrows see other shapes only as `ConnectableShape` (a closed shape's core geometry).
  Keep specific shape kinds out of arrow code.
- An arrow's label is mention text, so Find searches it as it does a note's, and arrows have no Find plugin of their own (`ArrowFindPlugin` is gone):
  Mentions' `MentionFindPlugin` reads the arrow's one placement (`ArrowLabels.placement(of:in:)`, registered with `arrow.mentionText { arrow, shapes in … }`,
  from its kept geometry's `label`, so an arrow with no label has none), washed, since the placement is `overCanvas` ([find](find.md), [mentions](mentions.md));
  ArrowsTests' `arrowFindTests` hold a hit to its word's ink.
  Arrows depends on Mentions (a product on the platform), so a list with arrows installs `MentionsPlugin()` after Titles and the table of contents,
  and what it stands on: Topology, ContextMenus, SlashCommands and Adornments (Titles') (`arrowsPlugins`, ArrowsTests' Support;
  the registry refuses the arrow's `mentionText` without Mentions, `ownerNotInstalled`).
- An arrow of no relationship type that holds a value has a pill of its own at the lead of its label (`ValuesPill`, Types': its first value,
  `+2 ›` for the rest, narrowing to a dot on a line too short for it; the geometry leaves it room as it does a relationship's pill,
  and the line breaks there as it does), and a relationship's pill says its first value as a part that is lit and pressed apart from the pill
  ([types](types.md#values-where-a-notes-rows-are-not), [adornments](../plugin-system.md#parts-of-a-label)).
  The pill is on the label, so a drag from a value in it moves the label along the line, as one from its words does, and the arrow stays bound;
  zoomed out neither is drawn but as the arrow's own skeleton draws a capsule where the lead is.
- `ArrowDefinition` is a `StrokedShape` (a core capability: a kind drawn as a line says how wide, in world units): `ArrowStyle.strokeWidth`, 3.5,
  whatever the arrow's props, which `render` strokes its body and heads with; for an arrow whose connection has a look with a width (a key's 2.5, below),
  that width, kept in its geometry's detail, so the cover below follows it (the kind's `hitMargin` stays 3.5's, the widest).
  The core covers a tinted outline of an arrow with it (`Outlines.tinted`: Neighbors' lights): in full the outline, its `indicatorPath` (the body,
  its heads and, with a label, the cut's outline), is stroked `max(2, 3.5 × zoom + 1)` view points wide, round,
  so the arrow's own line and heads are under it entirely rather than a thin stripe along the middle of a thick line at 200%; zoomed out,
  where the skeleton is a point-wide line, the plain 2 points.
  A group that lights lines alone (`TintedOutlines.linesAlone`) and a dashed one are stroked along `linePath`, the body and its heads less the label's cut,
  with nothing round the words.
  What goes along an arrow, or draws it again (a highlight's ink), asks the registry for its strokes (`registry.strokes(of:in:)`, `ShapeStrokes`): how wide,
  that same path, and apart, the body whole under its words (`bodyPath`) and what stands at its ends, its heads or its look's marks (`endsPath`).
  A bundle's member has none of them; the arrow that draws it does (`editor.shapesDrawnByOthers`).
  The cut is taken out of the body by Geometry's `CGPath.cuttingOut(_:)`, never Core Graphics' `lineSubtracting(_:)`,
  which gets an open path wrong (macOS 26.6): where the label isn't on the body's last straight stretch, that stretch comes back running to the body's start,
  or not at all, so a hover on an arrow with words that comes in straight (along a landing, to a key's marks) drew a stray line from its turn to its start
  and left its last stretch black.
  The selection's and a hover's outlines stay as thin as they are, and tldraw's arrows light nothing of this kind (the light is this app's).
  ArrowsTests: the arrow says 3.5 (`registry.lineWidth(of:in:)`, nil for a box) and a tinted arrow is as wide as its line and a point more at 50% and 200%,
  with none of it showing, and lit by its line alone, or dashed, has no frame round its words; the core's cover is CanvasTests' ([drawing](drawing.md)).
  `bundleTests` hold, by ink, that a lit line with words is covered whole and nothing off it is, wherever the words sit and however it comes in.

## Arrows follow tldraw

- **An end may be bound to a row** (`ArrowBinding.part`, left out when nil; fixture `arrow.v3.json`).
  Departures from tldraw, for a part end only: it sits at the middle of the row's left or right side,
  the side facing the other end (the far end's part's middle, never its side, so two part ends don't hang on each other; else its handle), a tie on the right,
  so a key between two rows of one table leaves and enters one side; it is unclipped and has no head gap (the binding is exact);
  a part the bound shape's geometry doesn't list (a row taken out under a locked arrow) draws at the stored anchor,
  written where its right side was when it was made by name, or the side it was bound at by the pointer.
  `ArrowGeometry.partSide(at:)` and `PartSide.normal` are where the level curve and the marks start (below).
  `ConnectableShape.parts` is the bound shape's `ShapeGeometry.parts`, so a row moved, a table moved or a fold redoes the kept geometry.
  An arrow moved alone keeps its part ends where they are (`CustomTranslation` leaves them out of tldraw's precise-and-probe; its side point is on the edge,
  so any move outward would free it).
  Which ends bind rows is `ArrowPartRules` (beside `ArrowBindingRules`; `ArrowPortsPlugin` answers from the port table:
  the arrow's channel is on the shape's rows in that end's role, or, where the kind takes it as a whole too (a class, for a call), by the point:
  the row under it, the shape on the line it has of its own; and for a plain arrow from the point, `ArrowBindingQuery.point`: a row that stands alone,
  never the line a shape has of its own, `plainEndIsAtPart`, [connections](connections.md)), and a re-aimed end, or a port's drag (`ArrowConnecting.bindsPart`),
  binds the row under the pointer (`frame(nearestY:)`), lit as the core's `hintedPart`; a drag from a row's dot starts at the row and, let go on its own row,
  draws nothing, on another row of its table, a key, never a loop.
  Let go on that same row in an expanded reference to its shape, it draws nothing either (`isOneShape`, by what each end's shape stands for).
  `boundParts`/`movingParts` (`ShapeReferencing`) let the core's `removeParts`/`moveParts` reach an arrow's rows:
  a removed row of a kind that takes bound shapes deletes the arrow, of another kind binds the end to the shape as a whole (its middle).
  A request by name (`ConnectionRequest.fromPart/toPart`) binds the rows it names and binds an end again whose part differs; a row to itself is refused.
  Every arrow with no part end takes the same code as before, so the parity transcript and goldens don't move.
  A row named on a binding to a shape whose geometry lists no rows (K10: a reference pill for the table a column is in,
  the key to a column on another board) is ignored by the geometry: the end meets that shape as a whole, at its middle, imprecise and inexact,
  whatever anchor the binding kept (a move re-points the end with `remappingReferences`, which keeps the row's); the connector's `make` binds such an end so;
  the row stays on the binding for Topology's edge and the kit's key index.
  A re-aimed end let go on a pill that stands for a row (`topology.directPart(of:)`, an endpoint's) names that row on its binding, as one made by name does.
  ArrowsTests' `partBindingTests` (over CanvasTesting's rosters) and ArrowPortsTests' `rowArrowTests` hold it.

- **An arrow with an end at a row is a level curve** (so is one at a shape as a whole that has **a line of its own** over its rows, below) (K4,
  `ArrowGeometry.Path.level(Cubic, startT:endT:)`, Geometry's `Cubic`; a departure from tldraw, whose arrows are arcs and whose elbow arrows, `kind: 'elbow'`,
  meet sides square with straight segments, checked at v5.0.1): when an end is bound to a part its shape lists,
  the arrow is a cubic from one end's curve anchor to the other's, each control the anchor plus its way out (`normal`) times its reach:
  half of how far ahead along that way the other anchor is, or `levelBackReach` (6.25) times the root of how far behind (a C, not a wide loop),
  never under `levelMinReach` (24) (`ArrowStyle`, nonisolated; React Flow's default edge has this shape).
  An end with a head at a shape that asks to be met level (`isMetLevel`: a prompt's card, a reference's pill) leaves on a straight stub too,
  of the head's gap and its longest (`ArrowStyle.headStrokes`, 3 stroke widths), so the head lies level however soon the curve turns after it:
  its base, a head's length back along the line, was else on the turn, and a head came in 45 degrees off beside a card.
  A head at a row, or at a shape not met so, stays on the curve (stubbed there too, a call and its callback between two stacked APIs crowded their labels);
  one that fans in at an angle of its own has no stub, its head at that angle; and like a mark's, the stub is cut short where ends face each other too near.
  tldraw has no level curves (it arcs), so there is nothing of its to match.
  An end that carries a mark leaves its row on a straight stub first, as long as the longest mark's reach and `levelMarkClearance` (6) whatever its own mark
  (`ArrowStyle.levelMarkStub`, `levelStub(ofMark:)`: 36), and the cubic starts at the stub's end (U9, UX walk 3 tables-1, tables-2, structure-2):
  the mark lies level and upright whatever the line does after it, a C between stacked tables, a fan, rows far across;
  and keys between the same two shapes turn at the same places, their middles one shape, so they cross only where their ends' order swaps, and then once (U12,
  UX walk 4 tables-1: with a stub as long as each one's own mark, 23.5 for bars inside a circle's 36, two keys in a 75 gap crossed twice).
  Between rows facing each other across a gap narrower than `ArrowStyle.narrowGap` (80, between their stubs),
  where every middle is near upright and lines between the same two shapes would lie on each other, each turns at a column of its own across the gap,
  by its place among the lines between those two shapes (`ConnectionBundle.run`, `ArrowSpread.run`: index of count,
  top to bottom by where they meet the shape on the right, so the columns are a column apart at least whatever the shape's size;
  by where it meets the shape where none is given) (going down, the line to the lower row first; `narrowTurnMargin` 0.1 of the gap in from either side),
  which keeps that order (U12, review E8); the columns start past the farthest mark of every line between the two shapes at the left side and its clearance
  (`ConnectionBundle.runMarks`, the marks the run's connections end with at each of its shapes, LineRows' answer once a run,
  so no arrow reads its run's every look: `ArrowSpread.startRunReach`, `endRunReach`, the nudges the run's fans stand marks out included) and end before the
  right side's, spread in what is left, (never one column for a run: where what is left holds fewer than a stroke and a gap, `narrowTurnSeparation` 5,
  between its columns, the range widens toward the side with more room, and with none, the gap's margins; review U13-E1),
  and with no room stand past the left side's marks, so a line never turns inside another key's circle and two that swap cross past the marks,
  never on them (U13, UX walk 5 tables-1: a 75 gap's columns from a share of the gap put a line through email's circle, and folded, its crossing on billing's).
  The line is a `CubicChain` (Geometry: the stubs and the curve, each a cubic, a straight one with its controls on it;
  a piece is measured as one even segment only where its controls are at the thirds, `Cubic.isEvenLine`, never merely because they are collinear:
  a level middle between rows at one height eases, and a label put by length must land where `fraction(nearest:)` says, review U9-C1),
  `ArrowGeometry.levelLine`, `levelBody`, which the hit, brush, the marks' places, the label and the outline read; `Path.level`'s cubic is the middle alone.
  Ends facing each other share the gap when it is too narrow for both stubs and `levelMinReach` of middle (the stubs shortened together, never past each other,
  what lies past each one's own mark, its offset and its clearance cut first, so a mark stays on its stub where the gap holds it: U13,
  a circle cut short at 25.5 lay on the turn), and where the ends face each other neither reach goes past the way between them,
  so the middle runs one way across and the curve never swings back behind where it starts (three keys between tables 75 apart crossed, one doubling back).
  Replaced: U4's `levelMarkReach`, which stretched one cubic's control to level a mark (up to three times the way ahead) and so overshot in a narrow gap and
  could not level a C without a wide loop.
  LevelCurveTests hold the level where the bars stop at draw's normal gap, the line's x kept between the sides at 30,
  the C's swing and its bars on a level stub, and three keys 75 apart one way across; CompositionTests' `keyLookShippedTests` two keys at one row's end,
  through the window.
  ArrowsTests' `endMarkTests` hold it.
  An end at a row is its side (K3's facing side, the normal straight out of it); an end on a shape as a whole enters it square to the side it meets:
  the kind's entry facing the other end where it gives entries (`ShapeGeometry.entries`, the core's: a table's first row's two sides,
  [engineering](engineering.md); a reference's pill's four, `ShapeEntry.around`, met at its left or right wherever the other end is `levelSideRoom` (80) beyond
  that side, however far above or below, so of a column of pills beside a shape no arrow runs down over the others to one's top),
  else the side of its bounds the line from its anchor to the other end leaves by, at that side's middle on the outline (a precise binding:
  where that line leaves the outline; an exact one: the anchor itself); a free end is its point, with no way out (its control is the point).
  The handle of an end on a shape as a whole stays where it is aimed (its anchor), and its stub runs from there to the side.
  Only an end on a shape as a whole with a head stands a head's gap off it, by length along the curve; a row end is exact.
  `bend` keeps tldraw's meaning: both controls move by 4/3 of it across the chord between the anchors (`bendAxis`), so the middle (the curve at t = 0.5,
  the bend handle) moves exactly by it, and `bendOrigin`, the unbent middle, is what the handle's drag measures from: the drag,
  ↑ ↓ ← → ("Bend Arrow") and Return ("Straighten Arrow", back to the plain level curve) work as on any arrow.
  Hit, brush (`distance`, `crosses`, the curve's polygon intersections), the head's base and the label's body (`ArrowBody(curve:)`, by length, so a label,
  its cut and its range sit on the curve) read the visible curve.
  An arrow let go of its shapes (copied without them, one deleted: `Arrow.releasing`) can't keep the cubic in a bend of the arc or line it is then,
  so it keeps the nearest, the middle by length across its new chord (`bendOrigin`, `bendAxis`); an end still at its row keeps its level curve,
  with a free end that has no way out.
  The kept outline stays the three points (start, middle, end) for silhouettes, and the curve goes in the detail (below).
  An arrow with no end at a row its shape lists takes the same code as ever: the parity goldens and transcript don't move.
  ArrowsTests' `levelCurveTests` hold it.
- **Row ends are sided together, by the shapes at rest** (U1, structure 10 to 13, paste 13):
  two row ends whose shapes' boxes at rest (`ConnectableShape.restBounds`, the stored box, never a layout wider for a moment) overlap across (stacked tables,
  or two rows of one table) both leave the right, wherever their middles are (`PartSide.sides`, Connections',
  since U9 the one rule `ArrowGeometry` and LineRows' bundles both side a row end by: `PartSide.drawn`, `entered`); shapes side by side each face the other,
  by their boxes' middles.
  So a table laid out wider while one of its lines is typed never flips a key across it, in a stack or side by side;
  the row's y and edge are the laid-out part's.
  Rejected: remembering the side an arrow had (the geometry keeps nothing).
- **An arrow with an end at a row is painted beneath the cards** (U1, structure 35 to 37; a deliberate departure from tldraw, whose new arrows go on top):
  just below the lower of the shapes it's bound to (`ArrowDefinition.paintsBelowAnchor`, the core's [editor](editor.md)), however it was made (a drag, ⌘L,
  a typed `→`, the card, draw, a paste), so a card it passes between its ends covers it and no line strikes through a table's text;
  its ends sit at the rows' sides, outside the cards, so its marks and heads show.
  A card lower in the stack than both its ends still lies under it.
  Where a container of the higher end (a database, a frame) is painted after the lower end,
  the arrow goes just above that container instead (the innermost such), still under the cards in it, since the container's opaque surface would hide it,
  its end and its mark; the anchor follows containment, so a shape joining a container re-places it: the arrow names its ends (`paintAnchorFollowsContainment`,
  the core's), and the index builds the paint list again only for a commit that puts one of them, or a container holding one,
  into or out of a container (review R26: every arrow counted, a plain one too).
  The stretch a card it isn't bound to covers is drawn again over the card, faint, the whole of it from where the line goes under to where it comes out,
  one stroke that joins the line at both edges (`ArrowUnderCardsOverlay`, `ArrowStyle.underCardColor`, a gray of 0.42, at `underCardOpacity` 0.55, quieter,
  `underCardWordsOpacity` 0.28, through the two ends of a row written as rows (`underCardWordsLeft`, `underCardWordsRight`,
  40% each) where a name and a type are, so it never strikes them as it does the gaps (review U12-E10),
  both times the opacity a dim that takes the chips along draws the key at (`OverlayContext.dimmedOpacity(of:)`), so it reads on the kit's light paper,
  a dark card and a gray one in both appearances; an arrow with a color of its own keeps its color; clipped to the closed shapes painted above it in its bounds,
  its label's cut kept where it is drawn, moved by the arrow's own offset as it glides; asked of the keys in view alone, `editor.shapesPaintedBelowAnchor(in:)`,
  nothing at no cost on a board with none, each against the cards in view, listed once a frame),
  so the line reads as passing through, never as ending at the row it disappears beside (U9, UX walk 3 structure-1,
  paste-1; U12, UX walk 4 structure-1: left out of each row's two ends, where its words are, review U9-E3's cut, it was a short dash floating mid-card,
  and in the line's own ink it was lost on the paper in the dark); and lit (a hover's tint), its light is drawn where it is painted,
  under those cards (the core's, [drawing](drawing.md)), never striking through their words (structure-4).
  Rejected: routing the middle through the gap between cards, which would make the geometry read every shape between the ends.
  PartBindingTests and KeyLookShippedTests hold it.
  An arrow bound to shapes as wholes stays above the higher, as tldraw's, unless it says it goes behind.
- **An arrow may go behind the shapes** (`Arrow.behind`, off by default; the other deliberate departure from tldraw's paint order):
  under every card of the board, those it joins and those it passes, and over the containers under the higher of its ends, whose surfaces would hide it
  (`ArrowDefinition.paintsBehind`, the core's [editor](editor.md)).
  It is what a program asks for an arrow of a board too dense for every line to miss every card (`place.behind`, [drawings](drawings.md);
  canvas-digest asks it of every edge, [digest](digest.md)): above the higher of its two ends, it crossed the title of any card lower in the stack.
  An arrow a person draws is as before, and `canvas draw` leaves it as it is unless the edge writes `behind:`.
  A card it passes covers it whole: nothing of it is drawn faint over the card, as a key's is, since on such a board those strokes would be the clutter again,
  so a line can look as if it ends at a card it only passes.
  Its label is under the cards too, and lit, its light is.
  One with an end at a row keeps its faint stretch over the cards that cover it while they are few.
  From 20 to 60 in view that pass under a card (`ArrowCrowd.thinning`, a crowd's count) the stretches go by degrees, to none:
  a board of a codebase's calls had fifteen across one card, through its methods' names.
  A marked one (selected, hovered, lit) keeps its own, so it can be followed, and a person's keys, which aren't behind, always do.
  Rejected: stacking the cards (the arrow is above the higher of its ends, so no order of the cards puts every arrow under all of them),
  and one setting for the board (a person's arrow on the same board would change with it).
  ArrowShapeTests and PartBindingTests hold it.
- **How an arrow looks, kept** (`ArrowLooks.swift`): when it works out an arrow's geometry,
  `ArrowDefinition` asks Connections' `ConnectionLooks` with the arrow, its channel and each end's shape and part ([connections](connections.md)),
  and keeps the answer in the geometry's detail, `ArrowDetail` (the relationship end's `EndLine` below, the `ConnectionLook`, the width,
  and for an arrow drawn level or with a look an `ArrowDrawing`: its body, the body less where a mark's circle cuts it, its heads' chevrons and the same closed,
  and each end's mark path).
  `render`, the outline (`indicatorPath`), the skeleton and its outline draw what is kept and ask nothing;
  a plain arrow keeps no detail (`detail` nil) and is worked out and drawn every frame as before.
  What the look read (a key's column) is read through the context, so a change to it works the geometry out again with nothing written to the arrow.
  `editor.arrowLook(of:)` says the kept look.
  One whose look is faint (`ConnectionLook.isFaint`, a connection that's going) has its line, marks and heads at `ArrowStyle.faintOpacity` (0.42),
  its words at `faintTextOpacity` (0.75), in full and as a skeleton, where it is drawn as one layer so a head is no darker on its line; tldraw has an
  opacity a person sets, which this isn't: nothing is stored.
- **A head at a card raised off the board** (a highlight's lift, [drawing](drawing.md)): the card is bigger up there and lies over the arrow's end,
  and the line goes in under it.
  A head wholly under it looks like depth, and one its edge cuts, as where the arrow comes in at an angle, like a mistake:
  such a head (`RaisedEnds`: more than `headUnder`, 4 world units, under the card and more than `headOut`, half a view point, out from under it) fades
  as the card comes up.
  Nothing of it is asked while no card is up.
  tldraw has no such thing.
  ArrowsTests' `raisedEndTests` hold it, zoomed in and out.
- **A head that comes down onto a title** (`CoveredEnds`, `ArrowDefinition.cleared(_:in:)`; a departure from tldraw): a shape's title stands over its top
  edge as a pill, one size on screen and drawn over the whole canvas ([titles](titles.md), [adornments](adornments.md)), right where a head stops, so an arrow
  into a titled note was a plain line.
  Such an arrow is drawn to end at the pill, a head's gap off it (`boundGap` and half the line), as it ends at a reference's pill,
  which is part of its shape's outline.
  What counts is any of the shape's adornments (`adornmentFrames(of:)`: the pill, the chips after it, a tab, a bar) that covers the head
  or lies across the line, and only for a headed end, bound and not exact, whose tip is over the shape's top edge.
  With no room over it for a head and as much again of line (`ArrowStyle.clearedStrokes`, 4 strokes, from the start, or from the arrow's own words),
  as between cards close together or zoomed out, the line goes on behind the pill and the head is under it, brought down as near the shape's edge as keeps
  its point off it.
  It is how the arrow is drawn at this zoom, nothing else: the kept geometry reads no camera (one that did would be worked out again on every pan)
  and ends at the shape, and so do its bounds, its bend's handle and its label's place.
  What goes by the line on screen goes by the drawn one (`drawnGeometry(of:in:)`): `render`, the outline, hits, the brush, a handle at a tip, the dashed line.
  A head under a title is past its kept bounds, by less than the gap at its end, so the arrow's `hitMargin` reaches as far.
  Skeletons are left alone, as their titles are drawn on their shapes; so is an arrow shown through a mirror.
  tldraw leaves a frame's heading out of where an arrow ends (`includeLabels: false` in `straight-arrow.ts` and `curved-arrow.ts`, v5.0.1) and paints
  the arrow over it; a head drawn over a pill here would strike out the title's words.
  `editor.drawnArrowGeometry(of:)` says the drawn one.
  ArrowsTests' `coveredEndTests` hold where it ends, CompositionTests' `arrowHeadsShippedTests` that each head is seen on notes and references, 200% to 25%.
- **A head is half of a short line** (`ArrowStyle.headLength`; a departure from tldraw): three strokes long, and on a line under six strokes half of it,
  a third with a head at each end, never under a stroke.
  tldraw's arcs give a head a fifth of the line (`arrowheads.ts`, v5.0.1; its elbow arrows half their last stretch), so one between cards 40 apart,
  as draw's `tight` puts a reference under a note, came down to a nub hardly wider than its line.
  The full drawing, the looks and the skeletons go by the one rule.
- **End marks** (a departure from tldraw, whose heads are one of nine stored per end, `TLArrowShape.ts`, drawn in `arrowheads.ts`, with no crow's foot,
  double bar or set-back bar and circle, v5.0.1): `ArrowMarks` (pure, nonisolated, measured from the frames:
  arrow-look §0) draws each end's mark along the line from its visible end by length, square to the line where it is, at the line's width: `many`,
  toes 8.5 either side at the end meeting on the line 13 out, the middle toe on it; `one`, bars 9 either side at 12 and 17.5; `zeroOrOne`,
  a bar at 12 and a hollow circle of radius 5 centred 25 out, the body cut inside it (`ArrowGeometry.bodyPath(cuttingOut:)`).
  A marked end (the look gives it a mark, `arrowhead` and `none` included) has no gap and draws the look's head, never the stored one,
  which is kept (`ArrowDetail.drawn`); so Toggle Arrowhead is left out there: the double-click on the end does nothing,
  Return and Space on its End part do nothing (`marked-end`, a named exception, [keyboard navigation](keyboard-navigation.md)),
  and the Shape menu leaves the end's item out (ContextMenus' `shownIn`, which asks the editor).
  Marks aren't hit (as tldraw's heads aren't); the outline holds them (as tldraw's indicator holds its heads).
  Zoomed out, each end's mark is drawn at the skeleton's width once it reaches `ArrowStyle.skeletonMarkLength` (3) view points along the line,
  the body cut only under a circle drawn; below `straightSkeletonZoom` (15%) the skeleton of a level curve whose ends face each other is one straight line
  between its ends, its heads along that line, no marks or stubs (U9, UX walk 3 tables-4: keys between close tables knotted into a scribble at 10%); a C,
  which leaves and comes back by one side (a key between stacked tables, or two rows of one table), stays its curve,
  which a line would lay along the tables' shared edge (review U9-E2).
  ArrowsTests' `levelCurveTests` hold both by ink.
  A look's width (a key's 2.5, a departure: tldraw's sizes are 2, 3.5, 5 and 10) is the line's, the heads' and the marks'.
  Lines stay ink: a relation's color is on its pill (K14).
  ArrowsTests' `endMarkTests` (each mark at each end in both appearances, the circle's cut, stored heads kept and unused with every toggle inert,
  the outline and the skeleton's 3-point rule, a row's rename laying the marks out again) and `lookTests` (a fixture's look over rosters) hold it.
- **An end at a shape as a whole that has a line of its own** (the core's `ShapeGeometry.line`, an API's server; `ConnectableShape.line`) is at that line,
  and the arrow is a level curve whatever its other end (a departure: tldraw's would be an arc clipped at the side's middle,
  beside an endpoint the arrow says nothing of): its handle is the line's middle, and it meets the shape at the line's end beside it (`levelSideRoom` beyond),
  or, between shapes as wholes one over the other, at the middle of its top or bottom, the other whole shape met the same way on any of its sides
  (`levelAnchor(…onAnySide:)`, so a table under an API is met at its top, not at its first row's side); joined to a row of a shape stacked with it,
  at the line's end on the side that row leaves by, as a table is at its first row.
  Only while the binding is imprecise (an end aimed at a spot of the shape, a side a script names, ⌥, and a loop on one shape are drawn as ever);
  a drag's end let go on the line is imprecise however slowly it came, and drops the row the hint lit on the way; an arrow moved alone keeps such an end,
  as it keeps a row's; ↑ ↓ on it (⌥Tab) step from the line to the first row and back, for a plain arrow, as a drag over them goes;
  and a shape lying on it is joined as tldraw joins one.
  ArrowsTests' `levelCurveTests` and ArrowPortsTests' `plainArrowTests` hold it, over CanvasTesting's `Docket`.
- **A shape that keeps a place for each line** (the core's `ShapeGeometry.entriesFrom`, by the shape at the other end: a prompt's card, its skills'
  arrows one under another) takes that line there, after the spread and with no fan; a new arrow to or from it is never bent round anything
  (`ArrowRound`), as its place is known only once it's there.
- **An end at a shape that is one line** (the core's `ShapeGeometry.isMetLevel`, `ConnectableShape.isMetLevel`: a reference's pill, no card it is expanded to)
  makes the arrow a level curve whatever its other end (a departure: tldraw has no such shape, and its arrow would run straight for the pill's middle):
  pills stand in columns beside what they are joined to, where a straight arrow from far above or below comes in behind the others of the column.
  It meets the pill as an arrow from a row does (`ShapeEntry.around`, `levelSideRoom`),
  and leaves a shape as a whole square to the side the way to the pill crosses, at that side's middle.
  Only while the binding is imprecise, as at a line of its own: a drag's end let go on a pill is imprecise however slowly it came
  (`ArrowTargeting.bindTerminal`), and an arrow moved alone keeps such an end (`Connectables.isMetLevel`);
  the arrow keys on the end leave it where it is, as there is one place on a pill to be (aimed at a spot of it, one key turned the line straight
  and moved its other end, with no way back but Undo); ⌥ still aims it at a spot, where it is tldraw's again.
  Half of a relationship's one line (`EndLine.bend`, below) isn't turned level at a pill, as that would break the line at the type (`isThrough`).
  A binding that names the row a pill stands for is met the same, as the pill lists no parts.
  ArrowsTests' `levelCurveTests` hold the shape, CompositionTests' `pillArrowTests` the pill, the hand's drag and the move.
- **Arrows drawn together** (K17, E8, the plan's departure 8; tldraw draws every arrow as itself, v5.0.1):
  the geometry reads Connections' `ConnectionBundle` (a provided layout input, LineRows' answer: [connections](connections.md),
  [line rows](line-rows.md)) and keeps it in the detail (`ArrowDetail.spread`, `bundle`), turned into a pure `ArrowSpread` for `ArrowGeometry(spread:)`.
  A bundle's member returns a hidden geometry (`ShapeGeometry.isHidden`, the core's: not drawn, hit or spoken) whose outline and bounds are its lead's,
  never empty, with no label; its `hitTest`, brush and indicator say nothing.
  The lead's pill counts the bundle (Connections' "writes · 9") and VoiceOver says it in the kind's place ("9 arrows, from /orders in orders API to orders",
  the fold line it stands at named, `AccessibleTraits.kind`).
  A slot (arrows with the same two drawn ends, whichever way each runs, any channels) bows by `slotOffset` times `ArrowStyle.slotSpacing` (30) on top of the
  stored bend, its ends also `slotEndShift` (6) a slot along their sides within the row, each the way its bow takes the line near that end (across the chord for
  an S, so the order of the ends is the middles' whichever way the chord runs; in toward the other end, or out, for a C, so slots nest: review R20),
  and where both ends are at one side (a C) all of them bow further out by half their run (`ArrowSpread.slotsReach`; as far as a container has room),
  so the first runs as one alone does and none in along the shapes' edge; their labels stand halfway,
  each further along than the last where the lines run too steeply for two side by side (`slotLabelPosition`);
  an arrow running the other way from its path's first takes the mirror of its slot, its bow measured across its own chord (review R23:
  a call and its callback were one line with a head at each end); `bendOrigin` moves with the bow,
  so the bend handle's drag still puts the middle where it's dragged.
  An end with a landing (`ConnectionBundle.landings`: where arrows from several rows come in at one shape met whole,
  whatever its kind) comes in level at that place, its shape's entry there (`ArrowSpread.startLanding`, `endLanding`), taking no fan's turn and no slot's shift,
  unless a person aimed it (a precise anchor); those from one shape beside it (`abreast`) turn together, past the farthest of their pills,
  and of those that come back to the side they leave by each turns out past the far shape's side too (`landingRoom`, 60),
  `rowLoopStep` further than the one inside it (`nest`), and comes in level from where it turned (a stub there, which the head's gap is taken off),
  so none crosses another, however far apart their rows are, or runs down its head.
  A fanned end with none, at a row or a shape too short for a place each (a pill, a folded table),
  turns its way out by its place in the fan (`fanStep` 25° apart, `fanSpread` 70° in all, the first from above: E8, kept there only);
  a marked one (a key's bars) keeps its way out level where its mark is, its curve too (a turn after the stub made two keys' middles different shapes),
  and moves along its side instead (UX walk 3 tables-2: the turn tilted the bars): `fanMarkSpacing` (24: a bar's height, its stroke and a gap) from the next,
  each in a slice of the row of its own at most; at a pill, within the flat of its side (`pillEnd`: the outermost of three keys ended beside its round end,
  touching nothing), where an unmarked end comes in level instead and joins the others there; in a row too short for that (the kit's 24) each one's stub,
  and its marks with it (`ArrowGeometry.markOffset`), stand `fanMarkStagger` (30) further out than its neighbor's on the side its line turns away from (its
  column, which the row's side gives from the outside in, so the line that turns away first has the nearest marks, at most `fanMarkStaggerLevels` (2) steps;
  a line that turned first would cross the longer stub of one beyond it: review U12-C2), never further than its stub holds it after a container's and a narrow
  gap's cuts (`markOffset`'s cap, review C6), so no bars cross; where the line has no room for the longer stubs (ends facing each other across a narrow gap)
  they spread across the row instead, the outermost `fanMarkEdge` (1.5) in from its edges (a bar is longer than a 24 row is tall, so two never fit in it:
  they stand apart, their lines inside it, review E3), each place's marks `fanMarkNudge` (6) further out than the one before,
  by place (a row's side has at most `Fan.mostPlaces`, 3: no two bars in one column), to its stub's end at most,
  so no two bars stand end to end in one column (U13, UX walk 5 tables-4-2's remainder: 3 apart in one column they read as one long stroke) (U12,
  UX walk 4 tables-2: U9's 8-point shift merged two keys' bars), and where the line has no room for that longer stub (rows facing across a narrow gap,
  where it would be cut short and the marks land on the turn) they spread as far as the row's height instead, the outermost at its edges.
  Marked ends sharing a row's side shorten their bars to what their slice of it holds (`ArrowGeometry.markHalf`: `fanMarkClear` 3.5 short of the next line,
  at least `fanMarkLeastHalf` 4), and where more than `Fan.mostPlaces` of them share places, one for each mark,
  their lines run level past the last column (`Fan.turn`, `fanned`'s `beyond`) before they fork.
  A fanned arrow's label slides toward its other end (`fannedLabelPosition`, `slidToward`, position 0 or 1, the range keeping it clear),
  unless the person moved it off halfway.
  Connections parting from one row to different places (`ConnectionBundle.parting`, `parted`: a row's writes and reads to two tables;
  `ArrowParting.swift`) leave the row apart along its side, top to bottom as their far ends are (`partingLineSpacing` 20 a step,
  or as many as the row's inner band holds, `partingBand`, a quarter of the row either way of its middle,
  so the outermost of three leaves 6 in from a kit row's edges, never on the line between two rows: U13, UX walk 5 connect-1, at 0.4 it read as the row above's;
  so four lines leave a short row on four points: `ArrowSpread.startShift` is the place in steps and `startSteps` their count, review U12-C3;
  a marked end has none, it has a place among the row's marked ends (structure new-2 reversed: two keys alike laid on each other read as one line,
  which the rooms could not tell apart); within the row's band, and no further than keeps a pill on the line inside the row: `ArrowSpread.startShift`,
  `startKeep`), so each line leaves on its own; a pill slid to that row stacks out from it in the row's band,
  past the pills of those before it in `parted`'s order (the one whose far end is farthest above or below the row nearest, its line turning away soonest,
  so a line that stays level longer never crosses one that has turned), `partingLabelGap` (8) apart,
  on a straight stub of its own line that turns after it (`startStub`), so it stays level with its row (U12, UX walk 4 evolve-1: U9's `partingLabelStep`,
  130 along the line, landed beside other rows' pills and, folded, between the next headers' bundle pills);
  a pill slid to its row with no other connection parting there (a row's only relation in a fan into one table,
  a closed header's bundle lead) is a stack of one on the same stub (`loneStack`), and those of one row and one table (`sharing`:
  its reads and its writes) stack side by side there; a connection between two rows of one shape (`ConnectionBundle.loop`, G32:
  a call from one endpoint to another of its API, a key to a row of its own table) is a loop out of its side and back,
  the kit's own and no part of tldraw's arrows nor `ArrowLoops`, which are anchors and a bend written for shapes as wholes:
  both stubs run `loopStub` straight out (`rowLoopLeg` 14, the room its own label needs, 2 `labelClearance` and its width, whether or not the person moved it,
  its own stack's, and for each connection it goes round, `Loop.around`, that loop's stub and `rowLoopStep` 12, or the stub of a pill slid to a row it passes),
  its pill is the start row's own stack at its start whichever way it goes, its end comes in among the unmarked ends at its row (`Loop.arriving`, `endShift`,
  no pill there to keep clear of), and its slot is one, nesting taking the place of a bow, so a call and its callback are one inside the other,
  each with its head (`slidToward`: a loop's is `.start`), so every slid pill sits in its row's band whichever way its line turns (U13, UX walk 5 evolve-1:
  on a curve already turned toward a table far above or below, it sat a row off, beside a row without that relation);
  a pill laid along its line (no fan) moves out along it, `partingLabelNudge` (6) at a time, (at least `partingLabelNudge`,
  and in at most `partingLabelSteps` (30) whatever the line's length) until no parted line beside it in the row's order (`partingNeighbors` 2 either way;
  not one with its own two ends, which its slot keeps apart) comes within `partingLineClearance` (14: its lit ring's reach, about 5 view points,
  in world units at the lowest zoom full drawing is shown at) of it (UX walk 3 connect-4, review U12-E6, E7);
  where lines run nearly side by side and no place has that much, the first with `partingLineLeastClearance` (6).
  Which end's parting an arrow with partings at both its ends is drawn by is the start's, never the order its shapes were worked out in (review C1).
  Both read only the other connections' records and answers (their pills' faces, `labelWidth`, and their bodies laid out without labels, `laidOut`),
  never their geometry, so no arrow's layout waits on another's label.
  The label is edited where it is laid (`ArrowDetail.labelPosition`, `editedLabel`: review R22).
  An end at a shape written as lines as a whole comes in at the row the answer names (its `entries`), clear of the rows other lines end at,
  that row's sides its entries.
  Inside one container both ends are in (`ConnectableShape.container`, read only for shapes with parts), a row end whose side has under `containerSideRoom` (60:
  a turn and half a pill) inside the container's edge less `containerClearance` (8) takes the other side, both together for ends sided together,
  where that has room (Connections' `PartSide.drawn`, the one rule the bundles side a row end by too: review R40);
  else its reach is cut to stay inside (never under half the least), a marked end's stub too: the stub is folded in before the cut,
  no longer than leaves the least curve room inside, so inside a database too tight for both the line stays in and the mark may lie partly on the turn,
  as a best effort.
  LevelCurveTests hold it over rosters in a corral (review R24): the stub whole and level with room, cut inside a tight one, and the other side taken.
  A departure, as tldraw's arrows know no container.
  ArrowsTests' `bundleTests` (a fixture provider) and CompositionTests' `sixtyEndpointsShippedTests` hold it.
  An arrow bound at both ends to shapes as wholes takes no slot's bow where it is one of a pair (`ArrowDefinition.spread(of:for:)`:
  the later of a pair holds a stored bend, a step of `ArrowConnections.pairBend`, which a slot's bow added to it could cancel;
  the first holds none and is imprecise at both ends), decided by what it holds and never by its ends' precision alone,
  which a nudge or a move sets (review R39); one made at its ends' sides (a port's: precise, straight) is no pair's and takes its slot's bow,
  or two of them would be drawn on one line (review U9-C3).
  What turns a position back into stored values starts from the line as it is drawn: the handle drags, the keys on an end,
  translating and freeing an end read the kept `ArrowDetail.spread` (`ArrowTargeting.geometry`, `Arrow.releasing(spread:)`),
  and a transaction that changed an arrow keeps its bundle answer while its ends are the committed ones (LineRows compares `registry.edges(of:)`),
  so a bend dragged is never drawn unbowed mid-step and jumps back at the release.
  An end at a shape as a whole joined to a row of a shape whose span across overlaps its own comes in at the side that row leaves by
  (`levelAnchor(preferring:)`, as two rows are sided together), so the line runs round the shapes' one side rather than back along the card it leaves (the
  writes arrow of E8's database render); the curve's reach is not otherwise cut short by the card it leaves.
  Connectables reads a bound shape's container through `shapes.shape`, never `shapes.document` (reading the document ties every row-bound arrow to every commit;
  `bundleTests` holds it kept).

- Arrow behavior and geometry deliberately mirror tldraw's arc arrows: binding precision and timers, clipping, arrowhead gaps, handles and hint overlays.
  The constants come from tldraw's source.
  Three intended deviations.
  The first is that a board or a view with a crowd of arrows doesn't draw each in full at every zoom:
  [seen from afar, and in a crowd](#arrows-seen-from-afar-and-in-a-crowd).
  The second is about outlines, at every zoom: every closed shape's outline, the shape an arrow's end is aimed at (the hint) included,
  stands off its edge 4 view points (`CanvasEditor.outlineStandoff`) where tldraw's lies on it, so every kind is outlined alike; an arrow's own outline, open,
  is on its line as tldraw's is.
  The third, below 35% only, from tldraw (whose arrows only trade a drawn style for a solid one, below 25%) and from the render:
  zoomed out an arrow is its skeleton (`ArrowSkeleton.swift`), which reads only its kept geometry's three points (start, the body's middle, end),
  never working `ArrowGeometry` out again: the arc through them, straight when the middle is under a quarter of a view point off the chord,
  stroked in its color at its own width but never under a view point, with butt caps, and each head a filled triangle sized and swung as the render's chevrons,
  a label left off; its outline there (`CustomSkeletonOutline`) is the same arc and the heads it draws,
  each the closed triangle `addHead` fills (`ArrowSkeleton.outline(startHead:endHead:strokeWidth:)`, the heads the arrow has),
  so any outline of a skeleton arrow, selected, hovered or lit by a tint, shows which way it points.
  Skeletons are this app's own: tldraw has none to match, so what one draws and outlines is for the app to say,
  and the heads in its outline deviate from nothing of tldraw's.
  The transcript and every render at 35% and above are untouched.
- An arrow has a color (`arrow.colorable()`, no default, [colors](palette.md)): with none it is `ArrowStyle.color` as it always was,
  and the parity tests and fixtures never see one.
  With one (`context.colors(of: shape)`, one lookup a render; a name the file lacks counts as none) its body and heads are the color's `solid`,
  its label's text, pills and the editor's text and caret the color's `ink` (`ArrowStyle.labelStyle(ink:)`, `ArrowLabels.placement(of:in:ink:)`;
  the editor reads the swatch's dynamic `NSColor`, so it follows the appearance), and zoomed out its skeleton the `solid`, at the cost it had.
  Chrome stays `ArrowStyle.color`'s and `bindingHintColor`'s: the binding hints, handles, the port dots, a channel's color,
  and Neighbors' lights (a lit arrow is covered in its light's color); the table of contents' row symbol is the row's own. tldraw's arrow (v5.5.2,
  `ArrowShapeUtil.tsx`, `TLArrowShape.ts`) has `color` (the body and heads, `getColorValue(colors, color, 'solid')` for the theme's mode) and a separate
  `labelColor` (the text, `'solid'` too), and a `fill` (the heads' fill) that the arrow here has no prop for.
  Deviations: one color, the label's ink following it (no `labelColor`); ink, not the solid, for the text (the solid is a line's, the ink reads on the canvas);
  a color is a name or a hex value in the file's list, not tldraw's fixed theme names; no head fill.
  ArrowsTests' `arrowColorTests` draw an arrow in both appearances (a named color, a pale and a dark hex value), as a skeleton, with `setColor(nil)` and undo,
  and a name the file lacks.
- Check tldraw (`packages/tldraw/src/lib/shapes/arrow/`, `bindings/arrow/`, `overlays/`) before changing arrow behavior, and call out any intentional deviation.
- In an arrow's label, Tab and ⇧Tab end editing and leave the arrow selected (`tabBehavior = .host`; the editor's delegate answers them as it answers Escape),
  and no tab is ever typed; stepping on from the arrow is canvas stepping's ([text editing](text-editing.md), Tab policy).
- A move to another board takes along an arrow bound only to shapes that move (`Transaction.move(_:to:)`; a read-only one stays and lets go),
  a deviation from tldraw, checked at v5.5.2: `Editor.moveShapesToPage` (`packages/editor/src/lib/editor/Editor.ts:7213-7265`) moves only the shapes it is given
  and their descendants (`getContentFromCurrentPage`, `:9580`, keeps a binding only when both of its shapes are among them),
  so an arrow that is not among them stays on its page and loses its bindings.
  Here a pair of shapes moved together keeps its arrow, however the move was asked for (a drop on a subboard's row, `/move-to`, a frame turned into a subboard).
  An arrow bound at one end and free at the other rides too, and its free end goes as far as its note does where the move is put down:
  `Transaction.rodeAlong` names what rode, and the caller translates those with the shapes it moved (Moving's commit does;
  ArrowsTests' `arrowTranslateTests` hold it with the real arrow, CompositionTests' `movingShippedTests` through `/move-to`).
  What rides is judged against what was moving before any arrow joined.
  An arrow bound to a shape that moves and one that stays is not let go of in a file with reference pills:
  it is kept through them (Moving's commit asks Draw's `CrossingArrows`, [moving](moving.md)), and that is a second departure,
  the owner's decision 13 for the engineering kit: tldraw leaves such an arrow on its page and unbound (`Editor.moveShapesToPage` above),
  here it goes where its start goes (with the start, ending at a reference pill for the shape that stays beside it, or staying,
  ending at a pill for the shape that moved beside its start), its end re-pointed to the pill (or the shape,
  if it is on the board the arrow ends up on) with the binding's anchor as it was, and its row (an end at a column keeps the column on the binding,
  through the pill for its table).
  A read-only arrow, and an end no pill may stand for (a private shape), let go as tldraw's does, as before.
- A second arrow made between a pair, with imprecise ends, is stored bent apart from the first (a deviation from tldraw, checked at v5.5.2:
  its arrows made between the same two shapes coincide, and a pair that runs opposite ways reads as one line with a head at each end;
  a person separates them by bending one or binding precisely at different spots, and nothing does it for them).
  Two arrows aimed at the shapes' centers read as one arrow with a head at each end, which a type related to itself (two arrows) must never be.
  So a new arrow bound at both ends to the centers, with no bend, takes `ArrowConnections.pairBend(index:from:to:)` (`ArrowPairs.swift`): the offsets 0, +1, -1,
  +2, -2 (and on) times `ArrowStyle.pairBend` (34 world units) by the first offset none of the arrows that already join the pair holds,
  either way (`ArrowConnections.parallels(of:_:except:in:)` lists them, one read of Topology's literal arrow edges of one shape, at a gesture, never in a frame;
  `freeSlot` reads each one's stored bend as the slot it holds, so after a delete the next arrow takes the freed offset and never one a surviving arrow bows
  through; an arrow bent some other way holds none), along the chord from the lower id to the higher and negated for an arrow that runs the other way,
  so two arrows of a pair bow apart whichever way each runs.
  The bend is tldraw's own property, so geometry stays a pure function of the arrow: a person who straightens one puts the pair back on one line,
  and nothing re-separates it.
  It is applied where an arrow is made and nowhere it is changed: a port's drag as it binds its end (`ArrowHandleDragSession.loopBack`, kept by that end,
  so the drag shows the bend a release keeps; the list excludes the arrow itself),
  and `ArrowConnections.arrow(for:existing:in:)` for a new arrow, whose `ConnectionRequest.beside` (`[ShapeID]`; nil: read from Topology, which a context lends:
  `ShapeContext.service`) a `canvas draw` run sets to its own and the board's arrows of the pair (`EdgeRequest.beside`, Draw's `Drawing.pairArrows(of:)`:
  the arrows `apply` commits and the arrows `provisionalConnections()` lays out are made beside the same list,
  the laid-out ones over a document that holds the arrows beside), since the run's arrows are not in Topology yet.
  An arrow with a side named (a precise end), one already bent, one `existing` made again, and a re-aim are left as they are.
  ArrowPortsTests' `pairTests` hold it (the formula for the second to the fifth arrow, the offset freed by a delete, an arrow the other way,
  a drag and a request alike, a precise or re-made arrow untouched, one step and an exact undo);
  PortEdgesTests and AutomationTests' `drawPairTests` hold the arrows a run passes, and CompositionTests' `drawConnectionShippedTests` the run's second arrow
  bent and the same script `unchanged`, also when one script draws the notes and both edges and when it adds an edge to a pair the board joins (the laid-out
  arrow agrees with the drawn one).
- **A new arrow with a shape in its way bends round it** (`ArrowRound.swift`;
  the owner, 2026-12: "New arrows bend around anything in their way, notes included"; a deviation from tldraw,
  checked at v5.5.2: `ArrowShapeUtil` starts every arrow at `bend: 0` and no arc of its goes round a shape).
  A straight one over a shape reads as two arrows that stop at it, so a machine's move back from `shipped` to `pending` read as one from `paid`.
  `ArrowConnections.bend(ofNew:id:beside:goesRound:in:)` gives a new arrow its pair's bend, and where that line runs over a shape, the least bend that doesn't:
  tried `roundStep` (12) apart on both sides, up to half the way between the ends and `roundMost` (420),
  keeping `roundClearances` (24, else 12, else 4) from every shape there, and `roundApart` (26) from the middles of the pair's own arrows.
  Of the two sides: the one that crosses fewer connections, then the one that stays in the container both ends are in, then the smaller bend by more than
  `roundTie` (24), then the left of the way it runs, so one that runs on to the right goes over and one that comes back goes under.
  Every kind with an inside is in the way (`solidBounds(of:)`, read from the grid by `ShapeContext.shapes(touching:)`), but the two ends, what holds them,
  what they hold, what lies over either, and other arrows; a shape cut by no more than `roundGraze` (2) isn't.
  Nothing in the way, or no bend that clears it: as it was, straight.
  It is worked out once, as the arrow is made, by a port's drag (which shows it) or a request
  (`ConnectionRequest.goesRound`, on unless a caller says otherwise), and kept as the arrow's own bend:
  nothing moved later bends an arrow or straightens one, and a person bends it on as any other.
  `canvas draw` makes its arrows without it (`EdgeRequest.goesRound`, off): it lays them out before their shapes are placed,
  and sends one that would cross a shape through a reference pill.
  An arrow with an end at a row is left as it was: it passes beneath the cards between its ends, drawn faint.
  ArrowPortsTests' `arrowRoundTests` hold it, and the parity goldens pass unchanged.
- **An arrow from a shape to itself is a loop on one of its sides** (`ArrowLoops.swift`, a deviation from tldraw in where its anchors go and how far it bows,
  never in its geometry). tldraw keeps an arrow bound to one shape at both ends and draws it between its two anchors,
  both taken as precise (`getBoundShapeRelationships`' double-bound, ported as `Relationship.sameShape`), clipped at the outline:
  its arrow tool lets go of one dragged back into its own shape between where it was pressed and where it was let go, a line across the shape.
  Here such an arrow is made a loop (`ArrowConnections.loop(on:side:beside:in:)`, `ArrowLoop`): both anchors precise on one side,
  on the outline (a pill's round end is short of its bounds; `outlineAnchor`), `ArrowStyle.loopHalfSpan` (28 world units) either side of its middle,
  no more than `loopHalfSpanShare` (0.4) of the side, in clockwise order round the shape (down the right side, left along the bottom),
  and a bend that puts its middle `loopReach` (64) out past the line between its ends (the side, on a box),
  so tldraw's geometry draws it out of the side and back in, its head pointing in.
  The bend and the anchors are the arrow's own (tldraw's properties), so geometry stays a pure function of the arrow and a person reshapes a loop by its handles
  as any arrow.
  A second loop on a side goes round the first: the slots of a side, read from the loops already on the shape (`parallels(of:a, a)`;
  `loopSlot(of:on:)` reads a loop's side from the way its chord runs and the half of the bounds its start is on, and its slot from its bend,
  so a loop reshaped (its ends swapped, its bend changed) holds none, and one with an end only slid along its side keeps its own),
  take `loopHalfSpanStep` (14) and `loopReachStep` (34) more each, the lowest free first, so a delete frees its slot.
  It is made where an arrow from a shape to itself is made, and nowhere it is changed: a port's drag let go on its own shape,
  on the side of the dot (`ArrowHandleDragSession.loopBack`, through `bindTerminal`'s `reshape`, in the commit that binds the end,
  so a move over the shape costs no second commit), and `ArrowConnections.arrow(for:existing:in:)` for a request from a shape to itself (Connect on one shape
  and `canvas draw`'s `edge "A" -> "A"`: on the side the request names, its start's first, else the first of the right, the top, the bottom and the left
  that no other arrow is at and that has room past it, `freeSide(of:in:)`, a loop already there taking no side; a script's, `goesRound` off, on the right;
  one made already keeps its ends and its bend unless a side is named it isn't on).
  ArrowPortsTests' `arrowLoopTests` (the drag), `connectionMakingTests` and `pairTests` (by request) hold it, and the parity goldens pass unchanged.
- A kind that takes bound shapes (`TakesBoundShapes`, the core's: the engineering kit's table, database, API and endpoint kinds adopt it)
  departs from tldraw the same way: deleting its shape deletes the arrows bound to it, but a read-only one, which lets go where it is drawn as above,
  and copying such shapes takes along an arrow bound only to shapes copied (tldraw's copy keeps a binding only for an arrow among the shapes given);
  no arrow knows it, the core does it ([plugins and kinds](plugins-and-kinds.md), [clipboard](clipboard.md)), and every other kind keeps tldraw's rule.
- Deleting a relationship type deletes its end arrows, in the same step, but a locked one (a deviation from tldraw, checked at v5.5.2:
  its arrow's binding util moves a terminal bound to a deleted shape to its drawn point and keeps the arrow, `ArrowBindingUtil.ts:111-125`,
  and overrides no hook that deletes it; here an arrow bound to a deleted shape still lets go of it where it is drawn, and stays, everywhere but this).
  The arrows are those between the type and the types it relates or nothing (its ends: the relationship index's, `RelationshipIndex.endArrows(of:)`,
  and the arrows on its own board bound to it, read from the transaction's records), on whichever boards they are, through pills as well,
  but not on the board shown when the step is on another board (a commit that reached it would be dropped);
  arrows between it and a note that is no type are plain arrows and stay.
  The handler is Types' `willDelete` (`RelationshipDeletes.swift`), which runs inside the delete's cascade, where the core's refusal checks are off,
  so it leaves a locked arrow (a lock on it, on a frame that holds it or on its board) for itself: that arrow lets go of the type where it was drawn, stays,
  and, with a name or a rule on it and one end at a type's note, is a loose end the check warns of (`This arrow isn’t attached at both ends.`,
  [relationships](relationships.md#deleting-a-relationship-type-and-what-is-left-behind)).
  The delete of the type is never refused.
  One Undo brings back the type and its end arrows exactly, on every board they were on.
  A type at an end deleted, a pill deleted, an arrow deleted by hand and Remove Type on a relationship type are tldraw's, and take nothing along.
  The step is "Delete Note and 2 Arrows" (the core counts what the handler deleted: [selection](selection.md)).
  ArrowsTests hold no part of it (the arrow knows no relationship): TypesTests' `relationshipDeleteTests` and CompositionTests' `relationshipSelfDrawTests` do.
- Labels are tldraw's (`arrowLabel.ts`, `PointingArrowLabel`): `Arrow.text` (`MentionText`, as a note's: pills for shapes,
  stored as one string with `@[label](shape:ID)` tokens, so the bytes are a string still, and a migration, `.change("text")`
  with `MentionTextFormat.escapedV1`, as notes' is, escapes text from before that reads as a mention, so it stays the text it was;
  `Fixtures/kinds/arrow.v2.json` sets every property, a mention and a look-alike in its text; a prose map's highlights,
  as type notes have, are to come; `canvas draw` writes both on an edge, `edge "A" -> "B" text: "calls @[Cache]"`,
  the title between the brackets naming the shape as in a note's text) and `labelPosition` (0 to 1 along the visible body, 0.5 by default; `ArrowBody`,
  the body as a segment or a trimmed arc).
  `ArrowLabels` measures (no wider than the body less 64 on a body wider than it's tall, else 16 ems, kept by the text as stored and width,
  each mention measured as a live pill by the name it shows now, `MentionTextStyle.measuredString`: a pure function of the arrow and its layout input,
  as its geometry must be) and places it (`ArrowLabelLayout.frame`, pure: centered at its position,
  clamped clear of an end with a head or a binding by `labelClearance`, 23), and the render cuts the body, heads and all, where it is (a rounded rect, 3.5),
  drawing the text through Mentions (`context.drawMentionText`, `ArrowStyle.labelText`: a `MentionTextStyle` at 15 on 18, centered (its `alignment`),
  the pills in the arrow's own color, over the canvas); its bounds, hit test (anywhere on the label), marquee and outline (the body less the cut,
  and the cut's outline) hold it.
  A double-click on the arrow (or on the bend handle), Return, or a click on the only selected arrow's label edits it (`ArrowLabelEditor`,
  a `MentionTextView` over the label with the arrow as its owner, its spelling checked as the app's is: `@` lists the shapes to mention, each a pill,
  and a `/` on an empty line lists the commands the arrow offers (`/lock` among them, Locking's, which is on every shape, and `/is-a`, Types':
  an arrow is `typeable()`, so a type picked there makes it an instance of that type; `/title` isn't, an arrow has no title),
  Return a new line unless the line is a command, which it runs and takes out of the label, Escape and ⌘↩ end it;
  all its text selected unless begun on the label; an empty one shows halfway, an "i" wide, and its first text puts it there,
  so an edit that types nothing writes nothing); a drag from the label slides it to the body's nearest point,
  snapping to halfway within 10 view points ("Move Label", Escape puts it back).
  Its row is its first line, each mention its shape's name as it is now (`MentionRows.affected`:
  a rename remakes the rows of the arrows that mention the shape), else "Arrow".
  The label is part of its kept geometry (`ShapeGeometry.label`, the core's, tldraw's `isLabel` geometry), which the hit test, marquee,
  outline and Selection's `labelFrame` read; zoomed out its skeleton leaves the label off and draws the arc whole (its text would be a few pixels,
  and a cut there, with its greeked bars as dark as the canvas, reads as a gap in the arrow), the outline the same.
  Deviations: tldraw's label is plain rich text, where this one holds mention pills and slash commands (Return on a command line runs the command,
  where tldraw's Return is always a new line: a line that is `/` and a command's name, and what it takes, is only ever typed to be run) and chips above it,
  one for each type the arrow is (Types' `TypeChips`, a plain type's, and a relationship type's second on an arrow,
  which says how many fields it gives the arrow and is red with a wave while an end is a misfit, its click the arrow's card;
  the arrow's first relationship type is not a chip but the pill that leads its label, below; and `from` or `to` above an unnamed end's,
  all Adornments' and Types', none the arrow's geometry, bounds or hit test; in the row Adornments lays out against the label, [adornments](adornments.md);
  the system font at 15 points on 18-point lines (tldraw's draw font at 20, as notes here are 16 to its 22), no text outline (the cut leaves the text clear),
  its padding 4 (tldraw's 4.25) and its frame on whole points, since the editor's TextKit 2 sets text on whole view points where string drawing doesn't
  (`LabelTests` hold the editor's text to the render's), and a squeezed label as wide as its widest line or the limit (tldraw measures it again at the limit).
  A rename lays the label out again: its frame is measured by the names its mentions show now, not those its text holds (a geometry can't read another board,
  and a rename writes nothing to the text), through a layout input: the arrow registers `arrow.mentionLayout { $0.props.text }`,
  Mentions sets `MentionLayout.names` on each arrow whose pills show a name other than the one the text holds (when a rename, on any board, changes a name,
  when the text changes, and as a file opens), the geometry reads it (`context.mentionNames(of:)`, passed to `ArrowLabels.frame(of:on:names:editing:)`,
  which keeps its measure by the text, the width and the names) and the editor lets go of the kept geometry (`editor.setLayoutInput`, [editor](editor.md)).
  Nothing is stored: no step, nothing edited, the text keeps the name it was written with, and undoing a rename lays it out as it was.
  A pill drawn missing is still measured by the name it holds.
  ArrowsTests' mention tests (`LabelMentionTests`, with `labelPlugins`: Mentions and what it stands on, a titled and mentionable `Box`,
  and a `head` command) hold a label with pills (measured with them, laid out again by a rename on the board and on another, longer and shorter,
  and by its undo, with no step of its own; each pill inside it, the arrow among `mentioners(of:)` of the shape it mentions;
  the editor's lines and pills on the render's, pills within 0.01 point and the pixels but anti-aliasing at 1× and 2×; what's typed written as mention text,
  a look-alike staying text, in one step; a mention-only label having a label and a row of its own);
  `labelSlashTests` the commands and the picker in an unshown window (`EditedLabel`: a slash mid-line is a slash, on a new line it lists `head`,
  Return runs it and takes the line out, a line that isn't a command is a new line, `@gro` picks a pill and the label grows);
  `labelTypeTests` `/is-a` in a label (the picker lists the types, not other shapes; Return picks one and a second runs the line:
  the arrow is an instance in one step, Add Type, the line gone, and the chip above the label, renamed with its type; over `Gloss`,
  a fixture box that `canBeType()`); CompositionTests' `slashCommandsShippedTests` `/lock` in a label,
  `typesShippedTests` `/is-a` in a label in the app's canvas view, `drawMentionsTests` an edge's `@[Title]`,
  and `persistenceTests` and `SubboardFileTests` the migration and the files.
  The parity goldens are plain labels', and unchanged.
- **An arrow that is an end of a relationship type is half of one line through the type's pill** (a deviation from tldraw, only for such an arrow; plain arrows,
  and so every parity golden, are as they were: `ShapeGeometry.detail` nil, `ArrowGeometry` called as ever, `isThrough` false).
  Types says which arrows these are (`EndArrow.input`, a layout input it provides: the type, the side, and, when the type has exactly one end on each side,
  the partner half; [types](types.md#what-a-shape-is)); `ArrowEndLine.swift` draws them, in both halves alike,
  as an `EndLine` kept in the geometry's `detail` (`ArrowDetail.line`), worked out when the geometry is, from the shapes it looks up (so a move of a far type,
  a re-aim of the partner or a move of the pill works it out again with no announcement from Types: the index of shapes follows what a geometry read;
  Types announces only when the ends themselves change).
  Three things: **no head at the pill** (the stored head flags are left as they are, and `canvas draw`'s end arrows read the same); **no words** (no label,
  no cut, no lead, no editing: the words are kept and name the row, which the type's card edits;
  a double-click or Return on such an arrow opens that card at the end's row name through `ShapeOpener.opens`, a claim Arrows makes for them alone,
  every other arrow being edited as ever; the bend handle is hidden on an arc half); and **one arc**:
  when the type has one end on each side and their far ends are bound to two different shapes,
  each half is its part of the circle through the far anchor of one half, the pill's middle (the hub end made imprecise) and the far anchor of the other,
  as `ArrowThrough` (pure: `bend(from:to:awayFrom:)`, the bend that makes the half lie on that circle on the side of the chord away from the third point,
  in `Arrow.bend`'s terms; `isStraight`, the pill within `straightness`, 0.25 world units, of the line between the two far anchors,
  a world constant where the spec's quarter of a view point would tie the geometry to the camera) which `ArrowGeometry` then clips at both shapes and draws as
  any bent arrow's, with `isThrough` (`ArrowDetail.isThrough`): at any bend (a person's under 8 draws straight; this one is worked out from the pill's place),
  and level at no end, whatever it runs to there (a reference's pill, an API's server),
  so the two halves meet at the pill with the same tangent, and drag of the pill (a move of the type's shape) bends the line;
  a straight line gets bend 0 whatever the arrow stores.
  Otherwise (a side with several ends, a type related to itself, an end free at its far end,
  an end whose partner has no far shape) each half keeps the bend it stores, with the two rules above.
  Zoomed out the skeleton reads the kept three points, so it follows the arc, and drops its head at the pill by the same `detail`
  (`ArrowDefinition.heads(of:in:)`).
  ArrowsTests' `endLineTests` hold the pure arc (three points, either way round, collinear, nearly collinear), the heads, the words,
  the circle through the three middles and no corner at the pill after each move of a far type or the pill, the cases with no arc, the plain arrow,
  the double-click and the skeleton (bitmaps); the parity goldens pass unchanged.
- **A pill leads the label of an arrow of a relationship type** (a deviation from tldraw, only for an arrow that has one; plain arrows,
  and so every parity golden, are as they were, `labelLead` nil and `ArrowLabels.frame(of:on:names:editing:)` the same function of the arrow).
  Types' `RelationshipPill` ([types](types.md#what-a-shape-is)) is an Adornments adornment at `inLabelLead` ([adornments](adornments.md), **A label's lead**);
  the arrow's geometry keeps its room.
  `ArrowLabels.laid(of:on:names:editing:lead:)` (pure, internal; `laid(of:on:in:editing:)` reads the layout inputs from a `ShapeContext`) is the label:
  given the sizes the pill may take (`AdornmentLead.faces`, read as `context.layoutInput(AdornmentLead.faces, of: shape)`,
  which Adornments provides) it has a label even with no words (`hasWords || lead`), whose frame is a padding (`labelPadding`, 4),
  the pill and then the words as they are measured (their own padding the gap; with no words the pill and a padding after it),
  as tall as the taller of the words and the pill and two paddings (26 for a pill 18 high),
  centred at `labelPosition` as a label is (clamped clear of an end with a head or a binding by the same range, the frame whole points,
  the pill's origin a point too), the words squeezed with the pill's room taken off (`size(of:bodyBounds:names:reserving:)`).
  The pill's face is the widest of the sizes whose label is no wider than the body less `labelSqueezeMargin` (64: a label's own room), else the last,
  which is a dot: "drop the value, then a dot", never wider than the line, still the pill (a click opens the card as ever).
  `Laid` says the frame, the lead's rect within it and the words' frame (`text`: the frame from the pill's right edge).
  The cut is the whole frame (the body, heads and all, is cut where the label is: `render` clips around `laid.frame`;
  `indicatorPath` and the outline cut and outline it, so a red ring of a misfit goes round the pill and its padding, once:
  the cut's outline is a closed piece of an open path, and `CGPath.grownOutward(by:isClosed:)` takes the inside of such a piece with the band along the line,
  for a label of words as for a pill);
  `geometry` holds `labelLead` beside `label` (and the bounds hold the label), so Adornments finds it (and `ShapeGeometry.labelLead` is all it reads of an
  arrow); the words are drawn in `text` (`drawMentionText`, Mentions' placement and Find's: `ArrowLabels.textFrame(of:)`),
  the pill by Adornments over the canvas, where it is pressed and hovered.
  `render` takes the label from the kept geometry (`ArrowLabels.laid(from:)`), not from Adornments' layout input,
  which a frame would ask afresh for every arrow (a pan of 450 relationship arrows cost a third more);
  Adornments keeps the answer for a shape until a commit that changed it (not one that only moved it) or `adornmentsDidChange` names it, as it keeps its labels,
  so a bound note's drag asks no label.
  `labelFrame(of:)` no longer asks for words (the geometry has a label only if there are words, an edit or a pill),
  so a press on the pill is on the arrow and the label's drag slides the label (`labelPosition`, which a label with no words but a pill honours);
  the editor goes over the words alone (`editingFrame` is `text`; an empty label is "i" wide after the pill),
  so the first character typed grows the label about its middle and the pill moves left by half of it, as a label's words do.
  The bend handle is left off where its point is within `leadHandleClearance` (4 view points) of the pill (`handles(of:)`): it would sit on the name,
  and a press there is the pill's.
  Zoomed out the skeleton ([above](#arrows-follow-tldraw)) draws what Adornments does not,
  a capsule of the pill's size where it is (`ArrowStyle.skeletonCapsuleFill` 40%, `skeletonCapsuleLine` 80%, in the tint of `AdornmentLead.faces`,
  none for the dashed pill, which has none), no letters, and the arc runs whole through it as it does through a label's place.
  When what the pill says moves its room with no commit to the arrow (a rename, a field added before the first filled one,
  the check's verdict) Adornments says the layout changed, and the arrow's frame follows.
  ArrowsTests' `arrowPillTests` hold it (no pill with no relationship type or with a plain type, the label's frame and its middle, the words after it,
  the body cut around it, every slope, a short line's name and dot, the first value dropping first,
  a rename and a value reaching the room with the arrow unwritten, the editor, the words' frame, the skeleton's capsule and nothing beyond it, the bend handle),
  and the parity goldens pass unchanged.
  Arrows imports Adornments for this (`AdornmentLead`; [build](build.md)).
- Moving arrows is `ArrowDefinition: CustomTranslation`.
  Alone (or with unrelated shapes) it is the POC's translation exactly; moved with a shape it's bound to, it keeps every binding, as tldraw.
  Its ends probe at the full delta (tldraw: half), a known deviation the transcript pins.
- What an end may bind to is tldraw's canBind, from any plugin: `ArrowBindingRules` (`registrar.arrowBindingRule { query in … }`, over `ArrowBindingQuery`:
  the arrow as it is, the end, a shape under it, the registry, and the `shapes` it's judged among, the editor's or a transaction's).
  An end binds only to a shape every rule allows, looking through the rest to the shapes behind, wherever an end binds:
  `ArrowTargeting.bindTerminal` (a port's drag, re-aims, the precise timer, a modifier's change) and a lone arrow's translation probe (`beginTranslation`);
  rules are asked only of the shapes the point hits, and with none nothing is filtered.
  The arrow code knows no channel: `ArrowPortsPlugin`'s rule does, and lets an arrow without one bind to anything,
  as arrows always did (the transcript holds them).
  A shape that stands for others (a reference) is also judged by what it stands for now: `ArrowTargeting.filter` adds Connections' `editor.portsAllow(_:as:at:)`
  for a re-aimed end (the start a source, the end a target), since the rule is per kind and a stand-in's kind has ports on every channel
  ([connections](connections.md)).
  `shapes.canBindArrow(to:)` is whether an arrow can bind to a shape in a `ShapeContext` (there, closed, not an arrow;
  `editor.canBindArrow(to:)` in the editor's), `registry.arrowMayBind(arrow, end, to:in:)` asks the rules for an arrow made without a pointer
  (`ArrowPortsPlugin`'s `make`), and `editor.beginArrow(from:side:at:canBind:complete:finished:)` (internal: only `ArrowPortsPlugin` calls it,
  with the side of the dot pressed) draws one for a port's drag: it inserts an arrow, its start bound to the shape at its center (imprecise) and its end free at
  `origin`, and returns an `ArrowHandleDragSession` dragging the end (`connecting`), which says its arrow is what it touches (`Session.touching` = `[arrowID]`,
  for a port's drag and for a re-aim alike, from the press to the release, `end` and `cancel` and their commits included,
  since `editor.session` is cleared only when the press ends: a service that counts arrows leaves an arrow in flight out until then;
  ArrowPortsTests' `arrowTouchingTests`), which binds by tldraw's rules (fast to the center, slow or after a 320 ms dwell precise, ⌥ exact, ⌘ or ⌃ nothing,
  ⇧ snaps the angle) only to shapes `canBind` and the rules allow, seeing through the rest; released bound,
  `complete(&record, target)` finishes it in one transaction and `finished(arrowID)` (`ArrowConnecting.finished`:
  `ArrowPortsPlugin` passes `{ editor.connectionDrawn($0) }`, Types') hears of it, still in the press and before its step closes,
  so what it does is the press's step; every way a drag session ends (`end` on a re-aim, `finish` on a bound release, a free release's delete,
  `cancel`) then tells the relationships (`editor.connectionReleased(arrowID)`, once: `connectionDrawn` does it itself), which count the arrow,
  still named by `touching`, as it is now.
  `BindingHintsOverlay` draws for the arrow being dragged (the session's `arrowID`), else the selection, so re-aims and a port's arrow hint alike.
  **A hint is for an aim, a deviation from tldraw.**
  tldraw's dashed stub and its dot or cross show where inside a shape an end was aimed; tldraw draws them for an imprecise end too, at the shape's middle.
  Here an imprecise end has none where nobody could have aimed: an arrow drawn from a dot (the connection being drawn, or one on a channel, both ends),
  or a shape that takes its arrows as a whole (`Connectables.isMetLevel`: a prompt, a reference's pill, the line over a table's rows).
  A row's end is exact and has none anyway.
  The stub ran from the arrow to the shape's middle, through its words, while it was dragged from a dot.
  An aimed end (precise: a slow arrival or a pause) keeps its stub and cross, and an imprecise end of any other arrow on no channel keeps tldraw's dot,
  as the proof of concept's fixtures have it.
  A plain arrow (no channel) drawn from a dot is not told apart from those once let go: selected, it has tldraw's dot.
  **A handle with no hint is at the tip, a deviation from tldraw.**
  tldraw has an end's handle at its anchor, which for an imprecise end is in the middle of its shape: with no stub drawn, it lay on the shape's words
  with nothing joining it to its arrow.
  An end that draws no hint (`Connectables.isAimed` is false, the one rule for both) has its handle where the arrow is drawn to end:
  at the tip, and at the start on the card's edge (`ArrowDefinition.handles(of:in:)`), where the keys and VoiceOver have it too.
  The bend handle's clearance goes by where the two are.
  A tip is clear of its shape, so a drag that aimed from there at once would let go of it at its first point: an end taken by its tip stays as it
  is until the pointer is out of the handle's reach (`ArrowStyle.tipHandleReach`), then re-aims as any end does;
  and a press held there makes it precise only once it has left (the pause is counted from there).
  A port's drag deviates from tldraw on purpose, as data-canvas's does: released free (or on Escape) the arrow is deleted,
  where tldraw keeps a free end (released free, `ArrowConnecting.letGo` hears of it with the arrow as it was drawn:
  where something could be made for what it starts from, Connections opens ⌘L's list there with that arrow still shown, [connections](connections.md));
  let go on the shape it starts from, it is kept, as tldraw keeps an arrow bound twice to one shape,
  but as a loop on the side of the dot it was pulled from (below), shown as soon as its end is back on the shape and let go of (its start the shape's middle
  again, straight) as the end leaves it, where tldraw draws it between the press and the release,
  through the shape (an end re-aimed onto the shape the other end is bound to binds as tldraw's does, and stays);
  it scrolls the canvas at its edges (`scrollsAtEdges`), where tldraw's handle drags don't, so a shape off screen can be linked to without zooming out;
  its start is the port's shape's center, with none of tldraw's arrow tool's hover and press timers;
  and the selection and the tool are left alone (no selecting the new arrow, no step of the selection's history) but for the release's three deviations from
  tldraw, all Types' (`connectionDrawn`, [types](types.md#the-release-of-a-ports-drag)): a port's release may give the arrow a relationship type,
  in the press's own step (the step is still `Add Arrow`); it may open a list of types at the arrow,
  and selects the arrow while the list is open (selecting what a tool makes is tldraw's own, so this retires part of this deviation);
  and between two types the release replaces the arrow drawn with a relationship type and an arrow to it from each type, one step,
  and selects the type (a port's drag otherwise leaves the selection alone), with the card that names it shown in the same step (`CanvasCard.adoptsPress`);
  and a pass of a port's drag, or a re-aim, over a relationship type's note counts as no end until the release (`Session.touching`,
  [relationships](relationships.md#the-service-fieldsrelationshipindexswift)): nothing of tldraw's is read differently.
- **An end is on a container anywhere inside it** (`Connectables.isEnd`): a shape of a `ShapeContaining` kind (a frame) is under an end wherever its outline
  holds the point, not only where it's hit (a frame that holds shapes is pressed only on its edge),
  as tldraw's targeting and its moved arrow's probe look inside frames (`hitFrameInside: true`, `arrowTargetState.ts`, `ArrowShapeUtil.onTranslate`,
  checked at 5.6.0); what it holds is in front of it, so found first, and one that won't take the end is looked through to it.
  So a port's drag let go in a frame's empty inside, or on a shape in it that doesn't take its channel, ends on the frame, aimed at its middle (or,
  arrived slowly, the spot) and clipped at its edge.
  **A deviation from tldraw, Connections'**: tldraw binds an end to the frame that holds its other end,
  and draws it from that end into the frame to the point it was dropped at (its nested-shape geometry, `getBoundShapeRelationships`,
  which `ArrowGeometry` ports as `Relationship`); here `ArrowPortsPlugin`'s rule keeps every arrow's ends off a container and what it holds
  (`ShapeContext.mayConnect`, [connections](connections.md)), so a miss between two shapes inside a frame is still a miss and the port's arrow goes,
  and the geometry's nested case is reached only by an arrow a move nested.
  ArrowPortsTests' `containerEndTests` hold both over a fixture container hit only on its edge.
- A row's or a card's pick makes an arrow with no drag (a deviation from tldraw, which makes an arrow only by dragging one):
  `editor.relate` makes it through the connector's own maker (`registry.drawConnection`, as `canvas draw` makes an edge), to a note or,
  for a note on another board, to a pill that stands for it, bound at both ends, one head at the end, and gives it the row's relationship type;
  its direction is set by the types (the row's side), not by which note the person was on.
  A row's delete (`editor.unrelate`) removes the arrow, its values and the pill it empties, on whichever board they are, in one step;
  tldraw's delete of an arrow leaves what it was bound to, and so does Selection's Delete here.
  Neither touches the arrow's geometry, bounds or hit test, and the parity goldens do not move ([relationships](relationships.md#relating-from-a-row)).
- CompositionTests holds the app to the proof of concept (commit 804db97): an arrow transcript compared byte for byte, and renders (outlines, binding hints,
  handles) compared pixel for pixel, drawn with skeletons off (`editor.skeletonZoom = 0`: the POC drew every shape in full at every zoom,
  so "re-aimed-zoomed-out", at 15%, would differ in the shapes, which the app draws as skeletons there on purpose;
  the goldens stay as recorded) and outlines on the edge (`editor.outlineStandoff = 0`: the POC outlined a shape on its own edge,
  B as the arrow's target in "re-aiming-into-b" hugging it, where the app stands every closed shape's outline off its edge 4 view points on purpose;
  both set in ParityTests beside each other, never in `Replay.swift`, which the POC compiles).
  The POC's notes look as a card does now, a plain note being paper ([editing](editing.md)), so the pixel boards' notes are made cards
  (`drawnAsCards`, ParityTests' own: a type no board holds), their chips left out; the goldens stay as recorded.
  `Tests/CompositionTests/Replay.swift` drives both the POC recording and the test.
  The fixtures come only from the POC, via `scripts/record-poc-fixtures.sh` (re-running it must change nothing, on the macOS they were recorded on:
  one that draws text its own way, as 27.3.1 does, changes the POC's pictures of words with the app's, and they're recorded again from the POC).
  Never regenerate them from the app to make a change pass; an intended change to arrow behavior needs an explicit note.
  A scenario that ends differently on purpose gets an entry in `intendedDeviations` (TranscriptTests): the golden line, the app's, and why.
  The one so far: a press doesn't bring a shape to the front (the POC's did; tldraw's doesn't).
  Scenarios are only ever appended, recorded from the POC; the one exception: retiring the arrow tool (A;
  arrows are drawn from ports alone now) took the scenarios and renders that drew with it, and re-aims of an arrow's end the same ways took their place,
  appended.
  The POC's timers run on real time, so keep an event 50 ms or more from when one fires, or it records either way.
  The "pan, then re-aim" scenario presses H and holds still 100 ms before `.up` (both no-ops in the POC),
  and the renders of the POC's welcome board draw the tests' `SampleBoard` (ShippedTesting) with the POC's note text, `pocWelcomeTexts`.

## Arrows seen from afar, and in a crowd

An arrow is drawn for the distance it is seen from; tldraw draws every arrow in full at every zoom.
A thousand arrows are a gray field from afar, and close up dozens cross a view that shows neither of their ends.
`ArrowLevels` (`ArrowLevels.swift`, a service) says which arrows aren't drawn as themselves, and draws one line for several,
through the core's `registrar.mergesShapes` ([drawing](drawing.md#shapes-drawn-for-the-distance));
`ArrowJoins.swift` keeps what each arrow joins, `ArrowLines.swift` lays the lines and `ArrowFade.swift` thins a crowd.

- **Only in a crowd**, so an ordinary board looks at every zoom as it does with none of this.
  A board with `ArrowStyle.closedCrowd` (100) arrows bound at both ends, or fewer, has none of its containers closed (below), however far away it is:
  notes, frames, six databases of ten tables.
  A view that `crowdFrom` (20) arrows lead out of, or fewer, thins none of them.
- **A closed container.**
  Zoomed out (`editor.drawsSkeletons`), a container is closed while what the arrows inside it point at can't be made out:
  the middle one of those things is under `closedGrain` (16) view points tall, a row counting as a row's height (`rowHeight`, 24)
  and a whole shape as its shorter side.
  One at least half (`closedShare`) of what is seen, both across and down, is what is being looked at, and is never closed.
  What is seen is the view, or the whole board where that is smaller.
  So a database that fills the window shows its keys, and one alone on its board shows them from as far as it is seen.
  Rejected: half of it either way, which opened a file's frame of three hundred rows, taller than the view, to keys a point apart.
- **A line.**
  An end inside closed containers is at the border of the outermost, and the arrows that then join the same two things are one line,
  those bound to a closed container itself among them, or a line of one: straight, thin and dark, such an arrow would stand out as if it mattered most.
  It is 0.8 view points wide for one arrow and 0.55 more each time there are twice as many, 6 at the most (`ArrowStyle.lineWidth(of:)`).
  It leaves what most of them leave and has a head at each end where some of them do (a key's is at the row it names), so calls that go both ways show two.
  Its color is the one most of them have, at `lineColorStrength` (0.85), or a gray (`lineColor`).
  Beside few others it is at full strength, and the more run beside it the more that goes by its count (`lineStrength(of:among:)`),
  so in a grid of packages the heavy ones are seen first.
  An arrow between two whole shapes that both show, neither a closed container, is drawn as ever.
- **What goes on in a closed container** isn't drawn, but where its longer side is `roomySide` (400) view points or more:
  its cards can be told apart then, and each two that are joined at rows, or more than once, have a line.
  An arrow alone between two whole cards there, or from one row of a card to another of it, is itself.
- **How lines run** (`ArrowLineLayout`): pure arithmetic on the boxes and the zoom.
  A line goes by the sides that face each other, left and right before top and bottom;
  where one box is well above the other it goes out of the side their edges are nearer to being in line on and back into it;
  between two containers that hold containers it is straight, as curves over a grid of them cross and can't be followed;
  and from an open container to a closed one in it, it goes straight across between the sides of the two that are nearest, over the outer's surface.
  Those that meet one side share it in the order of what each leads to, a wider one with more of it, clear of the corners.
  The digest skill's layout reckons with the same lines (`tool/lib/afar.mjs`), so what changes here changes there ([digest](digest.md#the-apps-lines-reckoned)).
- **Under the cards.**
  A line is painted a stretch at a time, each just over the topmost container it runs across, so every card covers it.
  Over a container that holds neither of its ends it is at `lineBehindStrength` (0.4) of its strength: it passes behind.
- **A marked arrow is itself**, in full, at any zoom and in any crowd (the core's `editor.isMarked`):
  selected, hovered, lit (a neighbor's light, ⌥Tab's), kept by a dim, edited, changed by the session under way, ringed for an issue, or with a hit of Find's.
  Hovering a card from afar shows its own arrows exactly, over the lines, and one that is `behind` stays under the cards.
  Hovering a closed container (its border, its name) shows those of all it holds (`shapesSeen(as:)`): its lines are theirs,
  and its own alone, a few of them, would say the rest lead elsewhere.
  The line it is part of stays as it is, its width too, so nothing else moves as the pointer does.
- **A crowd** (`ArrowCrowd`): the arrows, and the lines, in view with an end out of it are counted.
  From 20 to `crowdFull` (60) of them they are thinned by degrees, and an end counts as out by degrees too, over `crowdEdge` (5%) of the view's longer side,
  so nothing pops as the camera moves.
  One with an end in view fades as it goes from it, over `fadeReach` (0.3) of the longer side to `fadeLeast` (0.12) of its strength;
  its heads, marks and words, and the chips on it, are as strong as it is where they are.
  One with neither end in view, which only crosses it, isn't drawn.
  An arrow with both ends in view is as ever, and so is a picture of a few shapes (`drawnShapes`), which merges and thins nothing.
- **A line is one thing to a person**, as a bundle is ([connections](connections.md)), and nothing here is Arrows' own code:
  the core hands the line to every surface as `MergedShapes`.
  The pointer on it outlines it and lights what each of its arrows joins; a click selects them all, as does a right-click, whose menu is theirs;
  a drag from it brushes; a marquee that crosses it takes them, and never an arrow left out on its own ([selection](selection.md#groups-selected-as-one)).
  VoiceOver hears it once: "12 arrows, from Orders to Billing", or "between" them where some go each way.
  By the keys it is a part of each thing it ends at (`shapeParts(named: "lines")`): ⌥Tab from the frame goes to "12 arrows to Billing",
  its arrows lit while it has the keyboard, and Return selects them.
  An arrow is still a part of the two shapes it is bound to, however far away they are, so ⌥Tab from a table goes to each of its own.
- **What it costs.**
  What each arrow joins and what each shape is in is kept shape by shape (`ArrowJoins`), read again for the shapes a commit names,
  and not at all close up, or on a board where nothing is in a container.
  Which containers are closed is worked out as the zoom changes, and where that changes, every arrow is grouped again.
  Otherwise a commit groups the arrows it gave other ends or another place in the stack, and those at what it put in another container;
  it weighs again what the arrows point at only in the containers round what it changed.
  The lines are all laid again as the zoom changes, and otherwise those it made and those whose boxes it changed, with what shares a side with them
  (`ArrowLineLayout`).
  So a shape no arrow has to do with, added, resized or deleted, costs nothing beside the look at it, and a table made wider in a closed frame no more.
  A pan works out the crowd alone, from what is in view.
  `./build.sh bench` holds them ([benchmarks](benchmarks.md)).
- `arrowLevelTests`, `arrowLineTests` and `arrowCrowdTests` (ArrowsTests' `LevelTests.swift`) hold all of this;
  `arrowLevelEditTests` (`LevelEditTests.swift`) what a commit costs, and that after edits picked at random the lines are those of the board opened then;
  CompositionTests' `farArrowsShippedTests`, the pointer on a table and ⌥Tab from it, over the shipped plugins.

## An arrow by the keys

- An arrow's handles are its parts (Selection's `ShapeParts`, [selection](selection.md#parts-of-a-shape); `Sources/Arrows/ArrowParts.swift`,
  registered as `arrow.shapeParts(named: "ArrowHandles")`): with the arrow selected, ⌥Tab reaches its start and end (each where its handle is drawn:
  a half's end at a relationship type's pill where the line meets the pill), its bend while it has one of its own (always listed, crowded or not:
  keys need no room; half of a line through a pill has none), and its label while it says something, in reading order,
  each a `.handle` titled `ArrowStyle.startPart`, `endPart`, `bendPart`, `labelPart` ("Start", "End", "Bend", "Label"),
  its rect the handle as drawn (`ArrowStyle.handlePartSize`, 8 view points) or the label's frame.
  A read-only arrow lists none, as it shows no handles; an arrow being edited none (its editor's).
  Every arrow key is taken while one has the keyboard, so none nudges the arrow, and a held key's changes are one step, as a nudge's are.
- An end: the arrows move it a world unit (⇧: ten), "Move Arrow End".
  A free end moves and stays free; a bound one slides its anchor across its shape, made precise (exact stays exact),
  and lets go where the point leaves the shape (the shape at the point through `ArrowTargeting.filter`, as a lone arrow's ends do when it is moved,
  `CustomTranslation`). ⌥⌘ and an arrow (Selection's "Select Nearest Shape", which offers the focused part a `PartStep.toNearest` first) bind it to the nearest
  shape that way from where the end aims (`editor.nearestShape(to:toward:among:)`, the rule ⌥⌘ steps between shapes by,
  among the connectable shapes the end may bind to, less the one it is bound to), through `ArrowTargeting.bindTerminal(…, onto:)`: the shape picked,
  at its middle, imprecise, as a quick drag released there binds (`onto` skips the hit test and the slow-pointer judgement, a pointer's alone),
  with no outline left lit and its name announced; nothing that way leaves the end as it is and the keyboard on it.
  Return or Space toggles its head, the double-click's "Toggle Arrowhead"; on an end its look marks (a key's), nothing (`marked-end`: no head to toggle).
- The bend: the arrows move its handle as a drag of it does, so the bend changes by the step across the arrow (`bendAxis`): ↑ ↓ bend a level arrow,
  ← → an upright one, and a key along the arrow is taken and bends it no more; "Bend Arrow".
  Return straightens it ("Straighten Arrow"): an arrow with an end at a row goes back to its plain level curve.
- The label: the arrows slide its middle by the step to the nearest point of the body, as its drag does but with no snap to halfway (which would hold it there),
  "Move Label": from where it is kept, so ← undoes → exactly, unless it is drawn more than `ArrowStyle.labelKeySlack` away (kept clear of an end),
  when from where it is drawn.
  Return or Space edits it, as a click on it does.
- The Shape menu (the selection's menu, [context menus](context-menus.md)) has the arrow's own items Toggle Start Arrowhead and Toggle End Arrowhead
  (`ArrowStyle.toggleStartHead`, `toggleEndHead`), each a step of its title over every selected arrow, so a head needs no double-click;
  each is left out for an end its look marks (`shownIn`).
- A row end (a key's): ↑ ↓ step it to the shown row above or below on its shape (never onto the row the other end is at: a key is not a loop on one row,
  and a drag back over its own row binds nothing, so lights nothing), "Move Arrow End", announced by the row ("id in customers",
  the core's `accessibleName(of:)`); ← → are taken and change nothing (its side follows the far end);
  no row that way leaves it. ⌥⌘ and an arrow bind it to the nearest shape that way, at the row nearest its height when that shape's rows take it.
  ArrowsTests' `partEndKeyTests`.
  An end at a shape that is one line (a reference's pill) goes by the same rule (`stepRow`), with no row to step to: the arrows leave it, ⌥⌘ takes it elsewhere
  (CompositionTests' `pillArrowTests`).
- VoiceOver (`arrow.accessibility`, [accessibility](accessibility.md)): "Arrow, from Checkout to Payment" (a kept look whose ends both say how many adds it,
  `ConnectionLook.cardinality`, "many to one", "many to zero or one") (an end at a row by its row: "from customer_id in orders to id in customers"),
  the names of the shapes its ends are bound to after its kind (`ArrowStyle.accessibleRun`; a free end unsaid), its label's words its value.
- Deviations from tldraw (checked at v5.0.1, `tools/SelectTool/childStates/Idle.ts`: its arrow keys nudge the selection or, with the accelerator,
  step to the adjacent shape, and its handles are moved by the pointer alone): every key on a handle is ours;
  and tldraw's own a11y reads an arrow by its kind and text (`A11y.tsx`), never its ends.
- A plain nudge of a lone selected arrow (no part focused) is its translation (`CustomTranslation`), so it makes its bound ends precise where they are,
  unlike moving an end by its handle's keys, which leaves the other end alone: existing behaviour, kept.
- Tests: ArrowsTests' `arrowKeyboardTests` (ArrowKeyboardTests.swift, a `CanvasView` in an unshown window walked with `KeyWalk`, and the harness's keys):
  the walk and its exact inverse with every part shown and named, the Escape ladder, a free end's moves in one step, a bound end's slide and letting go,
  ⌥⌘ binding against a quick drag released at the same point, rebinding and nothing that way, heads by Return and Space, the bend, the label,
  the Shape menu's items, the description, and the parts of an arrow with no words and of one being edited.
  The parity fixtures are untouched.

- Connect (⌘L) makes its arrow with `ArrowConnections.arrow` and then gives it a drag's release: Connections' one release list (`editor.connectionMade`),
  which `finished` calls for a port's drag too ([connections](connections.md)).
- **A relation's pill on the line; the line stays ink** (K14, departures 7 and 9 from tldraw,
  whose arrows have one `color` for line and heads and a `labelColor`, and no list at release, v5.0.1): a connection on a titled channel (the kit's writes,
  reads, calls) wears the channel's pill at its label's lead (Connections' `ConnectionPillsPlugin`), in the channel's tint, white words,
  the same in both appearances, and its line, heads and label are ink as any arrow's; a person's own color (Color ▸) colors the line and never the pill.
  Where several titled channels fit a drawn arrow, it is drawn plain and the release's one list offers them (Connections' `ConnectionMade`),
  a pick its own step ("Change Relation").
