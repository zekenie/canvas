---
name: canvas
description: Put or lay out things on a live board in Infinite Canvas (sticky notes, types, formulas, relationships, frames, subboards, references, database tables, APIs, classes, states and the arrows between them) with `canvas draw`, a text language that places shapes by name; find out what's on a board with `canvas query`, a CSS-like query, or `--ask` in English; look at it with `canvas capture`, a picture; and point something on it out to the person with `canvas highlight`. Use when asked to "draw this on the board", "put these on the canvas", "make a diagram in the app", "connect these on the board", "what's on the board", "what mentions X", "is X inside Y", "what links to X", "show me X on the board", "how many…", "total these", "make the late ones red", or to turn a plan, list or architecture into shapes in the app. NOT for changing the app's Swift code, plugins, tests or docs; NOT for reading or writing .canvasboard files (only `canvas` touches a board); NOT for diagrams meant for a file (SVG, Mermaid, images).
---

# Drawing on and reading a board with canvas

`canvas draw` puts shapes on a board that's open in the Infinite Canvas app, while the user watches. You write one statement a line: what a shape is, what it's called, and where it sits against things already named (`right of "API"`). The app works out the distances. A script is applied in one step, or not at all, and anything ambiguous is refused rather than guessed.

**The board gets the drawing; what you'd say about it goes in your reply.** No note that sums the diagram up, explains it, or lists assumptions and next steps, unless the user asked for that on the board.

## What makes a board good

A board is where people come to understand something and work on it, beside you and after you've gone. It isn't a picture of an answer. Six defaults: asked for something else, a chain of boxes say, draw that.

1. **Start with what people will come to do.** Before you draw, write down a few jobs and questions, in the words the people in it use. Ask how and why: "what" only gets you a sorted list. When it's drawn, answer them from the picture.
2. **Draw the thing instead of describing it.** A sentence in a box is a piece of the map nobody has drawn yet. "Bridie knows Frances from choir" is two cards, and a line that says "choir". A card is a thing, and its name is often all it needs: what you'd have written on it is usually another card, a line, a field or a place. Draw the lines that matter, above all where changing one thing changes another. A chain of boxes, or a grid of cards all alike, usually means they're missing.
3. **Part of a board is exact, and part is still thinking.** In the exact part position, color and lines each mean one thing, and a gap means something's missing. Work out what position should mean for this subject: at a wedding, a seat; in a trial, maybe the motion a fact bears on. How a thing is going is usually a color or a field. In the loose part near only means "these go together, I think". Give it a frame of its own and leave it untidy. When a loose mark keeps meaning the same thing, offer to make it a field, a type or a named line.
4. **What people use together stays together.** The top board shows how the whole thing works: its main parts, drawn as they really fit together. It isn't a table of contents, or a list by status. A part with more to it than the whole needs, or with a job or words of its own, is a subboard: its card keeps its place and its lines up here, and the rest is one click in. Join two boards when one job keeps opening both. Each thing lives in one place. A reference shows it wherever else it belongs, and one with a query gathers what a job needs from every board, such as all that waits on one person.
5. **It's never finished.** Add facts as they come, to one side if they have no place yet. When that keeps happening, or it all turns on something the board can't show, rebuild it around what you've learned. Make the room first, then add, and change no facts on the way.
6. **What people move tells you what they know.** Read it before you add. If things keep ending up where you didn't plan for, the plan is wrong. Don't tidy away what they arranged, propose a big change before you make it, and make it plain where the next new thing goes.

**Simple stays simple.** Names, lines and a frame or two are enough for a small subject, so stop there. Add a tool when there's something the board can't say without it:

| it needs to | use |
|---|---|
| say the same things about each of many | a type with fields |
| keep a total right, or mark what's wrong | a formula, or a rule |
| show a thing where it's needed as well as where it lives, or stand for whatever fits right now | a [reference](#references) |
| say when in a day something happens | a [`calendar-day`](reference/calendars.md), with each thing at its time |
| go deeper into one part, or serve another reader | a subboard |

## A piece of a good board

One table, from a board for seating ninety wedding guests:

