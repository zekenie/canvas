# Connected boards

What canvas-digest and canvas-ingest draw, made over so a codebase reads as one connected thing. It replaces the November rule ([`board-layout`](../board-layout/README.md)): "no arrow crosses another" turned most links into pills, and a board came out as islands.

## The ask

- "i want to play with the idea that the ingest script for this repo should use software engineering shapes!", and of the drawing that came of it (files as frames typed File, a class card for each class, a row a method, an arrow a call): "ok i love everything about this."
- "i do need to play with retuning some of the constants in the injest around clustering / using refs. it's just not working for me. or like... we need to take some serious energy to reconsider how this thing works because just looking at the pictures it doesn't make sense. it looks too islandy."
- Shown a working prototype of the rule below on this repository's boards, and asked whether to build it for real in place of the no-crossing rule: "yes!"

## The rule

**A link is an arrow wherever both its ends can be seen.** Crossing another is allowed. What stands in for the no-crossing rule is that every link is drawn where a person would look for it, and that the picture says less the farther away it is.

On a board, a thing is *on* it, or *in a card* of it (on a board below; it is seen as that card), or *outside* (anywhere else; it is seen at one of the board's sides). So a link `a -> b` is drawn on every board from `a`'s up to the first that holds both, and down to `b`'s:

| `a`, `b` on this board | drawn |
|---|---|
| both on it | the arrow, as the document says it |
| one on it, one in a card | an arrow to (or from) the card |
| in two cards | an arrow between the cards, one for all such links, as heavy as they come to |
| `a` on it, `b` outside | an arrow to a pill for `b`, at the right |
| `a` outside, `b` on it | an arrow from a pill for what stands for `a`, else for `a`, at the left |
| one in a card, one outside | an arrow between the card and what stands for the outside |

An arrow whose end is seen as something else than it is, is *coarse*. A link that is a statement about its two ends (it has a value under an attribute the app says tells links apart: a relationship's `is`) is made once, exactly, on its start's board, its pill for its very end. On the boards over that one, up to the first that holds both ends, it is an arrow like any other, without what it states: a service that writes a table has an arrow to it on the front page. On the boards down to its end's it isn't drawn: the thing at its end lists who points at it. A `quiet` link isn't worth a pill for its own start: the card of its board says it, at the left.

**Leaf boards** (things, not cards): everything is drawn. What the board is about stands in the middle; who points in stands in a column at the left, what it points at in a column at the right. A side is a list: a frame for each board something is on, a pill in it for each thing there, once, whatever points at it. A side taller than the window shows well (nine tenths of what it shows at 20.7%, the least at which the app writes what is on a card) is said more coarsely until it fits: the thing with the most rows named becomes one pill for the thing, and so on down; then the board with the fewest links becomes one pill for its card, in a frame for what holds the card, and so on up. Between the things in the middle, the ten heaviest lines get the open ground: a line pays for each thing it goes behind, and one of those pays most, as they are what a reader looks for first.

**Maps** (a board where all that links join are cards with boards of their own: the front page, a module in parts): only the arrows needed. A link is left out where a longer way through the others says it, so every one can still be followed. Each card has one *strong* arrow, to what it leans on most; strong arrows make trees, and a tree of four or more has a color (where a map has one, a card of no tree is gray). A card is as large as the share of the others that lean on it. Cards run in bands (the document's ranks, else what points in, the board's own, what it points at), arrows downward. Where everything in a band the document has leans on one thing, and three arrows or more would say it, one arrow from the band says it. What is outside is a linked card: the card itself, shown there.

**Flows** (things joined to each other alone, thing to thing: an org, a plan, a board of types): what is joined runs down the page in one band with nothing drawn round it, and what nothing joins stands in rows under it.

**In the app**, an arrow is drawn for the distance it is seen from. Far away, all the arrows between two closed frames are one line, wider for more. The pointer on such a frame lights what everything in it joins, as its lines are theirs. Close up every arrow is exact, and where many lead off the screen they fade as they go. At any distance they go behind the cards, as the owner asked on 2026-12-24 ("i want layering to make it so the shapes are on top of the arrows"). The faint stretch the app draws over a card, so that an arrow to a row can be followed there, goes where many would be drawn: a crowd of them is the clutter again.

An arrow at a pill is level whatever its other end, as one from a row has always been: a straight one from far above or below came in behind the other pills of its column. (A departure from tldraw, whose arrows between two whole shapes run straight.) An end aimed at a spot of the pill (⌥) is tldraw's, and half of a relationship's one line through its type stays that line, whatever it runs to.

## The pieces

| | Where | Branch |
|---|---|---|
| **levels**: merged and fading arrows | `Sources/Arrows` | `connected/levels` |
| **draw**: what `canvas apply` and `canvas measure` must take | `Sources/Draw`, `Topology`, `References`, `Automation` | `connected/draw` |
| **looks**: three small looks the pictures lean on | `Sources/Titles`, `Subboards`, `References` | `connected/looks` |
| **digest**: which links are drawn, and where each is said | `.claude/skills/canvas-digest` | `connected/digest` |
| **place**: where everything goes | `tool/lib/place.mjs`, `tool/lib/bands.mjs` | `connected/place` |
| **ingest**: classes, methods and calls in the scan; the lenses | `.claude/skills/canvas-ingest`, `.canvas/lens.py` | `connected/ingest` |

The prototype is in `build/connected/source` of the worktree this is built in (git-ignored): `RULE.md` and `front/RULE.md` say what was tried and what lost, `sides.js` and `front/` are the layouts, `app-changes.diff` the app's part, `layouts/connected.json` the whole drawing. The pictures the owner said yes to are in `build/connected/pictures`. **What is built must look like them.**

## The formats between the pieces

### The graph document (a lens or an agent writes it; `digest` and the app read it)

New:

- `edge.fromRow`, `edge.toRow`: the row of that end, by the name `canvas draw` takes after the dot (`#id."row"`). Left out, the shape as a whole.
- `edge.layout.quiet: true`: drawn only where no way through the other drawn links leads from its start to its end (a file that names another and never calls it).
- `node.layout.stands: true`, on a node that holds shapes: seen from another board, who points out of it is it, not what is in it (a file, for the methods in it that call out).
- `layout.looks` at the top: what `digest` puts on the shapes and arrows that say its rule (below). Left out, the skill's own.

Gone: `layout.cut`, `layout.clustered`, `layout.direct`, `layout.pill: true`, and the placement `"stars"`. (`layout.pill: false` stays: nothing stands for the node, so a link to it from another board isn't drawn.) `digest check` refuses them by name.

### Looks

`digest` names no kind, attribute or channel, so what a color is called is not its to know. A looks file (`tool/looks.json`, or `layout.looks`) says what to write, and `digest` merges it into `props`, never over what the document says:

```json
{"into":  {"title": "{name} →", "frame": {"color": "#2F6FDE"}, "edge": {"color": "#2F6FDE"}},
 "out":   {"title": "→ {name}", "each": [{"frame": {"color": "#C4622D"}, "edge": {"color": "#C4622D"}}, "…seven"], "rest": {"frame": {"color": "#8A93A6"}, "edge": {"color": "#8A93A6"}}},
 "map":   {"into": "Used by", "out": "Uses", "own": "{name}", "trees": [{"edge": {"color": "…"}, "node": {"color": "…"}}], "rest": {"edge": {"color": "#8A93A6"}}}}
```

The seven most stood on have a color each, the same on every board where it can be. A side's frame is titled with an arrow so it is not a second shape called what the module is called: `"Canvas"` in a query is the card.

### What `canvas kinds` says (new, on the arrow kind)

`identity`: the attributes that make a link a statement about its ends (`["is"]`). `apart`: those that tell the arrows of a pair apart (`["channel"]`). A coarse arrow keeps the `apart` values its links share, and no other props. The kind of a side's frame needs no word of its own: it is the kind the document's own frames have most, of those that hold shapes and take every attribute the looks write on a frame; with none in the document, the first such kind.

### What `canvas measure` says of a document (new)

- `nodes[key].rows`: `{"<row>": y}`, the middle of each row an edge names, from the top of the node's room.
- `nodes[key].level`: `{"y": 8, "always": true}`, where an arrow to the node as a whole comes in at its sides, for a kind that has a place for one (a class's title line, a table's first row): how far from the top of its room, and whether every such arrow is level, or only one whose other end is a row, a pill or a node with one that is.
- `pills`: one for each thing a pill would stand for (`target`, and `row` where the app makes a pill for a row of its own), sized where it would sit (`place.pill.in`), whichever end it stands for (`place.pill.for`), a shape that holds shapes or a board included. Its place names a frame of a person's too, round what it stands for or round it.
- `edges`: those the app would refuse, rows and all.
- `lines`: the pairs of arrows the app draws as one line through what is between them, `{"edges": [131, 132], "through": "type:holds"}`: a relationship with one end on each side. `plan` lays the two out as that arc, so its pill stands near the line between the two things.
- It may be given a document whose edges have `place.pill` without `at` (what `digest sides` writes): where the pills are is known, where they sit is not.

### What `canvas apply` takes (new)

- `edge.fromRow`, `edge.toRow`, as above, in the record's keys too, so two calls between one pair of cards are two arrows from run to run.
- `edge.place.pill.size: [w, h]`: the pill shows what it stands for, that large (a linked card). The tool names no look: the app maps it.
- `edge.place.pill.share` may name any node of the board, in whatever frame.
- `edge.place.bend`: how far the arrow bows, in world units, as `bend:` writes it.
- `node.place.held`: a list of `at`, `size`, `in`, what of the shape a person put where it is; the file's is kept, and it stays theirs. A card's `size` is its width: how tall it is follows from what it holds now.
- A document of 3,500 shapes, 25,000 arrows and 6,000 pills in one step, in well under a minute.

### Between `digest`'s own halves

`digest sides` (in `cluster`'s place) turns the document into the one that is drawn: it adds the sides' frames and the coarse arrows, says which pill each arrow goes through, and leaves out what another way says. `canvas measure` measures that one, and `plan` places it. The two placers are pure functions over numbers:

```js
/** A leaf board. Thing: {key, w, h, above, minW, things?, at?}; a frame has `things` and its size is worked out; `at` stays put.
 *  Group (a side's frame): {key, minW, above, pills: [{key, w, h}]}. Line: {from: {key, y?}, to: {key, y?}, n, through?}; y from the card's top, at a row; two with one `through` are one arc. */
placeBoard({view: {w, h}, things, sides: {left, right}, lines}, options) -> {boxes, pills, bounds, measures}
/** A map, or any container in bands. Band: {key, title, things: [{key, w, h, above, at?, fixed?}], at?, w?, h?}, first at the top; one with
 *  `at` stays there, no smaller; a `loose` one, taken out of the order by a person, moves for none; a `fixed` thing is never drawn larger.
 *  Line: {from, to, n, strong?, through?}. `bends` come from the finished boxes alone. */
placeBands({view, bands, lines, across}, options) -> {boxes, bends, bounds, measures}
```

`boxes` are from the top-left of what holds each. Every arrow is painted behind the cards (`place.behind`), so no order of theirs matters.

### The scan (new, when the scanner can say it: Swift's can)

```
cards  [{file: [module, rel], name, title, kind, line, doc, rows: [{name, line}]}]     a class, or a type's extension in another file, or a file's free functions
calls  [{from: [card, row or null], to: [card, row or null], count}]                    cards by their place in the list, rows by name
```

A row says a method as its symbol is named, an unlabeled parameter by its own name (`unit(scale)`), and one that takes several of a name each time apart. A call from what has no row (a property, a macro's code) is the card's own.

## Decided

- **One rule for every document**, not one for codebases, and one search for places. A small thing of its own (a flow) goes to the maps' placer, in a band with nothing drawn round it: ELK's rows, made for boards whose links had mostly been cut, put arrows behind cards once every link was drawn (an org of 21 people had 11, and was first seen at 24%; it has none, at 57%).
- **What goes**: `cut`, `planarity`, `stars`, `share`, `restore`, `cluster`, spines, ELK, and the tightness call (a run sends no text anywhere and needs no key).
- **Nothing is dropped unsaid.** Every link of the document is drawn exactly, or coarsely, or can be followed along what is drawn; `report.json` counts each, and a test holds it.
- **A redraw keeps what is there**: shapes stay, new ones go to the best free place, what a person moved stays where they put it, run after run. The sides are `digest`'s own and follow. A pill a person made is theirs, one of the drawing's that they drew an arrow into stays for it, and one they moved stays until the document says another place for it; a locked shape or arrow that the document drops stops the run, which names it. A card they made wider or narrower keeps that width, and is as tall as what it holds. A frame a person draws round some of the cards is theirs: it grows round what it holds and takes in what it grows over, nothing in it is pushed out, and it goes along with what it holds where the document has all of that in another frame, or in one now (a locked one stops the run, which names it). What the document gave a shape and gives no longer is taken off again, unless a person changed it. And drawing an unchanged document again changes nothing.
- **Ordinary boards look as they did.** Merging and fading start only where there is a crowd, and never touch an arrow that is selected, lit or being worked on. A database diagram that fills the window keeps its keys at every zoom where its tables can be told apart.
- **This repository's lens keeps** its files typed File, its types, its layers stacked in order, and the plugin system's things. The platform layer's group frames go: the front page the owner said yes to has none. So does the types' frame, which it hasn't either: under the bands it took a fifth of the window, so the names of the smaller cards were cut. The types have a board of their own, Code types.

## Held by tests

- Every link of a document can be followed on what is drawn; nothing stands on anything else; the same input gives the same bytes in `jsc` and `node`.
- The time a plan of this repository takes: a minute of the clock on a quiet machine, in several processes. A search counts its looks at a line or a thing and stops at so many, never by a clock.
- Every name is whole, and over its frame, in the window the board was planned for and in a smaller one down to 20%.
- A frame's cost at any zoom is what is in view and what changed (`./build.sh bench`).
