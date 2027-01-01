# The graph document

One JSON file. It says what the things are (their kind and the attributes the app reads), which holds which, and what points at what. It says nothing about where anything goes: `digest` decides that.

```json
{
  "drawing": "shop",
  "layout": {"ranks": "rows"},
  "nodes": [
    {"key": "type:File", "kind": "sticky-note", "props": {"title": "File", "schema": "{\"type\":\"object\"}"}},
    {"key": "module:Billing", "kind": "subboard", "props": {"title": "Billing"}, "layout": {"rank": 0}},
    {"key": "file:billing/invoice.py", "in": "module:Billing", "kind": "frame",
     "props": {"title": "invoice.py", "is": ["type:File"], "fieldValues": {"lines": 412}}, "layout": {"stands": true}},
    {"key": "class:Invoice", "in": "file:billing/invoice.py", "kind": "class", "props": {"title": "Invoice", "methods": "send()\ntotal() → Money"}},
    {"key": "module:Mail", "kind": "subboard", "props": {"title": "Mail"}, "layout": {"rank": 1}},
    {"key": "class:Mailer", "in": "module:Mail", "kind": "class", "props": {"title": "Mailer", "methods": "deliver(message)"}}
  ],
  "edges": [
    {"from": "class:Invoice", "fromRow": "send", "to": "class:Mailer", "toRow": "deliver", "props": {"channel": "calls"}, "layout": {"weight": 3}}
  ]
}
```

That one edge is three arrows: on the front board from Billing to Mail; on Billing's from `Invoice.send` to a pill for `Mailer.deliver`, at the right; on Mail's from a pill for `invoice.py`, at the left, to `Mailer.deliver`.

## Who reads what

- The **app** reads `kind`, `props` and the ends of an edge. Every rule about shapes is its: what a kind accepts, what a title may be, what a type or a relationship allows, which shapes can be joined, what a value must be. When it refuses something, `digest` prints the app's words with the key.
- **`digest`** reads `key`, `in`, `kind` (only to ask `canvas kinds` what it holds, which pills can stand for it, and which of an arrow's attributes make a link a statement or tell a pair's arrows apart), an edge's ends, and `layout`. It checks no value, names no kind, attribute or channel, and writes back what you gave it, with places. A node's title it reads only to name a board's sides.

## The top

| field | meaning |
|---|---|
| `drawing` | the drawing's name. Required. The app keeps a record by it: drawing again with the same name updates the shapes by key. |
| `layout.ranks` | `"rows"` (left out) or `"columns"`: which way what has a rank runs. `--ranks` on the command wins. |
| `layout.placement` | `"rows"`: every container in plain rows, in the order of the keys, whatever its links. |
| `layout.looks` | what is written on the sides and the arrows of what has no look of its own, over the skill's own a member at a time (Looks, below). |

## Nodes

A flat list. A node says which node holds it with `in`.