```draw
sticky-note "Guest" size: 320x color: gray text: "Reply and diet" schema: "{\"type\": \"object\", \"properties\": {\"reply\": {\"enum\": [\"yes\", \"no\"]}, \"diet\": {\"type\": \"string\"}}}" formulas: {"$color": "if(reply = 'yes', parent.color, if(reply = 'no', 'gray', 'yellow'))"}
sticky-note "Party" below "Guest" size: 320x text: "Who invited them" schema: "{\"type\": \"object\", \"properties\": {\"invited by\": {\"type\": \"string\"}}}" rules: {"Somebody here knows somebody else at the table.": "any(inside.(contains(unique(incoming, outgoing).(parent.parent.title), parent.parent.title)))"}
sticky-note "Table" below "Party" size: 320x color: gray text: "Seats, and how many are free" schema: "{\"type\": \"object\", \"properties\": {\"seats\": {\"type\": \"number\"}, \"free\": {\"type\": \"number\"}}}" formulas: {"free": "seats - count({:is-a('Guest'):inside(:scope)}[reply != 'no'])"}

style guest size: 220x76 is: "Guest"
frame "Old friends" right of "Guest" (gap: wide) top level with "Guest" size: 980x640 is: "Table" fieldValues: {"seats": 8}
frame "Nolan" in "Old friends" below "Old friends" top (gap: 90) right of "Old friends" left (gap: 40) size: 560x160 is: "Party" color: purple fieldValues: {"invited by": "Aileen"}
frame "Bellamy" in "Old friends" right of "Nolan" (gap: tight) size: 300x160 is: "Party" color: teal fieldValues: {"invited by": "Lucia"}
frame "Duffy" in "Old friends" below "Nolan" (gap: 180) left level with "Nolan" size: 300x160 is: "Party" color: purple fieldValues: {"invited by": "Aileen"}
frame "Stein" in "Old friends" right of "Duffy" (gap: tight) size: 300x160 is: "Party" color: orange fieldValues: {"invited by": "Declan"}
sticky-note "Bridie" in "Nolan" style: guest fieldValues: {"reply": "yes", "diet": "anything"}
sticky-note "Tom" in "Nolan" right of "Bridie" (gap: tight) style: guest fieldValues: {"reply": "yes", "diet": "gluten-free"}
sticky-note "Frances" in "Bellamy" style: guest fieldValues: {"reply": "yes", "diet": "shellfish allergy"}
sticky-note "Carmel" in "Duffy" style: guest fieldValues: {"reply": "yes", "diet": "anything"}
sticky-note "Walter" in "Stein" style: guest fieldValues: {"reply": "yes"}
edge "Bridie" -> "Carmel" color: gray
edge "Tom" -> "Carmel" color: gray
edge "Bridie" -> "Frances" text: "choir" bend: 90
```

- **A guest's place is their seat.** Drag a party to another table and they've moved, and the free seats follow.
- **A line is two people who know each other.** A color is who invited them, and yellow hasn't replied.
- **Walter gets an orange ring**: a rule found that he knows nobody at his table, which a list of names would have hidden.
- **It beat a tidier layout**: guests in six columns by who invited them, where nobody could see who'd sit alone.

Commits, from a board of how an app was built, came out the other way:

```draw
subboard "1 Add frames" right of board (gap: 600) color: blue
subboard "2 Slash commands" right of "1 Add frames" color: teal
subboard "3 Frame to board" right of "2 Slash commands" color: purple
edge "1 Add frames" -> "2 Slash commands"
edge "2 Slash commands" -> "3 Frame to board"
edge "3 Frame to board" -> "1 Add frames" from: bottom to: bottom bend: -90 color: purple
frame "Features" right of "3 Frame to board" size: 580x180
sticky-note "Frames" in "Features" size: 180x60 color: blue
sticky-note "Turn into" in "Features" right of "Frames" size: 180x60 color: purple
edge "Turn into" -> "Frames"
```

```draw
class "FramesPlugin" in "3 Frame to board" methods: "+ turnable(through)"
edge "FramesPlugin" -> "Turn into"
```

- **Commits are read as a story**: a line, with a curve back to what one builds on. What each changed is inside it, pointing at the feature.
- **How features fit together is looked up another time**, so it has its own frame. All in one picture, it was a tangle.
- **At the wedding, one picture is right**: you need who sits where and who knows whom at once.

## Which page to open

Before you do one of these, read its page:

