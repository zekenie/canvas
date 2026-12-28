---
name: canvas-digest
description: >-
  Lay out a large body of connected information as boards in Infinite Canvas: a codebase, an org, research notes, a plan, a dependency map, anything with dozens to hundreds of things and the links between them. You write a graph document (nodes by key, where each sits, the links between them), and `digest` measures it in the app, decides where every shape goes and how each link is drawn on every board it concerns, then draws it with `canvas apply` in one step. Use when asked to "map this codebase onto a board", "digest this into boards", "lay out these notes and how they connect", "turn this graph into a canvas", or when a script would be over about 40 shapes or has things that many arrows point at. NOT for placing a few shapes by hand (that's the canvas skill and `canvas draw`), NOT for reading or querying a board (`canvas query`), NOT for changing shapes the user made, and NOT for diagrams meant for a file.
---

# Laying out a body of information as boards

`canvas draw` places each shape against ones you already named, and that's right for a dozen shapes. Past forty you can't see the board, so every distance is a guess. `digest` is the other way round. You say **what the things are, which holds which, and what points at what**, as a graph document with a key for each node. It asks the app for sizes, works out where everything goes and where each link is drawn, and the app draws the whole document by key (`canvas apply`) in one step, all or nothing.

Three layers, each passing the rest through unread: the app owns every rule about shapes (what a kind takes, what a title may be, what is refused); `digest` owns where things go and how links are drawn; whatever makes the document (you, or [canvas-ingest](../canvas-ingest/SKILL.md) for a repository) owns what the things are. Read the canvas skill first for the app and the boards.

## When

- A body of connected things you've read or gathered: a repository's modules and what uses what, an org and who works with whom, research notes and their citations, a plan's tasks and dependencies.
- You'd otherwise write more than about forty shapes, or arrows would run between groups.
- Drawing it **again** is the same command with the same `drawing` name: the app updates the drawing's shapes by key, makes new ones, deletes those whose keys are gone, and touches nothing it didn't draw. What the file has stays where it is (Drawing again, below).

## The steps

`digest` (this skill's folder; `.claude/skills/canvas-digest/digest` in this repository) runs `canvas` for you (all but the `canvas highlight` of steps 4 and 5), and finds it (`$CANVAS_CLI`, else the one beside it, else your PATH). `digest ready` says whether a draw could start: the app running with a board open, and new enough to have `canvas apply`.

1. **Write the document.** The format is in [reference/graph.md](reference/graph.md). A node needs a `key` (the same every run: it is the identity the app's record and the refusals use), a `kind` and, in `props`, whatever the app reads for that kind (`canvas kinds` lists the attributes). Make containers for the groups a reader would name: frames for a group on a board, subboards for a part big enough to open; `in` says which holds which. An edge is `from`, `to` (keys) and `props`, wherever its two ends are.
2. **Check it.** `digest check graph.json` refuses what can't be laid out: a key twice or missing, a kind the app doesn't list, an `in` or an edge's end that names no node, a wrong `layout` hint. Everything else (a value, a title, a type) the app refuses when it measures or applies, in its words, naming the key.
3. **Plan it.** `digest plan graph.json --out DIR [--view WxH]` decides which links are drawn on which board, has the app measure that, lays out every board, and writes `DIR/drawing.json` (what will be drawn, with places) and `DIR/report.json`. It prints a summary (below). Nothing is drawn. If the summary isn't what you meant, change the document and plan again.
4. **Apply it.** Show the user where first, if there's a card there to point at (the one `--on` names, or one the drawing has already): `canvas highlight "Billing" --style pointer --say "Drawing its parts here"` ([how](../canvas/SKILL.md#pointing-something-out)). `digest apply --dry-run --out DIR` answers what would be done and what the app would refuse; `digest apply --out DIR [--on NAME]` draws it. A refusal exits 1, prints each refusal by key with the app's message and hint, and changes nothing. One undo step (Edit › Undo Draw).
5. **Tell the user** what you made: the boards, what a reader finds at a board's sides, and anything the summary warns of. Point at the card you'd have them start from (`canvas highlight`).

`digest all graph.json --out DIR [--on NAME] [--view WxH]` runs the lot (from where the drawing is now, when the file holds it) and stops at the first step that fails. `--on NAME` is the board to draw on: a subboard's title, path or `#id`; left out, the front board's root, or, for a drawing the file already has, where it was drawn.

## How links are drawn

**A link is an arrow wherever both its ends can be seen.** On a board a thing is *on* it, or *in a card* of it (on a board below, seen as that card), or *outside*. A link is drawn on every board from its start's up to the first that holds both ends, and down to its end's, so no board has to be opened to learn that something points in or out of it. Arrows may cross, and run behind the cards. Nothing stands on anything else.

- **Both ends on the board**: the arrow you wrote. One end in a card: an arrow to or from the card. In two cards: one arrow between them for all such links, their weights added.
- **What is outside stands at the board's sides**, once, whatever points at it: at the left who points in, at the right what the board points at, a frame for each board (`Billing →`, `→ Core`) with a reference pill in it for each thing. Each is said exactly; but where something round who points in is marked `layout.stands` (a file, for the methods in it), that says it. A side grown too tall is said more coarsely, a thing for its rows, then a card for its board, until it fits.
- **A board whose links all join cards is a map**, and has only the arrows it needs: a link is left out where a longer way through the others says it, so each can still be followed. (So a query about all of a card's links asks for what is in it, `:is("X", "X" *)`: the arrows at the card itself are some of them.) A card is as large as the share of the others that lean on it. Cards run in bands, from what uses to what is used: yours (frames or cards with a `layout.rank`), else *Used by*, the board's own and *Uses*. What is outside is shown as its card, and what nothing joins stands in rows under it all.
- **Things joined only to each other** (an org, a plan, a board of types) are read as a page is, down and from left to right, each before what it points at, and what nothing joins stands in rows under them.
- **A color means what you say it does**, or nothing: give what is of one sort a `layout.look`, and its lines and its frame at another board's sides have that color wherever it is seen. What you give none is drawn in one gray.
- **A link that is a statement** (it has an `is`: a typed relationship) is itself on its start's board, to its very end. On the boards over that one it is an arrow like any other, without its type, and on its end's own it isn't drawn: the thing there lists who points at it.
- **An arrow that says several links**, or one from afar, has what they all share of what tells arrows apart (a `channel`), and no other props.

## What you can say

`digest` never reads `props`. What it goes by is in `layout`:

- **On a node**: `rank`, a number, for things that come in an order (layers, phases): the lowest at the top. `stands: true`, on a frame: seen from another board, it stands for what is in it. `look`: `{"frame": {"color": "#15803D"}, "edge": {"color": "#15803D"}}`, the props of what is drawn for it, and for all it holds, on other boards ([Looks](reference/graph.md#looks)); the node's own color is in its props. `pill: false`: nothing stands for it elsewhere, so a link to it from another board isn't drawn. Put it on a node whose props say `private: true`, which the app lets no pill stand for.
- **On an edge**: `weight`, how much the link counts (default 1). `quiet: true`: draw it only where no other way through what is drawn says it, for links that are worth knowing and not worth a line (a file that mentions another). At a board's left its start is the card of its board.
- **An end at a row** of a table, an API or a class is `fromRow`, `toRow` on the edge.
- **On what holds things, or on the document**: `placement: "rows"`, plain rows in the order of the keys, whatever joins them.
- **On the document**: `ranks`, `rows` (the default) or `columns`; `looks`, what sides and bands are called and the gray of what has no look, over the skill's own (`tool/looks.json`).

Keep a frame to what a reader takes in at once, about 15 shapes, and a board to one subject. A board of hundreds is drawn, but a window shows it whole too small to read, and the summary says so: make parts of it subboards.

## What the summary says

```
plan: 106 boards, 4,942 shapes, 24,427 arrows, 5,493 pills, for a window of 1440 x 900
links: 32,593: 14,383 drawn exactly; 9,345 drawn from or to what holds an end; 8,865 left out, as a longer way says so
sides: too tall as they were on 48 boards, so there 419 things said whole, not by row, and 777 boards by their cards
large: 8 boards the window shows whole at less than 20%: Formulas (16%), Draw (17%), and 6 more
```

Every link of the document is counted in one of these ways; one the app refuses, or one to a node with `layout.pill: false`, is left out and said, and `unsaid` names the boards where a link drawn elsewhere can't be. `apart` names boards in pieces with nothing to do with each other, `behind` counts arrows that run behind a card, and a `redraw` line says what stayed. `report.json` has the same for each board, with the time it took.

A plan is for one window: `--view 1312x772` says the room it has; left out, it's the board's window as it is, and with none open 1440 x 960.

## Drawing again

When the file already holds the drawing, `digest all` asks where its shapes are and what a person changed of them, and moves a shape only for a reason. An unchanged document changes nothing. A new thing goes to the best place free, a thing that grew makes room only where it must, and the sides, which are `digest`'s own, follow. What a person moved, resized or carried into another frame or board, a pill too, stays as they left it, with its arrows, however often it is drawn again; what it now covers makes room. (A pill moved only along its own column goes back to its order when the document next changes that board.) Carried to a board the drawing didn't make, or into a frame for what is outside a board, it is drawn where the document has it again, and a warning says so. A frame they drew round drawn things grows to hold what the drawing puts mostly in it; less than half in is out, where the document says, over the frame's edge. A property the document gave a node and no longer does is taken off, unless they changed it. A shape the document itself put elsewhere goes there all the same, and `overrode` in the app's answer says which changes of a person's were written over. What they locked and the document drops, an arrow or a pill too, stops the whole run, which names it and changes nothing: have it unlocked, or keep it in the document. A query that fails stops `digest`, as drawing afresh would move a person's shapes back. To lay a drawing out anew, draw it into a new file.

## Totals

A total (how many files a module has, how long they are) is a formula, never a number the document adds up: put `"formulas": {"lines": "sum({:is-a('File'):inside(:scope)}.lines)"}` in the props of the type's node, and each shape of the type gets its own answer, along a card's foot or in a note's row, kept current by the app. A color that follows from values is one as well (`"$color": "if(count(readBy) = 0, 'red')"`). What a formula reads is a fact the document gives each shape (`lines`, in `fieldValues`): [the canvas skill's formulas](../canvas/reference/formulas.md) has the language.

## Limits

- The app refuses what it refuses (a frame and what it holds, kinds with no channel in common): such an edge is left out, with the app's words as a warning.
- Sizes are the app's own. If the app changes how a shape or a pill is sized, plan again.
