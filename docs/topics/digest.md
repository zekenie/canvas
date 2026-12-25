# canvas-digest

The canvas-digest skill: a large body of connected information (a codebase, an org, notes, a plan) laid out as boards by a tool outside the app:
it reads a graph document, decides on which boards each link is drawn and how, has the app measure that (`canvas measure`),
works out where everything goes, and the app draws the result (`canvas apply`).
The driver, the tool, the rule, the places, drawing again in place, the report and the tests.
The codebase ingestion built on it is [ingest](ingest.md)'s.

Related: [ingest](ingest.md) (the codebase ingestion, which makes a graph document and draws it through this skill),
[command line](command-line.md) (`canvas kinds`, `canvas measure` of a document), [drawings](drawings.md) (`canvas apply`, the record it keeps, `:drawn-by`),
[arrows](arrows.md) (how the arrows it asks for are drawn, near and far), [references](references.md) (the pills at a board's sides),
[types](types.md) and [relationships](relationships.md) (what a typed document draws), [publishing](publishing.md) (what public means),
[queries](queries.md) (what it asks the file for) ([every topic](../../CLAUDE.md#map)).

The plan it was built to, with what the owner asked for, is [connected boards](../plans/connected-boards/README.md).
How to use it is the skill's own to say: [SKILL.md](../../.claude/skills/canvas-digest/SKILL.md),
and [the graph document](../../.claude/skills/canvas-digest/reference/graph.md).

## Architecture

Three layers, each passing the rest through unread.
The app owns every rule about shapes (what a kind takes, titles, types, channels, values, names).
This skill, the render layer, owns where things go and which arrows are drawn.
Ingest, or any producer, owns what the things are.

The tool therefore **names no kind, attribute or channel**.
It reads `canvas kinds`: what a kind holds (`shapes` or `board`), whether a document can draw it, the pills that can stand for it (`via`), and, of an arrow,
the attributes that make a link a statement about its two ends (`identity`: `is`) and those that tell a pair's arrows apart (`apart`: `channel`).
It checks no value, and of `props` reads those attributes, and a node's title, to name a board's sides.
What it writes on shapes and arrows of its own accord is data: the look the document gave the thing they are for (`layout.look`: Looks, below), or, for one
without, `tool/looks.json`'s, with the document's `layout.looks` over it.
`tool/test/names.js` (`names-lib.mjs`, and a test in `check-tests.mjs`) fails if any name `canvas kinds` lists is a quoted string literal in `tool/lib/*.mjs`;
`build.sh` runs it before it copies the skills into the app, so a slip stops the build.
The tool's own words are passed over by name, and no other: how ranks run, `rows` or `columns` (`OWN_WORDS`), which the engineering kit spells an attribute as.

### The driver

`.claude/skills/canvas-digest/digest` (sh) is the only thing that runs `canvas`.
The tool (JavaScript, run by the system `jsc`, else node) reads and writes files.
Everything goes in one folder, `--out DIR` (left out: the document without `.json`, plus `.out`).

- `check GRAPH`: `canvas kinds` into `kinds.json`, then the tool's `check`.
- `measure GRAPH`: the tool's `sides` writes `sided.json`, the document that is drawn, still without places.
  `canvas measure -` measures it into `measure.json`, on the board and at the `--on` it will be drawn on, so a pill says where its shape is from there.
  What the app would refuse of it goes into `refused.json` (the tool's `refused`), and `sides` and the measure are done again until it refuses nothing new.
- `plan GRAPH`: measures, then the tool's `plan` shares the boards out into `work/1.json`, `work/2.json`, ..., a process each lays them out (`lay`), and
  `draw` puts the answers together into `drawing.json` and `report.json` and prints the summary.
  There are as many processes as the machine has cores less two, at the most, and no more than the work is worth.
- `apply [--dry-run]`: `canvas apply -` with `drawing.json` on standard input; the answer in `results/apply.json`, or `results/apply.dry.json`.
  A refusal is printed by key with the app's message and hint, an edge by its ends, since the app counts edges by `drawing.json`'s list.
  An arrow or a pill that a person locked and the document drops the app names by its id alone: the driver adds what it joins, or stands for, and what it is
  in, from `current.json` (`withNames`).
  Only a refusal says "nothing was changed": where an apply timed out, the app may still be applying it, and the driver says so.
- `all GRAPH`: check, where the drawing is now (Drawing again in place, below), plan, `apply --dry-run`, apply.
- `ready`: canvas found, the app answering with a board open, `canvas help apply` known.

The window every board is laid out for is `--view WxH`, else what `canvas boards` says of the board's window, else 1440 x 960; and at the least 300 x 200
(`LEAST_VIEW`), as a window between two side panes has next to no room.
It is found before the sides are worked out, since how much a side says depends on it.
`--board ID` and `--on NAME` reach the measure, the queries and apply; `--timeout S` is what `canvas` may take to answer one command.
Exit 0 done, 1 refused or failed, 2 usage.
It finds `canvas` as `$CANVAS_CLI`, else the one beside it, else on the PATH, and warns when the skills are from another build than the app (`build-id`).
A run sends no text anywhere and needs no key.

### The tool

`tool/main.js` gives `cli.mjs` a reader and a writer for the engine it runs in; the commands are in `cli.mjs`'s usage.
In `tool/lib`, each a set of functions that take values and give values:

- `model.mjs`: reads the document (`readGraph`, every refusal of `check`) and models it (`buildModel`: nodes by key with the board, the frames and the container
  each is in, the boards outer before inner, the links).
- `looks.mjs`: the looks, whether some things have one between them, and putting one into `props`, never over the document's own.
- `seen.mjs`: how each end of a link is seen on each board, the parts of a board that have nothing to do with each other, what a side's things are grouped
  under, and what a container is called from a board.
- `leaf.mjs`: a board of things: what says an end that is outside, a side folded, which quiet links are drawn.
- `maps.mjs`: a map: the arrows that are needed, the strong ones, the sizes, the bands, a band's own arrow.
- `sides.mjs`: the rule put together (`sidesOf`): the document that is drawn, and what became of each link (`sides.json`).
- `sizes.mjs`: what is read of `canvas measure`, and what the app refused.
- `current.mjs`: what the file has of the drawing, and what a person changed.
- `board.mjs`: one board as numbers, a problem that names no document; `held.mjs`: what of it stays as the file has it.
- `solve.mjs`: a board laid out: bands, flows, rows and the rest, inner frames first.
- `rows.mjs`: plain rows. `bands.mjs`, over `spread.mjs`: a map, what has ranks, a flow. `place.mjs`, over `pack.mjs`, `settle.mjs` and `afar.mjs`: the rest.
  `curves.mjs`: the arrows as the app draws them, for both.
- `plan.mjs`: the boards as problems, shared out and laid out. `emit.mjs`: `drawing.json`.
- `health.mjs`, `report.mjs`: what a finished board is like, and what is said of the plan.
- `geom.mjs`, `util.mjs`: arithmetic and order that come out the same in every engine.

The same document gives the same bytes in `jsc` and in node, however the boards are shared out among processes.
Only `+ - * /` and `sqrt` round alike in both engines, so `geom.mjs` has its own sine, cosine and angle, and `curves.mjs` its own logarithm.
Nothing sorts by locale (`byTitle` goes by code unit), and the placers' chance comes from a table.

### The checks

`check` refuses what the layout can't read, naming keys: a key twice, missing, or beginning `digest:` (the tool's own shapes' keys), `root` on a node that
holds a board, a kind the app doesn't list or can't draw, an `in` that names no node, one whose kind holds nothing, or a circle of them,
an edge's end that names no node, a hint of the wrong type, a `look` that isn't a frame's props and an edge's, `stands` on what holds no shapes, looks whose
frames no kind takes, and the hints that are gone (`layout.clustered`, `cut`, `direct`, `pill: true`), each with what took its place.
A refusal the app has (a title, a value, a type, a channel) comes from the app, when it measures or applies.

## The rule

**A link is an arrow wherever both its ends can be seen.**
Arrows cross, and none runs over a card, since all of them are painted behind (`place.behind`).
What holds of every drawing is that each link is on every board it concerns, that nothing is dropped unsaid, and that nothing stands on anything else.

On a board a thing is *on* it, *in a card* of it (on a board below, seen as that card), or *outside*.
`linksOn` puts each link on every board from its start's up to the first that holds both its ends, and down to its end's, each end as that board shows it.
A link whose two ends are in one card isn't said on that board.
An arrow is *exact* when its two ends are the link's own, and says all the document says; it is *coarse* when an end is seen as something else.
An exact one is the document's edge on the start's board (where that is over the end's, on the end's), and on the end's one of the tool's that says the same.

A link with a value under an `identity` attribute is a **statement** about its two ends.
On its start's board it is said as it is, with all it says: never coarse, never folded, its pill for its very end, and no look of what is there.
On the boards over that one, up to the first that holds both ends, it is a link like any other: coarse, without what it says, folded, weighed, left out alike.
On the boards down to its end's it isn't said, since the app lists it on the thing at its end.

### A board of things

`leaf.mjs`. Every link that isn't `quiet` is drawn there.

- **Who points in** (`outside`) is said by the nearest thing round it on its own board that is marked `layout.stands` (a file, for the methods in it),
  else by itself, its row too where the app makes a pill for one.
  The start of a quiet link isn't worth a pill of its own: the card of its board says it, or of the next up that may be said.
  So is the start of any link that nothing may stand for (`layout.pill: false`).
- **What the board points at** is said exactly: the thing, and its row where the app makes a pill for one.
- **A card's arrow goes to a card**: the card, on the first board that holds both, that the outside end is in.
- **One pill for each thing at a side**, whatever points at it: the first arrow into it makes it and the rest share it (`place.pill.share`).
  What both points in and is pointed at has a pill at each side.
- **A side's frames** (`holdersOf`): what is at a side is grouped by the board it is on.
  A card goes into the frame of its own board where the side has one, else into the frame of what holds the card, so no board is at a side twice.
  A frame's name is the way to it from the board (`nameFrom`), and two that would be called alike say more of the way (`namesAt`);
  two boards with one title in one place have a frame each, called the same.
  A side has a frame only once a pill is made in it.
- **Folding** (`fold`): a side may be as tall as nine tenths of what the window shows at 20.7%, its frames' names counted (`tallest`: 3,635 in one 900 high).
  Under that zoom the app draws what is written on a card as bars; the tenth is room for the frames to stand beside what they are joined to.
  A taller one says the thing with the most rows named as one pill for the thing, and so on down;
  then the board with the fewest links becomes one pill for its card, in the frame for what holds the card, and so on up.
  A board alone in the frame its card would be in, with one pill either way, is left as it was.
- **Quiet links** (`spoken`): those with `layout.quiet` are drawn only where no way through the other drawn links leads from the start to the end.
  A thing in one that stands for it is that one, and an outside end is its board on the side it is at, or the card itself where the end is one.
  They are taken the lightest first, each left out if its end can be reached without it.
  One whose outside end nothing can say is no way for another.

### A map

`maps.mjs`. A board, or a part of one, where all that links join are cards that hold boards.

- **Only the arrows needed** (`keepNeeded`): the links are taken the weakest first, and each is left out where its end can be reached without it.
  For links without a circle that is the one answer there is; with one, the strong links are what is left.
- **One strong arrow a card** (`pickStrong`), to what it leans on most, that runs down the bands and closes no circle of strong ones.
  The placer keeps those the shortest and the clearest, and nothing else tells them from the rest.
- **Sizes** (`sizeFor`, `MAP.sizes`): a card is as large as the share of the others that lean on it, whichever arrows are drawn, and no smaller than its name.
- **Bands**: the document's (its frames, and what it ranked), else what points in (*Used by*), the board's own, what it points at (*Uses*).
  Where frames hold frames no band fits, and the cards go where things do.
- **A band's own arrow**: where everything in a band of the document's leans on one thing, directly or through others, and three arrows or more would say it,
  the strong ones aside, one arrow from the band's frame does. A link said so can be followed from each thing in the band.
- **What is outside** is its card, shown there (`place.pill.size`), in the room `canvas measure` says that takes: one card, whichever way arrows run, so a
  way may go through it.

A board's parts that no link joins are ruled each by itself, so a map can stand beside a board of things; cards no link joins stand among the map's own.

### The tool's own arrows and shapes

Links that become one arrow add their weights.
A coarse arrow has the values its links share under `apart` attributes, its look, and nothing else.
One the app refuses is drawn from the thing as a whole, then without those values, and if it is refused still its links are left out and counted
(`arrowsFrom`, by `signature`); an edge of the document's own that is refused is left out with the app's words, on every board.
One that says a link again on its end's board (`again`) has all the document says of it, over its look.

The kind of a side's frame is, of those that hold shapes and take every attribute a look writes on one (`frameWords`), the one the document has most, else
the first (`sideKind`).
The keys of what the tool adds begin with `digest:` and say what the shape or the arrow is for (`ownKey`), so they are the same from run to run whatever else a
document gains, and can't be a producer's.

### Looks

A color means what the document says it does, or nothing: the tool picks none of its own.
A node says its look once (`layout.look`: the props of a frame, of an arrow), what it holds has it too unless that says its own, and it is written on what is
drawn for the node on other boards, so one color is one sort of thing on every board of the drawing.
The node itself is the document's to color, in its `props` or by its type.

- **An arrow of a map** has the look of what it comes from: read down, all that leaves a card is that card's.
- **An arrow to or from a board's side** has the look of what is outside, and so has the frame there, where all that its pills stand for have one between them
  (`oneLook`); where they don't, the frame has `rest`'s, and each arrow is still its own thing's.
- **A band's own arrow** has the look its cards have between them, else `map.band`'s, a color of `null`, so the arrow is in the app's own ink:
  in `rest`'s gray it would read as one of the cards' own, cut off where it comes out under a card.
  It is said, not left out: `canvas apply` leaves an arrow what a document stops saying, so a band whose cards stopped sharing a color kept the old one.
- **An arrow within a board** has none, or `quiet`'s where it says quiet links alone.
- **A statement** has what the document says of it and no look: a producer that wants one colored colors it.

What has no look has `rest`'s, a gray, so a document that gives none is drawn in one gray, its cards and frames as the app colors them.
Coloring what the strong arrows made one tree of, and the seven places a board's arrows went to most, was here before and told nobody anything: which cards came
out in one color followed from the counts, and a color was another thing on every board.

### Nothing is dropped unsaid

`sides.json` counts each link of the document once, by the best that is drawn of it on any board: `exact`, `coarse`, by a `band`'s arrow, by a longer `way`,
`refused` by the app, `unsaid` (it goes from another board to a node with `layout.pill: false`), or `lost`.
A link left out for a longer way is checked against what is drawn (`lost`), so none is; one the app refuses may be said by a longer way all the same.
Each board is counted the same way, of the links said on it, and the summary names those that can't say one which is drawn elsewhere (`unsaid`),
and, should the rule ever be at fault, those where one can't be followed (`lost`).
What a board can't say is no part of it: whether the rest is a map is decided without it.

## Where things go

`canvas measure -` answers, of `sided.json`:

- `nodes[key]`: `size`, `above`, how far its name reaches over it, `titleWidth`, `rows`, the middle of each row an edge names, and `level`, where an arrow to
  it as a whole comes in, for a kind that has a place for one (a class's title line, a table's first row).
- `pills`: `target`, `row`, `from`, the frame each is in, and `size`.
- `edges`, those the app would refuse, and `lines`, the pairs of arrows it draws as one line through what is between them (`through` its key, `edges` their
  places in the document): those of a relationship with one end on each side.

A size it lacks is an error naming the key.

A board is then a problem of numbers (`problemOf`): its things as a tree, its two sides, its lines, and a map's bands.
Boards have nothing to do with each other, so `shareOut` gives the longest first, each to the process with the least to do.

`solve.mjs` lays out what each container holds, inner frames first, one of five ways (`wayOf`):

- **A list**, where something in it has a rank and nothing in it holds anything or is joined to anything: each rank in rows of its own, the lowest first.
  So are the things on a map's board that nothing joins, a map's key among them: a card for the types and an empty frame for each color stand in one row.
- **Bands**, where something else has a rank: each rank a band, the lowest first, down or, with `layout.ranks` `columns`, across.
  A frame alone at its rank is the band, but one that has a way of its own stands in it as one shape: it asked for rows, or its things are joined, and to each
  other alone.
- **A flow**, where all that joins what it holds goes from one whole thing of it to another, in circles or not: an org, a plan, a board of types.
  What is joined is one band with nothing drawn round it, so its arrows run down the page and behind none of it, and it is turned round where more of them
  would run from right to left than from left to right.
  What nothing joins stands in rows under that, and the band is laid out again for what of the window those leave.
  Past 60 things, or 120 pairs of them joined, it is laid out freely, as the search for a band's places grows with both.
- **Rows**, where nothing joins what it holds, or `layout.placement` asks: in the order of their keys, level at their tops, as many in a row as show them
  largest in the window (`inRows`), each row with the room over it that the names in it need (`roomOver`), as much as `placeBoard` gives them.
- **Free**, all the rest: `placeBoard` for the whole board at once, the things in the middle and a side's frames in a column at each side.
  A frame laid out by itself, no line going into it, is one shape to it.

A frame that holds nothing says only its name, so it is as wide as shows that whole where the board is seen whole, and flat (`blank`); in rows, a list or bands
as wide as the widest such name of its rank beside it, so they stand as a row of equals. One the file has keeps its size.

A map's bands are `placeBands`'s.
How far an arrow in bands or in a flow bows follows from where everything ended up and nothing else (`bow`), so a board drawn again as it was has the same.
Two arrows that `lines` says are one are laid out as the one the app draws: part of a circle, by the middles of the two things and of what is between them.
It costs its length, and more the rounder it is, and past half a circle as much as an arrow that leaves the page, so a relationship's pill stands near the line
between its two things; no bend is stored for them, as the app takes it from where the pill is.
An arrow is level where an end of it is at a row, at a pill that doesn't show its card, or at a thing as a whole that `level` says is met so `always`.
Each end of it that has a height for that says so, as `y`: the row's, the pill's middle, what `level` says, also for a table, which is met so only then.
Half of one line through, at a pill or a thing as a whole, has none: the app draws the arc to the middle.
At a thing with no place for one (a note, a frame) a level arrow goes by the middle of the side that the way from its middle to the other end crosses, so
upright out of the top of a frame whose pill is far above it, and the search and the report reckon it so (`level` in `curves.mjs`, `levelPath` in `health.mjs`).
What no card of the map is joined to stands under it, or at its right where its bands run across, as many in a row as show the board largest, the map with it.
The map is then laid out again for what of the window that leaves, so that the board fills it and not the map alone.
The two placers are pure functions over numbers that name nothing of a document; each file says at its top what it goes by.

`drawing.json` is `sided.json` with `place` on every node and edge (`emit.mjs`), the makers of pills before those that share them.
A place is from the top-left of the frame that holds the shape, or from its board's origin.

### Placing a board

`placeBoard` (`place.mjs`) puts what a board is about in the middle and its sides beside it, for the window the board is first seen whole in.

What makes a board good, the first the most:

- A line is short, runs left to right and isn't steep, and what it doesn't join stands clear of it.
- The same holds from afar, where the app draws one line for each two outermost things, and few of those cross.
  What a line costs grows slower than the links it says (`together`), and all the far ones weigh what the near ones do.
- The ten heaviest lines between two of the middle's things (`HEAVIEST`) are what a reader looks for first, so they lie in the open and can be told apart.
  What of one runs within 5 points of another line that shows, one of the ten or of three links and more, costs what going behind a thing costs: four times its
  length (`OVER`). The 10 points at either end are free, as the lines that meet one side come together there.
  Each thing one of the ten goes behind costs it 2,000 besides, and any other line 250 (`SOUGHT`, `HIDDEN`).
- Every name is whole where the board is seen whole (`minW`), and the board is as large there as what is on it lets it be.
- What stands almost in line with what is near it stands in line with it, where that is worth no longer way (`ASKEW`).

A line between two whole things of the middle may run any way, as many say no order (a relationship, one arrow for many links).
What settles it is a slight price for running right to left, and for any line for running up to a thing over its own (`AGAINST`): so a plan of notes reads from
left to right, and what calls stands over what it calls, where that costs nothing else.

How it goes about it:

- **A frame's inside** (`pack.mjs`): its things in columns, one to six of them, by which way their lines leave; each number of columns with its size and what
  its own lines cost.
- **The room for the middle** (`roomFor`): the window's shape less the sides, so large that its things fill 60% of it.
  They fill up to 84% where the board would else be seen at less than 20.7%, under which the app writes no names on cards.
- **What no line joins to anything** stands in rows under all the rest (`rows`), as many in a row as show the board largest.
- **The search** (`settle.mjs`), from places of its own.
  At first things may stand on each other, at a price that rises; then none may, and what is moved shoves up to four others out of its way.
  It moves a thing or two, turns a frame from one number of columns into another, and lets two of a side's frames change places.
  A move is judged by what it changes: the lines at what moves, what passes behind it, and where far lines cross and run side by side.
- **Between its two halves, and after them**: a frame is packed again now that where its lines go is known, a side's frames are put across from what they join,
  and its pills in the order of what they join, those of one thing (a pill's `of`) together.
- **Names**: every frame is as wide as its name needs, no wider than 1,000, and has room over it for its name (`nameRoom`): what is round it moves on.
  The app raises a frame's name clear over that of the first card in it (Adornments' `giveWay`), and to the left of the frame where something is in the way,
  which for the leftmost is out of the window.
  A frame's name is as large at every zoom and a card's shrinks under 25%, so it takes the most at 20%, the least a card has a name at: 132 units.
  Every frame has 134, so its name stays over it in a smaller window too, and more where the board itself is seen at under 15%.
- **Once more in a smaller room**, where the board came out at less than 20.7% though its room allows more; the better of the two is kept.

How long it searches goes by how much there is to place (`MOVES`, `STARTS`): a thousand moves from each of twenty places for five notes, 60,000 from each of two
or three for a large module.
It counts its looks at a line or a thing (`measures.looks`) and stops when they are used up (`PLENTY`, `ENOUGH`), never by a clock, so every engine stops at the
same place.
Five notes take 20 ms, a large module two to four seconds, and sixty things with four hundred lines about four.

What has `at` stays exactly there: the search leaves it, takes the room to be where it was, and finds the rest the best places free.
Two held frames keep the room between them, so a name goes to the left only where a person put them closer, or the board has grown to be seen at under 16%.

### The app's lines, reckoned

The search can't ask the app for an arrow, so it draws them itself, as the app does, and a change to how the app draws them changes these with it:

- **From afar** (`afar.mjs`): the one line for each two outermost things, as `ArrowLineLayout` lays it (`Sources/Arrows/ArrowLines.swift`).
  Which sides it takes, how far out one goes that comes back to the side it left by, how wide it is, and how the lines that meet one side of a thing share it:
  in the order of what they lead to, together in the middle of that, the wider with more of the side, clear of its corners.
  Its numbers are `ArrowStyle`'s: `lineGap`, `lineRoom`, `lineSpread`, `lineCorner`, `lineReturnReach` and its bounds, `lineWidth(of:)`.
  What a line leads to thus moves the ends of the others at that side: a search shares the sides out again up to 256 times, and in between each end follows
  its own line alone.
- **Close up** (`curves.mjs`): a level curve, one upright at an end, a straight line, part of a circle, as `ArrowGeometry` shapes them.
  Each but the last is one curve stretched, so how much of it is behind a thing, and whether it crosses another, is read off a table.
  `levelPath` and `arrowPath` give the same as points, for the report.

No test holds the two to one another, so whoever changes `ArrowLineLayout`, or which side a level arrow leaves by, changes these, and the ends `place-tests.mjs`
has of `ArrowGeometry`'s.

### Placing a map

`placeBands` (`bands.mjs`) puts the cards of a map, or whatever has a rank, in bands: one under another, or side by side where the ranks run across.

What makes a map good, the first the most:

- No arrow passes behind a card it isn't about.
- Arrows run down the page; the strong ones are the shortest and the most upright.
- Few of them cross, the strong ones least.
- Cards stand in rows and columns, clear of each other's names and of their band's title.

How it goes about it:

- **The width**: the cards fill 24% of a map of the window's shape.
  Things to be read where they stand (nothing drawn round any band, and their sizes their own) fill 34%.
- **How tall each band is** (`heights`): a row, where all of it fits in one and no arrow in it follows another; else what its rows and its longest way down
  ask for, and a share of what the window leaves by how many arrows it has.
- **The search** (`spread.mjs`), twice from places of its own: a card moved within its band, on a lattice of 50; two that change places; or a card with all that
  leads to it by strong arrows.
  Its arrows are straight at first; then they may bow, by 300 at the most.
  An arrow that a move leaves behind something bows round it, before the move is judged.
  An arrow of a whole band meets the band's edge where none of the band's cards is right by that, or it would look like that card's (`UNDER`).
  The bands stay as tall as the first half of the search left them.
- **After it**: cards of one size that are joined to the same things take the order they were given in (`twins`), two that still stand too near are parted, all
  beyond them moving on as one (`part`), a band that nothing joins to the rest begins where the bands do (`alone`), and each band is closed to what it holds.
- **The bends** follow from the finished boxes and the lines alone (`bows`), so the map drawn again has the same.
- **A small map is drawn larger**, its cards with it, until the window shows it whole at 33.56%, unless a thing's size is its own (`fixed`).
  `measures.scale` says how much larger, so that a card new on it later can be given at that size.

A `bare` band has nothing drawn round it and is exactly what it holds; a `loose` one a person took out of the order, and no other goes by where it is.

With something held (`at`) every size is as given and what is held stays: a new card goes to the best place free in its band by the same search.
The band grows down where it needs the room, a bare one along first, and the bands under it move only where it then stands on them.

## Drawing again in place

A shape moves only for a reason: the document changed it, what the document changed needs its room, or a person put something on it.

`digest all` asks the file for the drawing's shapes (`canvas query ':drawn-by("NAME")' --brief` into `current.json`) and for what a person changed of them
(`:changed("NAME")` into `changed.json`), each with `--limit 100000`.
A file without the drawing answers no rows, and the plan starts afresh; any other failure stops, since drawing afresh would move a person's shapes back.
An app that doesn't know `:changed` is said, and the plan goes on without it.
Of a frame a person moved, or put on another board, the app says that all in it went too; those are where the drawing put them in it, and are held no more
than before (`fileFrom`).
A row of `:drawn-by` has the shape's box, its board, the names of all it is inside and, where the drawing made what holds it, that one's key.
A pill's row is keyed `pill <its edge's key>` and an arrow's `edge <its key>`, whose `connection` says what the pill stands for (`fileFrom`).

- **A person's carry** (`carriedInto`): a shape they put in another container is there in the document `sides` reads, so its links are drawn from where it is.
  The report's `carried` lists them. Of a shape they only moved, the document's own change of container wins over its place in the file.
  A card they take out of a map's own band stands beside the band ever after, as the file shows it there (`isBeside`); so does one brought to the map's board.
  What is in a frame of their own is in the innermost of the drawing's frames round it, else on the board, and is theirs if they put it there (`guests`).
  The app leaves it in theirs, and puts what the drawing places mostly inside that frame in it too, which grows round it and nudges nothing.
  What is on a board of their own (`strays`) is drawn again where the document has it, with a warning, as its links couldn't be drawn there.
  So is what they put in a frame of a side, or in a map's for what is outside it; the frame round a map's own cards is as good as its board.
  What they turned into another kind the app draws anew, in its place.
- **What is a person's stays theirs** (`theirsOf`, `place.held`): the drawing says of each shape which of its place (`at`), its size (`size`) and its container
  (`in`, another than the document's) a person decided and the plan left as it is.
  The app doesn't write those, so `:changed` says them on the next redraw too, and drawn again unchanged the drawing is the same to the byte.
  Where something had to be put elsewhere its place isn't said, and is the document's from then on; that they had put it in another container still is.
- **What stays** (`hold`): everything the file has in the same container has `at` and its size, and a map's cards the scale they were drawn at.
  A band of the tool's is as good as the board it is on: they come and go as a board becomes a map, or is one no longer.
  Where nothing on a board is new, gone, larger, smaller, stood on or sticking out of its frame, all of it stays, sides too (`kept`), and the board isn't
  laid out at all.
- **What is new** goes to the best place free.
  In a frame the file has (`putDown`) that is where the frame comes to cover the fewest of the things beside it, then where it grows the least, then nearest
  what it is joined to; elsewhere it is the placer's, which stands it clear of what is held.
- **What grew, or a person put somewhere**, stays, and what it now covers goes to the clear place nearest where it was (`makeRoom`); what stood on another as
  the file has it is left.
  What a person put somewhere gives way only to another such that the document made larger.
- **A band** keeps its place too, a rank's or a map's: it goes down only where the one over it grew into it, and by no more.
  A new one goes under the one before it, or over the first there was.
  A band, or a card with nothing drawn round its band, that a person put somewhere is out of that order (`loosened`): none goes by where it is.
- **A size a person gave** is kept, a frame's too, but where what it holds needs more, and a card's proportions carry to where it is shown on other boards.
  A card they gave one is measured at it (`sides` writes it as `place.size`), so one as tall as its rows says how tall it is now.
  It is as wide as they made it still, so its size is said to be theirs (`heldOf`), and it has grown as any other card has.
- **A frame the file has** is as large as it is there, however near its edges what stayed in it is (`grown`).
  Where the rest needs more it has all the room round it that a new frame has, so that it grows once.
  Its name makes it wider only where more than a fifth of the name would be cut off (`isShort`): frames would all be another size whenever their board is.
  In ranks, what came over the first of them moves all there is in the frame down; what a person put as near the edge moves nothing.
- **The sides** are the tool's own: they stay with a board that is kept, and are laid anew, round what is held, on one that isn't.
  A pill that stays in its frame is as wide as the file has it, since apply leaves it so: the app would make one anew wider or narrower once a container on
  its place's line is called something else, or the file is, which would lay every side anew at each redraw.
  The app keeps a pill for the arrow that makes it: so the one that made it in the file does, else another that goes into it there (`turnOf`), and only then
  the first. Where all that go into it are new, it is another pill, as wide as the app makes it now.
  For a window of another height a tall side is folded anew, and only it: what is on the board has no part in that.
- **A pill a person moved** (`pillsPut`) stays where the file has it: in its side's frame, in another frame, or on the board itself, where it stands as a
  thing does, in no rank and no band.
  The file's arrows say which pill it is, by what it stands for, its row and the end it is at, whatever holds it (`fileFrom`'s `pills`).
  The others of its side go down their column round it (`down`), a card it covers makes room, and a frame left with none isn't drawn.
  Its frame, laid anew, has the room it would have in the column at the least: the app refuses a frame under its kind's least size, and with it the drawing.
  From then on the document says it where it is, so `:changed` has nothing more to say of it, and it gives way to what is new as any other does.
  One still in line with its column (moved up or down, or toward the edge the column keeps to, which its frame follows) can't be told from the tool's own
  then: it goes back to its order when its board is next laid out anew.
  Hence one that the document may itself have had where it is now (`hadIn`) goes back to its own frame on the redraw after: a card's pill put in the frame of
  the board that card is on, and on a map a card that points both ways, put in the other band.
  One put in a frame of the person's own is said on the board at that place, and the app has it in their frame while that holds more than half of it.
  It is as large as they made it, but for one that shows its card on a map, whose size is the document's.
- **Ranks** run the way the file has them, down or across: the way that leaves the fewest out of their order (`astray`), so one that a person moved doesn't
  turn the rest. Asked to run the other way (`--ranks`), a board is laid out afresh.

## What a plan says of itself

`healthOf` measures each finished board on its places, the arrows as the app shapes them: how many run `behind` a card, what stands `on` another (its name
over it included), how many `pieces` with nothing to do with each other its arrows make of it (what no arrow meets is no piece: a map's key, a loose note), its
`size`, and the `zoom` a window shows it whole at.
`report.json` has that for each board beside what became of its links, its pills, its sides (`height`, `whole`: things not said by row, `folded`: boards said by
their cards), `redraw` (`kept`, or the keys that are `new`, `moved`, `held`) and the milliseconds; and the totals.
The summary is those in a few lines, with the boards seen whole at under 20% by name, and the first five warnings.

## Pills and private shapes

Every shape is public unless a person made it private (`private: true`), and the tool makes nothing public or private.
It can't tell a private one (it reads no such prop), so a document that makes a node private says `layout.pill: false` on it too, and no pill stands for it;
else `canvas apply` refuses the pill by the node's key ([drawings](drawings.md)).

## Testing

- **`tool/test/run.js`** (jsc or node; `K/N` runs every Nth test from the Kth, and says how many of how many it ran) runs four files over documents made with
  `helpers.mjs`, whose `estimateMeasure` stands in for `canvas measure` and `rowsOf` for what the file answers:
  - `rule-tests.mjs`: the rule, on small documents, each clause of it.
  - `plan-tests.mjs`: whole drawings: twelve documents made up by a fixed rule (`madeUp`: boards in boards, frames in frames, rows, every sort of link)
    and those in `fixtures`; the same however the boards are shared out; what each redraw keeps; the report.
    What eight of them come out as is in `fixtures/drawn.json`, which holds the two engines to one another: `node test/run.js record` writes it, on purpose,
    when a drawing changes.
  - `check-tests.mjs`: the refusals, the commands over files in memory, the documents in `reference/graph.md`, the names rule.
  - `place-tests.mjs`: the two placers alone.
- **`holds.mjs`** reads a drawing back from the graph document and `drawing.json` alone, with none of the tool's code: `refusedOf` (what the app would refuse: a
  pill on another board, a sharer before its maker, a key twice, a frame under its kind's least size), `followed` (how each link can be followed on each
  board it is said on) and `standing` (what stands on what). The three hold of every drawing the tests make.
- **`tool/test/driver.sh`** runs the driver against a fake `canvas` (`fake-canvas.mjs`): its steps, what it asks the app, the refusals and the redraw's queries.
  Run by hand; it needs node (`DRIVER_JSC=<path to jsc>` runs the tool under jsc).
- **`tool/test/corpus.sh`** (`mise run test:digest-corpus`) plans the layout spike's document through the driver and the fake `canvas`, and `corpus.mjs` holds
  the drawing to `holds.mjs`: 71 module boards of this repository, what uses what, and the app's sizes (`docs/plans/board-layout/spike/data.tar.gz`).
  `JSC=1` plans under jsc.
- **`Tests/SkillToolsTests/DigestToolTests.swift`** runs `run.js` in parts under jsc.
- **`Tests/CompositionTests/DigestTests.swift`** runs `digest all` against the built `canvas` and a `CommandServer` of the test's own, and holds each run to the
  document: every node where `drawing.json` puts it, every edge an arrow between its ends or through the pill it says, no other shape,
  and one undo taking it all back.
- `fixtures/kinds.json` (the tool's reading of `canvas kinds`, `extract kinds`) and `kinds.answer.json` (the answer whole, which the names rule reads) are
  written by `mise run skill:kinds` and held by CompositionTests' `kindPagesTests`, never by hand.

## Not built

- Drawing part of a document: `canvas apply` is all or nothing.
- A view for each board (a subboard's has a little less room); a board laid out again when the window changes.
- A board too large to read whole split into several: the summary names it, and the document's containers are its producer's.
- A drawn board laid out anew in place: draw it into a new file.