| you're about to | use | read |
|---|---|---|
| draw database tables, an API, code, or a status's life, or propose a change to them | `table`, `database`, `api`, `class`, `data-type`, `state` | [engineering.md](reference/engineering.md) |
| give several shapes the same fields, write a rule, limit what a frame accepts | a type: `schema:`, `is:`, `fieldValues:` | [types.md](reference/types.md) |
| work a value out, or check a number | `formulas:`, `rules:`, `canvas calculate` | [formulas.md](reference/formulas.md) |
| give arrows a type and values of their own | a relationship | [relationships.md](reference/relationships.md) |
| **change anything in a calendar file** (it has `calendar-day` or `meeting` shapes) | `time-slot:` | [calendars.md](reference/calendars.md): deleting or moving a shape there can delete a real event, so ask first |
| draw a Claude skill or a prompt | `skill`, `prompt-card` | [skills.md](reference/skills.md) |
| draw more than you can place yourself, or a whole codebase | a graph document | [canvas-digest](../canvas-digest/SKILL.md), [canvas-ingest](../canvas-ingest/SKILL.md) |
| draw a pull request's changes, or keep a board of GitHub work | | [canvas-pr](../canvas-pr/SKILL.md), [canvas-github](../canvas-github/SKILL.md) |

## Check the app

```bash
canvas status
canvas boards
```

- **Pass `--board <id>` on every command after this**, the id from `boards`. Without it a command goes to whichever board is in front, which changes when the user clicks.
- With no board open, or when the user wants a new one: `canvas new ~/Boards/Plans.canvasboard`.
- Exit 3 means the app wasn't reached: [language.md](reference/language.md#errors) has each reason.
- `canvas` is on your PATH once `canvas install` has run. In the Infinite Canvas repository it is `build/canvas`, which `./build.sh` makes.

## The loop

