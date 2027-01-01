---
name: canvas
description: Put or lay out things on a live board in Infinite Canvas (sticky notes, types, formulas, relationships, frames, subboards, references, database tables, APIs, classes, states and the arrows between them) with `canvas draw`, a text language that places shapes by name; find out what's on a board with `canvas query`, a CSS-like query, or `--ask` in English; look at it with `canvas capture`, a picture; and point something on it out to the person with `canvas highlight`. Use when asked to "draw this on the board", "put these on the canvas", "make a diagram in the app", "connect these on the board", "what's on the board", "what mentions X", "is X inside Y", "what links to X", "show me X on the board", "how many…", "total these", "make the late ones red", or to turn a plan, list or architecture into shapes in the app. NOT for changing the app's Swift code, plugins, tests or docs; NOT for reading or writing .canvasboard files (only `canvas` touches a board); NOT for diagrams meant for a file (SVG, Mermaid, images).
---

# Drawing on and reading a board with canvas

`canvas draw` puts shapes on a board that's open in the Infinite Canvas app, while the user watches. You write one statement a line: what a shape is, what it's called, and where it sits against things already named (`right of "API"`). The app works out the distances. A script is applied in one step, or not at all, and anything ambiguous is refused rather than guessed.

**The board gets the drawing; what you'd say about it goes in your reply.** No note that sums the diagram up, explains it, or lists assumptions and next steps, unless the user asked for that on the board.

## Which page to open

This page is enough for most drawings. Before you do one of these, read its page first:

| you're about to | use | read |
|---|---|---|
| draw database tables, an API, code, or a status's life, or propose a change to them | `table`, `database`, `api`, `class`, `data-type`, `state` | [engineering.md](reference/engineering.md) |
| give several shapes the same fields, write a rule, limit what a frame accepts | a type: `schema:`, `is:`, `fieldValues:` | [types.md](reference/types.md) |
| work a value out, or check a number | `formulas:`, `rules:`, `canvas calculate` | [formulas.md](reference/formulas.md) |
| give arrows a type and values of their own | a relationship | [relationships.md](reference/relationships.md) |
| **change anything in a calendar file** (it has `calendar-day` or `meeting` shapes) | `time-slot:` | [calendars.md](reference/calendars.md): deleting or moving a shape there can delete a real event, so ask first |
| draw a Claude skill or a prompt | `skill`, `prompt-card` | [skills.md](reference/skills.md) |
| draw over about 40 shapes, or a whole codebase | a graph document | [canvas-digest](../canvas-digest/SKILL.md), [canvas-ingest](../canvas-ingest/SKILL.md) |
| draw a pull request's changes, or keep a board of GitHub work | | [canvas-pr](../canvas-pr/SKILL.md), [canvas-github](../canvas-github/SKILL.md) |

## Check the app

```bash
canvas status
canvas boards
```

- **Pass `--board <id>` on every command after this**, the id from `boards`. Without it a command goes to whichever board is in front, which changes when the user clicks.
- With no board open, or when the user wants a new one: `canvas new ~/Boards/Plans.canvasboard`.
- Exit 3 means the app wasn't reached. For `not_running`, start Infinite Canvas; for `unreachable`, a sandbox is probably blocking the socket, so ask the user; for `protocol_mismatch`, ask them to quit the app and open the one this `canvas` came with.
- `canvas` is on your PATH once `canvas install` has run. In the Infinite Canvas repository it is `build/canvas`, which `./build.sh` makes.

## The loop