| field | meaning |
|---|---|
| `key` | required: a non-empty string, unique in the document, the same from run to run. It is the node's identity everywhere: the layout, the app's record, the refusals. Nothing reads it for meaning, so make it carry what you know of the thing (`file:src/a.ts`). Titles are props: two nodes may share one. One that begins with `digest:` is the tool's own, and `root` on a node that holds a board is the drawing's own board: both are refused. |
| `kind` | required: a kind `canvas kinds` lists as drawable (`sticky-note`, `frame`, `subboard`, ...). |
| `in` | optional: the key of the node that holds it. That node's kind must hold shapes (a frame's: they sit in it) or a board (a subboard's: they sit on its board). No cycles. |
| `props` | optional object, for the app: any attribute `canvas kinds` lists for the kind, as JSON, with the value `canvas draw` takes (a string, number, boolean, null, list or object: `"title"`, `"text"`, `"color": "green"`, `"is": ["type:File"]`, `"fieldValues": {...}`, `"formulas": {"lines": "sum(inside.lines)"}`). Where a value names another shape (a type in `is`, a mention `@[...]` in a text or in a value of `fieldValues`), it may name a node by its key; a key wins over a title. An attribute that takes text may be given a JSON object or list, which is written as its JSON text. Passed through byte for byte. |
| `layout` | optional object of hints for `digest`; the app ignores it. |

| `layout.` | meaning |
|---|---|
| `rank` | a number. What has one runs as rows (the lowest on top) or as columns (the lowest at the left), whatever the arrows ask, and what has none goes after. On a map a frame with a rank is a band. Where nothing with a rank holds anything or is joined to anything, each rank stands in plain rows, in the order of the keys: so a map's key, an empty frame for each color, is a row under it. |
| `stands` | `true`, on a node that holds shapes: seen from another board, who points out of what it holds is it (a file, for the methods in it), and a way to anything in it is a way to it. Without one, each start has a pill of its own on every board it points into. |
| `look` | `{"frame": {...}, "edge": {...}}`, either left out: the props of what is drawn for it and all it holds on other boards (Looks, below). |
| `pill` | `false`: nothing stands for it on another board, so a link to it from there isn't drawn, which the summary says, and who points in from it is the card of its board. A node the document makes private (`props.private: true`) wants it: the app refuses a pill for one. |
| `placement` | `"rows"`, on what holds shapes or a board: what it holds stands in plain rows, in the order of the keys, whatever its links. |

## Edges

| field | meaning |
|---|---|
| `from`, `to` | node keys, on any two boards. |
| `fromRow`, `toRow` | optional: the row of that end, by the name `canvas draw` takes after the dot (`"Invoice".send`: `"send"`). |
| `props` | optional, for the app: the arrow's attributes as `canvas kinds arrow` lists them (`text`, `is`, `channel`, `fieldValues`, `formulas`, `endRule`, ...). |
| `key` | optional; an edge may carry one of its own. |
| `layout.weight` | a number above 0 and at most 1,000,000, 1 when left out: how much the link counts, for how near its ends stand, which arrow of a card is strong, and what is folded first. |
| `layout.quiet` | `true`: drawn only where no other way through what is drawn leads from its start to its end, and at a board's left its start is the card of its board. |

Edges are told apart by their ends, rows included, and their `is` and `channel`. Two alike are refused by the app.

An edge the app refuses (between a container and what it holds, between kinds that share no channel) is left out, with its words as a warning: `canvas measure` lists them before anything is drawn.

## How an edge is drawn

SKILL.md has the rule. What each end is, seen from a board:

| the ends, on this board | drawn |
|---|---|
| both on it | the arrow, as the document says it |
| one on it, one in a card | an arrow to or from the card |
| in two cards | an arrow between the cards, one for all such links, as heavy as they come to |
| the start on it, the end outside | an arrow to a pill for the very end, its row too where the app makes a pill for one, at the right |
| the start outside, the end on it | an arrow at the left, from a pill for the nearest thing round the start that `stands` for it, else for the very start, its row too |
| one in a card, one outside | an arrow between the card and the card that holds the outside end |

- An edge with a value under an attribute `canvas kinds` calls the arrow's `identity` (`is`) is drawn as it is on its start's board alone, to its very end. On the boards over that one it is like any other edge, without that value; on those down to its end's it isn't drawn, as the app lists it on the end itself.
- An arrow for several links, or from or to something other than a link's own end, is the tool's. It has a key that begins with `digest:`, the values under `apart` attributes (`channel`) that all its links share, and what the looks say. One the app refuses is drawn from the thing as a whole, then plain; if that is refused too, its links are left out and counted.
- An edge drawn from its very start on its end's board too is yours on the one and the tool's on the other, with all you said of it on both.

## Looks

A color says something only where you say what: give a node a `layout.look`, and what is drawn for it on other boards has it. `{"frame": {"color": "#15803D"}, "edge": {"color": "#15803D"}}` on every module of one sort makes that color mean that sort wherever one is seen. What a node holds has its look too, unless that says its own.

- **On a map** an arrow has the look (`edge`) of what it comes from, and a whole band's own arrow that of its cards, where they have one between them.
- **At a board's sides** an arrow has the look of what is outside, and so does the frame round the pills (`frame`), where all that is in it has the one.
- **A node itself** is drawn as its own `props` say. Give a card its color there, or by its type.
- **A statement** (it has an `is`) has what you said of it, and no look.

What has none has the skill's (`tool/looks.json`), with your `layout.looks` over it a member at a time:

```json
{"into":  {"title": "{name} →"},
 "out":   {"title": "→ {name}"},
 "rest":  {"frame": {"color": "#8A93A6"}, "edge": {"color": "#8A93A6"}},
 "quiet": {"edge": {"color": "#8A93A6"}},
 "map":   {"into": "Used by", "own": "{name}", "out": "Uses", "band": {"edge": {"color": null}}}}
```

`into` and `out` are what a board's left and right are called, `into`, `own` and `out` of `map` a map's bands. `rest` is what has no look, `quiet` an arrow within a board that says quiet links alone, and `band` a whole band's own arrow where its cards have no look between them (`null`, which takes a color away: the app's own ink, and no arrow of a card's, also where it had a color the last time it was drawn).

What a look says goes into `props`, never over what the document says there. The names are the app's to know and yours to say: a side's frame is of the kind your own frames have most, of those that hold shapes and take every attribute the looks write on a frame.

## What `digest` writes

- **`sided.json`**: the document that is drawn, before it has places: yours, with a frame for each group of pills and each band the tool makes, and the tool's own arrows; each edge that goes through a pill says which, and the links nothing draws as they are are not in it. It is what `canvas measure` measures.
- **`drawing.json`**: the same with places, for `canvas apply`:

```json
{"drawing": "shop",
 "nodes": [{"key": "file:billing/invoice.py", "in": "module:Billing", "kind": "frame", "props": {}, "place": {"at": [560, 40], "size": [640, 400]}}],
 "edges": [{"from": "a", "to": "b", "props": {}, "place": {"behind": true}},
           {"from": "a", "to": "far", "props": {}, "place": {"pill": {"at": [40, 40], "in": "digest:right|module:Billing|b:module:Mail"}, "behind": true}},
           {"from": "b", "to": "far", "props": {}, "place": {"pill": {"share": "a"}, "behind": true}}]}
```

- `place.at` is the top-left of the shape's room, from its frame's top-left when `in` names a frame, else from its board's origin. Negative numbers are fine.
- `place.size`: a frame's, and on a map a card's, is the layout's; any other node's is the app's measured size, at the width a person gave it where one did.
- `place.held`: which of `"at"`, `"size"` and `"in"` a person decided in the file, and the layout left as they are. The app doesn't write those, and `:changed` goes on saying them. A shape the file doesn't have is drawn where `place` says.
- `place.pill`: `{at, in}` where a pill sits, or `{share}`, the node whose edge makes it; `for` names the end it stands for where that isn't `to`; `size` shows the card itself, that large.
- `place.bend`: how far an arrow bows, on a map. `place.behind` is on every edge: its arrow is painted behind the shapes.
- **`report.json`**: for each board and in all: the links said there and how each is (`exact`, `coarse`, by a `band`'s arrow, by a longer `way`, `refused`, `unsaid` where nothing can stand for an end, `lost`, which none is), the arrows and pills, each side's height and what was folded, `behind`, `on` (shapes on another: none), `pieces`, `size`, `zoom` (what a window shows it whole at), `redraw` and `ms`.