1. **See what's there.** `canvas query --board 2 '[title]'` lists every titled shape in the file. Those are the names you can place against, and the ones you'd change by accident. A query lists 100 rows unless you say `--limit 500`, so check `count`.
2. **Keep a way back.** `canvas checkpoint --board 2 "<what you were asked>"`, as each turn begins, and keep the id it answers. Told "not like that", `canvas rewind` to the id the *last* turn began with, and draw again ([redrawing.md](reference/redrawing.md#going-back)).
3. **Show where you're about to work**: `canvas highlight --board 2 Checkout --style pointer --say "Adding refunds here"`. On an empty board, do it once you've drawn.
4. **Write the script and dry-run it.** Fix it until the rows say what you meant, then run it without `--dry-run`.
5. **Look at it.** `canvas capture --board 2 /tmp/board.png --shape "Checkout"`, then open the picture. The rows say where things landed, not whether it reads well: look for text that's hard to read, arrows over shapes, and gaps that say nothing. Fix what you see.

```bash
canvas draw --board 2 --dry-run - <<'EOF'
sticky-note "Ingrid" size: 200x60
EOF
```

Always pass a script through a heredoc with a quoted delimiter, `<<'EOF'`, or the shell changes your titles and text.

What comes back, a row for each statement:

```json
{"warnings": [], "dryRun": true,
 "changes": [{"line": 1, "did": "created", "kind": "sticky-note", "title": "Ingrid", "at": [[560, 300], [200, 60]], "inView": true}]}
```

- **`did: created` where you meant a change** means the title didn't match one on the board.
- **`pushedPast`** means the shape had to move past others, so it isn't where you said. Move those too, or place it elsewhere.
- **`inView: false`** means it's outside the window. `--reveal` eases the view onto what was drawn.
- **`problems` and `warnings`** say what's wrong with what you drew, and with shapes it affected. Read them all. `--brief` leaves out the rows that need no look.

When a script fails nothing is drawn, and the error's `hint` is usually the line to write instead. Mistakes come back together in `errors`: fix them all in one pass. After `timed_out`, don't run it again; dry-run it to see what landed ([redrawing.md](reference/redrawing.md#after-a-timeout)).

## Placing

**A gap is a minimum among the shapes your script places. Shapes already on the board are walls: they don't move unless you restate them with a placement.**

```draw
sticky-note "Nora" above "Old friends" (gap: wide) left level with "Old friends" size: 200x60 color: pink
sticky-note "Theo" right of "Nora" size: 200x60 color: blue
sticky-note "Paolo" right of "Theo" size: 200x60 color: green
```

To seat Lucia between Theo and Paolo, move Paolo as well. `Lucia` alone would be pushed right past him:

```draw
sticky-note "Lucia" right of "Theo" size: 200x60 color: teal
sticky-note "Paolo" right of "Lucia"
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
- **Gaps** are `none`, `tight` (40), `normal` (80, the default), `wide` (160) or a number: `right of "A" (gap: tight)`. Use `wide` where an arrow has a label, or runs down into a note: the note's title sits in the gap. Below a table, an API or a class a shape lands at least 86 under it.
- **There are no coordinates.** To move a shape, give it another placement. It's worked out once: nothing follows A when A moves. To put one in another frame, place it against something there, or name it by its `#id`: its title with `in` makes a second one.

## Titles are names

- **Quote every title** in straight double quotes, and match it exactly: `"deploy"` for `"Deploy"` draws a second shape.
- **A title already in the file means that shape**, on whatever board it's on, and your statement changes it. Any other title makes a new one. So keep titles short and specific: "Notes" may be the user's.
- **Title everything you draw.** A later script has no other good way to name it.
- **A note's title is the pill above it, and names the thing.** That's often enough. `text:` is for a few words the name, its fields and its lines can't say.
- **Two shapes with one title are told apart by a path**: `"Cart" > "Checkout"` is the Checkout in the frame or subboard Cart.
- **The user's own shapes are often untitled.** Find one by its words, `sticky-note:not([title])[text*="launch"]`, and name it by the `id` in its row: `right of #<id>`.
- **`@[API]` in a `text:`, an arrow's too, `description:` or value mentions the shape called API**, as a live pill. A title nobody has is refused. To write the characters, `\\@[`.

## Shapes

```text
<kind> "<title>" { key: value | placement }      make a shape, or change the one with that title
edge "<a>" -> "<b>" { key: value }               connect two (also <- and <->)
delete "<title>"        delete edge "<a>" -> "<b>"
style <name> key: value …                         a set of attributes for this script, used as style: <name>
// a comment
```

- **Most things are a `sticky-note`.** Use a `frame` for a region that holds shapes, and a `subboard` for a thing with a board of its own inside it.
- Text is quoted (`\n` starts a line), `true` and `false` are bare, and `null` clears a value.
- **Give a card that's only a name a small size**, `size: 200x60`, or it's a big empty square. `size: 320x` lets a note be as tall as its text, but a new one is never under 200. With both, it still grows to fit.
- **`color:`** is `gray`, `red`, `orange`, `yellow`, `green`, `teal`, `blue`, `indigo`, `purple` or `pink`, or a quoted hex value. Give each color one meaning.
- **Never invent an attribute.** [kinds.md](reference/kinds.md) has each kind's attributes, sizes and channels; `canvas kinds` is the live answer.
- `locked:` and `private:` are the user's to set.

```draw-error
// reason: unknown_attribute
sticky-note "Nora" owner: "Ann"
```

### Frames and subboards

```draw
frame "Still to seat" below "Old friends" right level with "Old friends" size: 320x300
sticky-note "Ingrid" in "Still to seat" size: 200x60 color: pink
sticky-note "Joe" in "Still to seat" size: 200x60 color: yellow
frame "Still deciding" left of "Still to seat" top level with "Still to seat" size: 440x300 color: orange
sticky-note "A children's table?" in "Still deciding" size: 220x60 color: orange
sticky-note "Ingrid by Bridie?" in "Still deciding" size: 220x60 color: orange
subboard "For the caterer" right of "Old friends" size: 400x
```

- **`in "Still to seat"`** puts a shape in a frame, 40 from its edges, listed down unless you place it. Draw a frame and what goes in it in one script.
- **A frame doesn't grow**, so give it a `size:` with room: a note is 260 by 200 unless you say, and each needs its gap. One that's full is `no_room`. Nothing sits across its edge. What's in it moves with it.
- **`in "For the caterer"`** draws on the board inside a subboard, without opening it. Draw the subboard first, then what's in it in a run of its own: **a run draws on one board**. Deleting a subboard deletes everything on its board.
- **An `inbox`** is one column that grows, for what comes in faster than you can place it ([language.md](reference/language.md#inboxes)).

```draw
sticky-note "Plates" in "For the caterer" size: 320x120 color: gray formulas: {"coming": "count({:is-a('Guest')}[reply = 'yes'])", "allergies": "join({:is-a('Guest')}[contains(diet, 'allergy')].(title & ', ' & diet), '; ')"}
```

- **To line shapes up across frames**, place one against the shape in the other. It goes on past its gap until it's inside its own frame, level with that shape, and a warning says so.

### Arrows

```draw
edge "Nora" -> "Theo" from: right to: left
```

- **`text:`** is the arrow's label. `from:` and `to:` name the side it leaves and arrives on; `bend:` curves it.
- **Written again, an edge is updated**, never drawn twice. Two arrows between one pair need different `is:` or `channel:`.
- **A note and a frame share no channel**: write `channel: none` for a plain arrow. A shape and the frame it's in can't be joined.
- **Arrows don't route around shapes.** A warning names any that one runs over: place the shapes so it doesn't.

```draw-error
// reason: no_channel
edge "Nora" -> "Old friends"
```

### References

A reference stands for a shape that lives somewhere else. It says the name and the place, a click goes there, and an arrow to it is an arrow to the shape. It's how people get from board to board.

```draw
edge "Ingrid by Bridie?" -> "Bridie" via: reference
```

```draw
edge "Plates" -> "Frances"
```

```draw
reference below "For the caterer" words: "everyone who said yes" query: "[fieldValues.reply='yes']" all: true
```

- **Use one wherever somebody would have to remember, or go and look.** A question points at what raised it, a total at what it counts.
- **An arrow to another board, or far away on this one, draws one by itself** ([language.md](reference/language.md#through-a-reference)). `via: reference` asks for one close by, `via: none` for the line.
- **Words and a query** stand for whatever fits right now, however many. People read the words; ask the app for the query ([`--keep`](reference/query.md#a-query-to-keep)) and check what it found.

## Changing what's there

Restate a shape by its title. What you don't say stays, and with no placement it stays where it is.

```draw
sticky-note "Walter" fieldValues: {"diet": "vegetarian"}
sticky-note "A children's table?" title: "Children by the door?"
delete "Joe"
```

- **Write only the lines that change.** Running a whole script again puts back everything the user has moved.
- `title:` renames; other lines in that script still use the old title.
- To change a shape's kind, delete it and draw it again in one script, with its edges.
- `read_only` means the user locked it. Tell them rather than unlocking it.
- Coming back to a drawing after a while, ask what the user changed before you draw: [redrawing.md](reference/redrawing.md#knowing-what-the-person-changed).

## Reading the board

Ask in English. The app writes the query, runs it, and says both. It reads every board of the file and changes nothing.

```bash
canvas query --board 2 --ask "who at Old friends hasn't replied?"
```

- **Read `query` and the rows**: do they answer what was meant? `count` is how many, and 1 or 0 for a yes or no.
- **A row** has the shape's `id`, `kind`, `title`, `board`, `inside` (the frames and subboards it's in), `at` (`[[x, y], [width, height]]`) and `properties`. What a formula came to is in `computed`.

A query reads like a CSS selector. A space means inside, at any depth, and a word asks about arrows:

```query
/* matches: "Bridie", "Tom" */
"Nolan" sticky-note
```

```query
/* matches: "Frances", "Carmel" */
:edge-from("Bridie", arrow)
```

[query.md](reference/query.md) has the rest, with [a question for the app's model](reference/query.md#a-judgment-a-query-cant-make) about each of many shapes.

## Pointing something out

`canvas highlight` takes the user's view to a shape and marks it for a moment. It never moves the view while they type or drag, so you needn't ask or wait.

- **Where you're working**, as in [the loop](#the-loop): once for each place, not for each shape.
- **When they ask where something is, or your reply is about something on the board**: `canvas highlight --board 2 '"orders".total' --say "Worked out here"`, in the usual marker style.

The other styles, and `canvas capture`'s options, are in [showing.md](reference/showing.md).

## What will bite you

**Habits from other languages**, all refused:

```draw-error
// reason: syntax
sticky-note Walter right of "Nora"
edge "Nora" --> "Theo"
# Guests
```

- A bare or curly-quoted title, `note` or `box` for a kind, `link` or `-->` for an edge.
- `#` for a comment, `label:` for an arrow's `text:`, `x:` or `at:` for a place.

## The other pages

[language.md](reference/language.md) is the whole draw language, with every error and its fix, and [references.md](reference/references.md) what a reference does to what you read. They're long: search them (`grep -n no_room`). `canvas measure -` sizes a script without drawing it.

The language and its solver are modified from [reladraw](https://github.com/reladraw/reladraw) (Apache-2.0; see THIRD_PARTY_NOTICES.md). This language isn't called that.