1. **See what's there.** `canvas query --board 2 '[title]'` lists every titled shape in the file. Those are the names you can place against, and the ones you'd change by accident. A query lists 100 rows unless you say `--limit 500`, so check `count`.
2. **Keep a way back.** `canvas checkpoint --board 2 "<what you were asked>"`, as each turn begins, and keep the id it answers. Told "not like that", `canvas rewind` to the id the *last* turn began with, and draw again ([redrawing.md](reference/redrawing.md#going-back)).
3. **Show where you're about to work**: `canvas highlight --board 2 Checkout --style pointer --say "Adding refunds here"`. On an empty board, do it once you've drawn.
4. **Write the script and dry-run it.** Fix it until the rows say what you meant, then run it without `--dry-run`.
5. **Look at it.** `canvas capture --board 2 /tmp/board.png --shape "Checkout"`, then open the picture. The rows say where things landed, not whether it reads well: look for text that's hard to read, arrows over shapes, and gaps that say nothing. Fix what you see.

```bash
canvas draw --board 2 --dry-run - <<'EOF'
sticky-note "Inbox" text: "Everything new lands here"
EOF
```

Always pass a script through a heredoc with a quoted delimiter, `<<'EOF'`, or the shell changes your titles and text.

What comes back, a row for each statement:

```json
{"warnings": [], "dryRun": true,
 "changes": [{"line": 1, "did": "created", "kind": "sticky-note", "title": "Inbox", "at": [[560, 300], [260, 200]], "inView": true}]}
```

- **`did: created` where you meant a change** means the title didn't match one on the board.
- **`pushedPast`** means the shape had to move past others, so it isn't where you said. Move those too, or place it elsewhere.
- **`inView: false`** means it's outside the window. `--reveal` eases the view onto what was drawn.
- **`problems` and `warnings`** say what's wrong with what you drew, and with shapes it affected. Read them all. `--brief` leaves out the rows that need no look.

When a script fails nothing is drawn, and the error's `hint` is usually the line to write instead. Mistakes come back together in `errors`: fix them all in one pass. After `timed_out`, don't run it again; dry-run it to see what landed ([redrawing.md](reference/redrawing.md#after-a-timeout)).

## Placing

**A gap is a minimum among the shapes your script places. Shapes already on the board are walls: they don't move unless you restate them with a placement.**

```draw
sticky-note "Web" text: "Browser app"
sticky-note "API" right of "Web" text: "Public HTTP API"
sticky-note "DB" right of "API" text: "Postgres"
```

To put a cache between API and DB, move DB as well. `Cache` alone would be pushed right past it:

```draw
sticky-note "Cache" right of "API" text: "Redis"
sticky-note "DB" right of "Cache"
```

```text
above | below | left of | right of "A"            also above-left of, below-right of, …
level with "A"                                    share its middle; also top, bottom, left or right level with
inside "A" top-left    on "A" top-right           over a shape, in a corner or on a point
right of board    inside view top-right           board: everything there; view: what the window shows
```

- **One direction centers the shape on the other axis**: `right of "A"` is level with A too. `right of "A" left of "B"` says nothing about up and down, so add `level with "A"`.
- **Only one new shape per script may have no placement.** It goes near the middle of the window, with everything placed against it.
- **Shapes with the same placement make a list**, stacked down the page 64 apart. To add to a list later, place the new one `below` its last.
- **Several targets make one box**: `below "A" and "B"` centers under the pair.
- **Gaps** are `none`, `tight` (40), `normal` (80, the default), `wide` (160) or a number: `right of "A" (gap: tight)`. Use `wide` where an arrow has a label, or runs down into a note: the note's title sits in the gap. Below a table, an API or a class a shape lands at least 86 under it.
- **There are no coordinates.** To move a shape, give it another placement. It's worked out once: nothing follows A when A moves.
- For a big shape that others sit on, use a frame. How overlaps and zones work is in [language.md](reference/language.md#inside-outside-on-and-zones).

## Titles are names

- **Quote every title** in straight double quotes, and match it exactly: `"deploy"` for `"Deploy"` draws a second shape.
- **A title already in the file means that shape**, on whatever board it's on, and your statement changes it. Any other title makes a new one. So keep titles short and specific: "Notes" may be the user's.
- **Title everything you draw.** A later script has no other good way to name it.
- **A note's title is the pill above it; what it says is `text:`.** Give it both.
- **Two shapes with one title are told apart by a path**: `"Cart" > "Checkout"` is the Checkout in the frame or subboard Cart.
- **The user's own shapes are often untitled.** Find one by its words, `sticky-note:not([title])[text*="launch"]`, and name it by the `id` in its row: `right of #7C1E2A04-4B9E-4E0C-9D8C-5B0E7F3A2C11`. Use an id only for a shape with no title.
- **`@[API]` in a `text:` or a `description:` mentions the shape called API**, as a live pill. A title nobody has is refused. To write the characters, `\\@[`.

## Shapes

```text
<kind> "<title>" { key: value | placement }      make a shape, or change the one with that title
edge "<a>" -> "<b>" { key: value }               connect two (also <- and <->)
delete "<title>"        delete edge "<a>" -> "<b>"
group "<a>" and "<b>"   ungroup "<a>"             a click on one selects them all
style <name> key: value …                         a set of attributes for this script, used as style: <name>
// a comment
```

- **Most things are a `sticky-note`.** Use a `frame` for a region that holds shapes, and a `subboard` for a thing with a board of its own inside it.
- Text is quoted (`\n` starts a line), `true` and `false` are bare, and `null` clears a value.
- **`size: 320x`** sets a width and lets a note be as tall as its text. `size: 300x200` sets both, and the note still grows if its text needs it.
- **`color:`** is `gray`, `red`, `orange`, `yellow`, `green`, `teal`, `blue`, `indigo`, `purple` or `pink`, or a quoted hex value. Give each color one meaning.
- **Never invent an attribute.** [kinds.md](reference/kinds.md) has each kind's attributes, sizes and channels; `canvas kinds` is the live answer.
- `locked:` and `private:` are the user's to set.

```draw-error
// reason: unknown_attribute
sticky-note "Web" owner: "Ann"
```

### Frames and subboards

```draw
frame "Sprint 3" right of "DB" size: 680x560
sticky-note "Fix the login" in "Sprint 3" text: "Sessions expire too soon"
sticky-note "Move billing" in "Sprint 3" text: "Invoices go to the new API"
sticky-note "Index search" in "Sprint 3" right of "Fix the login" text: "Search the archive too"
subboard "Payments" below "API" description: "Taking money, and giving it back"
```

- **`in "Sprint 3"`** puts a shape in a frame, 40 from its edges, listed down unless you place it. Draw a frame and what goes in it in one script.
- **A frame doesn't grow**, so give it a `size:` with room: a note is 260 by 200, and each needs its gap. One that's full is `no_room`. Nothing sits across its edge. What's in it moves with it.
- **`in "Payments"`** draws on the board inside a subboard, without opening it. Draw the subboard first, then what's in it in a run of its own: **a run draws on one board**. Deleting a subboard deletes everything on its board.
- **An `inbox` is for what isn't placed yet**, when things come in faster than you can place them. `in "Unsorted"` puts a shape on top of its one column, which grows to hold it; sort it later ([language.md](reference/language.md#inboxes)).

```draw
sticky-note "Refund policy" in "Payments" text: "Within 30 days, to the card that paid"
```

- **To line shapes up across frames**, place one against the shape in the other. It goes on past its gap until it's inside its own frame, level with that shape, and a warning says so:

```draw
frame "Done" right of "Sprint 3" top level with "Sprint 3" size: 340x560
sticky-note "Fix sign-out" in "Done" right of "Fix the login" text: "Shipped on Monday"
```

### Arrows

```draw
edge "Web" -> "API"
edge "API" -> "Cache" text: "reads first"
edge "Cache" -> "DB" from: right to: left
edge "API" -> "Payments"
```

- **`text:`** is the arrow's label. `from:` and `to:` name the side it leaves and arrives on; `bend:` curves it.
- **Written again, an edge is updated**, never drawn twice. Two arrows between one pair need different `is:` or `channel:`.
- **A note and a frame share no channel**: write `channel: none` for a plain arrow. A shape and the frame it's in can't be joined.
- **Arrows don't route around shapes.** A warning names any that one runs over: place the shapes so it doesn't.
- **An arrow to a shape on another board, or far away on this one, goes through a reference**: a pill beside the near shape that stands for the far one. You write the edge as ever, and the app places the pill. `via: none` asks for the line instead ([language.md](reference/language.md#through-a-reference)).

```draw-error
// reason: no_channel
edge "API" -> "Sprint 3"
```

## Changing what's there

Restate a shape by its title. What you don't say stays, and with no placement it stays where it is.

```draw
sticky-note "API" text: "Public HTTP API, versioned"
sticky-note "Fix the login" title: "Fix sign-in"
delete "Move billing"
```

- **Write only the lines that change.** Running a whole script again puts back everything the user has moved.
- `title:` renames; other lines in that script still use the old title.
- To change a shape's kind, delete it and draw it again in one script, with its edges.
- `read_only` means the user locked it. Tell them rather than unlocking it.
- Coming back to a drawing after a while, ask what the user changed before you draw: [redrawing.md](reference/redrawing.md#knowing-what-the-person-changed).

## A complete example

```draw
// A sign-up flow, left to right, and the work it needs underneath.
style work size: 240x160 color: blue

sticky-note "Sign-up form" text: "Email and password"
sticky-note "Auth service" right of "Sign-up form" text: "Creates the account"
sticky-note "Welcome email" right of "Auth service" text: "Sent once the account exists"

sticky-note "Rate-limit sign-ups" below "Auth service" style: work text: "Five a minute per address"
sticky-note "Verify emails" below "Auth service" style: work text: "Send a code that expires after a day"
sticky-note "Write the email copy" below "Welcome email" style: work text: "Short, and says what's next"

edge "Sign-up form" -> "Auth service"
edge "Auth service" -> "Welcome email"
```

## Reading the board

`canvas query` takes a selector, as CSS writes one, and lists every shape in the file that matches. It changes nothing. Pass it through a quoted heredoc, or in single quotes.

```query
/* matches: "Sign-up form", "Welcome email", "Verify emails", "Write the email copy" */
sticky-note:contains("email")
```

```query
/* matches: "Auth service" */
:edge-from("Sign-up form")
```

- **A row** has the shape's `id`, `kind`, `title`, `board`, `inside` (the frames and subboards it's in), `at` (`[[x, y], [width, height]]`) and `properties`. What a formula came to is in `computed`.
- **Tests follow with no space**: a kind, `"Title"`, `[text*="email" i]`, `:edge-to(…)`, `:edge-from(…)`, `:connected-to(…)`, `:downstream-of(…)`, `:mentions(…)`, `:is-a("Type")`, `:invalid`, `:incomplete`.
- **A space means inside**: `"Sprint 3" sticky-note` is the notes in Sprint 3, at any depth.
- **A yes-or-no question** is a query that matches the shape or nothing: `count` is 1 or 0.
- **`--count`** gives only how many, `--fields text` one attribute whole, and `--by kind`, `--sum`, `--avg` answer groups and totals. A value worked out for each shape is `canvas calculate`.
- **`--ask "their question"`** has the app write the query from English. Check what it wrote, in `query`.
- What's left of what, a query can't ask: read `at`, or take a picture.

All of it is in [query.md](reference/query.md), with [a question for the app's model](reference/query.md#a-judgment-a-query-cant-make) about each of many shapes.

## Pointing something out

`canvas highlight` takes the user's view to a shape and marks it for a moment. It never moves the view while they type or drag, so you needn't ask or wait.

- **Where you're working, every time, unasked**: `--style pointer`, with `--say` a few words of what you're doing ("Splitting this in two"). Once for each place, not for each shape. On an empty board, draw first, then point at what you drew.
- **When they ask where something is, or your reply is about something on the board**: `canvas highlight --board 2 '"orders".total' --say "Worked out here"`, in the usual marker style.
- **What depends on something**: `--upstream all`, and what it uses, `--downstream all`.

The other styles, and `canvas capture`'s options, are in [showing.md](reference/showing.md).

## What will bite you

**Habits from other languages.** A bare or curly-quoted title, `note` or `box` for a kind, `link` or `-->` for an edge, `#` for a comment, `label:` for an arrow's `text:`, and `x:` or `at:` for a place are all refused:

```draw-error
// reason: syntax
sticky-note Web right of "API"
edge "Web" --> "API"
# Services
```

- **Two unplaced shapes**, or a shape held on one axis only (`unplaced`): place it against something.
- **A shape in the way.** Everything already on the board is, however small.
- **A drawing that's one row of identical notes.** Give the parts their own kinds, frames and colors, and say on the arrows what passes between them.
- **A path that zigzags.** Run the main one a single way, left to right or down, with what it steps through lined up, and end it on what the drawing is about. Hang the exceptions off it.

## The other pages

[language.md](reference/language.md) is the whole draw language, with every error and its fix, and [references.md](reference/references.md) what a reference does to what you read. They're long: search them for the word you need (`grep -n no_room`) rather than reading them through. `canvas help draw` and `canvas help query` are the commands' own help, and `canvas measure -` says how big a script's shapes would be without drawing them.

The language and its solver are modified from [reladraw](https://github.com/reladraw/reladraw) (Apache-2.0; see THIRD_PARTY_NOTICES.md). This language isn't called that.
