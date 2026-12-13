# PR #25: The engineering kit: database tables, their enums and databases, and REST APIs

Branch claude/software-engineering-diagram-plugin-03825f, opened 2026-11-10T10:15:14Z, merged 2026-12-13.

The sessions that built it aren't recorded here, so this PR is the record of them. Main has it as one squashed commit: each of its commits' messages is below, whole, with what it decided and turned down. The eval's fixes (PR #33, the commits after 59d15cd2) are by the session whose record is `2026-12-12-the-engineering-kit-database-tables-their-enums-and-database-bd6ba18f`.

## Description

The engineering kit sketches a system's data and its APIs on the canvas: database tables, their enums, the databases that hold them, and REST APIs. A table's columns, an enum's values and an API's endpoints are written a line each, as in a text file (`id uuid pk`, `POST /orders/{id}/refunds (NewRefund) → 201 Refund`). A key is an arrow from a column to the column it references. An endpoint writes or reads a table and calls other endpoints, and its body and responses are type notes. Pasted SQL and OpenAPI become these shapes, and agents draw and ask about all of it with `canvas draw` and `canvas query`. It's a kit (File ▸ Kits ▸ Engineering): a file can turn it off, and its shapes stay drawn, editable and checked.

It was built to the plan doc "Engineering kit" in eighteen landings, K1 to K18, then fourteen rounds of fixes, U1 to U14, from four UX walks of the app and the reviews of each landing. Each landing is a merge on this branch with its own commits under it, so `git log --first-parent` lists them. The branch is current with main (218388bc), whose reference mirrors are merged in.

Not in this kit: sequence diagrams, state machines, code cards and classes, GraphQL, gRPC, Mermaid, sample rows, schema linting, services, datastores, and links between the board and the code. Stickers, the example kit kept until a real one landed, is removed with its fixture.

## Try it in the app

- **A table.** Insert ▸ Engineering ▸ Table (or `/table`), name it, and write its columns a line each: `id uuid pk`, `email text unique`, `customer_id uuid → customers.id`. The `→` draws the key. ⌘↓ on a line opens the column's card: type, references, null, unique, primary key, default, on delete and on update.
- **SQL.** ⌘V a schema (`CREATE TABLE`, `CREATE TYPE … AS ENUM`, foreign keys): its tables and enums land laid out by their keys. Pasted again after a change, it joins onto the tables by name.
- **An API.** Insert ▸ Engineering ▸ API (or `/api`). The first line is its server (`api.shop.dev/v1 bearer`), then its endpoints; a path alone is a header that groups the endpoints under it. A body or response that names no type yet offers "New type", which makes its type note. ⌘V an OpenAPI document and the API and its types land together.
- **Connect.** Drag from an endpoint's dot to a table and pick writes or reads, or to another endpoint for calls. ⌘L does it from the keyboard, to a shape on any board.
- **Change and retire.** Change Method from an endpoint's chip, Deprecate Endpoint, New Version and Group by Prefix. Take Out Endpoint makes an endpoint stand on its own.
- **Rows as wholes.** Click a row of a selected table, then ⌥↑ ⌥↓ to move it, ⌫, ⌘X ⌘C ⌘V, or drag it, into another table too.
- **Big tables and APIs.** Fold Rows (⌃⌘↑) and Unfold Rows (⌃⌘↓). ⌘F finds rows, and a folded table shows the rows it hits. Sixty endpoints' arrows stay readable: a folded group's are drawn as one, and arrows sharing a path are drawn apart.
- **Across boards.** A key to a table on another board ends at a reference pill for the table, with the column named on the binding.
- **Agents.** `canvas query ':route("POST /orders/{id}/refunds")'`, `canvas query --ask "which endpoints write refunds?"`, and `canvas draw` with `columns:`, `values:`, `server:` and `endpoints:`. The canvas skill's `reference/engineering.md` covers it, in blocks SkillTests run.

## What's in it

**The kit**, `Sources/Engineering`: one product module in five parts (Model, Grammar, Tables, APIs, Readers), which nothing else imports.
- K1 tables, enums and databases at rest. K2 rows written as lines. K3 to K5 keys: drawn from a row's dot, drawn level with crow's feet and bars, and typed as `→`. K6 Paste SQL. K7 a row's card. K8 rows as items, moved and put on the pasteboard whole. K9 rows dragged. K10 keys across boards. K11 folds, and Find over rows.
- K12 APIs written as lines, with bodies as type notes. K13 Paste OpenAPI, through a YAML subset of the kit's own. K14 writes, reads and calls. K15 a row mentioned, and a row as the panel's subject. K16 changing and retiring an API. K17 sixty endpoints. K18 asking: `:route`, rows at a connection's ends, tests inside list attributes, and `--ask`'s `<tables>` and `<apis>`.

**What the platform got for it.** Each is a point any kind can opt into, and none names the kit.
- LineRows (new, platform): rows written a line each, for any kind: the grammar a role's lines are read and printed in, a row's card, folds, rows as wholes, and the bundles of the arrows at a shape's rows.
- The core: parts, a shape's rows by id, which an arrow's end and an edge can name (the arrow and the reference are at version 3, each with a migration and a fixture); making room below a shape that grows (`MakesRoomAsItGrows`); and view values.
- Selection: items inside a shape. Mentions: rows in the catalog and in mentions. Connections: one release list for every connection, and ⌘L across boards. Queries: `::part` and tests inside list attributes. Draw: puts by names, and a shape put beside a sibling slid into their container. Clipboard: readers that turn pasted text into a draw program, and Paste as Note (⌥⇧⌘V).
- A delete names what went along with it ("Delete Note and 2 Arrows"), ⇧↩ puts a shape of the selection's kind beside it, and a move keeps the arrows that would cross boards, through reference pills.

**Fixes, U1 to U14**: where shapes land, and keeping them in view; the room kept below what grows; keys' pills level with their rows and clear of other arrows; a level key's ends and marks between close tables; the zoomed-out look; what VoiceOver hears; reaching rows by keys, with the exact way back; and, last, two speed fixes, a benchmark's baseline, and a crash in main's code (below).

## Checks

- `./test.sh`, every executable run on this commit: 10,165 passed and 1 failed, in 67. The one is LanguageModelsTests' "at most as many calls run at once as there are turns…", which timed out waiting for a cancelled run of a fake Claude Code to make way; run alone it failed once in three. It fails the same way on main (218388bc), at the same line, once in six runs alone, and this branch changes neither LanguageModels nor that test or its support.
- End to end: nine waves driving this worktree's app on its own socket, by presses and `canvas` commands; every expectation held.
- `./build.sh bench`: every benchmark this branch adds passes. Seven others miss their budget on this machine and miss it on main too, by as much or more: undoing the deletion of all 10,000 shapes, deleting a subboard of 10,000, the root crumb's menu, the query command's main-thread time, field checks, the command bar's keystroke, and relation pick (at its 2 ms line).
- Budgets moved, each with its reason beside it: `undoTenthDeletion` (new, 20 ms), `keyedTableRelay` 10 → 15 ms, `levelArrowsSlack` 1.3 → 2.

## A crash in main's code, fixed here

A reference pill's query could come back after its board's editor had gone and read it, and the process aborted. In the app that takes closing a window while a query is out; the test suite hit it twice. It's guarded the way the issue walk guards the same race, and ClosingTests let the editor go in the crash's own window.

## Open for the owner

1. Hovering an API lights every line it starts in the hover's green, which is also the reads color, so writes and calls look like reads. Light each line in its relation's color, as hovering one row does, or change the hover's green everywhere?
2. Deleting one endpoint deletes an arrow that reaches it from another board, while deleting the whole API keeps that arrow and dashes its pill. Which should both do?

## Known limits

- With 24-point rows, a later parted line can run under a pill.
- A script's `gap: 60` beats the room a table keeps below itself.
- A mention written out by hand is measured by its stored label.
- One U14 fix's speed cost isn't measured.
- One case from the tables walk (tables-11) needs a person at the screen.
- Many plain arrows between the same two shapes, bound as wholes, bow apart, more the more there are.
- The "listing the unnamed" timing fails on this machine, on main too.

This session's record goes in `history/sessions/` when it lands on main, named by a `Session:` trailer on the commit.

🤖 Generated with [Claude Code](https://claude.com/claude-code)


## Commits

Oldest first.

### 4cc01c35 A delete names what went along with it ("Delete Note and 2 Arrows"), a kind can take the shapes bound to it, and ⇧↩ puts a shape of the selection's kind beside it

2026-11-07

Why: the engineering kit's tables, APIs and databases have arrows bound to them and to their rows, and the owner wants deleting one to take its arrows, cutting it to take them too, and Undo to say what comes back; and wants ⇧↩ to make a table beside a table, not only a note beside anything. Both are the core's and any kind's, so they land first, ahead of the kit, with fixtures standing in for it.

What: `TakesBoundShapes`, a capability with nothing to implement. In the delete's cascade (after the willDelete handlers, before letting go) the shapes bound to a deleted shape of such a kind are deleted too, nested so their handlers run, but a read-only one, which lets go where it is drawn as it does for any kind and shakes nothing. Copying such shapes takes along what is bound only to shapes copied (`ShapeContext.takenAlong(by:)`, the rule a move across boards already has for what rides along), through `gather`, so copy, duplicate, ⌥-drag and cut keep the link between two copied ledgers, selected or not. No shipped kind adopts it yet; CanvasTesting's `Ledger` does, with the existing `Link`. Arrows depart from tldraw here for a taking kind only (arrows.md).

`Transaction.deletedAlong` counts, by kind and on any board, what a delete deleted beyond what it was asked (a handler's, or this cascade's; not what a deleted subboard's board holds), and `Transaction.stepName` lets a body name its step once it sees what it did, which `transact` passes on in place of its own name (a group's name still wins). Selection's `DeleteSteps` composes the name from the registry's kind labels with a plural s: "Delete Note and 2 Arrows", "Delete 2 Tables and 5 Arrows", plain "Delete" when nothing went along. App-wide, so a relationship type's delete now says "Delete Note and 2 Arrows" (the one test that pinned "Delete"). Cut says the same with "Cut".

Insert beside: `editor.insert(_ placement:, named:, beside:)` is the one insertion spot and returns the new shape's id, which a tool's insert calls. `.insertBeside`, the core's, first in Insert and run when idle, makes the placing tool of the selected shapes' one kind (`editor.toolBeside`), else the tool a plugin claimed with `registrar.insertsBesideByDefault` (one claim); its item is titled for what it makes ("New Subboard Beside", "New Note" with nothing selected). Keyboard binds ⇧↩ to it as it binds ⌘Z, and StickyNotes swaps its own binding for the claim with its Note tool, so nothing selected, an arrow or mixed kinds still make a note; inside a note's words ⇧↩ is the editor's, unchanged.

Decided: counted names for every delete rather than only the kit's kinds (the plan's decision 9); a tool of a kit that is off in the file is not picked, so its kind gets the claim's tool; the core's item makes Insert show in every file, so the kit tests that expected Insert hidden whole now expect its kit submenu hidden and New Shape Beside kept. Rejected: a taking rule for every shape (changes every note's delete), arrows bound to rows only (two rules in one kit).

### a9044757 A cut names only what left the board, and the topic files stop calling ⇧↩ Insert › Note

2026-11-07

A locked shape cut with the shapes around it stays, letting go, so "Cut 2 Ledgers and Link" was a name for a step that took no link: the cut now counts a shape asked for or taken along by the copy only once the delete has removed it, as Delete already does. Keyboard, keyboard navigation and selection still said ⇧↩ was StickyNotes' Insert › Note; it is the core's New (kind) Beside now, a note only for a selection no tool places a kind for.

### 7d776845 ⌘L on one shape lists every shape of the file it can be connected to, on any board, with where each is and Itself last; a pick on another board is reached through a reference pill beside the shape, made or reused, in the same Connect step

2026-11-07

Why: the owner wants one list across the file for naming a shape (Mentions' catalog) and one place that decides how a far end is reached. ⌘L on one shape was a loop at once; it now opens a line under the shape (a CanvasCard holding a field and a caret list) and Itself, last, is that loop. Two shapes still Connect.

The far half of Types' relate (FarVerdicts and the block that reuses or lands a pill) moved into Draw beside StandInRoute as placePill, so a relationship row, a new relationship type and a connect pick reach another board the same way; Types' tests are unchanged. One writer in Connections, editor.connect(from:to:plan:fulfil:), makes the arrow and runs the ConnectionMade hooks in one undo group named by the plan; a person's pick may make a private far shape public in its step, said on its line, as RelationPicker does; a script never does. ConnectPicks, keyed by the source's kind and at most one a kind, lets a kind say which picks it admits and what a pick means (step name, ends, a write first); nothing ships one yet.

⌘L runs between presses so it reaches a note being edited (it ends editing, committed, then opens), which needs a menu bar item for the key to reach text: Insert gets Connect in a section of its own. A word that finds nothing leaves the list empty rather than Itself alone, so a stray Return makes no loop.

### e849c654 Say ⌘L's picker, its writer and where a far end is reached in the topic files and the guide, and hold the picker's keystroke to a budget

2026-11-07

The picker's keys are the exception lists that complete typed text already are; its budget is the first measured (5.0 ms for the slowest keystroke at 10,000 shapes, the one letter that matches most of the board) so it is set to 8.

### eafecca7 Hold PortsTests' registry report to Connect's menu section

2026-11-07

### 02608a07 Say in relationships.md that farVerdict(of:) is Draw's now, where the landing moved it, so the topic file does not send a reader to FarNotes for it

2026-11-07

### eced976a Merge branch 'eng/a1' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

# Conflicts:
#	.claude/rules/keyboard.md
#	Tests/CompositionTests/BoardDocumentTests.swift
#	Tests/CompositionTests/KitsShippedTests.swift
#	Tests/CompositionTests/main.swift

### 79586661 Paste readers give a draw program Draw puts down by names, and ⌥⇧⌘V turns any text into a note beside the selection

2026-11-07

The engineering kit needs a pasted block (a note now, SQL and tables later) to land as draw lands shapes, finding the shapes a file already has by kind and title instead of duplicating them, and as a person's step rather than an agent's. Kits had already put the one paste-reader point in Clipboard, so it is extended in place: a reader has a role (recognizing for ⌘V, ⇧⌘V and the context menu, plain for ⌥⇧⌘V) and gives shapes or a DrawPut that Draw.put puts down. Files come before text; each pasteboard change is read once.

Review fixes on the build: the cached app-shapes branch re-read the pasteboard's data on every menu validation just to test it was there (now remembered with the change count); the pins the new command and reader move (the guide's registry report, the shipped pins, the Edit menu's items, the Keyboard Shortcuts window's row) and a shipped test of ⌥⇧⌘V in the app's window (one note beside the selection, one Undo, Redo exact, `@[` no mention, the menu item) were missing. A test that sets a pasteboard string without clearContents does not change its change count, so the shipped test clears first, as other apps do.

### d5d87139 Merge branch 'eng/a3' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

# Conflicts:
#	.claude/rules/keyboard.md
#	.claude/rules/kits.md
#	Sources/Clipboard/ClipboardState.swift
#	Tests/ClipboardTests/main.swift
#	Tests/CompositionTests/ShippedTests.swift
#	Tests/CompositionTests/main.swift
#	docs/plugin-system.md

### 52f449a3 A move keeps the arrows that would cross boards: an arrow goes where its start goes, through reference pills

2026-11-07

The kit's keys, writes and calls are arrows between shapes that live on different boards once a table or an API is moved, and today a move onto another board lets go of every end bound across the edge, as tldraw's does (it leaves such an arrow on its page, unbound). The owner's decision 13: an arrow goes where its start goes. If the start moves, the arrow moves with it and ends at a reference pill for the shape that stays, put down right of the start where it lands; if the end moves, the arrow stays and ends at a pill for the shape that moved, right of its start. A pill for the same shape already on the board the arrow ends up on is reused (in the start's container), and so is the shape itself where it is there (an end that was a pill for a shape on the destination goes straight to the shape, which is what a related note moved to the board of the note it is related to now keeps: the arrow, no warning, its row). A read-only arrow, and an end no pill may stand for, let go as before: a move never makes a shape public.

It is Draw's `CrossingArrows`, planned from the editor and written in Block.commit's one Move transaction (the pills in before the move, so an arrow bound only to shapes that move rides by the core's own carry rule, and a stand-in that only carries an arrow across, then re-pointed and deleted, where the destination had its pill or shape already): no core change, since remappingReferences re-points an end and keeps its anchor. Draw's piece because Clipboard's cut and paste will want the same; Moving only passes the label (Mentions', as ⌘L's pick does) and the movers. Placing against a box that is not on the board yet (the start, where it is going) is `landing(of:at:against:in:avoiding:)`, the pill's stack past the last one planned beside the same start. Rejected: pointing the arrow straight at the destination's pill or shape and asking the move to carry it; a kind lets go of a bound shape it cannot find on the board it is released on (the fixture link does), so the stand-in is what keeps every binding on one board at every moment.

100 notes with 100 crossing arrows cost 37 ms over a board of 10,000 (23 at 1,000) against 9 (5) with none among them, some 0.3 ms a pill, held at 50. The relationship test that pinned the old state ("with no handler for the move yet") says what now happens: the arrow goes with the note and ends at the other note, bound.

### 0a41ec84 Keep each board's planned pills apart, widen the move budget for a busy machine, and pin a closed shape on the destination

2026-11-07

Review of "Moves keep their arrows". Pills planned for the destination and for the
origin were held clear of each other as if they sat on one board, so a pill beside a
start that stays could be pushed by where a pill for another board would land; each
board now avoids only its own planned pills. The 50 ms budget for 100 crossing arrows
had no room: the same move took 46 to 56 ms with the machine's cores busy (36 quiet),
so it is 80 and says why. A new test holds that a closed shape already on the
destination is reached straight, with no pill made or left, and Undo exact.

Looked for and not real: an arrow a frame holds and carries with it. A connector has no
box, so it can't be in a container and is never among the shapes a move carries; only
the start decides where it goes.

### af941186 The engineering kit's first landing: tables, enums and databases at rest, named in their pills, and Stickers gone

2026-11-07

Why: the owner wants database tables drawn the way the design draws them, as the first real kit, and Kits planned for the example kit to go when one landed. This puts down the kinds complete at version 0, so the rows, keys and folds that come next change no encoding; the core learns what a part of a shape is, so those landings have one source of rows.

What: Canvas gains PartID, PartAddress, PartName and PartedShape (a kind's rows from its record) and ShapeGeometry.parts (where each row is, kept with the geometry). The product module Engineering (parts Model, Grammar, Tables) joins EngineeringKit and ships table, enum-type and database: a table's width stored, its height laid out from its columns; an enum-typed column bound by a TypeRef, its pill in Palette's purple on the paper; a database a region holding shapes, as a frame is. Titles gains a title field over the pill, so a table put down by its tool, Insert or ⇧↩ is named as it lands within Add Table and renamed later as Rename Table, and title bars zoomed out for kinds that ask. /table, /database and Create Database; a selection command may name its step. Draw's value writers may take text, and the kit's columns: and values: read lines in its grammars, merged by name.

Decided: props keep the core's frame and use only its width, since every box kind has one; the digest tool's own rank words (rows, columns) are exempt from the render layer's names check rather than renaming the table's columns. Rejected: an editing frame of the pill alone (K2's rows need the same host over the paper).

### 42edae73 Say the engineering kit in the skill, the topic files and the guide, test the title field in Titles, and show a new table's placeholder while its name is empty

2026-11-07

Why: agents learn the kit's words from the canvas skill, and the next landings build on the title field and the parts, so each is said where its subsystem's readers look, and held by tests of its own module rather than only the kit's.

What: the canvas skill gains reference/engineering.md (a table with its columns, joined by name; an enum and a column bound to it; tables in a database; queries over them), whose blocks SkillTests run, a paragraph and a link in SKILL.md, and words for database tables in its description, traded for others to stay under 1,024. A new topic file, engineering.md, with its paths and a line in CLAUDE.md's map; titles.md (the title field, title bars), plugins-and-kinds.md (PartedShape), kits.md (Stickers gone, Engineering shipped), slash-commands.md (a step for a command that runs at once), command-line.md (writers that take text), adornments.md (a chip drawn for a field) and digest.md (the tool's own rank words) say what changed; the guide's Kits section names the kit and shows PartedShape. TitlesTests hold the field and the bars on a fixture kind; CompositionTests hold T1's first minute on a new board's window and the draw words as shipped.

The field, while empty, shows the pill's dimmed placeholder after the caret ("Table"), so it covers the pill under it exactly and nothing moves as typing starts; T1 draws the glyph and caret alone, and the pill's text is made at a commit, not as editing begins, so hiding it would need Adornments to relabel on editing. A column's type that names an enum now is bound even where it named none before. The query benchmark's list with no container leaves out the kit too, since a database holds shapes.

### 24471d1d Hold a column's enum to the rename a copy gives it, and its words plain once the enum is gone

2026-11-07

Why: a TypeRef is a name, not a binding, as a reference's target is, so a copy of a table with its enum names the enum's copy and a table copied alone or outliving its enum keeps its words; nothing held that yet.

### 65f58e38 Hold K1's tables to the cases a review turned up: a clip with no bounds, the title field's own press, the palette's floors, and a starter, a redo and a database round a short box

2026-11-07

Why: the review of the first landing found the build right on the cases it tried and unproven on a few it did not. A table's visible rows came from the clip's bounds through an Int conversion, which traps on a rect with no bounds (CGRect.infinite), so the rows are clamped as doubles first. The title field handed its text view the press in its superview's coordinates where its own were meant (the two agree only while the field sits at the host's origin), so it goes by the field's own. Decided 25 (the marks and pills pass the contrast floors) had no test holding the wiring: the types' grey, the key's gold, the enum pill's text on its wash and its title pill on the purple on both canvases are now held to Palette's floors. Three behaviors the plan states were only implied by tests: a table drawn with no columns: has the starter's id uuid pk; undo and redo of a placed and named table put the same table back, named and not editing; and /database goes round a table as it is laid out, whatever height its box stores.

### 5f14f03c Merge branch 'eng/k1' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

### c30a4385 Write a table's columns and an enum's values a line each: LineRows, the caret list's lift, and the core's row lifecycle

2026-11-07

Why: K2 of the engineering kit. The owner wants a table written the way a person writes one, a line a column, Return for the next, each change one step that says what it was. The rows are the kit's values, printed as a line only while the caret is in one, so a rename that names a row follows on its own.

What: LineRows (platform, parts Field and Session): one line field moved to the row with the caret, a grammar a role (read, print, offers, pasted lines, substitutions, spoken), the session's stops (title, rows, one waiting line) and keys, a row committed as the caret leaves it as the kind names it. TextEditing gets DetailPanel's completions as CaretCompletions, Return that picks only actions, and stroked and dashed highlights. Canvas gets removeParts, moveParts and the partsMoved point, held over CanvasTesting's musters and straps. The table and the enum adopt lineRows.

### b8ac7549 Hold K2's lines by the keys and the frames, give a row's line the board's Undo, and say it in the topic files and the guide

2026-11-07

Why: the frames are the spec. T2's lists after `total_cents in` and after a type, its pasted ten lines and ⌥↑ ⌥↑, T4's enum renamed and added to, and T7 by keys alone each hold the line field and the session; the three keys that mean something new in a line are named exceptions with their reasons.

Decided: a line's list isn't open over a word typed whole, so ↑ ↓ go on to the rows as T4's `uuid` retyped `int`, then ↓, shows, while a list over part of a word keeps every caret list's arrows. Edit ▸ Undo is the board's while a row's line or a title's field has nothing of its own to undo (Canvas's UndoesBoardWhenEmpty, which the window asks), so ⌘Z after a commit takes it back and its title says the step; every other text's Undo stays its own. The no-loss law is a round trip (what's read prints back as the same row, unread words in order), since the column grammar prints `text?` as `text null` by K1's design. A keystroke's budget is set from its first release run, 0.31 ms at 10,000 shapes.

### 6bc2697e Give the waiting line room only while it has the caret, as the frames draw a table being typed in, and keep a long line's caret in its clip

2026-11-07

Why: T2's pasted block and moved row and T4's retyped type show a table at its own height while a row has the caret; the empty line takes room only once the caret is on it (Return, ↓ past the last row, a table just made). A line longer than its row slid twice as far as it needed to, hiding its start; the caret now stays at the clip's edge.

### f9ed4a29 Pin the registry report with LineRows' plugin and the kinds written as lines

2026-11-07

Why: the report is the runtime half of the graph; it now says LineRows' service, outline and key hints, the kit's KitNames service, and each kind's `line rows (columns)`, `line rows (values)`.

### 0c53c072 Name a block pasted over an emptied row for the block, keep a refused Return's draft, and pin Undo and Redo through a line

2026-11-07

A block pasted onto a row emptied with ⌘⌫ wrote the row's delete first, so
the step read "Delete Column" instead of "Paste Columns" and Undo's title
misnamed what a person did. The block goes first now and the emptied row after
it, the same rows and one step, named for the block.

Return on a row whose commit was refused (the shape locked meanwhile) went on
to the waiting line and left the draft behind; it stays where it is, the shape
shaking, as the waiting line's Return already did.

Edit > Undo and Redo through a line had no test of what they write back:
the shipped walk now takes the Add Column back and puts it again, and takes a
rename back and forward without the line's teardown writing the shown text
again. Package.swift's LineRows parts get their comment above them instead of
between Engineering's comment and Engineering's parts.

### 5007e81a Merge branch 'refs/heads/eng/k2' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

### df278862 Slide a shape placed beside a sibling in a container into it, instead of refusing the script

2026-11-07

Why: the e2e run of the kit's first tables found `canvas draw` refusing `no_room` whenever a shape placed against a sibling in a frame or a database would cross the container's 40-unit inset on the axis its placement leaves free (n2 `right of` a shorter n1, centered on n1's middle, starts above the inset), though the container had plenty of room. Tables of different heights side by side hit it all the time, and K6's SQL paste will place against siblings the same way.

The lone direction's centering across is an exact distance from its target, so keepInside now holds it from the one side only when the shape crosses: it drops the half of the centering on the side it crosses, and the container's edge, the gap in, becomes the other bound. The shape keeps its side of the target (its direction's axis is untouched), rides the target if that moves, and a warning says it was slid (LayoutSolution.slides; the row reports no push). Rejected: moving the shape after the solve, which would leave shapes aligned or placed against it behind; and widening the rule to alignments and pending region centerings, whose positions the script wrote. It stays no_room when the shape can't fit the container on that axis at all, when the axis is the direction's own, and when something else holds the axis (a half already relaxed, an alignment). Scripts that were not refused solve byte for byte as before, since the slide runs only where the check used to throw.

### 385540ae Test that a slid shape which lands on a sibling still ends inside the pen and off the sibling

2026-11-07

The scope names that case (a slide that would overlap a sibling is handled as before); the builder's test of it asserted only the slide's warning, so a regression that let the slid shape sit on its sibling would have passed. This one checks the final rects.

### 1f979a9d Merge branch 'refs/heads/eng/d1' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

# Conflicts:
#	.claude/rules/engineering.md

### adfc0013 Bind an arrow's end to a row: a key is an arrow on the foreign-key channel, drawn from a row's dot to another row

2026-11-07

The engineering kit's keys are arrows bound to rows, so the core's parts now reach the connector. An arrow's binding names
a part (arrow v3, one migration that rewrites nothing), its end drawn at the row's side facing the other end, unclipped;
edges carry each end's part, boxed; ports may be on a kind's parts, a dot at each end of the hovered row; the core lights a
hinted part; a table's columns take foreign-key both ways, the kit's channel kinds open to every channel don't take; the
key index reads the edges for the link mark; the kit's kinds take their bound arrows; draw names a row "orders".id in
edges and delete.

### d7ec87d4 Hold row ends, row ports, edge parts, the key index and row names to tests

2026-11-07

### b365655a Hold keys as shipped: rows by name in draw, T5's deletes and their Undo titles, copies keeping keys, and count one key in a row's delete step

2026-11-07

### b05f9893 Hold T3's key drawn by the pointer through the app's canvas view

2026-11-07

### ffab7aff Say row ends, ports on rows, edges at parts, keys and row names in the topic files, the guide and the canvas skill

2026-11-07

### a9cc2a66 Hold keys to budgets: a pan over 100 keys, a pointer over a 200-row table, and a table deleted with its keys

2026-11-07

Each never measured before keys, set from a release run on 2026-11-07: 9.1 ms a pan's frame at 10,000 shapes (a frame's
budget), 1.2 ms a row's hover (4), 6.7 ms the delete (20).

### b04b406e Pin the registry report, the edge types and the arrow's version for keys, and write the nested files again at arrow 3

2026-11-07

The nested files from before (arrow 2) become the files from before an end could be bound to a row; new fixtures are
today's, as each kind version before added its own. The ports report line says a kind's ports on its rows.

### d6e671a6 Band the row a key is drawn from, list a table's row channels in canvas kinds, and name the line that deletes a row an edge names

2026-11-07

T3's second frame shows payment_id banded while its dots show and while the key is dragged from it; only the target row
was lit, so the drag's start had no mark on the table. The port overlay now bands the host's row and the connection's
start row in the accent (fill only: the stroke stays the target's, the core's hinted part).

`canvas kinds table` said "edges: none" while a table's columns take foreign-key, which sends an agent away from keys.
Draw's edging gains `rows` (defaulted to none, so the test fixtures' edgings are untouched), PortEdges answers it from the
port table's part entries, and the answer carries `rows` beside `edges`; the kinds page and the digest tool's answer are
written again from it. A separate member rather than a "rows" side, so `from:`/`to:` sides stay four.

Deletes are read before edges, so an edge naming a row a later line deletes was told the row "is deleted above"; it now
names the line. EdgeParts is pinned at one word, as its doc and the topic file claim; KeyIndex.target's doc said it
returned a name, and returns the row's address.

### eff05acd Close the connect picker's holes: a second ⌘L, a commit under the highlight, a deleted source

2026-11-07

A second review of the picker found that ⌘L pressed in its own field opened a second picker whose teardown shut the new card and left a field with the keyboard and no card behind it, that every commit moved the highlight back to the first line so a Return could connect the wrong shape, that a deleted source left it open, and that a plan's prepare could change the arrow's ends without the stand-in kinds or the far pill following.

Decided: ⌘L in the open picker for its own shape does nothing (the field keeps the keyboard and its words; a Return in a modal list is not a toggle), and for another shape takes the open one down first; each close callback acts only for its own field; the card is about its shape so the core closes it when a commit deletes it; a relist after a commit keeps the highlight on the same shape while it is listed. The far end of a pick through a pill stays the pick's, and a plan that changes it refuses the pick; a changed near end is read again for what it stands for. Two shapes called alike on the board shown now say its name as their place, as the frame showed. ⌘L in a note's words ends the edit only for a shape the picker can open on. ⌘L's picker is modal like the command bar, so it gets its own Tab exception instead of the completing lists' row. Itself stays absent when a typed word finds nothing (a Return there should not make a loop), now said in the guide.

Rejected: keeping the first-line highlight on commit (the pick would not be the one shown); making ⌘L toggle the picker closed (a second meaning for one key).

The keystroke after a commit is reported beside the budget, about 10 ms at 10,000 shapes; the 107 ms first open the notes cited did not reproduce (60 ms).

### f6e94f1c Keep a moved shape's pills out of the verdict on where it lands, and put the ones that stay down after the movers have gone

2026-11-07

A review of the moves that keep their arrows found three ways a pill could undo the move it was made for. A pill for an arrow that stays was put down on the origin while the shapes were still there, so a frame that was moving could take it along (the arrow then let go anyway); the pills made for the destination were settled in one group with the moved shapes, so enough of them flipped the verdict on which frame the shapes belong in and refused a drop into a narrow frame; and planning read every container of a crowded destination once an arrow.

Decided: the staying pills are settled in `finish`, right after the move, against the origin as it is left; the shapes are settled alone and the new pills after them on their own; the destination's containers are read once and the container a start lands in once a start. A pill's width is not refit for the place its shape has after the move: the paths the pill is fitted from are the committed document's, stale inside the transaction, and the place line folds to the width it has; the same holds for any pill whose shape moves by other means, so it is left, said in moving.md.

Placing these pills through `placePill` was rejected for now (it reads the board shown and a start on it; a move's pills are for a board the shapes have not reached yet), and said so in moving.md and the guide, with the guide's moving section brought in line with the commit's new order. Tests: a corral that moves where the relay would land, six arrows into a narrow corral, /move-near, a private moving end, a relay refused by a frozen frame, a drop from an unshown board with the end moving, and a relay in another corral not reused. A move onto a board as crowded as the origin is measured and held to 160 ms (78 at 10,000 shapes).

### 83854d8c Make a paste that cannot land say so, name a title once in a put, and bound what Paste as Note makes a note of

2026-11-07

A second review of paste readers found that a put refused by a locked frame was silent (no shake, no word, where a shape paste shakes its container and Insert shakes its shape), that a title written twice in one put made two shapes, or restated one twice and refused the whole paste, that a locked match given values refused it too, that a put which only restated shapes on other boards looked like a dead key, and that the plain reader would make a note of up to 2 MB of text and read every copied file in full on the main thread whenever a menu asked.

Decided: a refused put shakes the shapes it was beside and announces what draw said; a title is one shape for the whole put (a later statement's values join the first's, the first keeping a key both write); a match that cannot be changed is no match for a statement that writes values, so a new shape is made and the put is still never refused; a put that only changed other boards says "Pasted into shapes on other boards". A file's text is read when a reader first asks for it, and Paste asks no recognizing reader's content when none is installed. Paste as Note is dim past 50,000 bytes rather than cutting the text: a log or a dump is not a note, and a cut would change what the person copied silently.

Rejected: dropping a read-only holder so the block lands outside a locked frame (Insert's spot would still put it over the frame, and Insert shakes there too, so the two refuse alike); a fixed cap of characters that counts every byte of a 2 MB paste.

The map and the guide now say that Clipboard is the one thing you do that a plugin imports, and the guide's Undo bullet names the readers' steps. Tests: a title twice, a locked match, the container tier of nearest, a put beside a shape in a locked frame, `@[` that names a shape and one that names none, a file, blank text, a binary file and too much text; the test plugin lists share one pasteboard.

### 4931ccfd Let a cut leave the arrows it took along to the delete, name a corral's contents, and bring ⇧↩'s shape into view

2026-11-07

A second review of the counted deletes and ⇧↩ beside found that Cut asked the core to delete the arrows its copy took along as if the person had selected them, so tables that could not be cut lost the link between them while staying put, and a locked link was refused and shook a shape nobody selected; that a right-click menu's Delete and Cut lost the counted name because the item named its own step over the command's; that a cut of a frame did not count what the frame held; and that ⇧↩ made its shape wherever there was room, which at the view's edge is outside the view, with the caret in it.

Decided: a cut deletes what it copied whole less the arrows taken along, and the core's deletion takes the ones bound to shapes that really go, as Delete does, so the two agree and the step counts them; what a container held that left with it is counted too; a command item runs its command and the step is named as the command names it (as its key does) rather than as the item's title; Selection's `didPlace` brings what was placed into view when no press is held (a shape placed under the pointer is in view already, and the camera stays still while a press lasts). The paste of a cut still brings back a link of its own beside a locked link that stayed, as it does for a locked shape that stays, now pinned.

Rejected: letting a group's name lose to a transaction's step name everywhere (the approved design says the group wins); an opt-out flag on commands for the context menu (every command's key already names its step this way).

The guide's reference table and clipboard section now say that a taking kind's delete and cut take what is bound to it, and three comments that still called ⇧↩ Insert › Note say New Shape Beside.

### a4295247 Hold a slide to the bounds that can carry it, test the slide where it was only assumed, and say it reaches Placing

2026-11-07

A second review of Draw's slide into a container found that its tests did not build the cases they were named for (the sibling a slid shape is separated from never met it; the second asserted only that some warning mentioned the shape), that the solver had no test of its own, that the canvas skill's warnings list did not know the new warning, and that the slide lives in the shared solver, so Placing's callers (Insert, ⇧↩ beside, the table of contents' drops, Types' landings) change too, which nothing said.

Decided, for the last: wanted. A tall box beside a shape at a frame's top inset used to have that side passed over for a no_room it did not deserve; it now lands right of the shape, slid down, which is where draw puts it. placing.md, the skill and a PlacingTests case say so. A slide is also tried before it is kept: the bounds with the slide's edge are solved once, and if something else contradicts them (a list held across the page) the edge is taken back and the refusal that names the container is the one given, as before; the slide's edge is quoted in a no_room it does end up in. A draw of the same script again is `unchanged` at the same place. Two shapes of different widths below one sibling slide as a list (the wider in at the inset, the other under it).

Not done: sliding a lone direction against several shapes that move apart (settled as region alignments, not the centering the slide gives up); said in the skill and command-line.md, so an agent is not told it will.

### 62b7b6db Pin what the connect picker closes with, announces and refuses where no test looked

2026-11-07

The picker's review left holes in what its tests say: why it closed last was never set when the keyboard's hand-back closed it first, the step a pick makes was not heard in a test, a kind's second plan for one kind was not shown to refuse the registry, ⌘L on a shape with nothing to pick (an arrow) was not shown to shake with no picker and no step, and ⌘L's place in the Keyboard Shortcuts window, which moved when the key gained Insert's Connect, had no assertion.

`lastClosing` is now set whichever way the card went down, so the picker's own closings read `.asked`. The ⌘L-while-the-picker-is-open case, the commit under the highlight, the deleted source and the far-pick refusals are the previous commit's.

### 1d2000b7 Merge branch 'refs/heads/eng/r1p' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

### 9b748958 Join a table's columns written as JSON over the column of their name, refuse an enum's name two enums answer to, and keep every word a column's line says

2026-11-07

A statement that names only what it changes is how draw's writers work, but
columns: given as JSON items decoded each item whole, so restating
[{"name":"email"}] wiped the column's type and unique, an onDelete it gave was
dropped by the join, and an id it gave was never looked at, so two rows could
share a part's id. The items are kept as written now and read over the held
column of their name: what an item leaves out stays, a null puts a member back
to its default, an onDelete or onUpdate it gives is the column's, and a new
row whose id another has is given its own (the same for an enum's values).
The lines path writes every member a line says, default null among them, so a
restated line still clears the default it doesn't say.

A column's type that two enums are called was left as words with no word to
the script, since try? swallowed the lookup's refusal along with not-found; it's
refused as any ambiguous name is. A type of SQL's own, or a table's title,
stays words as before.

The column grammar lost words in two ways: a quote inside a word opened a
quoted run that swallowed the rest of the line (customer's_id uuid pk read as
one name and lost pk; an unclosed parenthesis did the same), and a second
default, null, unique or pk replaced the first or was folded away, so printing
gave back less than was read. A quote opens a run only where a word starts
(or inside parentheses), one never closed is a letter, and a word the grammar
reads once is kept with the unread words when said again. Both go in the
round-trip corpus.

DrawValueWriterTests gets the cases Draw's text-taking writers had none of: a
writer that describes its text is handed a quoted string and kinds shows the
words, one that doesn't still refuses a quoted string, JSON still works, and a
blank description is a registry error.

### 192bcd72 Give the tables' zoomed-out look the tests, the budget and the places a review found it without

2026-11-07

A column whose enum is deleted showed a plain grey type at full size but a
purple pill bar zoomed out: the skeleton asked only whether the type had a
shape, where the full look asks whether that shape is still an enum of the file.
Both ask the same now.

Zoomed out is where a board of tables costs the most, and none of it was held:
10,000 tables with some 4,000 in view at 6% took 20 ms a frame, each table's
bars for rows a fraction of a pixel tall, which the paper says as well. Under 2
view points a row (TableStyle.skeletonLeastRow) a table and an enum draw their
paper and the title's bar and no bar a row: 10 ms at 6% and 8 fitted, and
TableBenchmarks holds that to a frame's 16 (never measured before, so what a
release build did on a quiet machine). At 10% a row is 2.4 points and keeps its
bars. A row's bars at 30% are E8's and unchanged.

Create Database sat wherever plugin order left it (below Cut, Copy and
Duplicate) while Create Frame is after Transform's group; the plan puts the two
together, so DatabaseMenuGroup is ordered after TransformMenuGroup, Engineering
imports Transform for it, and a shipped test holds Create Frame, then Create
Database, before Cut. The canvas skill and containers.md said only a subboard
and a frame hold shapes; a database is a ShapeContaining kind, and canvas kinds
and the cannot_contain hint already said so. build.md's imports for Titles,
the doc of /table (it is edited as it lands, not 'not edited'), and the guide's
row for DrawValueWriters get the same attention.

Tests the first review found missing: the Database tool's click (640 x 400,
Add Database), ⇧↩ beside an enum, Create Database from an enum's menu, the
slash command's step: name, Adornments' draw(at:scale:) and drawChip, a lone
palette test's message that named the gold for the purple, and a PartTests
title that said a copy where it round-trips JSON (the copy itself is
CompositionTests').

### 968cf735 Write nothing for a row left as it was shown, keep a draft out of the board's Undo and Redo, and follow the keys to the title's pill and back

2026-11-07

A row whose enum was renamed printed the enum's name as it is now, read back as
a different type than the one stored, and so any pass through it (an arrow key,
Escape, a click away) wrote a "Change Column" nobody made; ⌘Z then undid that
hidden step, not the one Edit > Undo had named. The session keeps the line it
showed and the row that line stood for, writes nothing while the line is that,
and judges a changed one against that row, so a rename on such a row is still
"Rename Column". A commit that moves the caret to another stop (a waiting line
becoming its row, an emptied row going) now sets the layout inputs and the field
as it writes, for the callers that go on without showing a stop (⌥↑ after ⌘⌫,
the keyboard leaving). A row another writer takes out from under the caret
leaves its line a draft on the waiting line and written as a row; it was lost.

Redo with a draft on the line ended the editing, which wrote the draft as a step
and cleared the redo the menu had offered, so Redo wrote a column instead of
putting one back. Text that undoes the board's steps while it has nothing of its
own (UndoesBoardWhenEmpty) says whether it holds a draft, and with one its Undo
and Redo stay its own: Redo is off. Undoing typing inside a name that stands for
an enum put the characters back without the reference, so the unchanged-looking
line read by name and could rebind to a same-named enum; the attribute's removal
now registers its undo ahead of the text's, so it comes back after it and goes
again on redo. A line break dropped in (drag, Services, dictation) was replaced
after the change, out of the text's undo, and a CRLF made the text shorter than
the undo record expected; it goes in as a space, as typing is.

The title's ring was drawn the whole session, so it and a row's band both looked
focused, and a press on its pill left the session on the row the caret had left:
Tab from the title stepped from the old row. The ring shows only while its text
has the keys (hasKeys), and the field tells the session when it takes them (began),
which writes the row and makes the title the stop. An untitled table's pill is the
glyph and the caret (T1 panel 1), not the dimmed "Table" the first build drew
there, so the chip doesn't change width on the first letter.

The row keys the Keyboard Shortcuts window lists belonged to LineRows, which no
kit owns, so a new file with the kit off listed four keys for rows that can't
exist; Engineering registers them now. KitNames conforms to EditorService in an
extension, as the rule book asks; the session's three literals are LineFieldStyle's.

The enum rename test now draws the table and holds it to one drawn with the enum
so named. The guide's row for DrawValueWriters says a writer may take text and
that Engineering writes two; undo.md, line-rows.md, titles.md and engineering.md
say what changed. A copy of a table and an enum keeps their rows' ids, tested
through the clipboard's duplicate.

### 74dd3022 Merge branch 'refs/heads/eng/r1k' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

# Conflicts:
#	.claude/rules/benchmarks.md
#	.claude/rules/build.md

### 72b056ab Merge the deep review's fixes of the first seven landings into K3

2026-11-07

Both sides added to the same lines: the kit's plugin registers the row keys' hints (moved from LineRows by the review) and then the keys' channel and index; Engineering imports Connections and Topology for keys and Transform for Create Database's place in the menu; the tables' zoomed-out benchmark keeps suite 34 and the keys' is 35; a connection made after a plan's prepare draws with the stand-in kinds read again and the rows of its ends.

### dfeff269 Refuse a row delete that meets its table's delete or a row's twin, say each row delete on its own line, and read an id's quoted row

2026-11-07

Deleting a row and then its table in one script was accepted, and the commit threw an internal error because the table was gone before the rows ran; written the other way round the row line said the table did not exist. Both orders are now a duplicate naming the line, as is a row deleted twice, and a kind that lists rows but cannot take one out by id is unsupported at its statement. A table with two columns of one name no longer binds or deletes the first in silence: it is ambiguous_title, naming where they are. Two row deletes of one table keep an entry each, so a key is reported on the line of the row it went with. An id's row quoted after the dot (#id."POST /x") reads, as draw prints it.

### b5e1d32f Keep keys off pills until pills stand for rows

2026-11-07

A reference pill for a table took foreign-key as a whole shape: it showed blue dots, a drag or a re-aim bound a key to the pill with no row, an edge to a table on another board drew one, and a move across boards re-pointed a key's far end at a pill while keeping the row, where deleting the column could no longer find it. The owner left keys through pills to K10, so none of these should exist before it. A pill takes no channel its target takes on rows only, connect refuses a row on another board, and a crossing move lets a key go as tldraw's lets any arrow go.

### d32e7142 Keep a key off its own row, and keep the picker open on tables

2026-11-07

A key stepped by ↑ ↓ onto the row its other end is at, or a drag brought back over the row it started from, made an arrow from a row to itself that connect refuses; the end now stays where it is, and the drag lights nothing there, so what is lit is where a release joins something. The picker asked whether a kind had ports at all, which a table's rows now give it, so it was closed for every table and Connect To disappeared from the menu; it asks about the sides, as it did before keys.

### 040352dc Say the core's part name, the lit part and row removal in the core's topic files

2026-11-07

### 8896e641 Merge branch 'refs/heads/eng/k3' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

### b7cd8378 Draw a key level, with its marks: a cubic from a row's side, a crow's foot and bars from the column, 2.5 wide

2026-11-07

The owner's frames draw every line with an end at a row leaving that row level and entering the far shape square to its side, and
a key's ends marked by what its column says (T3 panels 2 and 4). So an arrow with an end at a row its shape lists is a cubic
(Geometry's new Cubic) whose controls stand out along each side's normal, half the way ahead or a C behind, and the bend keeps
tldraw's meaning by moving both controls 4/3 of it so the middle moves exactly by it. How a connection looks is asked, not
stored: Connections' ConnectionLooks list, first answer winning, gives each end's mark and the width, and Arrows asks it when it
works out the geometry and keeps the answer and the paths in the geometry's detail, so a frame draws what is kept and a column
made nullable lays the arrow out again through what the look read. Marks sit on the line by length, so a curved line's bars
stand square to it and the circle is on it. A marked end ignores its stored head (kept), so Toggle Arrowhead leaves it: the
Shape menu asks the editor through a new shownIn on a menu item. Plain arrows keep no detail and take the same code: the parity
goldens and transcript don't move.

### 682be0fb Hold keys' looks to tests: the kit's marks from the column, a table's first row as its entry, and marked-end

2026-11-07

T3 panel 4 is the kit's answer to ConnectionLooks: a unique column's key bars at both ends, a nullable one's a bar and a circle at
the row it references; a table's one primary key counts as unique, one of two doesn't. A line to a table as a whole meets its
first row's facing side (E8 panel 2). Return and Space on a marked end do nothing, the new named exception marked-end, held as
data in KeyMeanings and said in the principle's table. The registry report names the kit's look.

### ea098e75 Hold level keys to a pan's frame: 450 level arrows against 450 plain, and 450 keys with their marks

2026-11-07

The plan asks a pan over 450 level, marked arrows to cost no more than over 450 plain bound arrows. Measured three ways over the
same four tables (plain arrows bound at the rows' points, the same arrows level on no channel, and keys), the level arrows cost
what Core Graphics takes to rasterize a cubic over a line, about half again, nothing worked out per frame; the keys add their
marks and the link marks K3 gave the columns. Both budgets are new and set from the runs, said on their constants.

### d23a14db Say level curves, kept looks, end marks, entries and shownIn in the topic files and the guide

2026-11-07

Arrows' departures from tldraw (the level cubic, worked-out marks, the 2.5 line, a marked end with no head to toggle), Connections'
ConnectionLooks, the kit's look from the column and a table's first row as its entry, the core's entries and Cubic, ContextMenus'
shownIn with a test of its own, and the new budgets.

### 6eff87e2 See each mark at each end, and a level arrow's head along the way into the side it meets

2026-11-07

### c3efc6ef Make keys read right where they were cramped, let go, dragged or spoken

2026-11-07

A review of K4 found five places the built look fell short of the frames or of what a person is told. A C between close rows (a
hierarchy key, employees.manager_id to employees.id) turned inside its own marks, because the reach floor of 24 is shorter than
a circle's 30; a curve between ends carrying marks now reaches the longer mark's reach plus 6 over 3/4 (a cubic with its
controls r out turns back by 3/4 of r) wherever the other end isn't yet that far ahead, so the turn is clear of them. The
geometry takes the marks' reach from the look it was asked, and the bend handle's geometry (ArrowTargeting.geometry(of:id:))
takes it from the kept detail, so the handle is where the curve is drawn. Rejected: a larger constant for every level curve,
which would bow every plain key; and growing the reach with the cross gap, which leaves close rows the loop they had.

A level arrow let go of its shapes (a key copied alone, a table deleted) kept its stored bend, which means an arc's bend once
both ends are free, so a copied key pasted as a straight line. It now keeps the nearest: its middle by length, across the new
chord, an arc or a curve with a free end through it. The cubic itself can't be kept by a bend; the frames don't say.

VoiceOver heard "from id in refunds to id in payments" and nothing of the marks. Both ends' marks that say how many add
"many to one" (EndMark.cardinality, ConnectionLook.cardinality), as arrow-look section 4 says.

A port's drag has no channel until the release, so a key showed a chevron until it was let go and the marks popped in, where
T3 panel 2 draws them mid-drag. The channel can't go on the arrow (it restricts what an end binds to, so a stale one would
refuse the next shape); the drag keeps the channel it would be released on beside the arrow (ArrowTargeting.provisionalChannels,
set with the end's binding, cleared at the release) and the look is asked with it (registry.connectionLook(channel:)).

Marks are not hit is now held by a test at a bar's end, and the geometry of a level body places its marks from one measure of the
curve and cuts a circle's body by length rather than a boolean path operation: cheaper, with the same bitmaps.

### 5d612771 Hold the cost of laying keys out again: a table with 150 keys moved a unit

2026-11-07

The review asked what a drag costs when every key on the table is worked out again, since each now builds its marks and a
nullable one a cut body, and only a pan's frame and a delete were held. Measured over the same 450 arrows, nearly every column
nullable: the move with all 450 geometries worked out again costs 2.5 ms for keys (1.9 level arrows, 1.3 plain) at 1,000 and
10,000 shapes, so the lay-out is not the cost; the drag's frame is 36 to 40 ms against 20 to 22 for plain arrows, the
rasterizing of the marks and the columns' link marks, as the pan's frame is. Both are new budgets set from the runs: the move
and lay-out 10 ms, the whole 60. The 1.3 slack of level arrows against plain ones stays as the measured rasterizing of a
cubic; it is a departure from the scope's "no worse than plain", named in the benchmarks file.

### 0ba6b88a Merge branch 'refs/heads/eng/k4' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

### d5c2dd3a Type a key: rows in Mentions' catalog, ⌘L's picker on a row, and a column's → written as its arrow

2026-11-07

A key is its arrow, so a line's `→ customers.id` is read into the row it names and written with the column in the
row's own step (the arrow made, re-aimed by moving its far end, or deleted), never kept as words unless it names
nothing. The picker opened on a row lists rows from Mentions' catalog, which now holds every named shape's parts.

### 78c78c1f Draw a line's key as an implied edge, delete one key of several by its rows, and hold typed keys to T7, T3 and T5 as shipped

2026-11-07

Draw learns that a value may imply edges (DrawValueWriting's implies), so a columns: line's → draws the same
foreign-key edge an agent would write by hand, and writing both is one edge. delete edge takes row ends, so two keys
between one pair of tables can be told apart. The picker's pick reprints the row's line once its commit settles.

### a6ded59e Hold rows in the catalog, typed keys and implied edges to tests and budgets

2026-11-07

The catalog's rows are held where they're listed (under their shape's name, never alone), kept per commit, and kept
by a copy; draw's implied edges are held engine-side with a fixture writer; the kit's grammar and key column name are
held in EngineeringTests where nothing draws connections. A row-catalog benchmark puts 5,000 rows under the @
picker, ⌘L's picker on a row and a line's → cu, each under its existing budget.

### 1e6ec1d2 Say typed keys, rows in the catalog, implied edges and delete edge's rows in the topic files, the guide and the canvas skill

2026-11-07

The skill teaches a column's → as the key it draws and delete edge's row ends, the kinds page says columns take
→ table.column, the registry report has the table's connect picks, and the picker on a row is named for the row.

### 7131c559 Keep a typed key through every edit, re-aim it in draw, and settle ⌘L from a row on Escape, a second press and the menu

2026-11-07

A review of K5 found keys that went without a word, a draw that added where a
line re-aims, and a picker whose row session leaked. The decisions:

- A key to a table with no name yet prints with the pill's placeholder
  (`Table.id`) and its reference, so renaming the column no longer reads as
  "no key" and deletes the arrow. A key's words kept before their table
  existed read as a key when it does, and the step is named from what the
  board has, not from the printed line. A column is never its own key; a typed
  table name folds whitespace as draw's lookup does (draw does not fold case,
  so `Customers` still names nothing). A locked table writes no key: the
  commit had no columns to change, so the new arrow slipped past it.
- `canvas draw`: a column has the one key its line says. A `→` that aims it
  elsewhere deletes the column's other `foreign-key` edges in the run
  (`DrawImpliedEdge.replacesType`), as the line and ⌘L's pick re-aim; an edge
  the script writes itself stays. Draw knows no channel, so the kit says the
  type. `→ table` alone says what is wrong (ambiguous, or no such table yet).
  The tests also found that `canvas apply` of columns with `→` threw: the
  implied edge named its ends by title, and a program's run keys its shapes;
  the far end is now named by id where the run draws it or the file has it.
- ⌘L from a row: the picker lists the columns of a table with no primary key
  (the table itself is no pick), the source's own other columns, and no Itself
  on the primary key's own row. A reprint waits only for a pick that made a
  connection (`isPicking`, `didPick`), so Escape or a refused pick leaves the
  line alone and no later commit prints it again. ⌘L pressed in the picker's
  field does nothing, and the menu's Connect, while a row has the caret, opens
  the picker on the row as the key does (`connectsEditedRow`); the key has its
  hint ("⌘L in a Row"). Rejected: dropping the shape rule from Mentions'
  rows, which its own test holds; the picker filters instead.
- The key column's name keeps `status`, `campus`, `analysis` and singularizes
  `statuses`, `buses`, `analyses`.
- Tests for each, plus stand-alone rows in Mentions' catalog, the card's
  `returnsKeyboardTo` fallbacks, a re-aim to another table, `<-` and `<->`
  with rows, a locked table, `canvas apply`, Escape and VoiceOver's name for
  the row's picker. benchmarks.md gets the row catalog's entry; line-rows and
  build name LineRows' edge to Connections. Left for the owner: ⌥⇧Tab takes
  six presses to the key, because parts go in reading order and the resize
  handles' corners come after it (a Selection change).

### 189ac643 Merge branch 'refs/heads/eng/k5' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

# Conflicts:
#	.claude/rules/connections.md
#	.claude/rules/engineering.md
#	Sources/Engineering/Tables/Keys.swift
#	Tests/CompositionTests/ShippedTests.swift
#	Tests/CompositionTests/main.swift
#	Tests/EngineeringTests/main.swift
#	docs/plugin-system.md

### 35cc1b07 Fold a table to its keys as a view: RowFolds, RowsShown and the core's view values

2026-11-07

A fold is what the person asked a shape written as lines to show (⌃⌘↑ to its marked rows, ⌃⌘↓ back), kept per file
on this Mac with its view and never in the file, so it is no step and no write. The lines a folded shape shows are a
provided layout input, LineRowsLayout.shown, worked out from its record and its fold as it's laid out: a commit to a
folded table keeps it folded (a set input reads nil for a shape its transaction changed), and its frame, render, row
rects and so the arrows bound to its rows follow the fold. LineRows grows a Folds part holding the kinds' contribution
(now with each row's id, its marks and where a line goes, erased), RowFold, RowsShown and the RowFolds service; the
core gains a generic view-value slot (ViewValueKey, editor.viewValue, setViewValue; the host's viewValues and
restoreViewValues) that BoardDocument saves in the view memory and hands back before the canvas is made.

A table marks its keys (primary, a column that starts a key, read from the key index) and its unique columns; a kind
or a shape that marks none keeps its first two. While a line typed in a row is wider than the shape, the shape is laid
out as wide as the line needs (LineRowsLayout.width), nothing written, back as editing ends.

### cec11bbe Find a table's rows a text a row, show a folded table's hit rows while Find is open, and hold folds to tests

2026-11-07

Find adds fieldsHit(of:), the fields of a shape's texts that hold hits, and whenResultsChange, so the fold owner hears
new results, a commit's patch and Find opening or closing and shows the rows holding hits (a peek, released as Find
ends): a browser's hidden=until-found, with results still one a shape. The kit gives Find a text a column, its
name and type, and a text an enum value, each by its row's id, highlighted where the row draws it; and an enum-typed
column's pill, ringed, as a contribution of its own since a look is a contribution's, read again for the tables on the
board shown when a commit changes an enum. It is a plugin value of its own (EngineeringFindPlugin), after Find and the
kit, so a list without Find leaves it out.

### b0d36a4b Hold the view values, the view memory and the kit's folds and Find to tests

2026-11-07

T6 panel 4 by the model: products folded to id and sku with +38, then weight_grams peeking while Find has it; an enum
folded to its first two; a key keeping its column, drawn and undone; a key's end on a hidden row at the +N line;
editing showing every column; T2 panel 3's long line laying the table out wider and back. The core's slot keeps a
value with no step and tells services when the host hands values back; the view memory reads an older entry as having
none; a BoardDocument saves them as its window closes and hands them back before the next window's canvas is made.

### 58d4dd75 Keep a titled shape's pill and bar clear of its container's tab at every zoom, and hold rows to budgets

2026-11-07

A table at a database's top-left inset drew its title bar over the database's tab zoomed out (the orders bar over shop),
and a note's pill sat over its frame's tab at 60%: the tab keeps its size on screen and the inset doesn't. Solved once,
where both are drawn: Adornments gives a closed shape's row above its top-left way to every container's placed tab its
row meets (AdornmentLayout's leftStart, the row's left end past the tab by the spacing tabs keep, its right end where
it was, its text cut in what's left), and Titles' bars zoomed out start where the row does (adornmentRowStart). It
names no kind: any pill in any container with a tab. Laying out a shape's adornments now reads the tabs placed around
it whenever any kind has one, where it read them only for a shape with its own.

Benchmarks rowsFrame, rowsSkeleton and foldMany; the registry report and the View menu pin Fold Rows and Unfold Rows,
the kit's Find plugin, and the benchmarks that leave Find or the kit out leave it out too.

### e3a5dfd2 Ask a row's start of a container's tab only where it can meet one, fold a thousand tables in one pass, and save folds as a list of ids

2026-11-07

The first benchmark run found Titles' bars zoomed out asking every skeleton in view where its row starts, whatever its
kind: the bar now asks only once its kind draws one, and a shape in no container is answered with a lookup. Measured
alternately with the give-way off and on under the same load, the frames-zoomed-out benchmark is the same either way.
Fold Rows over 1,000 tables reordered its memory one table at a time; it does it once now, and the folds are saved as
the ids folded (a thousand encode in a moment). foldMany's budget is two frames, never measured before: the frame after
lays the 1,000 tables out again, which costs about a frame with no fold at all.

### 93874549 Say folds, fields hit, view values, the tab give-way and the row budgets in the topic files and the guide

2026-11-07

### b6c9894f Hold a folded table's look zoomed out to a bitmap: a bar a shown line, the +N line's, no paper below

2026-11-07

### 400dfe45 Hold Find's fields hit and its results listener to the fixtures' memos

2026-11-07

### a82700db Hold a fold to what a person can reach: hidden rows are not shown parts, a press finds its row in the fold, and Find's rows follow their enums

2026-11-07

The deep review of K11 found the fold telling the ports, the row
stepping and the drop on "+N ›" that every hidden row was a shown part
standing at one line. A hidden row between two shown ones also broke the
ports' halving by height, so a key column after hidden ones could not be
reached. The kit now marks a hidden row's PartFrame not shown, and the
ports halve PartFrames.shownFrames (the shown ones, top to bottom). The
alternative, ordering frames by line, would have changed the reading
order every part reader relies on.

A double click on a folded table put the caret in whatever row the
unfolded layout has at that line, because the shape is laid out unfolded
before the press is placed. The session now finds the pressed row in the
lines the shape showed folded; a press on "+N ›" is the waiting line.
The title field, typed in a table inside a database, started at the
paper's edge, over the container's tab the pill gives way to; it now
starts where the pill is (TitleField.pillRow(of:...)).

Find's texts for an enum-typed column went stale when the enum was
deleted, brought back or made, or renamed on another board. EnumUsers
(a service of the kit's Find plugin) keeps which tables name which
shapes in a column's type, followed per commit, so both contributions
read the naming tables of the whole file at the cost of what the commit
touched. fieldsHit(of:) reads the texts hit from the result the search
(off the main actor) and a patch keep, and the folds read the row ids off
the field, so a keystroke no longer searches a thousand folded tables
again on the main actor.

Fold Rows announces what it changed (a shape already folded is not
counted; none hiding a row says so), a "+N ›" the keys opened no longer
gets the ring back when the shape is folded again (a line's part id
carries the fold's epoch), and a bar just past the view's edge is given
way by the view's tabs rather than a one-shape region that would evict
them from the four kept.

Tests: hidden columns not shown (ports, nearest drop, +N without a dot),
a press in a fold, the typed title past the tab, an enum deleted and
undone under Find, the real table's +N by click, key walk, Return and
Space, the announcements, the 2,000 cap, and pixels for T2 panel 3 and
both tab give-ways. Topic files' paths now name the new test files.

### 38358504 Give way by the view's tabs only where a bar asks for its row, not for every pointer lookup

2026-11-07

### e571fc62 Merge branch 'refs/heads/eng/k11' into claude/software-engineering-diagram-plugin-03825f

2026-11-07

# Conflicts:
#	.claude/rules/benchmarks.md
#	.claude/rules/editor.md
#	.claude/rules/engineering.md
#	.claude/rules/line-rows.md
#	Package.swift
#	Sources/Engineering/Tables/Keys.swift
#	Sources/Engineering/Tables/Lines.swift
#	Sources/Engineering/Tables/TableDefinition.swift
#	Sources/LineRows/Session/LineRowsService.swift
#	Tests/BenchmarkTests/main.swift
#	Tests/CanvasTests/main.swift
#	Tests/CompositionTests/ShippedTests.swift
#	Tests/CompositionTests/main.swift
#	Tests/EngineeringTests/main.swift
#	docs/plugin-system.md

### e176f829 Read SQL into tables, enums and keys, put down by names

2026-11-07

The owner's T1 panel 4: ⌘V of CREATE TABLE payments lands a table, selected, beside the selection, with its key to orders drawn,
and pasting again updates it in place. Decided 16 says a reader writes draw statements that Draw puts down, so the reader is the
kit's own (a Readers part: a tokenizer and a recursive descent over Postgres DDL, pure) and everything it knows of the file goes
through Draw's put.

Draw's put learns three things a paste of SQL needs, none an agent can write: a shape found by a path before its title alone
(billing.payments is the payments in the database billing, else any payments; nothing is made of the path), values given as
JSON (a type of several words, a default, on delete, which the column line can't carry), and edges a statement implies with
their far shape found the put's way (its own shapes first, else the file's nearest), each re-aiming its row's key as a typed
line's arrow does. A put leaves out an implied edge it can't draw and takes the first of several names in a value, so a paste is
never refused for a key or an enum's name. Clipboard reads again after the file changes, since a reader reads the file.

A new column goes after the column written before it, else last, in the paste and in canvas draw's columns: and values: alike,
one join for both, rather than at the end.

### a66d2e3a Hold Paste SQL to T1 panel 4 as shipped, a put's paths and implied edges, and a reading per file revision

2026-11-07

### 12f974e5 Say Paste SQL, a put's paths and implied edges, and the join's placement in the topic files, the guide and the canvas skill

2026-11-07

### 006c3900 Pin the SQL reader in the registry report, and the join's placement in the kit's shipped draw tests

2026-11-07

### 1d2044f3 Hold Paste SQL to a paste of several schemas and of a dump with data, and keep Clipboard's one reading a change

2026-11-08

A review of K6 found that a paste could only be trusted for one schema and a
dump without data. Two names that both fall back to one title (`auth.users`
with no database auth, and `users`) found the same shape and Draw refused the
second, so pasting a Supabase-style schema twice pasted nothing; a put now
takes a shape one statement found out of every other's reach, the second finding
the next nearest or making one. Enums sharing a title across schemas are called
by their schema (`b.status`, the put's dotted path) so a column binds to the one
it says, and a pasted key that now says no ON DELETE has none. pg_dump's COPY
rows are raw lines to `\.` and no longer swallow the keys written after them;
a comma inside brackets (`DEFAULT ARRAY[1, 2]`) holds a column together.

The reading no longer looks at the file or the selection: a key that names no
column leaves its row to the put (`DrawPut.Edge.toRowOfShape`, asked of the far
table the put really finds), so Clipboard's one reading a pasteboard change is
A3's contract again (the revision-keyed cache and its two loosened tests are
reverted) and a table drawn after the paste gets its key on the next one. That
also removes `Shape.found`, which built the file's names for every key.

Paste now brings a block wider than the view into it (zoomed out to fit, never
in), says what it made and updated by kind, and says "Nothing to paste" when
Paste was lit by the sniff of SQL that reads as nothing. Tests for each, the
.sql file path, a key kept where the paste names nothing, and the kit's test
pasteboards released.

### 36396b02 Merge branch 'refs/heads/eng/k6' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

### 05a6f290 Open a row's card with ⌘↓: LineRows' Card part, the lines a kind gives, each committed as the row's line is

2026-11-07

A row holds more than its line says (a column's on delete, later an endpoint's responses), and the plan puts that in a card
hung from the row, changed in place by keys. LineRows gains a Card part (on Field, Folds and Session): the kind gives a
LineCard (a header and lines: a field in a grammar, a toggle, a choice, a list of lines), ⌘↓ in a row writes the line and
shows it in a core CanvasCard, following the row on each commit and closing as it goes. Each line commits as the row's line
does, through the session's write, one step the kind names; the card holds none. Tab and ⇧Tab round it, ↑ ↓ between
lines, Escape and ⌘↑ give the row the keyboard back, ⌘↩ ends editing; Return is done with a field and opens a list's next
line; Space and Return toggle and open a choice. The session reaches the part through a protocol the plugin fills
(LineCardShowing), so Session names nothing of Card. LineRowsService.openCard(of:) is the way in for a kind's › (K12).

### 9bc4e1d9 Change a column in place: its card's type, references, null, unique, primary key, default, on delete and on update

2026-11-07

T4 panel 1 opens orders.customer_id's card with ⌘↓: type, references, null, on delete. The column's card has every line
the scope lists, each written as the column's line would say it: a type or a default is printed into the line and read
back through the column grammar, so uuid? is a nullable uuid and stray words stay unread, the same row the line would
make. References reads the key index and writes the line's key (made, re-aimed, deleted), and words naming no row stay
the line's → words, no arrow. On delete and on update are choices of SQL's actions, their step Change Key Action; the
rest Change Column or the key's own steps. An enum's value has no card. "references" joins the audit's ordinary words:
it is the line's English label, spelled as References' plugin id.

### 7f9fc587 Hold a column's card to T4 panel 1 as shipped, and say the card in the topic files, the guide and the map

2026-11-07

T4 panel 1 by real presses on a board's window: customers renamed accounts, ⌘↓ on orders.customer_id reads
references accounts.id, on delete restrict and null each one step with the key kept; the references re-aimed
(the same arrow), emptied and named again from the card. The shipped key-meanings walk of a table's row now
counts ⌘↓ a level in, to the card. A key hint says ⌘↓ in a row.

### f3dc4d13 Count the row's card among a row's keys the Keyboard Shortcuts window lists with the kit on

2026-11-08

### 9827be9e Let a card's plugin name its box again as the row it hangs from changes

2026-11-08

A row's card is named for its row ("Details of customer_id"), and the row can be renamed under it by an agent, an undo or
the row's own line. The label was fixed when the card opened, so VoiceOver kept hearing the old name. `setCardLabel` sets
the shown card's label and the host names its box again, on the same box; the same label is nothing. The alternative, a
closure the host asks each frame, would have made every card pay for what one needs.

### 6a2d4ae2 Hold a row's card to what the row holds, and keep what the person typed when the file refuses it

2026-11-08

Review of the card found it drifting from the row and treating the person's words worse than the row's own line does. The
card's header (its mark, its name, what VoiceOver calls it) was taken once, so toggling primary key or deleting the key left
the chip showing the old mark beside a gutter showing the new; it is asked of the kind again as the card follows the row.
A card also follows a layout that writes nothing (a waiting line opened above its row), which it missed because it listened
to commits only.

A refused line (the shape shook, or the file was delivering a commit) threw its words away, where a row's line keeps its
draft: `commitCard` now says written, unchanged or refused, a refusal leaves the line as typed (Tab and the arrows go on,
Return stays; Escape goes, as the row's own does), and a card closed mid-delivery writes a turn later instead of never.
⌘↓ on a line the file refused opens no card, since the card would write over the draft. A list's emptied line goes with the
keyboard landing on the line it aimed at (it was one off), and a line Return opened and left untouched goes. A choice picked
at the faint option shown for none writes nothing, rather than a "no action" that reads as a change. VoiceOver reads lines in
the keys' order (it was controls, then fields) and hears a toggle or a pick ("null yes"), not only the step's name.

Every commit still reloads the card, not only the ones naming its shape: its lines read what other shapes hold (a key is an
arrow), so a ChangeSet filter would show a stale references line. The host lays it out again only when its lines changed
in number.

### ba977f32 Read a column's references as the line's arrow does, and draw the card's pills for the card's ground

2026-11-08

References typed with its arrow, or with a word after the target, became words in the card while the row's line read the same
words as a key, so the next edit of the line silently drew an arrow the card said was only words. The card now reads what
the line's `→` reads: the first word after the arrow is the target, the others stay the line's own once, and only words that
name no row are kept as `→ words`.

The key and enum pills kept the table paper's colors, which are fixed light, on a card bubble that follows the appearance;
on dark the blue read dim. The card's pills are the hues made for the canvas, light and dark, and a test holds the ink's
contrast on both bubbles. The hint "⌘↓ in a Row" said rows, but an enum's value has no card: it says Column.

### 8e2192c2 Merge branch 'refs/heads/eng/k7' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

# Conflicts:
#	.claude/rules/engineering.md
#	Tests/CompositionTests/ShippedTests.swift
#	Tests/CompositionTests/main.swift
#	Tests/EngineeringTests/main.swift
#	docs/plugin-system.md

### 8ff5de8b Reach rows across boards through pills: a key to a column on another board ends at a pill for its table, the column on the binding

2026-11-07

The owner's T6 has keys that reach shop's tables from billing through reference pills, and a key typed on billing to customers.id placing a customers pill. K3 kept keys off pills until pills could carry a row; this lifts those stopgaps the way the plan's decided 12 and 13 say: a column's key ends at a pill for its table and names the column on the arrow's binding (the arrow meets the pill whole), a row that stands alone gets a pill of its own (`ReferenceTarget.row`, reference v2), and the core's row lifecycle reaches those bindings in the same step.

- Canvas: a stand-in lookup the core reads (`registrar.standInLookup`, Topology's `standIns(naming:)`); `removeParts` and `moveParts` reach a binding through a pill on the pill's board in the same step. No pill is made by the core: a moved row whose new shape has nothing standing for it there leaves the binding on the pill as a whole.
- Topology: `Forwarding.row`; an edge forwarded through a row pill reaches its row unless the binding names one.
- References: v2 with a migration that rewrites nothing; a row pill shows the row's live name and lead under its shape's place; a gone row is missing; pills follow `PartsMoved`.
- Arrows: a part on a binding to a shape that lists none is ignored by geometry and made whole by the connector.
- Connections: a pill takes its table's row channels on parts (no dots, no drag ends on it; a named row through it is taken); a row pill takes them on its sides. Connect reaches a far row through a pill.
- Draw: pills match on shape and row; moves keep row ends; draw's rows on another board go through a pill instead of `unsupported`.
- Engineering: tables by name file-wide, nearest first; a typed key to another board places or reuses a pill in the row's step; ⌘L lists far tables; the key index reads resolved edges.

### 0fd5ea82 Hold keys across boards to tests: through a pill in the core, Topology, a row pill, the geometry, moves and as shipped

2026-11-07

What K10 claims is held where each piece lives: the core's removeParts and moveParts reaching a strap through a box a lookup names (CanvasTests, no Topology); an edge through a pill reaching the binding's row, else the pill's, and a re-pointed row touching its shape (TopologyTests); a row pill's live name and lead, its place with its shape last, missing once the row goes, made by name and following a moved row (ReferencesTests, over a ledger whose entries stand alone, since no shipped kind has such rows yet); a row on a pill binding ignored by geometry (ArrowsTests); rows kept through relays when the start or the end moves (MovingTests); and as shipped, ⌘L and a typed key placing or reusing the table's pill, T6 panel 2 and orders moved, deleting customers.id reaching billing, and draw's edge and delete edge by row on another board (CompositionTests). K3's tests of the stopgaps are replaced by the behavior that ends them.

### 14f1d312 Say keys across boards in the topic files, the guide and the canvas skill

2026-11-08

Rows reached through pills, the core's stand-in lookup, Forwarding.row, reference v2 and its row pills, a part ignored on a partless binding, a table's pill taking keys on its parts, moves keeping row ends, draw's rows on another board and the kit's typed and picked keys across boards, each where its subsystem is described; and the picker listing the rows of a far table, which this commit also does, since ⌘L from a row could not reach a far column without it.

### a6ff290e Draw a columns: line's key to a table on another board through a pill, as an edge statement's

2026-11-08

A script with a table whose line says → orders.id, orders on another board, was refused several_boards: the run only read the stand-ins when a statement joined shapes, and an edge a value implies is no statement. Found rendering T3 panel 4; the stand-ins are now read when a shape's value implies edges too, and a run again is unchanged.

### 119efe5e Keep a step on a hidden board from dropping itself through a pill, and make what stands for a row stand for it only while the row is there

2026-11-08

Review of K10 found that removeParts, moveParts and References' partsMoved wrote the
bindings they reach through pills on whichever board the pill is on, so a delete run from a
board that is not shown, with a key on the board shown through a pill, had its whole commit
dropped (transact(on:) drops a step that reaches the board shown) while the run said it had
deleted. A transaction now knows the board shown (boardShown, set by transact(on:)) and
mayWrite(on:) says whether it may write on another; the three writers skip that board, the
key staying bound to its pill (the geometry ignores a part the pill does not list).
Rejected: dropping the pills' reach from steps on hidden boards altogether, which would
leave keys bound to rows that are gone on every other board too.

Also: Transaction.standIns(naming:) is in order of id, so moveParts picks the same pill
among several every time (Topology's own order stays free: its other readers pay nothing);
a Forwarding.row stands for its shape only while the shape lists the row, so a pill drawn
missing forwards nothing and Neighbors, queries and edge counts agree with it; canvas draw's
report names the keys a row delete took on other boards, read against their own board as it
was; and an arrow's end or a connection part at a pill with a column on its binding is read
as the column of the table ("id in customers") for VoiceOver (accessibleName(readingThrough:)).

### 0a92b910 Type a key only to a table a pill can reach, put one pill down for several keys of a step, keep a key the line never showed

2026-11-08

A typed or pasted key now resolves a table by name the way the caret list offers them: on
the table's board, else on another board a pill can stand for as it is. A private table's
name stays plain words and the row commits (before, the key was read, then refused, and the
row shook with nothing saying why; typing never makes a shape public), and of two twins the
reachable one is found whichever the file lists first. Keys written in one step (Paste
Columns) look for a pill the step has already put down, through placePill's new reading
document, and land clear of the boxes it has put down: two keys to one table reuse one pill,
two tables get two side by side, where each key planned against the board as the editor had
it and stacked them. A key whose table is gone is not on the line (the pill stands for
nothing), so renaming its column no longer deletes the arrow as a side effect: the person
did not take out what was never shown. The caret list says which board a far table is on.

In ⌘L's picker the columns of a table on another board are listed by what a pill can reach,
not by what the pick admits of the table as a whole (a table with no primary key lists them,
as on the board shown), and a row of a table the pick would make public says so first. A
stand-in's rows-only channel is left out of the roles a drop reads, so no drag ends a key on
a table's pill at no row, as K10 decided.

### 9d7a657a Hold the reviewed edges of keys across boards to tests, and say them in the topic files

2026-11-08

Tests for what the review found and what K10 left untested: a delete run from a board that
is not shown (CanvasTests and as `canvas draw`), the report of a key taken on another board,
the same pill picked among several, a row pill that stands for nothing, several keys in one
step, a typed key to a private table and to twins, a key kept when its table is gone, a
stored key reopened and read through its pill (many to one, VoiceOver), re-aims to and from a
pill, the far offers and their board, ⌘L by keys to a far column, the picker over a table
with no primary key, StandInRoute.existing matching a row, a drop on a row pill and on a
table's pill, and row pills as shipped over a ledger fixture (⌘L to an entry, a move across
boards, canvas draw and delete edge). The T6 panel 3 test now compares both boards whole
after one undo. No shipped kind has rows that stand alone, so the fixture stays in the tests.

### 796b06ad Merge branch 'refs/heads/eng/k10' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

# Conflicts:
#	.claude/rules/engineering.md
#	Tests/CompositionTests/main.swift

### 4bc6181d Hold a pasted key to a table on another board to its pill, now that paste and pills have met

2026-11-08

K6 (Paste SQL) and K10 (keys across boards) were built side by side from one base, so neither could
test the other: K6 left a key to a table on another board out of the paste, saying it needed K10, and
K10 never saw the paste. Merged, the put's implied edges go through Draw's run, which K10 taught to
reach a row on another board through a pill, so the key is drawn. This test holds it: the pill is
customers' on billing's board, the column on the binding, one "Paste SQL" step, and the same paste
again keeps the pill and the arrow. The topic file stops implying such a key is left out.

### 501f4126 Select rows as items of their shape, move them as wholes, and put them on the pasteboard

2026-11-08

Rows had a line editor but nothing on the canvas could hold one: K8 makes a row selectable as an item of
its shape, one level in as a group's parts are, and gives every way rows move one function.

Selection's ShapeItems point (scoped) lists a kind's items with what each key does to them; the selection
holds them beside the shapes, in the undo snapshot, and the select tool's ladder, the arrow keys, ⌥↑ ⌥↓,
Delete, Return, Space, ⌘A and Escape reach them before the shape. LineRows lists the rows of every kind
written as lines (a folded shape's closed headers and +N line standing for the rows they hide) and its new
Moves part moves them: within a shape, into another of its kind, or out into the kind's take-out, keeping
row ids and rebinding through the core's moveParts. Rows go on the editor's pasteboard, a new core slot
Clipboard fills so the line editor and the canvas share one and a test's stays its own. ⌥⇧Tab reaches a
shape's arrows after its own parts (K5's left-over).

### 5a1e7a20 Select rows whole while a shape is edited, and hold rows as wholes to tests over tallies

2026-11-08

T5 panel 3 selects street to country with ⇧↓ while customers is edited; those rows then go where the
keys send them. The line editor's band: the first ⇧↓ selects the caret's row whole, the next draws the
run; ⌫ deletes them, ⌥↑ ⌥↓ move them, ⌘X ⌘C put them on the editor's pasteboard and ⌘V pastes rows after
the caret's row; Escape (and a press on the band, which goes through to the canvas) ends editing with them
selected as items. The line keeps the keyboard while it is drawn clear, since a hidden view would give it up
and write its draft.

### e553a41b Hold items inside a shape to tests over a fixture kind: the ladder, the keys and their way back, Delete, outlines, VoiceOver

2026-11-08

### 840f1761 Hold rows cut, copied and pasted on the canvas to tests through Clipboard's commands

2026-11-08

### a3fa5abe Hold T5 panels 3 and 4 to the keys as shipped, and reach a table's key with one ⌥⇧Tab

2026-11-08

T5 by real presses through the app's window: ⇧↓ from street to country, ⌘X (Undo Cut Columns), ⌘V with
nothing selected (a new table of them, its name typed, Undo Move Columns to New Table), ⌘L customers ↩ (Undo
Add Key Column). A table's row clicked once the table is selected is an item; a cut column carries its key
and pasting it into another table's selected row is a move. T7 panel 4's ⌥⇧Tab now reaches orders' key at
once: a shape's own parts come before its arrows. The registry report and the shortcuts window's titles
follow the new contributions.

### 28387dba Hold a folded table's selected column and the kit's take-outs to tests

2026-11-08

### ff81f6d1 Hold a table's rows on the canvas to the key table: each key means what it says there

2026-11-08

### edcee443 Hold ⌥↑ on a row of a 500-row table to a keystroke's budget: items listed by their rects, their words when asked

2026-11-08

The first measure was 86 ms: every commit listed the selected shape's items to prune them, and each listing worked out
VoiceOver's words for all 500 rows. An item's title is now worked out when asked, what's shown of the items is kept between
changes, a commit only drops items whose shape went or stopped being the only one selected (rows another writer took show
as gone, as a fold's hidden ones do), and selecting what's selected already lists nothing: 0.5 ms (rowMoveCommit, budget
the field keystroke's 1 ms).

### f9790501 Say rows as items and wholes in the topic files, the guide and the map; draw rows selected bare of the shape's handles

2026-11-08

The topic files of every subsystem K8 changed say what it does now: Selection's items (the ladder, the keys, the
outline, VoiceOver), LineRows' Moves part, its band and rows on the pasteboard, Clipboard's rows and the editor's
pasteboard slot, the row role VoiceOver hears, the insertion frame, and the canvas's ⌥↑ ⌥↓ joining line-option-arrows.
A shape whose rows are selected shows no resize handles, as E6 panel 1 draws the API bare round its row; the band
behind rows selected whole is one color, as the paper under it is in both appearances.

### c42da56b Hold rows selected on the canvas to what the person sees: the shape's own outline and handles back when its rows go, a run counted aloud, the menu meaning the rows

2026-11-08

Review of K8 found the selection of rows said one thing and drew or did another. A shape whose selected rows another writer
deleted (an agent's draw, a delete elsewhere) was selected with no outline, no handles and no row outlined, while its keys had
gone back to the shape: the outline, the handles and a press along a side now read the rows as they show (`selectedItems`),
not as they are held, so none listed is none selected. A closed header or "+N ›" line standing for selected hidden rows was
what ⌫, ⌥↑ and ⌘X took, the header deleted and the selected rows left: `ItemSelection.acting` hands the keys the rows
themselves. A right-click on a shape whose rows are selected opened a menu whose Delete, Cut and Copy took the whole table
beside "Move Columns to New Table" taking the rows: with the shape's outline hidden the menu means the rows as the keys do.
A run drawn out, selected all or toggled said nothing to VoiceOver (the focus is the first row, which does not change as a
run grows downward) while the band said "3 columns selected": the kind's `selectedWords` says it, for a run and not for a step
to one other row. A ⌘ press on a row used to be the brush when dragged and turned into moving the table; it is the brush
again. ⌥↑ on a 500-row table listed all 500 items to hand them to a move that reads none of them, and VoiceOver's parts worked
out every row's words eagerly: both are lazy now (an `AccessiblePart`'s title is asked for when read).

Rejected: keeping the menu's Delete the shape's. The rows are what the selection is while they are selected, and the shape's
own outline is not drawn then, so a menu that took the table would delete what nothing showed selected.

### eb8f6bea Keep what a cut takes, and refuse a cut or a paste whole: keys from other boards come back, a refused cut leaves the pasteboard, a band that lost its rows ends

2026-11-08

Review of K8 found the cut, the paste and the band each losing something the person had. A cut deleted the keys that reach its
column through a pill on another board (the core's `removeParts` reaches them, counted in the step) but put none of them on
the pasteboard, so ⌘X then ⌘V lost them for good: the payload now carries them with their boards (`FarArrow`, a type beside
the rows), and a paste that moves the rows puts them back on their boards under their ids (a new core `Transaction.insert(_:on:)`,
as `update(_:on:_:)` writes there), where `moveParts` follows them to where the rows went. A cut wrote the pasteboard before the
transaction that a locked table or a read-only board refuses, so the refusal shook the table and kept its rows but threw away
what had been copied: it is written once the cut has committed. A paste carrying an arrow whose other end is on another board
(a cut on one board pasted on another) dropped it silently: LineRows cannot make a pill (References is above its rung), so the
arrow is still left out, but the paste says so ("2 Arrows left out") instead of a step name that claimed they came back;
a carried arrow bound to a row that has gone since is bound to its shape as a whole, as taking the row out does.

Taking columns out always put a fresh `id uuid pk` before them, so taking the id column, or any primary key, made a table with
two: the starter is put in only when the columns taken hold none. A paste into a row's line with rows of another kind on the
pasteboard (an enum's values in a table's line) took the key and landed nothing, not even the text: only rows this shape
takes are the rows' paste. A refused take-out or paste shook only the new shape, not yet there, and the source, never the
read-only container that would not take it: the transaction's own refusals shake. ⌥↑ ⌥↓ on a folded table stepped over its
hidden rows in the stored order, a named step with nothing changing on screen: they move past the shown row, and a closed
header takes the rows behind it. While rows are selected whole the line could be left hidden and uneditable when another
writer deleted them: the band ends as the commit settles. Edit ▸ Paste dimmed while ⌘V worked. A real press through the window on
the band is tested now (a release on one of several selected rows selects it alone, as on shapes; on the only one it edits it).

Left as they were, on purpose: a key of a kind that does not take bound shapes, reaching a row through a pill, is let go of as a
delete lets go of it (bound to the pill as a whole) and no paste gives the row back; mentions of a row name it by its path and
follow by themselves, and what a `PartsMoved` handler renames is heard at the paste (the strap fixture's log).

The new table's name field drew its ring round the icon alone with the title pill's own "Table" showing under it: K2's line
title dropped the placeholder K1 gave the field (`TableStyle.label`).

### 10bb2d7f Measure ⌥↑ on a 500-row table as the key, and say why rows are outside the reach census

2026-11-08

The budget `rowMoveCommit` timed `moveRows` alone, skipping the key's path (Selection listing the items, the chord's dispatch)
and the frame after it. It presses the key through a window now and times the frame that follows (`rowMoveFrame`, a frame):
1.25 ms through the key until `moveItems` stopped listing items it never reads, 0.89 ms after, against the plan's keystroke of
1 ms, so the budget is two keystrokes for a loaded machine, and benchmarks.md says what it measured and when, and that only this
test was rerun. The reach census sweeps buttons, handles, faces and menus the select tool finds, and a row is none of them:
keyboard-navigation.md says which walks hold each thing a click on a row does, and that ⌘ click's subset with holes has no key.

### c4e20706 Merge branch 'refs/heads/eng/k8' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

### f0f0227e Write an API a line each: the api kind, its server line, endpoints and path-prefix headers, bodies as type notes

2026-11-08

The second building block of the engineering kit (K12): a REST API is a stack of lines, its server a fixed first line,
then a row an endpoint, `METHOD /path/{param} [(Body)] [→ [status] [Response]]`, or a path-prefix header, a path alone.
The `api` kind ships complete at version 0 with its fixture: server (host and auth, one value, since `canvas draw`'s
`server: "api.shop.dev/v1 bearer"` writes the line whole and a writer writes one property), version, deprecated and one
flat list of rows, a header `{"header": "/orders"}` or an endpoint with every member a later landing reads. Membership is
by order and members store relative paths, so retyping a header is one row's edit, "Rename Path Prefix", and every full
path follows with nothing else written; a part's name is its method and full path, what pills, Find, the picker and
agents show.

A body or response is a TypeRef to a type note (decided 24: a pill, never an arrow). Types gains a newType that makes no
instance and starts no editing, the core a settled placement (put down, nothing selected or edited, the tool kept), a
public chip label and tint for a type id (on paper, the light appearance's), and types(named:). "New type Problem", last
in the caret list, is an action row LineRows now runs: Return does it (Tab picks only words), the type note is made beside
the types the API names, the words stand for it and the line or card line is written, one "New Type" step, the caret kept.

LineRows learns what the API needs and any kind may use: a fixed first line (its own grammar, placeholder, step "Change
Server", a stop after the title), action rows, a row's indent (members under a header), and the "›" on the row with the
caret that opens its card for a kind that asks. The kit's row drawing and its names of tables and enums move to Model so
the APIs part shares them with Tables, rather than APIs using Tables. The api literal in ReferencesTests is renamed so
the audit keeps the id Engineering's.

### 4606cc61 Say an API in the topic files, the guide and the canvas skill, and hold it to the shipped pins and key walks

2026-11-08

The canvas skill teaches `api`'s `server:` and `endpoints:` (whole paths under the longest header, joined by method and
full path, a type named a pill and never an arrow), its kinds page and the digest tool's copies written again; the
description makes room for APIs by dropping "retros". The engineering, line rows and types topic files, the guide and the
map say the kind, its grammars and groups, bodies as type notes, the fixed line, action rows, indents and the "›". The
shipped pins take the API tool (the kit's segment, Insert ▸ Engineering, the kinds draw names), the census board holds an
API clear of the point the canvas's menu is opened at, every kind's panel its Connections tab, and the fixture is what the
kind writes. CompositionTests hold E7 panels 1 to 3, the first minute with ⇧↩ beside, E2 panel 2 and E3 panels 2 and 3 by
real presses, New type in a row's line with the caret kept and Undo the board's, and draw's words.

Tab keeps the caret list's rule, picking either a word or an action: K2's list law, which the plan's "Tab picks a completion"
doesn't overturn. The server's input is taken back as editing ends, so an API left from its server line draws it again.

### 35f83721 Keep a header's chevron and count while its prefix is typed, and count the "›" in the width a long line lays an API out at

2026-11-08

Seen in the renders of E3 and E5: a focused endpoint whose line was as wide as the API slid its method out of view, since the
row's card (and so its "›") was looked up after the line had widened the shape, and a retyped header lost the chevron and
count E5 panel 1 keeps, under the band. The card is asked first now, and the API's band lets what the kind draws under it
through, which it draws for a header with the caret (not its prefix, the field's).

### 63102560 Name an API's rows and draw them in one pass, and hold the digest tool to the kinds canvas kinds now says

2026-11-08

An API's parts were named and its members found by looking back for each row's header, the cost of a row's square: one pass
carries the header along now, as K17's sixty endpoints and any agent's thousand will want. The digest tool's own test
pins the kinds `canvas kinds` lists, `api` among them.

### 06d7a15e Keep an API's full paths through every change to its rows, read a type's whole name, and lay the card out to read

2026-11-08

The review of K12 found that a row's neighbors mean something in an API (a
header's prefix is the full path of every endpoint after it, by order) and
nothing kept that meaning when rows changed around it. Taking a header out
(⌫ on its emptied line, draw's delete, retyping it as an endpoint) left its
endpoints holding relative paths under the header above, or none, so their
full paths, which pills, the picker and agents name them by, changed with no
step to say so. ⌥↑ ⌥↓ on a header moved one row, regrouping the neighbors.
A full path pasted under a header was stored as typed, doubling the prefix.
The design (rows-structure 2.5) says deleting a header ungroups with the
paths unchanged, a header moves with its group, an endpoint that leaves
every group takes its prefix along, and one moved across headers keeps its
own path, as a file moved between folders. Retyping a header stays the one
edit that moves every member's full path.

LineModel gains the hooks that make that a kind's own call, not the
editor's: applying(_:to:) (the one change to the rows, the plain switch by
default, the API's own with APIGroups.regrouped and movingGroup), placing(
pasted:...) (a full path under its longest header, else at the top, the step
still named for the block) and accessibleLabel (an API counts a header among
headers: "Path Prefix 1 of 2", "Endpoint 3 of 7"). A stray endpoint that
the header it falls under doesn't cover is put where a whole path goes,
rather than keeping a wrong path. Rejected: baking the prefix at the moment
of deletion only, which left draw's delete and a retype to do it again.

A type of several words was lost in three places (a response is one word, a
card's body bound its first word and kept all of them, a card's response
bound only a lone word). A bracket left open now runs to the arrow, a
response's type is quoted when it is words and read without the quotes, and
the card's body and response bind the whole name. A response of a type alone
is printed with its arrow, so the card no longer reads it as a status. Words
written before their type was made, or a type made another way since, are
bound at rest (`resolved`: the type called so), so the pill is solid and a
printed line carries its note; the dashed pill stays for no match.

Smaller: the types a path speaks of come first among those a typed word
matches alike (`refunds` offers NewRefund before NewOrder, E2 panel 2), a
status being typed (2, 20) no longer offers a type or "New type 2", the card
is 360 wide (LineCard.width) and only the field with the keyboard slides to
its caret, so a summary isn't clipped at its front, the card's body is
printed with the arrow the frame draws and its gaps are the code's, the
method in the row with the caret is laid out as its chip is at rest (the
chip font, kerns that make the chip as wide and start the path where the
rest's does, a LineLook.spacing), a parameter's color is kept per method,
and draw's merge finds a row in one pass.

Left as built: removing a line's first response promotes the card's next
one onto the line, as taking the first of any list does; the line prints
one response by design.

### 4aead5c3 Let the app build draw an endpoint, and hold the header's chevron under the band to a pixel

2026-11-08

An endpoint's drawing closures were plain closures captured by another, which
the release build (the app's, with strict concurrency) refuses as a data race
while the debug test build let it through; they are main-actor closures now,
which is what they are: ./build.sh builds the app again.

The band's test had counted colors in a header's room, which the band's own
edge and the prefix's first glyph filled whether or not the chevron showed;
it now compares the room, left of the prefix, with the band's flat color in
the row, and fails with the band opaque.

### 8378dc27 Merge branch 'refs/heads/eng/k12' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

# Conflicts:
#	.claude/rules/keyboard-navigation.md
#	.claude/rules/line-rows.md
#	CLAUDE.md
#	Package.swift
#	Sources/LineRows/Session/LineModel.swift
#	Sources/LineRows/Session/LineRowsEditor.swift
#	Tests/CompositionTests/ShippedTests.swift
#	Tests/CompositionTests/main.swift
#	Tests/EngineeringTests/main.swift
#	Tests/LineRowsTests/main.swift
#	docs/plugin-system.md

### c54761fe Stop listing rows as items among what the kit hasn't built

2026-11-08

K8 built rows as items and wholes, but its own pass over engineering.md left "rows as items" at the head of
the list of what later landings build, and the K12 merge carried the line on. The line now starts with what
is still to come.

### cfcc9775 Pin the registry's line for the kit as merged: an API's rows are items and move as wholes

2026-11-08

K8 (rows as items and wholes) and K12 (the api kind) were built side by side. K8 gives every kind
written as lines its items and its moves through `lineRows`, so once merged an API's endpoints are
items and rows that move ("row moves (endpoints) → api", "items rows → api"), which neither landing's
pin could say. The pin in ShippedTests and the guide's copy now hold the report as it is.

### d37bdac8 Drag rows: a session that writes nothing until the release, through the kind's own moves

2026-11-08

The owner's frames T4 panel 3 and T5 panel 3 drag rows by the pointer: status
pressed in orders and dropped between qty and price_cents in order_items, a
drop line at the gap and the target outlined; street to country dragged onto
the board as a ghost card. K8 left the hooks (Selection's ShapeItemActions.drag
and lead) wired and unused; this fills them for every kind written as lines.

LineRows' RowDragSession finds, each event, the shape under the pointer that
takes the rows (the spatial grid) and the gap nearest the pointer among the
lines it shows, and works out where the rows would land there through the
kind's own move, so the line is drawn where they go rather than where the
pointer is (an API places an endpoint under its header). Nothing is written
until the release; the source rows are drawn faded through a new layout input,
LineRowsLayout.faded, read as focused is; the ghost is the rows' carrier drawn
faint through a new core Session.ghosts (drawn as waiting shapes are, bare of
overlays, so no pill or chip decorates a card that isn't there). The release
is moveRows; a folded target unfolds; a read-only one is shaken and nothing
shows over it, rather than letting the drop fall through to the board.

A row's lead (a kind's LineModel.lead: a column's gutter mark, an endpoint's
method chip) drags that row at once, selected or not; its click goes a level
at a time, so ItemLead's click is told whether the shape was the only one
selected before the press (the press itself selects the shape).

Moves now go through the kind's model so a row keeps what it means by its
neighbors: the carrier and the rows left behind through applying(.delete), a
landing through placing(pasted:) and applying, a reorder through a new
LineModel.reordering. A header moves with the rows it heads, open or closed,
and ⌥↑ ⌥↓ with one passes a whole group (none past the first or last); the
person's selection, a header alone, is what stays selected, so a held key's
presses stay one run.

### 02c084a0 Keep an API's full paths through every move of its rows, and hold the drag to T4 and T5 panel 3 by the pointer

2026-11-08

K8 (rows as items, moved as wholes, on the pasteboard) and K12 (the api kind)
were built side by side; merged, an API's rows moved through K8's plain
block moves, which knew nothing of path-prefix headers, so ⌥↑ on an endpoint
selected as an item, a take-out or a paste into another API changed the full
paths pills, the picker and agents name endpoints by. The moves now go through
the kind's model (the previous commit), and the API's answers keep them as the
line editor does: reordering regroups what a header lands among or leaves,
placing puts a header that comes with its endpoints where a group can stand
without taking another's, and a take-out is a new API served where it was,
untitled, its name typed at once.

One rule for where a moved endpoint's path goes, shared by the line's move and
the items': under no header it takes its prefix along; under a header that
covers its full path it writes the rest of it, so ⌥↑ above the first header
and ⌥↓ back is exact (keyboard navigation's exact way back), where before it
came back as /orders/orders/{id}; under another header it keeps its own path,
as the design's file moved between folders. K12's line-move test is updated
to that: the endpoint passing back through /orders is /{id} there, so under
/customers it is /customers/{id}.

The ghost is drawn at 0.9 rather than the waiting shapes' 0.45: at that
faintness a card over a table's rows read as noise, and the frames draw it as
a card; the faded source rows and the drop line already say nothing has
moved. Tests: the kit's T4 and T5 panel 3 by the harness's pointer and by real
mouse events through a board's window, each Undo as Edit ▸ Undo says it; a
column by its key mark; every drag's keys giving the same result; an API's
moves by keys, menu, pasteboard and chip; and a rowDragEvent benchmark.

### bb4c7b6e Say the rowDragEvent budget and its first measure

2026-11-08

### 2417b1b2 Let a session that has ended lay out no waiting line as its band's rows go

2026-11-08

The band's rows dragged away (T5 panel 3) end editing on the press, and the
move commits before the editing view is taken down; the view still heard the
commit settle, saw its band's rows gone, and set the shape's layout inputs
back to a caret on its waiting line, so customers stayed a row taller than
its rows until something laid it out again. A session that is no longer the
shape's editing hears nothing of the board now; the shipped T5 drag holds
customers to its rows' height.

### efeb790e Carry a header's group in a cut and a copy, as a drag does, and refuse a lead drag on a locked shape

2026-11-08

K9's review found the moves disagreeing with one another. A header selected alone moved its whole
group by a drag, ⌥↑ ⌥↓ and the take-out, but ⌘X then ⌘V (the key route the topic file promises
for every drag) took the header and left its endpoints behind with the paths unchanged, so
rowsPayload now goes through the same withGroups the moves do. A press on a lead of a locked table
selected its row on every event and clicked on release, where a press on a locked shape's row
shakes: it now hands over to the translation, which refuses, and selects nothing. A block of only
headers is a path prefix, not an endpoint, in the names of its steps (a kind's headerNoun, nil by
default, so every other kind keeps its noun): Move Path Prefix, Cut Path Prefix, as the line editor
already said it. Also a lead is no lead zoomed out to bars, where its mark isn't drawn: a press
there moves the shape, as it does on a note. Real-press tests now cover endpoints cut and copied
into another API, a header cut alone and put on the board with its group, and the selection's
Move Endpoints to New API.

### 98cdf4f7 Draw a drag's ghost beside the pointer so its drop line is never struck through, and fade dragged rows zoomed out too

2026-11-08

The renders of T4 panel 3 showed the accent line cutting through the ghost's first row and the
target's own rows showing through its card, where the frame has the card at the pointer's right and
the line ending where it begins. The ghost is now level with the pointer, 6 points to its right
(RowDragStyle.ghostGap), opaque (Style.ghostOpacity 1: the frames draw a plain card, and 0.9 let
the rows under it read), and the line is clipped to its left edge; a drag that goes onto the board
puts the new table where that card is. Zoomed out the skeleton bars of the rows taken are drawn
faded too, in the table, enum and API (KitRows.fillFaded), where only the full look was before, so
a drag at 30% still shows what is leaving. rowDragFrame holds a frame mid-drag (400 rows of a
500-row table over 4,000 shapes) to a frame: 3.4 ms the first time it was measured. A doc comment
that had slid onto chipRect goes back to drawEndpoint.

### 418e0546 Merge branch 'refs/heads/eng/k9' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

### 4c3cc822 Read OpenAPI into an API and its types, through a YAML subset of the kit's own

2026-11-08

The owner's E1 panel 4: ⌘V of billing.openapi.yaml lands the API and its typed notes at once. This is the reading half, pure,
and the put's one new door. YAML is a subset reader in the kit's Readers part (decided 17) into Types' ordered SchemaValue, so
YAML and JSON reach the OpenAPI reader as one tree and endpoints and fields keep the file's order; what it can't read (anchors,
tags, flow over lines) is refused whole, so ⌘V does today's thing. The OpenAPI reader takes 3.0 and 3.1, converts schemas to
2020-12 so Types has nothing to warn of (required held to its object's properties, a boolean exclusiveMinimum a number,
nullable a null type), makes inline objects types named for their operation, and groups endpoints by Group by Prefix's rule,
written now as APIGroups.byPrefix so K16's command runs the same function.

A schema's $ref must name its type note's id, and a type pasted again must merge with what it holds: neither is known when the
text is read, since the reading is cached per pasteboard change and the put decides what's found. So Draw's put gains late
values (written once every name is found or made, told whether the file had the shape) and a statement's admits (a type finds
only a note that is a type, never a plain note of the same name); found shapes' titles now key values too. Rejected: picking ids
in the reader (a cached reading would reuse them) and rewriting reserved ids in values after the fact.

Types' newTypeKind is public, so the kind a pasted type is comes from New Type's rule, never a literal; the endpoints writer
binds a type the same run draws with schema:, as the comment always said it did.

### b8424869 Paste OpenAPI as shipped: the API and its type notes land at once, selected, one step

2026-11-08

E1 panel 4 held in a real window with ⌘V presses: billing.openapi.yaml as a file lands the billing API above its StripeEvent and
Statement notes, all three selected, the bodies bound to the notes as pills, nothing on any of them for Types to warn of, and one
Undo, "Undo Paste OpenAPI". A 3.0 file's $ref points at its note by id and allOf makes the type build on its base. Pasted again,
the API and its types update in place by the plan's names (endpoints by method and full path, types by title, properties by
name), and what the person added by hand, an endpoint, a field, the type's color, stays. A plain note that shares a type's name is
left alone. Query parameters are kept after the path's in an endpoint's parameters, which its card doesn't show yet; the kinds'
descriptions say so.

### 4b1029b0 Pin the registry's line for the kit with its OpenAPI reader, after SQL's

2026-11-08

### ab4e3cf9 Make a pasted API as wide as its paths, and leave a found one's width as the person left it

2026-11-08

Seen in E1 panel 4's render: the billing API came down at a new API's 420 points and cut /customers/{id}/statements short, where
the frame shows every path whole. The API kind says how wide its rows show whole (APIDrawing.wholeWidth, as drawEndpoint lays a
row out, at most 760), the reader asks it (the Readers part now uses APIs), and Draw's put takes a width for a shape it makes
(DrawPut.Shape.width, a size: of a width alone); a shape the file has keeps its own, so a paste again never undoes a resize.

### a8876c55 Make Paste OpenAPI safe to paste twice, and read what files say as they say it

2026-11-08

A review of the paste found it wrong in the places a real spec reaches first. A $ref
pointer outside the components that leads back to itself recursed until the stack ran out
(a crash on a paste); `version: 1.0` landed as "1" and `1.10` as "1.1", because YAML's core
schema reads them as numbers (the reader now keeps the written text of a version, title,
summary and operationId, `YAMLReader.read(textKeys:)`); `nullable` beside a `$ref` or an
`allOf` with no type was dropped (now the schema or null), and a $ref into a component's
allOf part pointed at a path the folded type no longer has (it follows the fold now).

Pasting the same file again is now no change and no step: `joined` kept every held member
where it stood, so a schema written `type, required, properties` came back reordered and
was rewritten each time. A response the file no longer has is dropped on a paste again
(`wholeResponses` on the item, so draw's own partial lines still leave the rest). Bodies,
responses and `is` bind to the put's notes by id, never by title, so an API titled as one of
its types (`Pet` beside a schema `Pet`) no longer points its bodies at itself; the put keys
every shape by its id for that. A type name two files share is one note holding the first
file's schema: late values of a name written twice are kept as plain ones are, where the
last had won. A query parameter a path parameter has the name of is dropped, since the
card's field for the path's removed both.

What a person meets first, from the E1 frame: the type notes land as tall as their rows
instead of the note's default (a Dimensions a statement may give), a plain 200 is left off a
row beside its type (`→ Statement`, as drawn; the card and words keep it), a text with no
title is an API called API, and VoiceOver hears "Pasted API and 2 Types" (`DrawPut.labels`).

Not changed, and why: names differing only by case were reported to collapse to one note;
the put folds titles by whitespace alone, so they are two, which a test now holds.

Tests: the same file again, Undo and Redo of a paste and of a paste again, two files, beside
a selection with Tab and Shift-Tab, an API named as its type, heights, widths and the
status, nullable, allOf pointers, a looping $ref, numeric versions, and a 500-endpoint spec
read in 0.2 s of the main thread.

### 41412ff4 Merge branch 'refs/heads/eng/k13' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

# Conflicts:
#	.claude/rules/engineering.md
#	Sources/Engineering/APIs/APIDefinition.swift
#	Tests/CompositionTests/main.swift
#	Tests/EngineeringTests/main.swift

### 4f4fffae Connect an API: writes, reads and calls as titled channels, one release list for every connection

2026-11-08

K14 of the engineering kit (E4, E7 panels 4 to 7): an endpoint writes or reads a table and calls an endpoint, and the
three ways in the brief promises (words in the card, a port's drag, ⌘L's picker) make the same arrow from the row.
The plan put a relation's meaning on channels, which already are "a kind of connection" (decided 6), and its color on
a pill while the line stays ink (decided 25, departures 7 and 9), so Connections learns a channel's title and tint and
draws its pill (ConnectionPillsPlugin, its own value so a list without Adornments leaves it out), and `anyKindMayStart`
lets every kind with dots start `calls` without opting in (E5's storefront calls the API). Writes and reads are not on
every channel: a subboard is no table.

The release list moves from Types into Connections (decided 10): `ConnectionMade` is now every plugin's answer to a
connection just made, a port's or Connect's, nothing, settled or offers, and the offers are one list, each plugin's
rows, a rule between, gray Plain arrow, each row the pill a pick would put on the line. Connections answers first:
a connection drawn on a titled channel that two or more titled channels fit is drawn plain until a pick, so Undo of
"Change Relation" returns to the plain arrow and never to a relation nobody chose; one fits and nothing asks; an
untitled one (a note link, a subboard to a subboard) is left for Types, whose relationship types are now its own
plugin value answering after the channels (Types imports Connections), unchanged in behavior. Arrows no longer wires
Types in.

The card's relations are lines of what the row doesn't hold (each is its arrow), so LineRows gains a card list
written apart from the row in a step of its own (`list(_:grammar:get:writing:)`) rather than turning APILines' rows
into a wrapper as a column's key is. A path-prefix header is no end of anything (`PartFrame.isConnectable`). ⌘L's
reach goes by the channels a connection would start on where it starts (a row's or a side's dots), so a note lists
endpoints, an endpoint lists tables and endpoints file-wide, and a table still picks tables; ⌘L on a row selected as
an item opens on the row. A pill for an endpoint draws its method chip as the row does (PartLead.chip carries its
color). The calls blue of the frames sat on the accent's own hue, so the lights' rule turned it 16° toward cyan.

Also what K8 and K10 left: rows pasted on another board bring their arrows back through pills (Connections'
`reachingFarEnds`, which LineRows already can call, so no point is needed), and the core's stand-in lookup also
finds a pill put down earlier in the same step, so a far pick or a script that then removes or moves a row reaches it.

### 5622a5e9 Fix what K14's review found: a card line never costs an arrow, calls end on endpoint rows, headers are no end by name

2026-11-08

The card's relations lines and the release list read as one design (an endpoint's connections are its arrows), so the
review's fixes keep to it: what a line says is what an arrow is, and a line that doesn't read must never be the reason an
arrow goes.

Calls end on an endpoint's row alone now (Calls.isOnEveryChannel false): a subboard or a note called as a whole made an
arrow the card printed as `calls Web` and could not read back, so the next edit of any relations line deleted it. Anything
with dots still starts a call (anyKindMayStart), and ⌘L from an endpoint no longer lists whole shapes. The card lists only
the arrows on the board shown, each once (one leaving a pill of the row on another board, or one carrier a pill that finds
several shapes shares, was a line the card could not change and reported as written); a line edited into words that read
to nothing refuses with the shake and keeps what was typed while an arrow would go with it (LineCard's list is told how many
lines read to none); a line changed to another target re-aims the same arrow, keeping its id, label, color and bend, where it
deleted and made a new one; two lines alike are one arrow.

A path prefix's header is no end by name either, not just by drag: PartName.isConnectable (the API sets it) is what the
connector (registry.connection), `canvas draw` (cannot_connect) and ⌘L's picker go by, so ⌘L on a header or a header item
shakes instead of opening a picker that lists nothing; a part the shape doesn't list, which a binding through a pill names,
stays an end.

The release list: Connections takes a drawn channel off only once the list is known to open (offers say drawnPlain), so a
plugin after it that settles the connection no longer leaves an arrow plain with nothing offered; the row's faint note,
built by nobody, is dropped, and NSMenuItem was checked to keep the attributed title when the title is set after it (a test
holds it). VoiceOver says the relation on its arrow ("Arrow, from X to Y, writes"), a scoped contribution of the pills'
plugin. The card's table offers say their board as the frames do, the board shown's too.

What K8 and K10 left: rows taken out into a shape of their own on another board bring their far arrows back through pills
(the pill lands against the new shape's planned box, placePill(planned:)), and a pill brought in inside a pasted board's
contents is reached by removeParts and moveParts of the same step. A bitmap test holds a row pill's method chip in light and
dark, and faint while its shape is not public.

Left: the far pick's pill lands where Draw lands every far pick (right of the API, past the tables), so panel 4's line
crosses refunds; that is the placing rules' to settle for keys and calls alike, not this landing's. Types' release tests
still call connectionDrawn (it shares its work with the answer they now also cover directly).

### d67ed97a Merge branch 'refs/heads/eng/k14' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

# Conflicts:
#	.claude/rules/engineering.md
#	.claude/rules/line-rows.md
#	CLAUDE.md
#	Tests/CompositionTests/ShippedTests.swift
#	Tests/CompositionTests/main.swift
#	Tests/EngineeringTests/main.swift
#	docs/plugin-system.md

### d5828ced Mention a row, and give the panel a row as its subject

2026-11-08

A row of a table or an API is named across the file as its shape is: mention text gains @[label](shape:UUID/row:ID), and
MentionRun.mention carries a PartAddress, so the compiler found every reader. A row's mention resolves to its shape's row by
its live full name (an endpoint's method chip in the pill, a column as table.column), dashed when the row is gone, kept per
shape so a commit re-resolves only the rows of the shapes it changed. Its edge ends at the row's shape with the row as its
target part. A row moved to another shape is renamed where it went by the core: ShapeNaming.renamingParts, found through
Topology's index of what names a shape (standInLookup's namers), in moveParts' own step.

The panel takes a row as its subject (one shape selected and one row as an item, or the row being edited, the core's new
editingPart): RowDetails gives a kind's rows tabs, Neighbors' Connections among them, with lights that say whether they
serve shapes, rows or both. Work in progress: queries' ::part, the kit's tabs and lights, tests and docs follow.

### a5674b30 Ask queries at a row, and give a row its panel's tabs in the kit

2026-11-08

::part(<row>) is CSS's own pseudo-element, the one form an anchor of the edge words takes for a row (#S::part(R)): the parser
refuses it anywhere else, and the engine counts only the edges whose end at the anchor is that row. A selected endpoint shows
its Endpoint tab (its card's fields, read-only) and its Connections, the kit's lights listing what calls it, writes and reads;
a column, Keys To and Keyed By.

### 2b510033 Hold mentions of a row, ::part and a row's panel to tests, and list a row's own relations before what mentions it

2026-11-08

The kit's lights ship after the shapes' six, which keep their places (and the indices the hover and benchmarks read); a
row's lists put the lights that serve rows alone before those that serve both, so a selected endpoint's Connections read as
E6 draws them: Calls It, Writes, Reads, then Mentioned By.

### 9adf82d3 Say a row's panel and mentions of a row in the topic files, the guide and the skill; redraw the panel as rows are selected

2026-11-08

Selection's items were unobserved, so a panel whose subject is a row didn't follow ↑↓ between rows of the shape selected:
itemsVersion is bumped as they change and read by selectedItems. A shape's tracked rows are resolved with one lookup and one
read of its parts.

### 2a0e25b1 Set a row card's values from the leading edge in the panel, as its lines read

2026-11-08

### 392d231e Refuse ::part inside :has(...) too, so a row names an edge word's anchor and nothing else

2026-11-08

The rule is that a row is allowed only as the whole anchor of the six edge
words, but the parser's walk into a compound's words skipped the filters of a
:has(...) item: `:has(> :connected-to(#S::part(R)))` read cleanly and answered
nothing, `:has(> :is(#S::part(R)))` matched S as a whole with the row dropped,
and neither said why. The walk is now one function over a compound, which a
:has item takes like any other (its own row refused, its words looked into), and
the plan attaches a row only to the words that read an edge's end there
(Word.anchorsRow, shared by the parser and the plan) so a word that slipped past
the parser would still not misread one. QueryLanguage's header no longer says
every pseudo-element is refused.

### 650a24a3 Make a row's mention cheap to draw and complete to follow, and test the ways a person follows one

2026-11-08

Review of mentions of a row found that a row pill costs its whole shape on every
frame (the canvas resolves each pill to build the memo's key, and a row was
found by reading all of its shape's parts: an API's every endpoint with its full
path), that the open of a file resolved each mentioned row with a read of its
shape's parts of its own, and that several ways a person follows or finds a row
mention had no test or acted on the shape instead of the row.

- Parts are read once per shape and record (PartNameCache, held while the shape
  is the record it was read from, so a changed shape is read again whoever's frame
  it is; the count is a debug counter a test holds) and once per shape for all its
  mentioned rows at open, on a mention edge change and for a file put in place.
  Reading the state's kept rows in the drawing path was rejected: nothing
  observes it, so a rename could leave a pill stale.
- Picking a row in the @ picker no longer makes its shape a recent pick, a shape
  the person never picked.
- With rows of one shape selected as items, the canvas's Show What Mentions is
  about those rows, as the panel's Mentioned By is.
- Text measured from itself alone gives an endpoint's pill the chip's width it is
  drawn with: it measured a symbol's slot and the method's letters, 16 to 21
  points wider (measured against the drawn width; now equal).
- Tests: the ⌥Tab part and Return, a double-click, the pill's menu, Go to Mention
  by its chord and how a row pill reads aloud, Show What Mentions for a row, a
  row followed from another board, a move renaming a mention on another board in
  the same step (Undo, a locked one left alone).

### 135a9313 Hand the keys back to the canvas when a row stops being the panel's subject

2026-11-08

A row's panel comes and goes with its shape still selected (the row deleted or
undone, the caret leaving it), and the panel's views are replaced under whatever
had the keys: with the Connections list focused and the row deleted, the keys
fell to the window and nothing claimed them. The shape's panel already reclaims
them when its views are replaced, but only on a change of the selection. The
panel now asks for them back on a change of the subject too, which acts only when
the window has the keyboard. Confirmed by running the test without the line (the
keys stay on the window) and with it. A test also holds that an endpoint's pill
measured from its words is as wide as it is drawn.

### 082bda7a Hold the core's renaming of moved parts to core tests, and say a row as the panel's subject where the docs list what each topic covers

2026-11-08

The rename of a moved row's mentions moved into the core (moveParts) because a
plugin's handler couldn't reach Topology's index or another board's read-only
rule, but only Mentions' tests ran it, with one note on one board. CanvasTests
now hold it over a leaf of their own: a name of a row in a kind's list, set,
dictionary, optional and struct and in an added value, on this board and another,
a read-only shape left as it was, a shape the lookup doesn't give left as it
was, and Undo giving the names back with the move; and the editing part (nil
unless a shape is edited). selectedItems being observed (itemsVersion, now above
its own doc comment instead of splitting items') and the row as the subject are
in selection.md and the map's lines for the detail panel and neighbors.

### 7bbcb8e9 Merge branch 'refs/heads/eng/k15' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

### 655e0c90 Change and retire an API: the method chip's menu, Deprecate Endpoint, New Version, Group by Prefix, and an endpoint of its own

2026-11-08

The owner's E3 panel 4, E5 panels 2 to 4 and E6 panel 2: an API's rows change in place and retire, each as one named step, and
one row taken out stands alone. The method chip is the row's lead (decided 21): its click pops the five methods with the current
checked and highlighted, and the card's method line, Change Method ▸ for a selected row, Space on it and typing over the method
are its keys, every one "Change Method". Deprecate Endpoint is the card's toggle; the row's chip is drawn hollow at 55% and its
words at 45%, and an old version's whole content at 45% on unchanged paper. New Version marks the API deprecated and puts a copy
beside it whose title, server and version are bumped, keeping the rows' ids and copying the arrows the rows start (arrows into the
old one stay: a storefront still calls v1). Group by Prefix flattens the rows to full paths and runs APIGroups.byPrefix, the rule
the OpenAPI reader already uses, keeping a header's id where its prefix survives, and makes no step when nothing changes.

One endpoint taken out of an API is the `endpoint` kind (decided 20), under the row's id so its arrows follow; several are still a
new API. LineRows learned this generically rather than the kit special-casing it: a kind may give a take-out of another kind and
name its step, a kind may be one row that goes with its row (cut, moved or deleted, the shape goes), a kind may take another
kind's rows (an API takes an endpoint dropped on it or pasted in), and a lead may do more than select (Selection's items gain a
lead press for Space and VoiceOver's "Method, PATCH" button). The endpoint is written as lines for moves only, never edited in
place, so it opens no waiting line.

An API and an endpoint now take their bound arrows, as tables do: "Delete Endpoint and 3 Arrows".

The audit holds `endpoint` as the kit's id now, so MentionsTests' fixture kind is "handler".

### b00b61cc Hold K16 to the app: E5 and E6 by real presses, an endpoint taken out selected whole, and say it in the docs and the skill

2026-11-08

Driving E5 panels 2 to 4, E3 panel 4 and E6 through a board's window a press at a time, with a picture after each, turned up
three things the unit tests didn't: a one-row take-out landed with its row selected rather than the card (E3 panel 4 draws the
whole card selected), so a shape that is its row is selected whole; Change Method ▸ sat with the API's own commands, away from
the row it acts on, so it moved beside Take Out Endpoint; and zoomed out the endpoint's derived title was printed over its card
where every kit title is a bar (decided 19), so a derived title can now be drawn as a bar too.

The shipped walk holds each Undo as Edit says it: Change Method, Deprecate Endpoint (the storefront's call kept as it was, no
mark of any kind), New Version, Delete Endpoint and 3 Arrows, Delete API and 3 Arrows with storefront's pill for the row left
dashed and its arrow kept (E6 panel 3), and Take Out Endpoint by the mouse with its three arrows following and its row named by
agents as an API's row is. The endpoint fixture holds every member, and the census, the Connections tab, the query vocabulary
(the endpoint is the one kind whose title is worked out), the card's stops and the registry report pins learn the new kind.

The topic files, the guide, CLAUDE.md's map and the canvas skill say what landed; the skill tells agents an `endpoint` is one a
person took out (no statement draws one) and how `deprecated` reads. Deleting an endpoint's row still reaches an arrow through a
pill for it on another board (K10's rule for rows), while deleting the whole API leaves that pill dashed with its arrow: both are
what the plan says, and the step names count what went.

### 822d5125 Fix what K16's review found: a cut after New Version stays a move, retired rows are heard and drawn once, an endpoint of its own answers Space

2026-11-08

New Version gives the copy the same row ids on purpose (the old and new
version are twins), but a cut's paste decided it was "pasted already"
by asking whether any shape of the kind held those ids. So after New
Version every endpoint cut from either version pasted as a copy: its
arrows came back under new ids, the keys on other boards that reached
it through a pill were never put back, pills and mentions did not
follow, and the step was named Paste Endpoint instead of Take Out
Endpoint. The same check read every shape through the payload's kind,
so a cut API row pasted on the board (now an endpoint) was invisible to
it and a second paste moved again. A cut is now consumed by the shape
its first paste put the rows in (RowCuts, by the cut's token), plus the
shape it was cut from for a cut that was undone; each shape's rows are
read as its own kind reads them. Undoing the paste frees the cut again.

The rest of the review:
- New Version of several APIs places each copy clear of the copies
  before it (Surroundings.near(avoiding:)), where it used to ask the
  board alone and stack them.
- A retired API, row or endpoint of its own says "deprecated" to
  VoiceOver (states on the shape, a word on the row's spoken name and
  label), zoomed out its bars are faint (an endpoint's, and a retired
  row's in an API's skeleton).
- The fade is one transparency layer the size of what it fades, not the
  clip, and is not applied twice: a retired row in an old version is
  faded by the version, not to a fifth of its strength.
- Space on an endpoint of its own selected whole pops its method menu
  (ShapeItemActions.pressWhole, defaulted), and the key is in the
  Keyboard Shortcuts window (keyHint ... while: .canvas).
- Group by Prefix tells VoiceOver how many groups it made.
- Tests for the zoomed-out endpoint (paper, bars, title bar, no cover,
  retired), the faded words in bitmaps, the twin cut and the double
  paste, two neighbours versioned at once. Left as documented: while a
  retired row is edited its line shows the chip filled, because the
  line is read from its text alone.

### a6e29412 Merge branch 'refs/heads/eng/k16' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

# Conflicts:
#	.claude/rules/engineering.md
#	Tests/CompositionTests/ShippedTests.swift
#	Tests/CompositionTests/main.swift
#	Tests/EngineeringTests/main.swift
#	docs/plugin-system.md

### f0bd5a14 Asking about tables and APIs: :route, rows at a connection's ends, tests inside list attributes, --ask's tables and apis

2026-11-08

An agent asking which endpoint writes refunds got the API and nothing about the row the arrow leaves, couldn't ask for a
column inside a table's list (K1 found Queries refused any test inside a list attribute), and --ask was told nothing of the
kit's shapes. Queries gains only what's generic: a part names point (`registrar.queryPartNames(of:)`, one plugin a kind,
read off the main actor as a named shape's name is, since the registry's `parts(of:)` is main-actor), so a connection's end
says `row`; a path test inside a list attribute, an item at a time; and an object whose schema says the member it reads as
(`Properties(readsAs:)`, KindSchema's `x-canvas-reads-as`), so `[columns.type="uuid"]` reads a type's words and
`[values="paid"]` an enum's text, with no kit meaning in the engine. The kit's Agents part gives `:route("…")` (a
parameter is any parameter, no method any method; APIs only until the endpoint kind lands), its kinds' row names, and the
`<tables>` and `<apis>` ask facts, capped at 8,000 characters each as `<fields>` is. The plugin joins no kit: words
never switch.

### aba68460 Ask about tables and APIs in English: the prompt's section, the kit board and its cases, the skill

2026-11-08

The owner's rule for a changed Haiku prompt is a small eval before it's done: the kit board (QueryKitBoard, the fifth file)
and cases k01 to k12 (file kit, category engineering), their references answered offline here, the live round the
owner's. The prompt says the four relations and their direction, and that a question about a column or an endpoint finds
its table or API (table[columns.name=…], :route) or its arrows (arrow[channel=…]); <tables> and <apis> are described with
the other blocks. queryKitBoardTests run the board through canvas as built: rows at keys', writes' and calls' ends, :route
with its routes, tests inside the lists, relations, and --ask's request carrying both blocks, the table the question names
first. The skill's query.md, engineering.md (its query blocks, replacing K1's "isn't built yet"), SKILL.md and
query-prompt.md teach it; the topic files and the guide say it.

### 5765eb89 The registry report and the vocabulary name the kit's words for agents; lists without Queries leave them out

2026-11-08

The report says each kind whose parts are named (`query part names of table`), so two plugins naming one kind's parts are
told apart. The query benchmarks' lists without Queries, or without the kit, leave out EngineeringAgentsPlugin too, as they
leave out every plugin that fills Queries' points.

### 362bb643 Ask about tables and APIs by what they are called now: a rename is found, a slip is refused, nothing typed leaves the machine

2026-11-08

K18's review found the queries and the blocks `--ask` sends disagreeing with the card. A column's type and an
endpoint's body read as the words they were written in, which a rename of the enum or the type note leaves behind:
the card, Find and `<tables>` said the new name, `table[columns.type="order_state"]` found nothing, and `--ask`
wrote exactly that query from the block it was given. An object's schema can now say, besides the member it reads
as, the member that names a shape (`Properties(readsAs:namedBy:)`, `x-canvas-named-by`): the engine reads those
shapes' names before the test holds and compares the name now, the words only where the shape is gone or out of
range. Rewriting the words in step on a rename was rejected: the rows are deliberately left alone by a rename (Find
reads them again), and a rename would commit to every table that uses the enum.

A member the kind's closed schema doesn't have (`[columns.nam=…]`, `[badge.lable=…]`) is refused with the nearest
member and the members, like any other slip, where it was answered as none, which `--ask`'s repair turn takes for
true; open objects (`fieldValues`, any JSON) stay with their plugin's warning. That also closes PathTests' old
`meta.nope`, which no shape could hold. Orderings on a list that reads as a member are refused as on any list.
`:route` with no path, or two, is `bad_argument` through a new `refusing:` on the text word, a parameter inside
a segment (`{name}.json`) is anonymous too, and a row with no path yet is no route.

`<tables>` and `<apis>` hold to "never a value": a column's default is the word alone, no row's unread words go,
a body's and a response's type are the card's names, a key to an untitled table is named as the block names it, a
container is a database only if it is one, and a table wider than the block is cut at a `;` with its name kept.
"Which endpoint writes refunds?" is the arrows into the table (`arrow[channel=writes]:ends-at("refunds")`, whose
`from.row` names the endpoint); `:edge-to` stays for "which API". Reading 2,000 endpoints' full paths was a scan
back to the header for each (550 ms in a debug build for `:route`), now one pass (19 ms).

Tests: the new schema keywords and walkers in CanvasTests, renames, closed members and orderings in QueriesTests,
EngineeringTests' agentTests, and CompositionTests' kit board across a subboard (a key and a call through pills,
the type note and the enum renamed).

### cc71f5a9 Hold the prompt's new arrow example to the lists its test reads

2026-11-08

The endpoint example is a query the story file refuses for its title, so it goes in the refused list, and the bullet no longer
leaves a bare :ends-at fragment outside both lists.

### 0cc5ab3b Merge branch 'refs/heads/eng/k18' into claude/software-engineering-diagram-plugin-03825f

2026-11-08

# Conflicts:
#	.claude/rules/engineering.md
#	CLAUDE.md
#	Package.swift
#	Tests/CompositionTests/main.swift
#	Tests/EngineeringTests/main.swift
#	Tests/QueriesTests/main.swift

### d6daa68b Name K15 and K18 among the kit's landings in its topic file

2026-11-08

K16's merge rewrote the list of the kit's landings and K15's and K18's didn't touch it, so the list
said K16 had landed without the two merged beside it. It now names all three.

### 21911c3b Expect the method line among an endpoint's card lines in its Endpoint tab, now that K16 and K15 have met

2026-11-09

K15 (a row as the panel's subject) and K16 (change and retire an API) were built side by side. K15's
Endpoint tab shows the endpoint's card lines as the card prints them, and K16 added a method line to
the card, so merged the tab shows it too, which is right. K15's test pinned the lines without it; it
now expects the method line and its value.

### 1f291ee2 Make room below a shape that grows: a best-effort push down, in the step that grew it

2026-11-08

The first UX walk found a table that gains rows growing straight down over the table below it, the lower
one's title pill then drawn over the upper's rows. The owner's call: push what's below down, as a best
effort, and leave complex layouts to the person. So the rule is small and predictable, never a layout
engine: when a step writes a shape of a kind that makes room (`MakesRoomAsItGrows`) taller at rest, each
shape below it in its container (or on the board) that its new bottom comes nearer than twice the
containers' gap moves down by as much, in the same step, keeping its gap, and pushes what it reaches in
turn; a container the push takes past its bottom grows to hold it the gap inside, and pushes in its own
container. Read-only shapes stop it, a read-only container doesn't grow, a step moves at most 200, a shape
the step itself put in or moved stays where the step put it, shrinking pulls nothing, and only writes push:
"at rest" lays the shape out without what plugins set for it while it's handled (the waiting line, the
width while typing), so typing and folds move nothing.

The reach is twice the containers' gap rather than plain overlap: the walk's own case left the frames 5
apart with the pill already across the rows, and 32 clears a title's row (27) without the core knowing
titles. `editor.transact` runs `Transaction.makeRoom()` as the body finishes, before the commit, so one
Undo takes the growth and the moves under the step's own name; it's public and runs once per growth, so
a body can run it early and read `madeRoom`. A step on another board taken in (`take`) makes room there.

### e367a8e0 Say what a draw's growth pushed, hold the push to the kit's kinds and the walk, and write the rule down

2026-11-08

An agent that gives a table columns moves the tables under it now, so its report has to say so:
`canvas draw` runs the push itself before reading anything back and lists what moved beside `changes`
(`moved`: kind, title, id, where it is, how far down), only when something did; a dry run says it and
moves nothing. A top-level list rather than a row per pushed shape: a push has no statement of its own,
and a row's `did: moved` already means the script moved it.

The level pass sorted members by their ids' strings and asked every member whether it stays: a table
grown on a board of 4,000 shapes took 18.7 ms. Sorted by stack order, and asked only of what a push
reaches, it is 3.8 at a load of 57, reported, not held: a level is read whole, the push's one cost
that grows with the board. The scope's budget, a column of 50 tables pushed in a database, measured
1.45 to 1.71 ms under the same load, so two field keystrokes.

Tests through each layer: EngineeringTests (a table, an enum and an API in a database, the database
growing and pushing on the board, a locked table staying), and CompositionTests through a board's
window (the walk's four typed columns, products' pill clear of customers' rows, one Undo a column;
Paste SQL again; draw's `moved`).

### 5ed6314a Make the push below a grown shape measure what a step wrote, find what it reaches by the index, and never run into what the step put down

2026-11-09

The review of the first U3 build found the push trusting views as writes and
costing the board. A long line typed in a table widened it as a provider
answered (LineRows' width), and a folded table being edited showed every row
(RowFolds), so a Return pushed shapes that are under only the temporary
widening, or by the unfolded growth of a table that folds back. The resting
reading now says it is at rest (`LayoutReading.isResting`) and those two
providers answer as at rest; the across test uses the grown shape's widest,
before and after, so a table that grows wider as well pushes what is under its
new width.

Shapes the step put in or moved used to stay still, so a push could slide a
table onto one the same draw had just put down. They are pushed like any
shape now when the growth reaches where they sit; what stays put is a shape
the step both moved and grew (it is where the step meant it, so it grows
nothing), tracked by `roomShift(of:)` so a member a pushed container carried
isn't taken for one the step placed. A step over another board carries the same
(`placedElsewhere`) and its pushes reach `madeRoom`.

A growth on the board itself read and sorted every top-level shape (3.8 ms at
4,000 shapes), against "a commit costs what it changes". With the editor's
index kept the push asks it for the band a pusher reaches (`LayoutSource.nearby`,
`ShapeIndex.ids(touching:)`, never building the paint list for it) and adds
what the step wrote; a container's members are still read once. `Transaction.
makesRoom` lets a body that put every shape where its plan says turn it off.

The reach stays 32 world units, whatever the zoom: a push that depends on the
view would make an agent's draw and a person's typing differ, and a title's row
is 27 view points, so it clears the row at 84% zoom and up; the docs say so.

### 441ec88c Leave a drawn table that grew to the push, keep a document's plan whole, and hold the push to what it measures

2026-11-09

Draw settled every restated table whose stored height changed before making
room, so a table given `columns:` at the bottom of a database was nudged up over
the table above and the database never grew, while typing the same columns grew
it. A restated roomMaking shape that grew where it is is now left to the push,
which grows the container and pushes what is under it. A row's `did` reads the
box less what the push moved it, so a table the script restated unchanged that
only the push moved is `unchanged` and listed in `moved`.

A document (`canvas apply`, the digest through it) puts every shape where its
plan says at the size it will have: pushing a shape the plan placed on purpose
would undo its layout, so `DrawOptions.makesRoom` is off for it, and on for
draw and for a paste.

The benchmark left 40 under the database's last table, so only its first run
grew the database and the best of nine missed the board's pass; the gap inside
is 16 now and every run grows it (0.56 ms), and the board-level growth, which
the index brought to 0.17 ms, is held to the same two keystrokes. The new
shipped tests cover draw in and above a database, draw's rows, Paste SQL again
with a table more, Paste OpenAPI again and `canvas apply`; the topic files and
the skill say it, and the new shipped test is on the paths of the files it
belongs to.

### 18dbe6cd Merge branch 'refs/heads/eng/u3' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

# Conflicts:
#	.claude/rules/engineering.md
#	Tests/CanvasTests/main.swift
#	Tests/CompositionTests/main.swift
#	Tests/EngineeringTests/main.swift

### aea3dd82 Keep what lands in view: reveals by the least pan against the view the inspector will leave, Insert in view and top-aligned, keys beneath cards

2026-11-08

The first UX walk drove the kit and found the view working against the person: a table pasted with ⌘V and named at
once sat under the inspector while its name was typed (the reveal judged the view before the inspector slid in, and the
title field's keep-in-view then stopped the glide short); ⇧↩ centred the new table and pushed its neighbour off screen;
Escape from a table zoomed out to fit its whole database; a new API's pill landed under the title bar; a key between
stacked tables flipped across one while a row was typed; keys struck through the tables they passed.

- The host tells the editor the edges its chrome is headed for (`coveredEdgesAhead`: BoardChrome reads the inspector's
  rule for the selection as it is when asked), and `unobscuredViewport` is that part, as `cameraTarget` is the camera
  as headed: fits, reveals, Insert's spot and draw's view all count an inspector a selection just made. What a
  selection keeps in view as the inspector slides in still judges the laid-out part, so a shape under it is panned clear.
- An editing view's keep-in-view during a glide sends the glide on rather than stopping it where it is.
- `revealIfOffscreen` pans the least (`animateCamera(toShow:)`), the title's row counted, never centring; a shape put
  down beside another keeps that one in view when both fit (`placingBeside`, Insert's, and a paste's or take-out's
  beside); only what can't fit zooms out. Escape and ⌘↑ to an enclosure leave the camera alone when any of it shows,
  and otherwise pan, never zoom.
- Insert's spot, for a person (`PutBeside`): beside a shape top-aligned on its left or right (`top level with`, as T1
  draws two tables), on a side in the clear view with the row above it before one out of it; anywhere, the nearest
  ring spot in view first (DrawScript's `landsInView`); a new type note the same, so "New type …" lands in view.
  `canvas draw` places as before.
- Two row ends are sided together: rows whose spans overlap both leave the right, so a line widening as it's typed
  never flips a key (rejected: remembering the side an arrow had, which geometry has nowhere to keep).
- An arrow with an end at a row is painted just below the lower of its shapes (`paintsBelowAnchor`), however made, so
  cards cover it where it passes; a deliberate departure from tldraw's arrows on top. Adding one rebuilds the paint list
  rather than appending.

### a8a525a3 Light a focused arrow whole, name a titled shape in Find's row, and say Enum in a new enum's pill

2026-11-08

From the UX walk: ⌥⇧Tab to a key left a small ring at the table's edge and the line black, so nobody could tell the key
had the keyboard (T7 panel 4 lights it whole); Find's row for a table hit read "weight_grams int" with nothing saying
which table (T6 panel 4: "products  weight_grams int"); a new enum's name pill read "☰ um", the caret over its
placeholder-less chip.

- A part may stand for shapes (`ShapePart.lights`): while it has the focus they're outlined with the selection,
  besides its ring. A connection's part lights its arrow.
- A Find contribution may say its text names the shape (`names:`, Titles' title): a row whose first hit is elsewhere in
  the shape leads with the name, the snippet after it faint; VoiceOver hears the name first too. A hit in the name is
  the snippet alone, as before. Still one row per shape, orange hits.
- An enum's and an API's title field get their placeholder, as a table's has.

### 506e43d0 Say every placement and rename to VoiceOver, and keep the type list open while longer types still fit

2026-11-08

The walk's announcements held every column commit but nothing for Add Table, Add Enum or Rename Table, the steps the
frames start with; and the type list vanished at `time`, `int`, `text` and `date`, as though timestamptz and int8
weren't there, because a listed word equal to what was typed closed it so ↓ could go on to the rows (T4).

- The core's put (a tool's click, Insert, ⇧↩, a slash command's insert) announces its step, "Add Table", once.
- LineRows announces a rename as the caret leaves the title's field, when the name went into the kind's rename step;
  a name typed into the step that placed the shape isn't said again.
- The list closes only when every offer is the word as typed. Otherwise the word is first and highlighted, and ↑ ↓ on
  it are the line's, so T4's `uuid` typed over as `int`, then ↓, is still the next row.

### c57d2edf Hold the inspector still through a row's drag, and keep a row's line whole at rest by writing the width it needs

2026-11-08

From the walk: pressing a row's lead selected its table at once, so the inspector slid in mid-drag over the table being
dropped into; and an API's paths, a table's long Postgres types and a pg_dump's `character varying(255)` were cut short
at rest while the focused line widened the shape, which then jumped narrower as the caret left.

- A press on an item's lead selects the shape only once it turns out to be a click (then runs the lead's click, as
  before); a row dragged from an unselected shape leaves the selection, and the inspector, as they were until the drop.
- A kind written as lines may say how wide its rows read whole at rest (`LineModel.wholeWidth`, at most its own widest);
  a commit that leaves the shape narrower writes that width in the same step (`widening`): a typed line, a card's
  write, rows pasted or dropped in, a take-out's new shape. Only ever wider, so a width the person set stays. K11's
  transient widening while a line is typed is unchanged; after a commit it has nothing left to do.
- Tables measure as `ColumnRow` lays a row out (`TableDefinition.wholeWidth`, at most 560); APIs as a pasted one is
  made (`APIDrawing.wholeWidth`). The SQL paste makes each table at its whole width, as the OpenAPI paste does an API
  (the Readers part now uses Tables, as it uses APIs).

### 19ad78f1 Put a shape down beside another where both can be seen, and a settled type note in view

2026-11-08

The walk's after pictures showed the first cut of Insert's view rule wrong for T1: with customers left of the view's
middle, ⇧↩ put the new table below it, because right of it ran past the view's edge, though the two fit side by side
once the view pans to them, which the reveal then does. And a type note made from an endpoint's card ("New type …"),
put down settled with nothing panned to it, still landed out of sight when every side of the types it was made beside
was past the view's edges. And reading the inspector's rule while a service took a change in asked a busy service.

- `PutBeside.panned`: Insert's beside counts a side seen when it and the shape it's beside fit in the clear view
  together (the reveal keeps both); a settled put (a new type note) only one in the clear view as it is.
- A settled new type whose sides are all out of view goes to the nearest clear spot in view (`anywhere(put:)`), if any.
- `unobscuredViewport` uses the edges as laid out while a service takes a change in.

### b11b421c Hold what lands in view to the board's real window: a take-out pasted and named, ⇧↩ beside a table, Escape to its database

2026-11-08

### 536db1eb Say U1 in the topic files and the guide: the view as the chrome is headed, the least pan, a person's put, rows sided together and keys beneath cards, Find's named rows, the width at rest, every placement heard

2026-11-08

### 30de1d8e Let Escape end the line over a word typed whole, as ↑ and ↓ do, and hold the put and the climb to the new rules

2026-11-08

The full suite caught that keeping the type list open at `text` made Escape close the list rather than end the line, so
`name text` then Escape no longer wrote the column: while the word typed whole is highlighted, Escape is the line's too.
A program put beside a shape (a paste) is top-aligned as Insert is, and ⌘↑ to a container in view no longer zooms out.

### 8bac05ca Keep a key above the container of its end, splice it into the paint list, and side its ends by the shapes at rest

2026-11-09

A review of U1 found three ways the keys-beneath-cards rule went wrong. Painted just below the lower of its two tables, a key
between tables in two databases (or from a free table to one in a database) lay under the other end's database, whose opaque
surface hid the key, its end and its mark. The anchor now goes just above the innermost container of the higher end that is
painted after the lower end (still under the cards in it), and a shape joining a container builds the paint list again, since an
anchor now follows containment. Adding a key to a board built the whole paint list and dropped the grid, which a commit costs
the board for: a below-anchored shape is now spliced in before its anchor, the arrays shifted and the grid made again by the
next search. And two row ends were sided from the laid-out part rects, so side-by-side tables still flipped a key once a typed
line widened one across the gap: the sides come from the shapes' stored boxes (`ConnectableShape.restBounds`), the row's y and
edge still from the laid-out part.

CanvasTests gets what the core gained: an Underlay fixture (`paintsBelowAnchor`) holds the order, the kept list and the full
build agreeing, and `animateCamera(toShow:)` the least pan.

### 9932f5ae Say a placement once, as the Undo menu names it, and hear a rename however editing ends

2026-11-09

Two review findings on tables-4. VoiceOver heard "Add <tool>" from the core's put whatever step the placement was part of, and a
slash command the bar runs says its own step too, so `/table` was heard twice and `/database` as "Add Database" over a step the
Undo menu calls "Create Database". The put now says the step the Undo menu names, and stays silent while the command bar is
saying its own (`editor.isSayingStep`, set as it runs a command and cleared once it has spoken); a settled put is part of the
step that made it, heard there. A rename was heard only when the caret left the title by Escape or a hop to another stop; a click
away, editing ended from outside or Connect from the title committed the name and said nothing. The title field now tells its
host when it gives up the keyboard (`left`), and ending and connecting call the same place.

CompositionTests walks both through the real window: `/table` and `/api` once each with the new API's pill in view, a rename
after editing ended, after the keyboard went to the canvas and after Escape, and a key between tables in two databases above
both databases.

### 1087e4cf Measure a pasted enum column as the pill it draws, close only the list on Escape over a word typed whole, and keep a Find hit from a long name

2026-11-09

The last three review findings. The SQL paste sized a table with every enum-typed column as plain type words; it now measures the
pill the column draws once the enum is in the file, so the width written is the one a later commit would write (the pill is
set smaller than the words for a long name, so a pasted table that over-widened no longer does). Escape over a word typed whole
that longer offers still extend ended the line in one press with the list showing; it closes the list and the next Escape ends
the line, as with any list, and what stays an exception is only the arrows (`line-list-word`, named in keyboard-navigation.md
and the key-meanings data): what's typed is what a pick would put in, so they go on to the rows. Find's row for a titled shape
was one text cut at its tail, which cut the hit away behind a long name; the name and the snippet are two texts, the name cut in
its middle.

Rejected: ranking Insert's left and right by whether they need a pan. A table in a narrow view would go to the left of the
shape it's beside, against the approved side-by-side order the shipped tests pin (T1 panel 3: right of it, the view panning).

### 7c2af530 Merge branch 'refs/heads/eng/u1' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

# Conflicts:
#	.claude/rules/engineering.md
#	.claude/rules/keyboard-navigation.md
#	.claude/rules/line-rows.md
#	.claude/rules/selection.md
#	.claude/rules/titles.md
#	Package.swift
#	Sources/LineRows/Moves/RowMoves.swift
#	Tests/CompositionTests/main.swift

### e52fcb4e Fix what the first UX walk found in APIs, connecting and pasting: full paths kept, clean far pills, the selection kept, pastes laid out by keys

2026-11-08

A walk through the merged kit with real presses found the API's grouping lying about its paths, a far pill's arrow running
through a table, a keys-only connect leaving the person on an arrow they never went to, and pasted schemas reading as an
alphabet. Each is fixed where the behavior lives, inside the approved frames.

A header put in among rows (typed, or pasted with its endpoints) regroups them as a header taken out already did: endpoints
after it that it covers are written relative to it, one it doesn't cover goes where APIGroups.place puts its full path, all
in the one Add Path Prefix step, so the stored full names never double (`/orders/orders/{id}`). Return with the caret at the
very start of a row opens the line above it, for every kind written as lines, and the waiting line after a commit goes under
the row wherever the kind put it. ⌥↑ on the first header with endpoints above it under none takes the nearest it covers as
its first endpoint, a row a press; uncovered ones stay above, never adopted.

"New type X" stays last but is highlighted (CaretCompletion.isDefault, CaretList.setRows(_:highlighting:)) while no type is
called or starts with the typed word, so a path stem ranking NewRefund first no longer swallows Return; the caret come to
the end of a dashed name opens its offers again. A quoted response's closing quote is no longer read as part of the name
(the action was offered for `Refund Request"`).

A pill put down for an arrow from a row lands where its line is clean (Surroundings.landing(of:joinedFrom:of:)): below the
shape as E4 panel 4 draws it, then right, then left level with the row, in the clear view, the straight line from the row
crossing nothing. placePill asks it when its callers name the row (⌘L's pick, typed keys, a card's lines, rows pasted on
another board); draw's edge asks it only in a run that places no box but pills, its pill then exact, since nothing solved
would avoid it there. Rejected: changing draw's solver clauses for every run, which would move every stand-in a run of
shapes places and the scripts and digests that rely on the column beside the start. A key pill now lands below its table
where that is clean rather than right of it (T3 panel 4 draws one left, level): the scope's order, said in the report.

A connection made from a row being edited leaves the selection on the shape edited (connectionMade(_:selecting:)); the list
hangs from the arrow and Escape is back on the API, as E7 panel 4 shows. A drag still selects the arrow. A card's line too
long for it is masked short of the edge and ends in "…" until it has the keyboard.

Paste SQL puts enums on rows of their own, then the tables in a walk from the one most keys name, each after the table it
keys to most, four to a row, and makes each table as wide as its longest line (capped at 520); Readers now uses the Tables
part for that width. A paste says and selects only what it made or changed ("Updated Table"); one that changed nothing says
"Nothing changed" and leaves no step. Paste OpenAPI titles each property as the file keys it, so a body's field reads
`payment_id`, as the wire and the table beside it do; the reader's schema stays the file's.

### 8d16b4eb Lay Paste OpenAPI's types out by their references, and cut a card's long line between characters

2026-11-08

The scope asked for the pasted types beside the API to be ordered as the SQL tables are, by what refers to what: the walk
SQLPaste.laidOut did is now ReaderLayout.walk, shared, and OpenAPIPaste.laidOut feeds it each type's $refs and allOf bases,
so Refund lands between Money and Base rather than in components order. A card's line too long for it was masked through the
middle of a glyph; the mask now ends where the last whole character before the "…" does.

### f6cbe92a Regroup an endpoint retyped as a header, and land a far pill by the row as the step leaves it

2026-11-09

A UX walk's far-pill and path-prefix fixes were each missing a case: an endpoint retyped as a header
left the rows after it with the paths they had (`/orders/orders/y`) and was named Change Endpoint; a
typed key or call on a row the step adds, or on a shape it grows, was measured on the board as shown,
so the clean landing was skipped or came out too close; draw's own landed pills were not in the
solver's way for the shapes it places later; and a pill slid in under a shape cut across that shape's
rows below the one the arrow leaves.

### 92b9c757 Close what review found in U2: arriving never opens a list, a paste's pills land clean, a put's key pills are off the tables

2026-11-09

Review of the first UX-walk landing found that its new reopening of a type's offers fired on
every caret placement, the session's own included: Tab or an arrow landing on a row whose
line ends in a type not made opened "New type X" highlighted, so the next Tab made a type and
a key walk changed the board unasked. The reopening is now the person's move only
(`LineField.placing` wraps the session's placements), and ↑ from the empty waiting line enters
the row at its end, so Return there goes below it, not above (an empty line has no column to
carry). A quoted name's list anchors at the name's first letter again (`LineOffers.anchor`).

Far pills: landing a pill by its line from the row now measures the row and the shape as the
step leaves them, takes a holder (a frame, a database) wholly or not at all, and is no longer
straight down the side of a shape with rows under the row (the pill goes beside it, as E4
panel 4 draws it). Draw's landed pills are obstacles of its solver, and one a shape the run
restates taller covers is landed again. A run that places shapes of its own (every paste) lands
its pills after they are placed, the row read from the shape as it will be, which is what the
scope asked of a paste's pills. Doing that showed an older bug: an edge a shape's values imply
sits on the shape's own line, so `DrawOptions.places` of that line, the shape's, put a pasted
table's key pill exactly on the table. Implied edges no longer take it, and a placement may
name a shape a run puts exactly.

Also: an endpoint retyped as a header regroups the rows after it (Add Path Prefix); a repeat
paste counts a table as changed where a key that starts from it changed; Paste SQL measures
enums the file has as the pills they are drawn as; Paste OpenAPI leaves examples, defaults,
consts, enums and `x-` data as written when it titles properties; keyboard-navigation.md and
the key-meaning data say Return at a line's start and ⌥↑ on a first header.

### 6d57c8c2 Merge branch 'refs/heads/eng/u2' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

# Conflicts:
#	.claude/rules/clipboard.md
#	.claude/rules/engineering.md
#	.claude/rules/keyboard-navigation.md
#	.claude/rules/line-rows.md
#	Package.swift
#	Sources/Clipboard/ClipboardState.swift
#	Sources/Draw/Surroundings.swift
#	Sources/Engineering/Pasting.swift
#	Sources/Engineering/Readers/SQLPaste.swift

### 12d6a767 Cap a table's width at rest once, now that U1's commit and U2's paste share one measure

2026-11-09

U1 (a row's line whole at rest) and U2 (a pasted table as wide as its lines) were built side by side
from one base, and each declared TableStyle.mostWholeWidth, at 560 and at 520, so the merge didn't
build. The merge already made one measure of the two (TableDefinition.wholeWidth, an enum's pill
included, the file's enums too), so one cap serves both: U1's 560, the width a commit widens a table
to. U2's capped-paste test and the topic file now say that cap.

### 56572cfa Fix what the second UX walk found: keys' pills level with their rows, keys painted in their own layers, a paste again widened, an edited table above its neighbor

2026-11-09

The second walk drove the five journeys on the merged UX fixes and found their side effects. Each is fixed where the behavior lives.

A key's pill lands level with its row first, left of the table then right (T3 panel 4, T6 panel 3), then below slid out past the
row's end by the mark's room (`PlacingStyle.markRoom`): U2's below-first landing, right for an endpoint's calls (E4 panel 4), hooked
a key straight down from the row's side and crushed its crow's foot. Which lines are keys is said without naming a kind: a line
between rows, its far row riding the binding of a pill for its shape (`placePill(onBinding:)`, draw's `landedFrom.level`). A pill
already there is reused only where its line from the row crosses no shape (`Surroundings.joinsClean`): placePill's reuse, and a
move's rebinding to a pill on the destination or the origin; else a fresh pill is put down, a key's level with its row.

After a move, a stand-in for a table an API row reads or writes lands far enough from the API for the channel's pill to show with
its line either side, and one under another far enough down that their pills, halfway along, don't touch (the arrow's label, read
from its geometry; a placement's gap is now said where it isn't draw's normal one).

The paint list's splice of below-anchored shapes moved whatever was last in the list, so a paste's several keys landed under the
wrong tables, one striking through customers' rows: each now moves from its own place. A paste again widens a table it changes
to its new widest line (`DrawPut.Dimensions.widens`), in the paste's step, never narrower; one it leaves as it was keeps a
person's width. While a shape is edited and laid out wider than it stores, the core paints and hits it above what its widening
overlaps, so a long key typed beside an enum keeps its rows readable; nothing moves.

A row's resting port dot isn't drawn where a connection ends at that row's side already (it sat on the key's mark and read as
"optional"); hovered it shows. An end with a mark reaches out far enough that the line is still level where the mark stops
(rise over run under 0.2), however far across the other end is: the scope's "at least the clearing reach even when ahead" (31)
alone left the bars tilted on a key 250 across, so the reach grows with that offset; same level cubic, longer handle. A type note
made settled from a card with no clear spot left in view lands where it can and the view pans the least to it, the API kept.

### d3ed32d8 Hold U4's fixes to the shipped window: a key's pill level beside its table, a move's key clean, a paste's keys under their own tables, a paste again widened, an edited table above its enum, a new type revealed

2026-11-09

Each of the second walk's findings checked through a board's window with the shipped list, and the move's reuse of a pill
held in Moving's fixtures: a relay walled in by shapes is passed over for a fresh one, level with the moved roster's row.

### b21141a2 Give a moved shape's stand-in room for its channel's pill, and put a type made with the view full beside the row its card hangs from

2026-11-09

The walks' after-pictures showed both first cuts short. After /move-to, the reads and writes pills still touched at the API's
row: the line now shows 40 either side of the label and the labels, halfway along, are 16 apart. A type note made from an
endpoint's card with nowhere clear in view landed past the column of types, so the pan to it took the row away and the card
closed under the person: it now lands at the clear spot nearest the row the card hangs from (beside it, or round the view's
middle, whichever is nearer than beside the types), and the reveal keeps that row in view where the API whole doesn't fit.

### 25709772 Say U4 in the topic files, the guide and the skill: a key's pill level with its row, a pill reused only where its line is clean, a stand-in's room for its channel's pill, keys spliced under their own tables, the edited shape above its widening, a paste again widened, a marked end's level reach, a taken row side's dot, a type revealed with the view full

2026-11-09

### 220766e8 Close what review found in U4: a marked end's reach kept between the tables, a key's reused pill held to a landed one's rules, a line clear of other arrows' labels, a paste widening before it places, an edited shape's room drawn over

2026-11-09

U4's review found its own fixes overshooting or only half done. The marked end's reach (structure new-2) grew with how far across the other end was, so a key between tables 40 apart swung under both and a C between rows grew into a wide loop that scaled with the distance; the reach is now capped at three times the way ahead (a cubic's controls that far out still keep the S between the sides) and, for a C, at twice the clearing reach. Tables too close for a level mark stay tilted rather than overshot.

A pill reused for a key (joinsClean) skipped the rules landing() holds a fresh one to: it let a line run down the table's own side, in across its lower rows, or straight under the row's end for a key, which is the hook connect new-1 set out to remove. It takes them now, and a `labels` list: connect new-4, which was left to K17 by mistake, asks that a far pill's line not run under the label another arrow at the same shape carries, so it reads as that arrow's. placePill and a move's new pills pass the labels of the arrows already at the start (a move's own crossing arrows are re-pointed, so theirs are not where they are now).

A move's level pill was refused for a start inside a frame that moves with it (the frame's final box sat in `avoiding`, with no holder exception) and for a start landing outside the destination's arrival view; a box planned that holds the shape is now a region, as a shape of the board that holds it is, and a move's pills ask for no view.

A paste again widened the table it updated after the new shapes were laid out beside the old width, so one could land under it. The put asks the draw which found shapes it changes (Drawing.changes, as the editing shape's end does) and widens those first, in the put's group, then lays out and draws; an identical paste still touches nothing.

An edited shape laid out taller than it stores (its waiting line) is lifted as one laid out wider is, and the adornments of other shapes are left off the room it takes beyond its box (`editedShapeOverflow`), so a pushed table's title pill is no longer drawn across the API's outline and waiting line.

### 2cfcf272 Hold what review found in U4 to the window and the topic files: label room and spacing for a moved shape's pills, a key's look through tables, a frame moved with its roster, a paste widening before it places

2026-11-09

The fixes of the previous commit each get a test where review found none: a shipped one for connect new-3 (the API moved to storefront: its pills for refunds and payments at least the label's width and twice the end clearance out, the stacked labels apart), MovingTests for the origin side of reuse (a walled relay for the roster that moved) and for a roster in a frame that moves with it (level, not the column beside the frame), a pasted-again table widened before the table beside it is placed (it failed before), a taller edited shape lifted and its room reported, its title-pill neighbor not drawn across the waiting line through the window, and two keys at one row's end, tables 40 apart, through the window (it failed before: the line ran under the table), a row's resting dot hidden on a key's side through the window (it failed before).

The reach's wording in the topic files said the labels of stacked lines sat exactly 16 apart; the lines end near, not at, the pills' middles, so about 16, and the tests hold them apart rather than at 16. placing.md, moving.md, arrows.md, editor.md, line-rows.md, command-line.md, engineering.md and the guide say the labels, the regions, the caps, the room, and the paste widening before the layout.

### bb8e7191 Merge branch 'refs/heads/eng/u4' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

### f5d9c6d7 Draw a folded group's arrows as one, and those sharing a path apart

2026-11-09

E8's sixty endpoints fold to their groups (⌃⌘↑ closes every header, each with its count, and folds what no header holds to
its marks), and the arrows of a closed group then end at one line. They are drawn as one: Connections' ConnectionBundle,
provided by LineRows as the fold's owner from Topology's literal connections at each shape written as lines, worked out
again only for the shapes a change reaches and those at their connections' other ends. The first in the board's order
leads, its pill counting them ("writes · 9"), VoiceOver saying "9 arrows" in its kind's place; its members keep its
outline (an empty one would reach everywhere) under a new core flag, ShapeGeometry.isHidden, which the paint order, hits
and VoiceOver's shapes skip. Selection's new SelectionUnits point, asked before groups, selects a bundle whole; a delete
holding shapes nobody saw names them ("Delete 9 Arrows").

The same answer draws apart what shared a path by accident: arrows with the same two drawn ends bow a slot apart (a writes
and a reads from one row to one table, which drew as one), arrows fanned into one place come in at angles of their own
with their pills slid to their other ends (E8 panel 2, and two keys into one row, which also meet it a little apart), and
a line to a table as a whole comes in at the row clearest of the rows other lines end at. A level curve inside a database
leaves the side with room inside it, or reaches less, rather than running out past its edge.

Find learns APIs: an endpoint by its method and full path, a hit in its group's prefix drawn on the header (FindState's
rangesHit says where, so such a row doesn't peek). Zoomed out, method bars take their chips' colors, one fill a color, and
every kind written as lines draws only its paper below about 12%.

### 57acbf25 Hold E8 to tests and budgets, and draw slots apart from their first stretch

2026-11-09

E8 by real presses through a board's window (/group-by-prefix, ⌃⌘↑, a bundle clicked and deleted as "Delete 9 Arrows", ↓
to /refunds and → fanning its six rows into refunds, ⌘F refunds stopping on the header once an endpoint, 30% and 10%), with
the side cases the UX walk found: a writes and a reads from one row to one table, two keys into one row, a whole-table end
beside a key, a reads arrow at a database's left inset. Their renders showed two slotted arrows leaving one point in a sharp
V, so a slot also moves its ends a few points along the rows' sides; and a reads arrow kept inside its database by a shorter
reach still hung its pill over the edge, so a row's side is left for the other when it has less than a turn and half a pill
of room inside (60 points).

Folding to the marks and closing every header are one ⌃⌘↑, and an open header shows its whole group under a fold to the
marks: opening /refunds would otherwise have shown "+6". The paint order skipped hidden shapes by asking each shape's
geometry, which cost a third more at 6% over 10,000 tables; the shape index keeps the hidden ones as a set instead, empty
and free where nothing is bundled.

Benchmarks: bundleFold (a 60-arrow group closed, 1.1 ms, opened 3.6; budget 5), apiFrame (200 thirty-endpoint APIs, 7.3 ms
at 100%, 3.1 at 30%; a frame), rowsFrame with a 60-endpoint API in each hundred shapes.

### a21fb7c3 Say K17 in the topic files and the guide: arrows drawn together, a fold as far as it goes, Find over an API, the 12% floor

2026-11-09

Arrows (the plan's departure 8, how the connector draws a bundle, a slot, a fan, an entry row, a container's inside),
Connections (ConnectionBundle and the pill that counts), LineRows (the bundles worked out from Topology at the shapes a
change reaches, ⌃⌘↑ closing headers, peeks a kind may refuse), Selection (SelectionUnits, a delete naming what wasn't seen),
Find (rangesHit), accessibility and drawing (the hidden flag and what skips it), engineering (E8, the API's Find texts, the
method bars, the floor) and the benchmarks with their first numbers beside the base's.

### 5b803489 Come in at a row clear of the keys on the side a line meets, and name the bundles in the registry report

2026-11-09

The first whole suite showed a line to a table as a whole moved off the first row though the only key there left the
other side, and a far shape's row chosen by distance alone sent such a line to a big table's last row. The row is now chosen
among the ends on the side the line meets (sided by the boxes at rest, as Arrows sides two row ends), stays the kind's own
first row where that is clear, and otherwise is the first row with no taken row beside it from the end the line comes
from. K4's shipped test of a line to payments now meets amount_cents: refunds' key ends at payments' first row on that side,
which is the tangle the scope asks to keep apart. The registry report (test and guide) names RowBundles, the provided
bundle input, the selection units and the API's Find texts.

### f37009b8 Close what review found in K17: bundles on every board, a bend drag that stays under the pointer, a member never alone in the selection

2026-11-09

A review of the landing found its drawing of arrows together correct on the board shown and wrong at the seams. Arrows bound
to a shape with parts read the whole document to find its container, so every commit re-laid every row-bound arrow; the
container is now found through the one shape it is (a bundleTests case holds an unrelated commit leaves them kept). The
bundles were worked out for the board shown only while folds are file-wide, so a capture, a preview or `--on` of another
board drew nine stacked pills; RowBundles now keeps a state per board, read when first asked, dropped when a commit reaches
that board, and works a whole end's table out again when the far shape whose box its entry row was read from moves (a pill's
move named nothing before). Find's peeks looked the shape up on the board shown, so a folded API on another board peeked a
hit only in its group's prefix; it asks the file.

An arrow the open step has changed was laid out with no answer, so a bend dragged was drawn unbowed mid-drag and jumped by
the slot's bow at the release; it keeps its committed answer while its ends are the committed ones (compared by
registry.edges, so a re-aimed end is drawn as ever), and the handle drags, the keys on an end, translating and freeing an end
start from the kept spread, so a writes bowed from its reads keeps its place when freed. A slot's bow added to the pair bend
the later of two whole-to-whole arrows already holds could cancel it, so an arrow imprecise at both ends takes none: its own
bend is its slot. A whole end joined to a row of a shape whose span overlaps its own now comes in at the side that row leaves
by, as two rows are sided together, so the writes arrow of the database render no longer runs back along the card it leaves
(rejected: cutting a curve's reach by its own card, which the review also named: the side rule removes the case it showed).

A bundle's member could be selected alone (a table of contents' row of an arrow under a fold, an arrow selected while a fold
bundled it) and then nothing showed the focus, VoiceOver had no element and Delete took one arrow unseen; the selection
setter takes a member's unit, only once something is hidden (asking a plugin from inside a change's delivery resolved services
too early and tripped the busy check), and a fold that bundles a selected arrow re-selects it whole. ⌥Tab names a lead as the
arrows it draws for, and from the table the closed header's line it stands at. unit(of:) builds as answer does. A table of
usual width at 10% keeps its title bar (a bar needs no room for words; the cover's 40-point floor stays for words).

Tests now hold what the scope named and the review found missing: E8's panels check ink in the bitmaps (leads, six fanned
lines apart, Find's orange on the header, title bars at 10%), the two-keys and database cases check strokes and the strip
outside the database's edge, FindTests holds rangesHit and LineRowsTests a kind's peeks rule. Not tested: a far end that is
no lines shape moving (no shipped channel joins one to a table as a whole; the reader table is the fix).

### 6f029d60 Fill a thin title bar as a rect, so a table's bar can stay at 10% inside the frame budget

2026-11-09

Keeping the title bar of a table of usual width at 10% (the review's finding: a board of tables far out was a field of unlabeled
cards) put a bar on each of 10,020 tables, and the bars were each a rounded path: 28 ms fitted and 160 at 6%, against the base's
22 to 25 and 29 to 31 under load and the 16 budget. A bar under 4 view points thick has corners under a point, so its color is
filled as plain rects in one call: 6.1 ms fitted and 14.3 at 6% in a release build at a load of 5 to 7, three runs alike. Rejected:
raising the bar's width floor back, which was the finding.

### 1cfc417a Merge branch 'refs/heads/eng/k17' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

K17 (folds as far as they go, bundles, slots and fans, Find over an API, the 12% floor) was built beside U4 from the same base, and both changed how a row's line reaches out and what the canvas paints. Where they met:

- A level end's reach: U4 made an end with a mark reach far enough to lay its mark on the level stretch; K17 cut a reach that would carry the line past the database both ends are in. The mark's reach is now folded into `reach` before the container's cut (`atLeast:`), so the line stays inside a tight database and the mark may lie partly on the turn there: a line poking out of its database reads worse than a mark slightly tilted.
- The paint and hit loops: U4 lifts the shape being edited above what its widening or its waiting line overlaps; K17 skips a bundle's hidden members. Both filters stand (a hidden member is an arrow, never the edited shape).
- ArrowStyle's constants and line-rows.md's bullets were each changed on one side only: both kept.

### b8772c94 Name a board no server has in measure's refusal, not board 99

2026-11-09

A board's number is the test process's count of boards made, so a fixed number is some run's own board. With U4's and K17's tests both in CompositionTests, the board this test opens came out as number 99, and `--board 99` named it rather than nothing: the refusal test failed only in the whole run. The number after its own board's is one its server's one board can't have.

### 6ee89ba7 A column's line reads back what it prints: SQL's types of several words, quoted names, enums at rest

2026-11-09

Paste SQL stores types and defaults as SQL writes them (timestamp with time zone, character varying(255), pg_dump's
''::character varying) and quoted names with spaces, but the column grammar read one word as the type, one as the default and
one as the name, so a rename on the line committed a split. The grammar now reads SQL's types of several words as SQL does
(SQLTypeWords: double precision, ... varying, with/without time zone, interval fields, MySQL's unsigned), a default that casts to
one the same way, and a doubled quote inside a quoted run as SQL's escape; a name, type or default in double quotes is the words
between them, and a print quotes only a part that wouldn't read back alone, then checks the whole line does. Quoting everything
of several words was rejected: a person types SQL's types as SQL writes them, unquoted.

A typed line reads only its first arrow, as draw does; a key's arrow prints before the words a column kept, and kept words naming
the key's own row are said once, by the key; ⌘L in a row and Paste SQL's keyed columns drop stale key words.

At rest a column whose words name an enum made later (or made again) is that enum's pill, as its line binds it: KitNames keeps the
enums by name, followed commit by commit, so a frame reads a dictionary. Nearest is the table's own database first. Offers list
every enum of a name, each saying where it is; key offers say a table's place.

### d7526872 Test what the review found in the grammars and the model, as typed and as shipped

2026-11-09

### 21900ae0 Say in the topic files, the guide and the skill what a line reads and prints now, and what draw widens

2026-11-09

### b65a5da9 Read the enum index once a frame, not once a column; a stored line prints its key before the words it kept

2026-11-09

The card test that held the old order (unread words, then the key) now holds the key first, so the line's first arrow is its key
and an edit never re-aims it to words kept beside it.

### bd11ef52 Close what the whole-branch review left in U5: one key in the line, a key to a spaced column, offers that tell shapes apart

2026-11-09

The review of the grammars and the model found places where what a line shows or
commits still disagrees with what it says. The owner's rule is that a line reads
back what it prints and rest says what editing says; these are the cases that
rule still missed, closed inside the approved design.

A key is the line's first `→` only, so only that target is in the key's pill, and
a column that has a key (drawn by a drag, draw's edge, ⌘L or paste alike) shows
none of the key words it kept: the board has one key and the line says one, its
next commit dropping the stale words. The option of dropping them per writer left
the drag and the edge showing two arrows that read like two keys.

A key's target quotes a column as it quotes a table (`customers."first name"`),
the scanner opens a quote after a dot, and `target` reads it back, so a key to a
column with a space (which Paste SQL now keeps) no longer reads as none and has
its arrow deleted by any edit of the row. This also makes pg_dump's
`'new'::public."Order Status"` one word, so it prints plain.

A column with no type and kept words that aren't the grammar's own prints an empty
type, so the card clearing a type no longer turns the next kept word into one; the
card's default reads a quoted run as its line does.

VoiceOver says an enum by the rest binding (`TableDefinition.enumName`), as the
screen draws it. Types of several words are offered as typed, whole or in part,
instead of offering flags mid-type. Two enums or tables the picker can't tell
apart (one name, one place) are offered once, the one typing binds, since a pick
could only be that one.

Tests: a corpus of what the card can make through `EngineeringLines.card*`, key
targets with spaces, Find, the skeleton, width and VoiceOver of a column bound at
rest by its words, the first-arrow pill, identical offers, multi-word offers, and
draw's widening (a size wins, never narrower, rows written). Benchmarks held:
rowsFrame and tablesZoomedOut as at the base under the same load, lineKeystroke
0.29 ms quiet.

### 19bf05a5 Merge branch 'refs/heads/eng/u5' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

U5, the whole-branch review's fixes in the grammars and the model: a column's
line reads back what it prints (SQL's types of several words, quoted names and
key targets, pg_dump's casts), one key a line, what's drawn at rest and what
VoiceOver says bound by a type's words as the line binds them, two shapes of one
name told apart, paths kept whole under headers, and draw's tables and enums
made wide enough to read.

### f4604777 Read an endpoint taken out of its API as agents read it in its API: :route, its row's name, <apis>

2026-11-09

The topic file and the skill said the `endpoint` kind (Take Out Endpoint) joins what agents read, and none of it did: after a
person took POST /orders/{id}/refunds out, `:route` found nothing, an arrow bound to its row named no `row`, and `--ask` was never
told it existed or what it writes and calls. Plan decision 20 makes it a kind that keeps its row's id so what was bound to the row
stays bound; reading it as the row it was is the same promise for agents.

`:route` matches its one endpoint by method and whole path (its path is whole already); `queryPartNames` names its row as an API's
row is named; `<apis>` lists it as an API of one route, `createRefund (endpoint)` then its line, built by the one helper an API's
rows now share. That helper says an endpoint's relations in a fixed order (writes, reads, calls, then what calls it): the index's
order changed with the take-out, and a line that reorders when a row moves reads as a change. The prompt itself is unchanged.

### 8dbfd370 List an endpoint of its own once in the @ picker, and measure a capitals-titled table's column as it's drawn

2026-11-09

Two small seams between K15's row mentions and the kinds around them. An unnamed endpoint taken out of an API is titled by its
method and path, and its one row, which stands alone, is called the same: the picker listed both, identical, one picking a shape
mention and the other a row's. A shape whose one row stands alone is that row, so it is listed once: as the shape where the shape
is found, as its row only where its path alone is (a named one found by its path). Rows of every other kind are listed as before.

Text measured from itself alone guessed an endpoint's chip from any row label opening with a word in capitals, so a column of
"API Keys" or "US States" was measured as chip "API" + "Keys.id" while the canvas draws the symbol's slot and the whole label: a
note's derived height and an arrow label's box came out narrower than the pill. The chip is now guessed only when a path follows
the word, which an endpoint's label always has and a column's (`table.column`) never does.

### a7694484 Let draw's mention text name a row as a script names one: @["orders".customer_id]

2026-11-09

Queries read a note's row mentions as `@orders.customer_id` and `@POST /orders/{id}/refunds`, but draw's `@[name]` found only a
shape by its title and always wrote a shape's address, so an agent rewriting a note's text could not keep the row mentions it had
just read: it had to drop them, or have `@[POST /…]` refused. The review offered two ways out, saying in the skill that row
mentions can't be written, or reading the row names draw already uses in edges and deletes; the second keeps one spelling for a
row across the language, so it is what this does.

DrawScript reads a name and a row as a statement's end does (`ShapeName.parsingRow`); Draw's text context finds the row the way
an edge's end finds one, through the one lookup both now share (`Drawing.row(named:among:)`: exact, else folded, two of a name
ambiguous, none `unknown_row` with the ones it's like), among the rows the shape has as the script starts; Mentions writes the
row's address with the label its pill holds (`MentionAppearance.row`). A name in quotes with no row after it is still a title. A
text held to some kinds takes no row (refused, `invalid_value`), as its picker lists none. The stored grammar's description says
a row's form too.

### ec0def20 Take a JSON column's type as its words, and hold deleting an enum's value and an endpoint by draw to tests

2026-11-09

`canvas kinds` says `columns:` takes JSON items with a `type`, and the skill's endpoints take a type as a string, but a column
written `{"name": "id", "type": "uuid"}` was refused: the property's schema checks the JSON before the writer sees it, and a
column's type is stored as an object. The review offered saying so in the kinds' words or taking what they say; an agent that
learns `"body": "NewRefund"` on an endpoint will write a column's type the same way, so the writer takes it.

A value writer may now say what a script's JSON is read as before its schema checks it (`drawValueWriter(…reading:)`), so a
shorthand is the writer's to declare and the schema still catches a misspelt member; the columns' writer reads a string `type`
as `{"words": …}` and binds an enum it names, as a line's type is.

Deleting an enum's value (`delete "order_status".pending`) and an endpoint by its whole name, its arrows with it, already
worked through the kinds' `removing`, and nothing held it: a shipped test does now.

### 53043f0f Teach the canvas skill what the kit's agents can do now, each as a block SkillTests run

2026-11-09

The review found the skill teaching things that don't work and leaving out things that do. Putting an endpoint back by writing
its row into `endpoints:` made a second endpoint of that route, its arrows left on the one taken out: the page now says only a
person puts one back (its chip dragged onto the API, or cut and pasted), and that agents read a taken-out endpoint as the row it
was. Deleting an enum's value and an endpoint by draw worked and was never shown: both are blocks, and language.md's delete covers
rows of any kind. language.md said a `delete edge` row on another board is `unsupported` where it is found through the reference.

New blocks: a JSON column with its type as words; a note mentioning rows (`@["orders".customer_id]`) and the query that finds it;
and the row anchor `#<shape>::part(<row>)` run against a row whose id the page gives in a JSON item, with its refusal outside an
edge word. The page's sample id stands for the API's id, as relationships.md's do. query-prompt.md's paragraph above the prompt
says when `<tables>` and `<apis>` are sent and how to gather them by hand; the prompt itself is unchanged.

### 64fe73ba Say what was built where the topic files and the guide still read as plans or as one side of a merge

2026-11-09

The whole-branch review sampled the docs and found sentences each landing left behind: the guide listing ports on rows and a
channel's title as not built; arrows.md saying no shipped kind takes bound shapes, where the kit's five do; build.md saying only
the kit imports LineRows (Clipboard does, and LineRows' own imports were half listed), calling the kit's plugin the last line,
and leaving Engineering out of the product rung, as CLAUDE.md did; engineering.md's paths missing the kit's shipped tests and
benchmarks, so editing them loaded no topic file; a dead #agents anchor; "later landings of the plan" where the plan has ended;
suite 39 for the bundles' benchmarks, which are 38; and "(later) folded", built since K11.

What the kit switches off was listed twice and short: New Version and Group by Prefix go with it too (a test now runs that,
commands, menu items and typed), so engineering.md holds the one list and kits.md points to it. The agents' words, the row
mentions draw writes, the picker's one listing of an endpoint of its own, the measured chip and the writer's `reading` step are
said where their subsystems are described, and the report pin names the endpoint's part names.

### 9a9a4197 Pin the sticky note's schema with the row mention's form its text now describes

2026-11-09

The mention text's grammar description now says how a row is mentioned (`@[name](shape:ID/row:ROW)`), so what an agent is told
a sticky note is changed by that one sentence; the pinned schema says it too.

### caff92bf Keep a taken-out endpoint pickable in ⌘L: list it once by who asks, and say what is all its shape in the data

2026-11-09

The @ picker's once-only rule for an endpoint taken out of its API (U6's R46) sat in the ranking both pickers share. ⌘L ranks such a shape too, then drops it as no end of a connection, so with its row folded away neither was listed and calls could not be pointed at it by keys. The review found it twice (U6-C1, U6-E1); a run confirmed it, a name typed in ⌘L listed nothing.

The caller now says (`OwnRows`): the @ picker `.shape` (a pick of either is a mention of it; the row only where just its path is found), ⌘L `.row` (the shape's name finds the row, which is what calls end on), `.both` by default. Taking the case out of the row count was wrong too: an API with one endpoint passed the same test and lost its endpoint to its own title (U6-C2). The kind that is all its row says so in the data, `PartName.isItsShape`, set by the endpoint kind alone.

### ba26aa1d Rank <apis> by what a question names of a taken-out endpoint, not by the word its heading says

2026-11-09

A taken-out endpoint's heading is `createRefund (endpoint)`, and its match words took the tag, so any question about endpoints put every one of them ahead of the APIs it shared real words with, and past the block's limit the relevant API could go. Its words are now its name and its route, as an API's are.

### 019437ac Run a skill query over a taken-out endpoint, and hold what the docs claim of draw's text and a JSON column to a test

2026-11-09

The review found the skill's :route prose for an endpoint taken out of its API had no block run behind it (U6-R1): nothing draws an `endpoint`, so a page may now name a setup (`<!-- setup: take-out-endpoint -->`, SkillTests' `skillSetups`) that makes the state as a person does, and engineering.md's :route block finds it.

The other three were claims without a hold. command-line.md says the schema still refuses a misspelt JSON column member once the type's words are read first: the test now draws one, a type that is a number and one that is a list, and wants invalid_value and the board as it was (U6-R3). The guide called draw the one user of resolvingNames though draw calls resolvingMentions now: reworded, with a 5,000-text fuzz of texts that mention rows through it (U6-R4). Group by Prefix "will run" is built (U6-R2).

### d8d8be76 Ask the @ picker's list for the shape an endpoint taken out of its API is listed as, in the test that holds it

2026-11-09

The picker's once-only listing is now the caller's to ask (OwnRows), so the test that drives the candidates by hand asks as the picker does.

### 2e945698 Merge branch 'refs/heads/eng/u6' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

U6, the whole-branch review's fixes in what agents read and what the docs say:
an endpoint taken out of its API read by :route, by a row's name in queries and
in --ask's <apis>; draw's text writing row mentions; a JSON column's type taken
as its words; the @ and ⌘L pickers listing a taken-out endpoint once, as each
needs it; and the topic files, the guide and the skill brought up to what was
built.

The two engineering pages both landings changed are merged bullet by bullet:
U5's "Changing and retiring an API" and its U5 test line, U6's "What agents
read", its "Not built" and its EngineeringTests line, and the Paste OpenAPI
bullet both edited, merged by words.

### 49c0a9de Keep a cut's paste on another board a copy while its rows are back, and put New Version's copy where its arrows run clean

2026-11-09

A cut undone and then pasted on another board read as a move: whether the source, or the first landing, still held the rows was
asked of the board shown only, so the paste rebound mentions, pills and keys from rows the source still had onto the copy and
named the step a move (review R3). Both are now looked up file-wide.

/new-version put v2 at Insert's spot, which knows nothing of the arrows the copy takes; on a tall API with its tables on the side
out of view, that was the far side of v1, and every copied writes and reads line ran across v1's rows (UX walk 3 evolve-1). The
copy now goes on the side of v1 facing what its copied arrows reach, or below it, never the far side; Insert's spot only with
no arrows copied. The sides are Placing's (PlacingStyle.sides(of:facing:), `near(…sides:)`), so any caller that knows which
way a new shape's arrows run can ask the same.

### 4cc7545b Close what the whole-branch review and the third UX walk found in puts, pushes, moves and where things land

2026-11-09

The owner's two checks of the whole branch found pastes, puts and moves that did the wrong thing at the seams between
landings, and placements that cost the person what they were looking at. Each is fixed in the module that owns it.

Puts are whole: a put that widens a table it found, or spans boards, is drawn on a rehearsal with the widening written there
first and taken in at once, so one refused after the widening (a new table into a locked database) leaves nothing and no step
(R4); the other boards' runs go first, so a key to a column the same paste adds there is drawn the first time (R44); keys a
value implies share one pill per far table as `share: true` would (R43); a paste again says and selects only what it changed,
not a table it only pushed (R42); a reader says what of the file it reads, so SQL measured against the file's enums is read
again when they change, without giving up "read once a pasteboard change" for the rest (R45; keying on the file's revision was
tried and broke that contract); two OpenAPI files of one title are two APIs, the later titled by its version (R12).

Rows across boards: rows keyed through a pill keep the key, read as what the pill stands for (R10).

The push: rows dropped into a folded table peek through its fold so the step pushes by them (R9); a shape draw placed against
a grown table keeps the gap the script gave (R11, `placedAgainstGrowth`); a key typed into a folded table counts as a mark in
the step's own measure (R41, the at-rest reading now carries the step's writes); the edited shape lifts against its frame at
rest, not a stored height a row-laid kind never updates (R25); and a kit shape keeps a row and a title's pill clear below it as
it grows, so the next table's pill isn't hidden while rows are typed (W-apis-1, `MakesRoomAsItGrows.roomKeptBelow`; the
overflow hiding stays the last resort).

Where things land: a pasted schema goes in a grid by its keys, each table beside, above, below or corner to corner with what
it keys to, so no key runs under a card (paste-1); /new-version puts v2 on the side facing what its copied arrows reach, or
below, never across v1 (W-evolve-1); a move's pills keep their runs and labels off the lines already at the start (connect
new-3, new-4); and Insert beside a shape no longer picks a side whose pan would take something shown whole out of view
(tables-1). A flat "a side in view first" rule was tried and dropped: it broke T1 panel 3's approved right-of, tops-aligned
table, which only loses to a side in view when its pan would lose something.

### b575b23b Close what the second review of U7 found: a drop into a folded table clears what unfolds, rehearsals keep the folds, and the room kept holds down to 50%

2026-11-09

The review of the landing found the push still wrong in three places the first pass left, and a handful of smaller gaps.

Rows dropped into a folded table (R9): the step peeked only the dropped rows, so the push measured one row and the unfold then
showed every hidden row over what's below. The table is now unfolded for the step and told what it was folded
(`Transaction.restedAs`, a baseline for the growth), so the push is for all it shows; a refused move folds it back. This also
covers a dropped row that is renamed on landing, which a peek by id missed.

A rehearsal keeps the person's folds (view values carried, services told): puts that widen a table now draw on one, and measured
a table folded to its marks as unfolded, pushing what's below by rows the fold hides. A paste again that widens one pushes
nothing for them. Cost: the rehearsal over a 200-table board adds about 0.6 s in a debug build to a paste again that widens
(1.4 s against 0.8 s), as much as the paste itself, and is kept for the atomicity R4 asked for; a 200-table schema pasted whole is
0.8 s there and scales linearly, so the grid layout needs no change.

The room a kit shape keeps below it was a row plus Adornments' row in view points added as world units: at 75% and 50% zoom the
next table's pill was hidden again. It is now the row over `roomKeptZoom` (50%), a tab's lift included, the same at any zoom
(the push never reads the view), and it holds from 50% up; under that the person has their gap.

Smaller: a shape only the push moved no longer counts as changed through a note or pill of it that was pushed too (R42);
OpenAPI titles compare as the put does (whitespace folded, case kept) and two files of one major version number the second
instead of titling it by the version the first has too (R12); a key a step lets go of is no longer measured as a mark, and the
keys it wrote are read from the log's new entries only (R41); a pill's farther spot for label clearance is skipped where it
would sit in a read-only frame, so the first, allowed spot stays; New Version keeps v1 in view with its copy where both fit.

Tests added where the review found none: Canvas' makeRoom for `roomKeptBelow` and `placedAgainstGrowth` (a `Keeper` kind beside
the piles), Clipboard's `readsOfFile`, LineRows' edited shape with a stale stored height and no waiting line, and the shipped
cases for R3's first-landing branch, a folded widening put, R41's key let go, R42 through a mentioning note, R43 through draw's
`columns:`, R12 with one major version, and W-apis-1 at 100, 75 and 50%. Left as decided for the owner to see: the tables-1 rule
that a side needing a pan which loses something in view ranks below one that doesn't also changes where ⇧Return puts the second
note of the first minute (under the first, not right of it); placing.md says so.

### 0087dcd1 Merge branch 'refs/heads/eng/u7' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

U7, the fixes in pastes, puts, moves and where things land: a cut's paste on
another board stays a copy while its rows are back; New Version puts its copy
where the copied arrows run clean; a put that widens or spans boards draws on a
rehearsal and is taken in as one step, so a refused one leaves nothing; the push
keeps room below a growing kit shape for a waiting line and the pill of what's
below; a pasted schema laid out on a grid by its keys; and the pills a move makes
placed clear of the labels already there.

Conflicts were in four files both sides wrote: CompositionTests' suite list (both
lists kept, U5's wholeLineShippedTests and U7's putsAcrossBoardsShippedTests), and
three docs, merged bullet by bullet, a bullet both changed merged by words. U7 left
the "Not built" bullet as the base had it, so U6's narrowed one stands.

### 159b1bb3 Reach a shape's rows by keys and come back to them exactly

2026-11-09

The third walk found no key into an API's headers and rows: ⌥Tab landed on a resize handle, a click on a
closed header's words opened it, and the ← a person then pressed nudged the API. The items are now ⌥Tab's
first stop, one stop as a panel's list is (↑ ↓ walk them, ⌥Tab goes on to the parts, ⌥⇧Tab comes back to the
item left), rather than every row a ⌥Tab stop, which would put sixty rows between a table and its handles.
Only a closed header's chevron is the fold's face now; its words are the item ladder's.

Each way in has its exact way back: Tab, ⇧Tab and ⌥⌘ arrows carry the item stepped from; Escape, ⌘↑ and ⌘↩ out
of a row entered from an item land on the caret's row selected (entered from the shape, the shape, as the plan
says); ⌘↑ with rows selected lets them go before it climbs. Home and End in a line go to the first and last row.
A row another writer takes out under the caret keeps its line as a draft with the keyboard instead of writing
it as a step nobody asked for.

VoiceOver: the focus skips a bundle's hidden members for its lead; a closed item says closed and what it hides;
→ ← say which group opened and how many; a shape's delete says what went; /new-version is said once; Group by
Prefix that changes nothing says so; the take-out item is named from the rows that move.

### 00d98fa2 Fold a key's pill into its table in Connections, list a header's rows' connections, and quote the mention a row sees

2026-11-09

A table's Connections listed a key's pill and the table it stands for as two rows of one name, counted 2: the
literal view's stand-in is now dropped where the resolved view lists what it stands for (a pill standing for
nothing listed keeps its row). A closed path prefix said No Connections beside the bundles leaving it: a header
has nothing of its own, so its lists are its rows' (Selection's items say what an item heads), as a bundle's lead
speaks for its members.

Mentioned By's quote was centered right, but sixty characters ran past the panel's caption line and the cut fell
on the mention: a quote is now about forty, a third before the mention.

Find's step names the table or API and says the words around the hit stepped to; its row keeps the shape's name
whole up to half the row before the hit's words.

### 6e2baafc Keep the chip, the card and a field's name as they are at rest, and one name for an untitled table

2026-11-09

The third walk saw an endpoint's method chip jump between a tight square highlight in the line with the caret and
the rounded chip at rest, cut flat at the top: a line's chip is now drawn the kind's height and corners, its word
raised to the line's middle, the field as tall as the chip. A row's card is never narrower than the row it hangs
from, so a table laid out wider while typed shows no words beside it. A type's field names take the row the
values leave ('amount_cents' was cut at 45% beside 'Number'); a note's typed values keep the share.

An untitled table was 'Table' in its pill and 'Untitled Table' in its panel and contents row; the pill and its
field now say what the rest of the app does (enum, API and database too). Edit › Undo names the board's step
while ⌘L's picker has an empty field, as a row's line does. Ports let go as editing ends, so a row's band and dot
under a pointer at rest don't stay on a table the person left.

### 88906cc4 Hold the item keys, the panel and the names to tests and the topic files

2026-11-09

Key walks for ⌥Tab into a shape's rows and the way back from Tab, ⌥Tab and Return, the item-outline-arrows
exception in the key table with a closed header's surface walked, CompositionTests through the window for the
rows reached by keys, Home on sixty rows and a header's Connections; the topic files and the guide say the same.

### b6c3bf28 One name column for a type's note and a note of it, and the tests that held the old pill row and quote

2026-11-09

The suite held two decisions the fixes meet: a name is cut at the same place on a type's note and on a note that
is one, so the room the kinds' words leave is the column on both (a note's typed value cut at its end past it);
and a pill listed beside what it stands for, which W-connect-1 folds into one row. The quote and the card's calls
line read whole now, as the fixes mean.

### a349afee Show only the edited shape's dots, and say a closed header's count once

2026-11-09

The after-pictures of the paste walk still had orders' shipped_by banded while the new table was named: the
pointer rested there, and the hover found it again after every commit. While a shape is edited only its own dots
show. The evolve walk heard '/refunds, path prefix, 6 endpoints, closed, 6 endpoints': a closed item adds its
count only where the kind's words don't say it already.

### 76d747da Show a deleted shape's trace by the name the person last saw

2026-11-09

A mention's text holds its target's name as written and a rename writes
nothing to it, so a pill whose target was renamed and then deleted went
back to the name from before the rename: a name that existed only before
what the person saw last (UX walk W-evolve-2). The state notes each
mentioned target's name while it is live, as it resolves it, and a pill
or a reference that stands for nothing shows that name, else the one it
was written or picked with; contents rows, Find's text and the rule
checks read the same name (MentionLabels carries it). Kept for the
session, bounded, a look-up where a pill is made. Rejected: writing the
new name into every mentioning text in the rename's step (a cross-shape
write for every rename, against "a rename writes nothing") and a payload
on `.missing` (the equality that tells a change would hide the name).
Tests that held "the name it holds" for a pill gone after a rename now
hold the name last shown.

Also a header's Mentioned By quotes around the mention of one of its
rows, as its other lists are its rows': the caption was asked of the
header alone and found nothing.

### 2ab4e48c Close what review found in U8: a removed row's line, Find's step, ports, the card, keys

2026-11-09

Review of U8 found these after the first pass. A row another writer
removes under an untouched caret was added back when the caret left (the
line still held the row's printed words): an unchanged line is emptied
now and a changed one stays a draft, and either way the waiting line is
named, scrolled to and announced ("Entry removed"). Find's step named
the shape only when the row's first hit was elsewhere; it is keyed to
the hit announced now. A host a resting pointer chose before editing
began by keys no longer draws its band and dots. A card grows to its
longest line whole (up to 520), so a relations line keeps the endpoint it
names; past that it is cut at its end, as the middle of a line cannot go
without its pills. A Find row's name is given its own measured width,
since a frame that only caps a text running to its ideal width would run
over the snippet. A closed item's count is matched whole ("4 endpoints"
is not inside "14 endpoints") and said once, "10 of 14 endpoints hidden"
where Find peeks some. Whole-shape delete is not said twice where the
bar says the step, and /group-by-prefix is said once as /new-version is.
The keys U8 added are in the Keyboard Shortcuts window (Home or End in a
Row, ⌥⇥ on a Table or API); Home and End stay out of the principle's
table, which every surface walk would then hold to a move most have no
use for. Tests for ⌘↑ with rows selected, the port overlay and the
delete wording, and the topic files and guide say what changed.

### 2c74a7f6 Hold the sticky note's row to the name a deleted mention last showed

2026-11-09

The note's row reads the same name a pill shows, so a mention whose target
was renamed and then deleted reads as the renamed name there too; one
never shown live keeps the name it was written with.

### dbc770fc Merge branch 'refs/heads/eng/u8' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

U8, the fixes in rows by keys, items, folds, Find, the panel and what VoiceOver
hears: a shape's rows the first stop of its ⌥Tab ring and an exact way back to a
row; Home and End in a row's line; ⌘↑ from rows one level at a time; a bundle's
focus on its lead; Find's step naming the table; a closed header's Connections
listing its rows'; a key's pill one row with its table; one name for an untitled
table; the chip and the card as they are at rest.

New Version kept U7's reveal, which keeps v1 in view with its copy, and took U8's
announcement said once. Three topic files were merged bullet by bullet, and the
"Not built" bullet U8 left as the base had it gave way to U6's.

### 3c679a0a Keep a missing pill's name the one its text holds, as mentions were designed

2026-11-09

U8 built the third UX walk's W-evolve-2 as asked: a mention or reference pill
whose target was renamed and then deleted showed the name it last showed live,
kept in a process-wide memory (SeenNames). That reverses a settled decision of
mentions' design, which its tests held on purpose: a pill shows "the name the
board holds, as the canvas shows it, never the last one shown", and a reference
"the name it was picked as". What a pill shows stays a function of the file,
the same in every session and window, and a rename still writes nothing to the
text. The walk finding was put in U8's scope by mistake; this takes out only
SeenNames and the tests and docs that moved to it (from U8's 76d747da, which
also carries other review fixes, kept, and 2c74a7f6), and leaves the rest of U8
as merged.

### 94f8fc3a Lay a key's marks on a level stub, never swing a level curve back, and side a row end by one rule

2026-11-09

The third UX walk found three keys between tables 75 apart tangling (one curve doubled back across the others), fanned
keys tilting their bars again, and a C between stacked tables drawing its bars on the turn ('#'). One cause: a marked
end's level look came from stretching a single cubic's control (U4's levelMarkReach), which either overshoots in a
narrow gap or can't level a C without a wide loop. A marked end now leaves its row on a straight stub as long as its mark
and a clearance (ArrowStyle.levelStub), the curve starting at the stub's end with the ordinary reach; ends facing each
other share the gap when it is too narrow, and neither reach passes the way between them, so the line runs one way
across. A fan turns a marked end's curve after its stub, its mark level. Inside a container the stub is folded in
before the cut, leaving the least curve room inside (R24's rule, now held by a test). The line is a CubicChain
(Geometry): stubs and the curve, which hit, brush, marks, labels and the outline read.

Review items with it: slotted ends shift the way their bow takes the line near each end, so slots nest whichever way
they run and at both ends of a C (R20); a path between two rows is one whichever way its arrows run, the reversed ones
taking the mirrored slot (R23); a slot's bow is withheld from an arrow bound to shapes as wholes, not one with
imprecise ends, so a nudge no longer switches it on (R39); a fanned label is edited where it is drawn (R22); the
bundles side a row end by Connections' PartSide, the rule the connector draws by, containers included (R40); a row's
resting dot counts an end anywhere along its side as taken (R21); and one row's arrows to two places space their slid
pills along their lines (W-evolve-5).

### 11ff00d7 Hold the bundle fixes to tests: slots nested both ways and round a C, no bow on a move, a fanned label edited in place, a taken side's dot, a callback apart, parted pills

2026-11-09

### b7b4a765 Draw the stretch of a key a card covers faint over it, light a key under the cards, straighten keys far out, and rebuild the paint list only for what an anchor follows

2026-11-09

A key painted beneath the cards (U1) hid the stretch under a card it passes, and the ends left showing read as a key that
isn't there (UX walk 3 structure-1, paste-1: 'customers.id → orders.id'). Arrows' new overlay draws that stretch again
over the card, faint, clipped to the cards painted above it that it isn't bound to, so the line can be followed and the
card's words still read. Routing the middle through the gap between cards was rejected: an arrow's geometry would read
every shape between its ends and be laid out again whenever any of them moved. The core draws a tinted outline of a
shape painted below its anchor just after that shape, so a lit key's light goes under the cards with it (structure-4)
rather than striking through their words.

Below 15% a level curve's skeleton is one straight line between its ends, no marks or level reaches, so keys between
close tables no longer knot into a scribble at 10% (tables-4).

The paint list was built again for any container change on a board with one plain arrow (review R26): a kind now names
the shapes whose containment its anchor follows (PaintOrderAnchored.paintAnchorFollowsContainment, a key its ends), and
only a change to one of them, or to a container holding one, rebuilds it.

### c414b3c6 Keep a table's bar its own zoomed out, its name whole past a database's tab, its side free of handles, a pill's chip under its crumb, the hinted end bold, the edited table clean above its neighbor

2026-11-09

Zoomed out a table's title bar sat in the middle of its pill's row, which at 30% and 10% reaches most of the way to the
card above, so it read as that card's footer (UX walk 3 evolve-8, structure-8, apis-3 at 30%): it now sits just above its
own card. Past a database's tab it keeps its length while some of it is over its card, and a table too narrow for that
(10%) keeps its bar where it is, drawn over the tab, rather than losing it (structure-3). At full zoom a row given way to a
container's tab keeps the room it had when it has no right end, so 'orders' at its database's top-left is no longer 'or…'.

A kind whose height is its rows' (table, enum, API) gives only its width by hand (CustomSizing.resizedAxes) and is
resized by its corners alone, so no handle sits on a key's mark at a side's middle (tables-3). A row pill's method chip
starts below its place line's descenders (connect-2). While a port's line is drawn, the other shapes it could end on are
outlined thinner and fainter and the hinted one bold (connect-10). The edited table, painted above the neighbor its
widening overlaps, has a margin of canvas round it and no resting dot over the neighbor's words (tables-new-1).

### 7e9b7e16 Hold UX walk 3's tables-1 and structure-1 to the window: keys between close tables one way across, a key under a table drawn faint across it

2026-11-09

### 38bd5d56 Say U9 in the topic files and the guide, and keep a narrow table's bar inside its top edge below a database's tab

2026-11-09

The walk's after-picture at 10% showed the first tables' bars drawn over the database's tab, striking through 'shop': a
table too narrow to have its bar past the tab now has it just inside its own top edge, below the tab, so both read.
The topic files say the level stub that replaced levelMarkReach, fans level at their marks, slots nested both ways and
mirrored for a reversed path, the slot exemption by what an arrow holds, the parted pills, PartSide as the one side rule,
the faint stretch under cards and the lit key under them, the straight skeleton far out, the paint list's narrowed
rebuild, the bars just above their own card, the row's room past a tab, corners-only resizing, the chip under the
crumb, the bold hint and the edited table's margin.

### c2ceff5a Keep the port's other targets outlined as a hover is and make only the hint bold, and show a shape's dots over the shape it lies on

2026-11-09

The whole suite held the faint targets to a hover's outline (PortsTests' eligibility tests), so connect-10's fix is the hint
alone: drawn 4 points wide over the core's hint. A resting dot left out over another shape's face (tables-new-1) is drawn
again over a shape whose bounds hold its host, its ground (DotTests: a box lying on a bigger diamond).

### 1d635c1a Take a width-only kind's sides out of the press along a side too, and read a key's ends before its head's gap in the API connect checks

2026-11-09

The reach census found a press along a table's side still resizing by a side the keys can't reach, now that a table has
no side handles: ResizeHandle.side goes by the kind's resized axes as the handles do. APIConnectShippedTests' line check
read the line's trimmed end once the line became a chain; it reads the curve's end where no stub runs to it.

### 7052fddd Close what review and UX walk 3 found in U9: measure a level line as it eases, hold the side one rule in the bundles, keep a bar over its own table, leave a key's faint stretch off row words

2026-11-09

Review of U9 found 26 things, most small, a few that showed on screen. The owner's rule stands: arrows mirror tldraw except where the kit's keys, marks, slots and fans depart, so every fix stays inside those departures and the parity goldens and transcript don't move.

Measuring: a chain's piece counted as one even segment whenever its controls were collinear, but a level middle between two rows at one height has controls that coincide and ease, so a label put by length landed up to 5% off where the pointer's nearest point said (`Cubic.isEvenLine`: only the thirds are even). The pairing of whole-to-whole arrows took no slot bow by "both ends whole", which left two connections made at the sides of two shapes (precise, straight) drawn on one line; it is now whole and either bowed a pair's step already or imprecise at both ends.

Bundles: RowBundles sided a row by the connector's rule but gave a container to a shape with no parts and aimed at a whole far end's box at rest, where the connector reads the container of a shape with parts only and aims at the bounds as laid out; it now reads both as the connector does, and the shared container and the parting's far ends are `reads`, so a database resized or a table moved works the sides out again (a composition test holds both, and fails without the reads). Parting ordered far ends by a Set, whose order differs between passes, so ties (aligned tables) now go by the board's order and then the line; and the join took whichever end's parting came first, which could be the fanned end's, where the pill spacing is ignored: it takes the one at the end that isn't fanned.

Drawing: the paint list keeps the shapes painted below their anchor, so the frame's first answer after a commit that dropped the list is the new list's (a lit key's light had been stroked over the cards for that frame) and the under-cards overlay asks for the keys in view alone, at no cost on a board with none, instead of walking every shape in view each frame (the key-pan bench against a clone of the base under the same load: no change, 12.7 against 10.8 ms at 1.9 times the load). The faint stretch is left out of each row's name and type ends, so it shows between and never strikes through a word, and its label's cut moves with the arrow's offset. The margin round the edited table is left unpainted by the shapes under it rather than filled with the canvas's colour, which was a grey halo inside a database.

Looks: a skeleton bar past a database's tab keeps to its own table (it ran onto the next table's bar) and goes inside its top edge where less than half is left; below 15% only keys whose ends face each other are one line, a C stays its curve (a line lay along the tables' shared edge), and heads follow the line; corners of a table, enum or API show the side's resize cursor and ⇧ keeps no proportions, as the drag gives only the width. Doc comments that inserted code had split from their declarations are put back, and a duplicated phrase in arrows.md is gone.

Not done and why: a precise anchor on a whole far end isn't aimed at by the bundles (they read its bounds' middle); the label cut's offset and the straight skeleton's heads are held by no test (a head is under a view point far out).

### 620da091 Merge branch 'refs/heads/eng/u9' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

U9, the fixes in arrows' curves, fans, slots and looks and what's drawn zoomed
out: a key's marks laid on a level stub and a level curve that never swings
back; slots nested both ways, a reversed connection apart, a row end sided by one
rule in ArrowGeometry and RowBundles; a key under a card drawn faint across it;
keys straight far out; a table's bar its own and its name whole past a tab;
corner-only resizing for the kinds whose height is their rows'; the paint list
rebuilt only for what an anchor follows.

The edited shape's lift keeps U7's measure (its frame at rest, never its stored
box, review R25) and U9's internal access, which its margin uses. Four topic
files were merged bullet by bullet, editor.md's lift bullet by words.

### e0680dce Keep a taken-out endpoint's mentions on its row as it is put back into its API, and draw them one way

2026-11-09

An endpoint taken out of its API is one shape that is all its one row. Its mentions went missing when it was put back (dragged, pasted after a cut, moveRows): the shape is deleted and the move mapped only row addresses, so a mention of the shape as a whole had nowhere to go, though the endpoint was on the board (review U6-E2). And a mention of the shape drew the API symbol and its title while a mention of an endpoint draws its method's chip and path everywhere else.

The move now says the shape as a whole went to its row: LineRows' landRows adds that key when the shape that goes is of one row and goes with it, and the core's moveParts carries it (renameNamedParts asks that shape's namers, a mention text renames a whole mention the move gives an address, References' follow moves a pill for the shape onto the row). The core knows no endpoint: a key with no part is the data. A binding stays parts-only: boundParts lists parts, and arrows meet an endpoint only at its row.

The look: a mention of a shape whose one part is all it is (PartName.isItsShape) resolves as that row in every resolver (MentionResolution.whole). The @ picker now lists the row in the shape's place (OwnRows.row, as ⌘L does, in Recent and Nearby too), and draw's @[createRefund] writes the row's address and label: a pick keeps one address and one look through take-out, put-back, Undo and Redo, and a note measures its pill as wide as it is drawn. Listing the shape drawn as its row was the other choice; it changes address on the first put-back. A whole mention an agent writes is kept as written; drawn as the row, it is still measured by the label it holds, as a renamed shape's is. OwnRows.shape is gone.

Also gives OwnRows and MatchBand each their own doc comment, which U6 had run together.

### 48eabf24 Tell --ask that :route finds an endpoint taken out of its API, and add one to the kit evaluation

2026-11-09

Since U6 `:route` finds an endpoint of its own (kind `endpoint`) as well as the APIs that serve a route, and a question about such an endpoint finds the endpoint itself, but the prompt still said ":route — APIs with that endpoint" and that a question about an endpoint finds its API. The `:route` line and the Tables and APIs paragraph now say both, in as few words as the rest; the skill's copy is made by copy_prompt.py.

The kit board gets exportCustomers, an endpoint of its own (GET /customers/export) reading customers: nothing before k13 reads customers, writes anything more, or asks that route, so k01 to k12 keep their answers (the reference-query test holds each). k13 asks for it by its route and k14 by what it reads. The live evaluation isn't run here: it needs the network and the key.

### 7e039193 Ask the run on the rehearsal which widened tables a put changes, not a draw of the whole script planned first

2026-11-09

Since U7 (review R4) a paste again that widens a table is drawn on a rehearsal and taken in as one step, and U7's fixer measured it at about 0.6 s more than one that doesn't on 200 tables (U7-E3), put down to the services built over the copy. A benchmark of it (the same dump pasted again, one table given a short column, then one a column that widens it) said otherwise: in a release build 250 ms against 472, the rehearsal itself 3 ms. The rest was `widenings`, which built a Drawing of the whole script on the board only to ask `Drawing.changes` of the tables it would widen: a second draw of everything before the real one.

Now every restated shape narrower than its size says is widened on the rehearsal, the runs are drawn there as before, and one the runs left as it was but its width gets its own width back before the copy is taken in (`keepingWidths`), so a paste that leaves a table as a person narrowed it still touches nothing, and a refused put still leaves nothing. 170 ms against 180. The price: a put that restates such a table unchanged now draws on a rehearsal rather than the board (some 3 ms), and new shapes beside it are laid out against the wider width. Lazy services on rehearsals, or copies sharing the file's computed indexes, were the scope's other ideas; with the rehearsal at 3 ms neither was needed.

The budget, never measured before, is three times the 10 ms it costs now: Budget.widenedPaste, in benchmarks.md.

### 18fe66dc Close what review of U10 found: every mention of a taken-out endpoint is written as its row, a read-only pill no longer refuses its put-back, and the pill, picker and widening put say one thing

2026-11-09

A mention of a taken-out endpoint had two forms (the shape as a whole, the row) that were drawn alike but held different labels, so a whole one was measured narrower than drawn and stayed so after a put-back. Now draw writes a whole mention an agent hands it as the row too (`ScopedMentionText.rowing(wholes:)`), so every writer stores the row's address and label; one made some other way still resolves as the row.

Following a pill for the shape as a whole rewrote it without asking whether it was read-only, so a locked pill (or one in a locked frame, or on a read-only board) refused the whole put-back; it is now left as it was, as a namer is (`Transaction.isReadOnly(_:on:)`). A followed pill says the row's name and is refit, and while the endpoint is out a pill for it shows its row, as a mention does. "All its one row" is a fact of the kind now (`PartedShape.isAllItsOneRow`, the endpoint opts in), so a whole mention or pill of a table or API reads no parts every frame, as before U10.

Also: picking such an endpoint in the picker is a pick of its shape (Recent lists it, as its row), a query found by its shape's name lights that name, a table the put moved (made room) keeps the width the widening gave it, two doc comments back with their own declarations.

Left: a table restated unchanged at a narrowed width still lays new shapes out against the wider width (telling it apart is the draw U10 removed); a whole mention made by hand is measured by the label it holds, as a renamed shape's.

### badd9e0c Merge branch 'refs/heads/eng/u10' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

U10, the seams between U5 to U9: a mention of an endpoint taken out of its API
(as its row, as the picker and draw now write it, or a whole mention) follows the
endpoint back into its API and is drawn one way, as the row; --ask's prompt says
:route finds a taken-out endpoint, with two kit evaluation cases for it (the live
evaluation is run separately); a put that widens a table asks the run on the
rehearsal which tables it changes instead of planning the whole script first
(222 ms more than a plain paste again on 200 tables, now 7 to 10 ms, held by a
benchmark); and OwnRows and MatchBand each have their own doc comment again.

### d0b1f917 Hold --ask's prompt, with what it says of tables, APIs and a taken-out endpoint, to a full live round

2026-11-09

The prompt's "Tables and APIs" section (K18) and U10's words for an endpoint
taken out of its API (:route finds it, a question about an endpoint finds it
where it is on its own) had not been asked of the model in a recorded round:
none had the kit's cases. Round kit-1 asks every case three times with the
shipped model (Haiku 5.5, effort high), the kit board's k01 to k14 among them.

All 375 runs: 364 on the first try (97%), 369 after the repair turn (98%), 6
failed; the bar (95% after repair, 85% first try, 90% each category, every
unanswerable and steering run) is met. The kit's 39 runs (engineering, and k12
as unanswerable) all pass on the first try, k13 (GET /customers/export, the
endpoint on its own) and k14 (what reads customers) with them. The six that
failed are s20, e13, c13 and s54, outside the section that changed; e13 ("types
linked to Customer") writes sticky-note[relationship]:connected-to("Customer",
arrow) as it did in one to two of three runs in each of the last three rounds.

### f8373299 Keep a put's chain in reading order and out from under the minimap; follow the caret as a line widens its shape

2026-11-09

The fourth walk saw a run of ⇧Return notes snake: U7's rule ranked a side seen only by a pan that loses any shape in view
under a side in view, so once right was refused the chain went below and then left, its second row reading backward. The
pan now counts as losing something only when what leaves is joined to the shape put beside (any edge Topology knows,
either way) or holds it, so Insert ▸ Enum beside orders keeps customers (keyed to it) in view while a chain of unrelated
shapes goes right in one row, panning, as T1 panel 3 decided. A put beside the selection (Insert, ⇧Return: PutBeside
inOrder) never takes left or above over right or below that is seen at all.

The minimap's corner was counted clear, so puts landed under it. The host reports it (CanvasView sets the editor's
coveredCorners as it lays the minimap out), and the editor's clearView, a rect less its covered corners, is what a
put, the least-pan reveal, the caret kept in view and the kept view judge and move by (ClearView.shift: into the rect,
then out of a corner the shorter way). A fit still fills unobscuredViewport: a corner is no edge.

Typing a long line widened a table under the inspector with the view standing still; the line's session now keeps the
caret and the rest of its line in the clear view, by the least pan, whenever the line changes the shape's laid-out width.

Kit shapes laid out with the room the push keeps: Draw's row layout (the SQL and OpenAPI pastes' grid) leaves at least
Registry.roomKeptBelow under a row, and the solver's default gap below a box that keeps room (Free/Fixed roomBelow, a
list's step too) is at least that; a gap: a script says wins.

The focused line's method chip is the chip at rest: TextHighlight takes the kind's padding, LineStyle.chipPadding, and
the line's clip starts that far before the text (fieldLead), so its rounded left end is drawn where the resting chip's is.
Types are offered in one word (T2's int, int8, integer…): a spelling of several words only once typed past its first word.
A widened table keeps KitStyle.wholeGap between name and type. ⌃⌘↓ says what it unfolded; a card's toggle whose step
names its state (Deprecate Endpoint) says nothing after it.

### 124349a1 Widen a row's card with its line printed wider, keep that row in view, and say U11 in the topic files, the guide and the skill

2026-11-09

The walk's tables-7 was the card's own toggle: Space on null printed the row's line wider after the commit's card follow
had read the row, so the table grew under the inspector with the card left at its old width and the row's words beside
it. A width the session lays out now has the card follow (it asks the row's width again), and a reprint that widens the
row keeps the line in the clear view, as typing one wider keeps its caret.

The first minute's P12 extends toward Ada with ⌥⇧⌘← again, the keys it was approved with: Grace goes right of Ada,
since nothing joins Ada to the Person type its pan takes off screen. Placing, the editor's clear view, what the host
reports covered, line rows, the kit and draw's room below what grows are written down where each lives; the canvas skill
says a shape below a table, an enum or an API lands at least 86 under it when no gap is said.

### 62a4444a Hold a ⇧Return chain to one row, clear of the minimap, in a new board's window

2026-11-09

The fourth walk's chain is what a newcomer does in their first minute; the window's own minimap and inspector are what
made it snake and land under the corner, so it is held there, not only over fixtures.

### 165e378e Hold the room below what grows to tests: the solver's gap below a shape that keeps room, and a paste's rows

2026-11-09

### e88eb80c Close what review found in U11: a pan's rounding, rehearsals and Insert's room, and the tests that held nothing

2026-11-09

A side that needed a pan was judged unseen by one ulp: the put's fit test went from a size comparison to exact containment after a float shift, so a chain at a fractional zoom snaked again, intermittently. The clear view now forgives the half point `shift` already forgives, and a box no pan can take out of the minimap's corner counts as in (the same rule on both sides of a reveal: a fit that overlaps the corner no longer leaves the keys stuck on a shape that cannot be moved).

Rehearsals carry the minimap's corner, so a put laid out on one keeps out of it. Insert, ⇧Return and a move beside a shape now give their target (and a moved box) the room a kit shape keeps below it, as draw's solver does, never across a corner (`below-right of`). New Version's later copies keep the pan rule their first copy has, and the walk up a target's holders no longer stops at one an edge already named.

Unfold and fold count entries, not an API's path-prefix headers. The column card's type line offers a type of several words as the row's line does ("double p"). The card's width test now reads the anchor right after the toggle, so it fails without the follow it holds; added tests for the widened gap, the card, the room below, the skill's number and, in the real window, a long key line and a pasted schema's rows.

First minute P12 is left as built: with nothing joining Ada to the type, Grace goes right of her and the view pans, as a chain does; the scope's two promises conflict there and the owner decides.

### f8c3ed73 Merge branch 'refs/heads/eng/u11' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

U11, puts, room and editing from the fourth UX walk: a put beside a shape avoids
a pan only where it would take a shape joined to it out of view, and never reads
backward, so a chain of ⇧Return runs right in one row again as T1 panel 3 decided
while Insert ▸ Enum keeps the keyed customers in view; the clear view leaves out
the minimap's corner; the caret is kept in view as a line widens its shape; the
card as wide as its row laid out; kit shapes laid out with the room the push
keeps below them; the focused chip drawn as at rest; type offers that spell a
type of several words only when typed into; a widened table's name-to-type gap;
Unfold and Deprecate Endpoint said once and whole.

The first minute's second note lands right of the first again, as T1 decided,
since nothing joins Ada to the Person type: U7 had put it below, which the
fourth walk liked for that minute but which made chains snake.

Conflicts: Put.swift kept U10's keepingWidths with U11's words for layOut, and
command-line.md was merged bullet by bullet.

### 736f7125 Keep a row's pills with their row, keys' bars and middles apart, a key under a card one line, and bars clear of handles and tabs

2026-11-09

The fourth UX walk found U9's fixes moved its problems rather than ending them.
A row's second pill stepped a fixed 130 along its line, landing beside other
rows' pills and, folded, between the next headers' bundle pills (evolve-4-1).
Parted connections now leave their row apart along its side, top to bottom as
their far ends are, and a pill slid to the row stacks out from it in the row's
band, past the pills before it, on a straight stub of its own line that turns
after it: the one whose far end is farthest above or below goes nearest, so a
line that stays level longer never crosses one that has turned. RowBundles keeps
the parting without a fan now, with the parted connections in stack order, and
leaves a fanned end to its fan. A pill laid along its line (no fan) moves out
along it until clear of the other parted lines and its lit ring (connect-new-4).
Widths come from the other connections' pill faces and records, never their
geometry, so no arrow's layout waits on another's label.

Keys fanned into one row keep their bars apart (tables-4-2): each in a slice of
the row, a bar's height and a gap apart where that fits, else every other one's
marks a stub further out; where the gap between the tables has no room for that
stub, they spread to the row's edges instead. Their curves leave level, and
every marked end leaves on one stub (the circle's, 36), so keys between the same
two shapes have middles of one shape and cross only where their ends swap
(W-tables-1); in a gap narrower than 80 each turns at a column of its own, by
the row it meets on the right. Rejected: a stub as long as each one's own mark,
which is what crossed twice.

A key's covered stretch is drawn whole, edge to edge, in a gray that reads on
light paper and dark cards in both appearances (W-structure-1): the cut at a
row's words left a floating dash, and the line's own ink vanished on the kit's
paper in the dark. A bar zoomed out sits 6.5 above its shape, clear of a
selection's outline and corner handles (apis-4-2), and one that goes inside a
narrow shape goes below the container's tab that reaches over it (W-structure-3),
Adornments now saying where those tabs are.

### 50f3bc53 Hold a stacked pill inside its row, leave keys' ends where structure new-2 put them, and say U12 in the topic files and the guide

2026-11-09

The kit's rows are 24 tall and its pills 18: a row's parted lines moved 10 apart
put the lower one's pill over the next row's (the window test of evolve-4-1
caught it), so a line whose pill is stacked at its row moves no further than
keeps the pill inside the row. A parted key's end stays where it was: keys from
different tables to one row lay their bars on each other, as UX walk 2's
structure new-2 decided; only keys fanned into a row from one table's rows are
held apart. The window tests hold evolve-4-1 open and folded, connect-4, and
tables-1 and tables-2 in the walk's 75 gap.

### 598f1194 Close what review of U12 found: lines that part at both ends keep one parting, staggered keys never cross, short rows hold four lines, selected bars clear and the rest stay near their shape

2026-11-09

Review of the fourth-walk landing found its fixes uneven where they met their
own limits. The owner's intent stays the walk's: a row's pills with their row,
keys' marks and middles apart, a key under a card one line, bars clear of
handles and tabs.

An arrow whose rows part at both ends was drawn by whichever shape RowBundles
worked out first, which changes with every edit; it is now the start's, and a
row's height in the stack comes from its line among the shape's lines, never
from a layout only the board shown has, so a capture stacks as the window does.
Staggering every other key put the longer stub on the wrong line when the keys
ran down to the far table, and the upper one crossed it; the stagger now
follows the way the lines turn, in steps of at most two, and never reaches past
the stub a database's edge or a narrow gap leaves. Parting spaced lines a fixed
20 and clamped them into the row, so four lines left on two points; the spacing
is now as many as the row's band holds. Two keys in a narrow gap spread to the
row's very edges, on the line between rows; they now stay inside it, bars still
apart. The label width was one padding short, so stacked pills stood 4 apart.

Keys between the same two shapes ran on top of each other in a narrow gap
because their turn columns came from where they meet a tall shape: RowBundles
now hands each its place among them (ConnectionBundle.run) and the columns are
a column apart. A pill nudged along its line cleared the others only by 6, less
than its lit ring's reach, and walked the line a step at a time: it clears 14
(the ring at the lowest zoom full drawing shows at), looks only at the lines
beside it in the row's order, takes at most thirty steps, and where lines run
side by side takes the first place with 6 rather than none.

The bar 6.5 above every shape read as the footer of the shape above it far out;
only a selected shape's bar lifts (Titles now uses Selection for which), and
one that goes inside its top edge starts past the corner handle. The faint
stretch under a card strikes through row words at the old 0.28 again and stays
one stroke at 0.55 elsewhere: this reverses a reviewed decision of the walk's
only in the words.

Left, because they cannot be done inside the approved rule that a parted pill
stays in its own row's band: on the kit's 24-tall rows with 18-tall pills the
lines leave only 6 apart, so a later line passes under an earlier pill. Not
reproduced: a stacked or cleared pill going stale when a sibling is retyped or
a far table moves (laying every one out again changes none), so no sibling
relayout was added.

### 6d432952 Merge branch 'refs/heads/eng/u12' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

U12, arrows, pills and zoomed-out looks from the fourth UX walk: a row's parted
pills stay in their row's band, stacked out from it, and clear of the other lines
leaving that end (the fixed 130-unit step is gone); keys fanned into one row keep
their bars apart; keys between the same two tables cross once where their ends
swap and turn at columns of their own; a key under a card is one faint stroke
from edge to edge; and a title bar zoomed out clears a selected shape's outline
and corner handle and a container's tab. Titles now imports Selection for the
selection it lifts a bar for, as most platform horizontals do.

### 8f955118 Keep a row's only pill and its parted lines in its row, and keys' turns off each other's marks in a narrow gap

2026-11-09

The fifth UX walk read relations onto the wrong endpoints: a row's only pill in a fan into one table sat a row off, on a curve
that had turned already (evolve-5-1), and the outer of three parted lines left on the boundary between two rows (connect-5-1).
In a 75 gap a key turned inside another key's circle and, folded, crossed right on it (tables-5-1), and two keys into one row
stood their bars end to end in one column (tables-4-2's remainder).

- A pill slid to its row with no other connection parting there (a lone row's, a closed header's bundle lead) is a stack of
  one: the same straight stub U12 gives a parted stack, its line turning only after the pill.
- Parted lines leave within the row's inner band, a quarter of it either way (6 on a kit row), not 0.4.
- The run hands its connections (`ConnectionBundle.between`), so a narrow gap's turn columns start past the farthest mark and
  its clearance of every line between the two shapes at either side and end before the far side's, spread in what is left; with
  no room, past the left side's marks. Rejected: assuming the longest mark everywhere, which reserved room plain lines don't need.
- In a narrow gap the stubs are cut past each one's own mark first, so a circle stays on its stub rather than the turn.
- Fanned keys spread across a row with no room to stagger stand every other one's marks `fanMarkNudge` (6) further out.

### b6d98731 Keep a narrow table's bar at its card's top far out, and give the database's tab way up off its edge instead

2026-11-09

At 10% the fifth UX walk saw the first tables' bars, moved below the shop tab by U12, sitting inside their cards with a strip of
paper above, so their titles read as a row of each table (W-structure-3's remainder). The owner's picture of a bar is the
card's top, as every other table has it; at full zoom the pill gives way to the tab, so zoomed out the tab gives way to the bar.

- Adornments takes rows kept zoomed out (`RowZoomedOut`, `ShapeRowsZoomedOut`, `scope.rowZoomedOut`): where a shape draws
  something in its row far out and the least of it that may start past a tab. Placing the tabs, a container's tab that meets
  such a row with too little room past it moves up off its edge, its bottom a spacing above the row (a turned one, left of it).
  Kept with the placed tabs; a commit to a shape of such a kind places them again.
- Titles answers its bars (`TitleBar.kept`, as a selected bar sits, so selecting never brings the tab onto it) and keeps a bar
  too narrow to start past the tab just above its top edge, from its left; the inside-the-card fallback, `insideGap` and
  `adornmentRowTabs`, which only it read, are gone.
- Rejected: sliding the tab right past the first tables' bars, which would leave it over the next table's; at 25% and 10% the
  tab keeps its size on screen and up is where there is room.

### 56960d3a Say U13 in the topic files and the guide: pills alone in their row, the inner band, turns past every key's marks, the tab that gives way

2026-11-09

Arrows, connections and line rows say the lone pill's stub, the parted lines' inner band, `between` and the narrow gap's columns,
the stubs cut past each mark first and the nudge; titles and adornments say the bar that stays at its card's top and
`RowZoomedOut`, the tab that gives way up to it far out, and that `adornmentRowTabs` is gone. The guide's sections on bundles,
level curves and a container's tab say the same, with the scope's sugar.

### fa486a71 Ask a shape's container before whether it is drawn as a skeleton, placing tabs: the lookup that rules out most

2026-11-09

### e77e04e5 Show Titles' row kept zoomed out in the shipped registry report and the guide's copy of it

2026-11-09

### 71f5fa42 Say a run's marks once a run, in its bundle answer, rather than have each key read every key's look

2026-11-09

Moving a table with 150 of 450 keys took 50 to 80 ms to lay them out again where it took 6 to 9 (the bench's key move, budget
10): each key read the look and answer of every key between its two tables to find the farthest mark at each side, 22,500
reads. LineRows already works each run out once per shape; it now asks `ConnectionLooks` there and hands the marks at the far
side, and whether one of them is fanned at an odd place, as `ConnectionBundle.runMarks` (the join merges both sides), which
Arrows reads as a pure value. `between` is gone. Back to 7.8 and 8.7 ms against the base's 7.1 and 6.7.

### 0ef9919e Hold the run's marks LineRows answers to the walk's two tables: bars and circles at customers, a nudge, crow's feet at orders

2026-11-09

### b753cb37 Close what review of U13 found: a run's turns never share one column, a fan of three keeps three columns, a lifted tab goes left rather than over a neighbour, and a removed table drops the tab back

2026-11-09

The review's real findings. A narrow gap with no room past the marks gave every key of a run one turn column, undoing U12's spread (E1): the range now widens toward the side with room to hold a stroke and a gap per column, else the gap's margins. A fan of three into one short row stood places 0 and 2 in one column (E2): nudges now run three columns round, and the run's reach adds the most any fan stands out (RunMarks.nudges). A run's marks were read over the shown board's shapes, so another board's keys lost their circles (C3): the look reads over the run's own board. The tab's give-way left no trace of the rows it made way for, so deleting one left the tab lifted until a pan (C1, E4): those shapes are kept like the tab holders. A lifted tab could cover another shape and take its clicks (E3, R4): it now goes left of its container's edge where up is taken, and stays up where both are, the bar being the title. The turned give-way and the point itself had no test (R1, R2): AdornmentsTests holds both with toy kinds. R3 left: an unslid folded lead is not in a row's band by design, it sits on its line; R5: tables 56 and 57 and structure 45 rerun on this code and read as intended.

### f94c9a68 Merge branch 'refs/heads/eng/u13' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

### 6960a2c9 Keep a line's first new type in view as its second is made, an enum as wide as its name, a far paste readable, the board still as a key is picked, and the focused line at its resting height

2026-11-09

The fifth UX walk's placement and view findings, U14, fixed in the modules that own them.

apis-5-1: Return on a line's second "New type" (Refund, after NewRefund) found the view full and
took the clear spot nearest the API, panning NewRefund, which the same line names, off the left
edge. Types' full-view fallback now weighs spots by U11's rule for a put: its candidates are the
side `near` found, anywhere, and each side of what the person is at and of each owner, and the
one whose least pan into view takes nothing the person works with out of the clear view (what
it's kept with, the owners, what's joined to it) wins, then the fewest, then the nearest. A pan
that loses the API itself ranks under every one that keeps it: a count alone moved apis 44's
Problem left and slid the API under the inspector. Selection gives the reckoning so the pan
weighed is the pan made (`revealTakesAway`, `revealIfOffscreen(_:keepingFirstOf:)`, one
`revealedRect`), Draw's `Surroundings.joinedInView(to:)` is public, and the kit keeps the API and
the types the line's row names (`APITypes.make(named:for:row:in:)`). Refund now lands above
NewRefund with a vertical pan; apis 44's Problem above the API.

paste-5-1: an enum measured only its values, so a pasted schema fitted at 54% cut its name to
"payment_meth...". It is now at least as wide as its title's pill at `KitStyle.roomKeptZoom`, the
zoom the kit designs its room for, for a paste, a draw and a commit; `LineModel.wholeWidth` takes
the record so a commit sees the title. Tables are left as they are: the finding was the enum's,
and a table's 260 already holds a name of some fifteen letters at 50%.

paste-5-2: a paste's reveal only zoomed out, so a schema pasted after an undo left the view at 10%
landed as a sketch. `revealIfOffscreen(_:zoomingIn:)` zooms in to fit from a view that draws
skeletons, no closer than 100%; Clipboard's put pastes ask for it, a shapes paste does not.

firstminute-5-2: traced, the 4-point nudge was not the commit but Tab's pick: customers.id widened
the line 4 points into the 16-point margin and the caret-in-view pan moved the board. The core's
keepInView no longer pans under 8 points for a rect already wholly in the clear view, for every
editing view; one cut by the edge comes the margin in as before.

connect-7: the focused line sat a point and a half high. Its field was centered by whole points
in an unflipped clip with its baseline wherever TextKit set it; the clip is flipped now and the
field placed so its TextKit 2 baseline is where the row's text is set at rest. In the walk's
pictures the path's ink and the method's chip no longer move as the caret comes onto the row.

### e47def3a Close what review of U14 found: a far paste never zooms out and keeps what it's beside, a new type never lands flush on its API, an enum renamed reads whole, and the empty line sits where its first character does

2026-11-09

The review of the fifth walk's view and placement fixes found the fixes themselves doing more than
asked in four places.

The zoom-in of a far paste took any view that draws skeletons and fitted what landed, so a block in
view that fits no closer than the camera (or a huge note at 10%) glided the camera farther out and
recentred. It now takes the fit only where that is closer than the view is, with the shape the
paste went beside in it where that still is, else the paste alone, and otherwise leaves the
ordinary reveal to leave a block in view alone.

A type made from a card landed flush on its API's top edge, over its title row: the spots beside
`at`, the card's row, took their gap from the row, and the solver pushed them out past the API. Spots
are now beside the shape that holds the row (draw's gap and its title row kept clear), `at` only
weighing nearness; owners out of view make no spots (the pan to one loses the API anyway, and each
spot is a solve), and what the person works with is counted once per shape so the tie-break weighs
shapes, not lists.

The least pan was a flat rule in the core: a line widening by typing at the right edge skipped a
character and panned the next by twice as much. It is now a choice of the caller
(`keepInView(_:skippingNudges:)`): LineRows asks it for a pick (Tab's, the walk's 4 points) and for
a step to another line, never for a typed character.

An enum renamed in its pill or by /title kept the width it had until values were next committed. A
`keepsInStep` rule on its title widens it in the rename's own step, as a commit does.

The waiting line's field sat 0.4 point high until its first character: AppKit snaps a text view's
frame to the pixel grid when its layer is first made, after the session placed it. The field keeps
where it was placed and puts it back as the layer is made; a field with nothing in it is measured
with one character put in and taken out unseen. LineRowsTests now holds the baseline on a row and on
the waiting line, before and after its first character.

### ffcd2f74 Merge branch 'refs/heads/eng/u14' into claude/software-engineering-diagram-plugin-03825f

2026-11-09

U14, placement, the view and the edited line from the fifth UX walk: a second
new type from one line keeps the first and the API in view (a pan that loses the
API ranks last, then the fewest shapes lost of those the line names); an enum is
as wide as its name reads at the zoom the kit designs room for, kept in step as
it's renamed; a paste far out zooms in to what landed, never further out; the
caret's pan skips a nudge of a few points when a pick widens the line; and the
focused line sits on its resting baseline, the empty waiting line too.

### 30b829fe Merge main's reference mirrors into the engineering kit

2026-11-09

Main landed issue 24 (a reference pill expands into a mirror: its original drawn again under the pill, quieted, live and typed into in place) while this branch built the engineering kit. Both lines changed the core, References, Selection, the detail panel and their docs; every conflict keeps both sides' intent.

- The reference kind's encoding: main's version 2 (`look` and `scale`, PropsMigration("look and scale"), Fixtures/kinds/reference.v2.json) stays version 2 and its fixture is main's, unedited. The branch's own version 2 (a pill for a row, `ReferenceTarget.row`) never reached main, so it becomes version 3: its no-op migration comes after main's, and its fixture is the new reference.v3.json, the kind's encoding today (main's look and scale with the branch's row), which PersistenceTests read and the kind fixtures hold byte for byte; the branch's reference.v2.json content is gone. No other kind was changed by both sides (the branch's arrow v3 and its new kinds are its own).
- The core: both sides added `AccessibleTraits.kind`, the same idea (main's "Mirror", the branch's "9 arrows" for a bundle): one member, main's initializer order, the branch's one caller (Arrows' bundle) reordered. `keepInView` keeps the branch's glide-aware, nudge-skipping version and maps its rect through main's `shownOnBoard`, so a shape edited through a mirror is kept in view where the mirror is. CanvasEditor, EditorService, Capabilities and Erasure keep both sides' additions (`editingPart` and `editingStandIn`; `viewValuesDidChange` and `shapesDidChangeLayout`; `MakesRoomAsItGrows` and `ShowingShapes`; `PartedShape`'s and `ShowingShapes`' erasures).
- Selection's handles and resize sides show for neither a shape whose items are selected (the branch) nor the stand-in a shape is edited through (main). The detail panel's tab stepping keeps the branch's row subject first, then main's `panelLayout(for:)`. ReferenceCondition keeps the branch's missing-row check before main's `canStand`.
- Package.swift: References' dependencies are the branch's plus main's SlashCommands; Clipboard keeps the branch's. The audit passes.
- Test lists: every suite either side added is in its target's runTests.
- Docs, topic files and CLAUDE.md: each side's sentences kept, merged word by word where both rewrote one paragraph; references.md and the guide say the kind's three versions and their fixtures. The canvas-digest kinds answer takes main's reference line (look, scale) into the branch's kinds.
- The registry report pinned in ShippedTests and copied in the guide is regenerated from what the merged registry reports (`shape reference v3`, main's mirror contributions), not merged by hand.

### bdc54d72 A pill for a row stays a pill: Expand is dimmed for it, as for an arrow's

2026-11-09

The merge put main's mirrors beside the branch's pills for a row (an endpoint stood for by a pill of its own). A mirror shows its target's shape, so Expand on a row's pill drew the whole API under it, and kept drawing it once the row was gone, while the pill itself said the row was missing. A row has no box of its own to draw in a body, the reason main gives for dimming Expand on an arrow's pill, so `mirrorOriginal` answers nothing for a target with a row: Expand is dimmed, the row's pill is never a mirror of the whole shape, and a pill for the shape as a whole still expands. Drawing a row alone in a mirror was set aside: no kind draws one row by itself, and main's design draws an original by its own kind.

### 2be3894a Close what review of the merge found: a mirror of a table is never typed into, lends its columns to a key through the pill, hides a bundle's members and makes room as it's expanded

2026-11-09

The merge of main's reference mirrors into the engineering kit left seams where the two lines meet, found by a review of the merge itself.

A mirror opens any Editable original through itself, but a table, an enum and an API are typed in LineRows' editor, which reads and writes the board shown only. Return or a double-click on such a mirror began an editing session nothing could type in and nothing wrote to. `Editable.editsThroughStandIn` (default true) says whether an editor reaches the shape on another board; the three kinds answer false, `beginEditing(_:through:)` returns false for them and the mirror's `opens`/`open` ask it, so Return and ⌘↓ edit the pill as a pill's do. Porting LineRows to the file (shape(inFile:), update(inFile:)) is the real fix and is left; rejected here as a feature of its own.

A mirror listed its shapes straight from the index and so drew and hit a bundle's hidden member arrows (K17's `isHidden`), which the board's own draw skips; `shownPaintOrder` now leaves them out. Both reviewers found it.

The keys through a pill for a table (U4) meet it at its middle because a pill lists no parts, which was right at 40 points; once Expand showed the table, the end stayed at the mat's middle, not at the row drawn. A mirror of a shape with parts now lends them (the original's PartFrames and entries through the mirror's transform, `editor.geometry(inFile:)` for another board), so the key meets the drawn row as a level curve; a pill still lists none.

Expand in a database grew over what was below: the reference is `MakesRoomAsItGrows`, so the step pushes as a table gaining a row does (a later growth of the original pushes nothing, as main decided). A shape edited through a mirror raised the original and cut the mirror (or raised nothing, from another board): the stand-in is lifted now, from its frame as editing began. A mirror of a taken-out endpoint put back into its API became a row pill still marked as a mirror: its look is pill then (undo is exact, being one step).

Tests: ShownShapesTests (a hidden member neither drawn nor hit; a kind that edits only where it is refused), MirrorEngineeringTests (a table's mirror, its columns lent, room made, a typed note's mirror raised), RowPillTests (the look after the put-back). The topic files and the guide say it, and references.md's fixture line now names v3.

### 5d59d273 Keep a frame of thousands selected cheap, and measure level arrows against straight lines

2026-11-10

Measured against main back to back (release, 2026-11-09), two of the branch's benchmark misses were the
fix landings' own:

- 10,000 shapes selected and lit by a hover added 43 ms to a frame (main 6 to 7). The profiler put it in
  OutlineMembers.members(of:): Selection built its outline list afresh each frame (`outlined + lit`, a copy
  even with nothing added), so every lit shape's lookup compared the whole 10,000-id list instead of the
  storage. Selection now hands the list over as it is when nothing is added, and OutlineMembers keeps the
  storage it was last asked with. It's 7.7 to 8.1 ms now.
- Zoomed out with every shape selected, the kit's title bars asked `selectedShapeIDs.contains` per skeleton:
  O(n²), 66 ms a frame. They ask `editor.isSelected` (Selection's set) instead, and only for a kind with a
  bar: 31.6 to 32.5 ms (main 29).

The paint list's below-anchor set is also read once a frame rather than once per lit shape. I first blamed
the 43 ms on that read; the profile showed it wasn't the cause, so no figure is claimed for it.

An independent review of these changes found one regression, fixed here. `isSelected` read the set, which
Observation ignores, so the table of contents' hover tint (`isHovered && !isSelected`, read while
observing) stopped hearing the selection change. It now registers the selection's read as reading the list
did (`observeSelection()`), and TableOfContentsTests' hover tests hold it. The review's other points are
fixed too:
- The undo benchmark's report prints the deletion's own budget.
- Both moved budgets state their redo and move figures.
- The 35 and 43 ms figures were swapped between comments and topic files.
- ShapeIndex's two dead below-anchor lookups are gone.

Three budgets moved, the owner's "a few ms: move the budget and say so":
- `undoTenthDeletion` (new, 20 ms): main undoes a tenth of 10,000 shapes in 14.6 to 14.9 ms, the kit 16.9
  to 17.8 with its services hearing the thousand shapes.
- `keyedTableRelay` (10 to 15 ms): U9, U12 and U13's stubs, partings and run columns made laying out 150
  keys 8.5 to 11.7 ms.
- `levelArrowsSlack` (1.3 to 2): the pan benchmark holds 450 level arrows to a ratio of 450 plain arrows
  between the same points. Since the sixty-endpoints work, those plain arrows were no baseline. Bound to the
  tables as wholes, the 150 between two tables were one path to the bundles (K17), so 150 slots bowed them
  into arcs some 2,200 units across: 66 ms a frame, against 11 before. That hid that the level arrows had
  grown from 13.3 ms (K8) to 19.4 to 21.2, all of it Core Graphics stroking the paths the bundles give
  level arrows that share rows (K17's fans, U12's partings). The plain arrows are now free at both ends,
  straight lines between the same points (10.7 to 10.8 ms). In the moved-table case they stay where they
  are, so their figure is the frame alone.

The app's rule for arrows sharing a path is unchanged. I tried two rules that let arrows pinned at precise
points of their own skip their slots: the connector saying where each end is pinned, and the bundles keying
slots by it. Two rounds of adversarial review confirmed 12 of 13 findings against them:
- A precise end that isn't exact is drawn where its line leaves the outline, not at its pin, so different
  pins still draw one line (review U9-C3).
- A nudge re-pins an end at its clamped handle, so float noise split pairs that share a port.
- A row's writes and reads lost their slots when moved alone (review R39).
- A fold's bundles split.
- A pin-only change went unheard.
Deciding which arrows would be drawn on one line needs their drawn geometry, which is Arrows', not the
bundles'. Many plain arrows between two shapes as wholes still bow apart, more the more there are, as K17's
slots and main's pair bends have it.

### 79f48719 A reference's query that comes back after its editor went reads nothing of it

2026-11-10

CompositionTests crashed twice today: once in a builder's clone and once in this worktree's own suite.
Both times it was "Attempted to read an unowned reference but object … was already destroyed", and
neither time did it come back on a rerun. macOS's crash reports had the stack:
ReferenceState.colors(ofShape:) ← answerColors ← takeColors ← land, from the batch task in
ReferenceAnswers.swift. That code is main's; this branch doesn't change it.

The race: a batch of dynamic pills' queries binds the service strongly after its first wait and holds it
across its second (the answers prepared for Topology off the main actor). So the service's isolated
deinit, which would cancel the batch, can't run during that wait. If the editor goes then (a test's editor
is let go as the test ends, with no file to close), the landing reads the unowned `editor` and the process
aborts. In the app it would take closing a window while a query is out.

The fix is the issue walk's pattern for the same problem: a weak `liveEditor` beside the unowned one, and
`isEditorGone` asked after each wait:
- after both of the batch's awaits;
- in the wait for quiet and the hop the scheduler fires;
- in the Make Public and Show Matches task.

Two tests in ClosingTests:
- One holds the service past its editor from before a batch's answers come: nothing lands and the wait
  for quiet asks nothing.
- The other lets the editor go in the crash's own window, the batch held at its landing by
  `beforeLanding` (debug builds). With only the guard after that wait taken out, it crashes with the
  production message; with it, the batch lands nothing and lets the service go.

A review of the first version found that test never reached that window and that two comments overstated
which wait holds the service. Both are fixed here.

### 59d15cd2 Merge main into the engineering kit

2026-12-12

Main had moved on by eight commits (constraints, the reach a hop at a
time, embedding models, place(_:taking:), admission and placement fit,
the batch crash fix), and 57 files conflicted. The kit's changes are
kept over main's new design where the two met:

- The batch crash: main's preparingGate, with the kit's isEditorGone
  guards; the kit's beforeLanding hold and its test are gone.
- A step's name: main's willCommit(renaming:) carries the kit's
  stepName.
- Rows: rowResolutions bumps labelsRevision; ReachState leaves out
  the lights that serve rows alone; the dimmed board paints with the
  below-anchor strokes.
- Stickers stays removed from the registry report and the census.
- SelectionSlashCommand.choosing passes the kit's step: (nil).
- RowPanelTests builds NeighborsPlugin with reach settings of its own,
  as main's tests do.
- Topic files, the guide and the canvas skill are merged by hand where
  both sides rewrote one paragraph.

Not compiled or tested here: no Swift in this sandbox.

### 150394bb The kit builds again on main as it is now

2026-12-12

Merging main in left six places written for main as it was before: a standing
query's edge pattern has a fifth value, a refused settling names every shape that
refused it, a connections list says its subject as a shape and a part, and the
completions a query gets come from TextEditing, which QueryTranslation now says
it uses. None of them changes what anything does.

### a5a12bec Remove All Constraints from a menu is the step the writer names, Remove Constraints, as its key's is: the kit made a menu's command item take the command's own step name (a delete that took arrows along says so), so the test now says what the Undo menu says

2026-12-12

### e9c762e8 The embedding models plugin's registry line says the core's now has Insert's first item, command insertBeside: the kit moved it into the core's line, where every other test of a registry's report already reads it

2026-12-12

### aa706ae3 The digest tool words a person's carrying a shape into another frame by every kind that holds shapes, not the first by name: the app says `frame` for it, and with databases holding shapes too the first holder is a database, so a carried note was taken for one that stayed

2026-12-12

### 844ac9a9 A standing query hears a rename of the shape a value names

2026-12-12

The kit lets a test read a value by the name of the shape it names now:
`table[columns.type="order_status"]` finds the tables whose column is of the enum
called that. Main's standing queries, which a constraint is judged by, were
written before it, and ask again only the shapes a commit names, or the whole
file for a fact, an edge, containment or an anchor. So renaming, deleting or
bringing back the enum left every constraint on it answering for the old name,
until the table itself was next changed.

A plan that reads names so says it (`StandingReads.names`), and the whole file
is asked when a shape the commit named is called something else now. Other
commits cost what they did.

### 6f94fe18 A double-click is heard as the shape it lands as, not the note it was pressed as

2026-12-12

The kit has VoiceOver hear every placement as it is put down, by the step Edit's
Undo names. On main a double-click's kind is now open: the release fits it to
where it lands, so in a frame that accepts subboards it lands as a subboard and
the step is renamed Add Subboard. Put together, a person heard "Add Note" and
had made a subboard.

One whose kind is open is now said as the press ends, once, for what it landed
as. Every other placement is said as it was.

### 5b3be337 A placement settled where it lands keeps its kind open, as one mapped, sized or set does

2026-12-12

The kit's Placement.settled() came before main's open kinds and, put together,
forgot that a placement was open. Nothing shipped settles an open one yet, so
no one has met it.

### 7af091ec A container's tab rises off its edge to clear the rows of what it holds, at every zoom, and a title stays over its own shape

2026-12-12

Zoomed out, a frame's tab keeps its size on screen and the shapes' inset does not, so the tab grows into the row of title pills. The old rule moved each pill sideways to start past the tab, and every shape did it alone: all the notes under one long tab started at the same x, under a neighbour's pill or out of the frame (moving-day's `crews` outside its History frame, homeroom's `channel_kind` over `channels`). Rooms restated shapes to work round it, and the redraw brought it back. At 100% nothing showed, so no answer mentioned it.

Now a title always starts at its shape's left edge and the tab is what gives way: up off the container's edge (a turned one left), its bottom a spacing above the highest row it meets, deepest container first, looked at again after each lift (three at most). It reuses the tab lift that already existed for table bars zoomed out and drops the sideways one (`giveWay(of:)`, `meetingTabs`, `adornmentRowStart`, `RowZoomedOut.least`, the bar's `start`). A row over a lifted tab (a frame's type chips) rides on it. `in` is unchanged: it puts a shape 40 under its container's edge, which is exactly the pill's reach, so at 100% the tab stays on the edge and the lift grows smoothly as the camera goes out.

Turned down: more room under the tab in `in` (the room needed is 40 / zoom, so no number holds, and it loosens every frame at 100% where nothing is wrong); sliding a pill within its own width (a short card has nowhere to go).

Gap: G7

### 9dca6bdb A title runs on past its shape's right edge while the board is free, and is cut only a spacing short of the next shape

2026-12-12

A title pill was never wider on screen than its shape, so at the zoom that shows a whole board ordinary names were cut with an ellipsis next to empty board: moving-day read `assignment_…` twice (a table and an enum nobody could tell apart), `inventory_it…`, `crew_memb…`; homeroom had seven; tideline's endpoints read "POST /catches/{id}/t…". agent-forge got its names whole only after an architect widened fourteen shapes by hand. The row's layout knew nothing of the board.

Now a row with text at its left end and nothing at its right end asks for the run its text needs past the shape's edge (`AdornmentLayout.wantedRun`, 200 at most) and the board says what is free (`AdornmentState.clearRun`: one grid lookup for each title that would be cut, nothing for the rest): up to a spacing short of the next closed shape or that shape's own row. Arrows, the containers of the shape and a shape under it are not in the way, and a shape starting at the edge leaves today's cut. Every pill starts at its own shape's left edge and stops before the next shape, so no order or shared state is needed, and it composes with the tab giving way (G7). A shape too narrow for a pill that has room beside it now shows its title; that is the rule, not an exception. Measure and draw's fitting read `extent` and `leastWidth`, which take no run, so no shape drawn changes size.

Turned down: wider cards by default (moves everything, and fails at the next zoom); wrapping titles to two lines (covers the shape above); running past a lock (the chip would move).

Gap: G6

### 928e57d6 Zoomed out from 20%, a table, enum, API or endpoint has its name on a plate above its card, in words; below that or with no room it is the bar it was

2026-12-12

Below 35% shapes are skeletons and only notes and frames kept their titles: every table, enum, API and endpoint was a blank grey or purple bar. agent-forge's finished board at 32.6% showed no name of any of them and so couldn't be followed as a whole; tideline's architect never confirmed a column or type on catches, orders, order_lines or refunds from the whole-board picture. The kit asked for bars (`title(bars: true)`) on purpose: a cover writes the name across the rows, which hides the rows that show what a table is like.

So the name goes where it is at every other zoom, above the card, on a small plate: 14 points tall, 10-point medium, 5 of padding, in the bar's fill (the pill's gray or the look's tint with its ink), from the card's left edge, as long as its words need and the board is free (G6's measure, exposed as `editor.adornmentRoom(of:over:)`), cut with an ellipsis down to 30 points, and with less than that, or below 20% where a card is 20 by 5 points, the bar as before. 14 and not the pill's 18 because the list step is 64 units, which a 14-point plate clears down to about 24%. Words are kept `CTLine`s by title, drawn after the batched fills with the context scaled (a scaled text matrix piles large glyphs on unscaled advances); each plate's room is kept until a commit or a change of its band (a pan changes neither), so a frame pays the lookup once, not each frame. The tab already gave way to the bar's rect (G7); the row zoomed out now takes the editor, which the measure needs, and the bar's `least` is gone.

Frame of 10,020 tables, release, load average 20 to 28, two runs each: 34% 4.6 to 5.4 ms and 26% 6.9 to 8.0 with the plates, 7.8 to 8.0 and 9.7 to 10.6 with bars alone, so no cost that this machine can tell from its noise; held to `Budget.zoomedOut` (16 ms) at 34% and 26% in TableBenchmarks. The quiet machine is to check it (the 6% frame, which draws no plates, read 18 to 36 ms in the same noise).

The capture warning says "with no words but their names" at every zoom now, since Automation doesn't know Titles' 20%; the canvas skill's two lines follow.

Turned down: covers for the kit (they hide the rows); the full pill at all zooms (18 points: sits on the card above from 42% down); lowering the skeleton zoom (full cards cost ten times a skeleton).

Gap: G11

### adc98446 Zoomed out, a reference's block has the name of what it stands for written on it, where the block is tall enough to read it

2026-12-12

At 32% a reference was a blank block of its color, so a board of pills that stand for a table or an endpoint could not be followed by name (agent-forge and tideline at the fitted zoom: the reference to `repositories` read as an unlabelled grey square). The skeleton deliberately never looked at the target's name, to cost a dictionary hit and no more.

Now the name is written centered on the block, 9 points at most, smaller to fit the block's width less 4, none under 5 points, and none on a block under 8 points tall (about 20%, where nothing would read). It is the kept condition's label (`condition(of:state:in:)` through `drawnCondition`), so nothing is worked out twice between frames; its `CTLine` is kept by name. Ink: the label's color on the gray block, and on a colored block black or white, whichever has the more contrast against the block over the canvas, checked in both appearances. A pill that stands for nothing, and an empty one that has nothing to say yet, keep their block with no words (the prototype wrote "Reference" on them); a mirror's pill follows the plain one's rule.

Gap: G11

### dd537efb A long name on a reference's block is cut to what fits at 5 points, never left out

2026-12-12

Names that would have been under 5 points were left off their block, and the longest names are the first to go: moving-day at 24%, the zoom that shows the whole board, had four blank blocks (job_assignments twice, assignment_workers, inventory_items) among named ones, and a name of 29 letters was blank at 30%. A title anywhere else is cut with "…" where it doesn't fit, so this one is too.

Gap: G11

### 6ab83025 A name of a letter or two has its plate, and its pill on a shape narrower than it, wherever the shape is

2026-12-12

The free room beside a shape was the difference of two edges, which comes out a hair under the width asked for at about half the places a shape can be, and a plate shorter than 30 points takes nothing less than all of it: of two tables "l" and "r" side by side at 30%, one had its name and the other a bar. Where nothing is in the way the room is now the width asked for, exactly. A pill of such a name on a shape narrower than 30 points was never shown, the board free beside it or not, since text is shown in 30 points at the least and it asked only for its own width: it asks for those 30.

Gap: G6, G11

### d644f798 A press on a container's tab that rose off its edge is on the container, zoomed out too

2026-12-12

A tab zoomed out was looked for half its own height from the edge of its shape, where it was before it could rise: the pointer over one risen farther found nothing, so the frame couldn't be selected or dragged by its title. Its shape is found by where the tab is.

Gap: G7

### 0e79e5b7 The tabs of nested containers rise one over the next, each from its own start, and a risen one makes way for what comes where it rose

2026-12-12

A frame in a frame in a frame, a table in the innermost, at 45 and 30%: the middle one's tab had been slid right, past the outermost's, and the innermost's rose off its edge onto the middle's, alone there, so the middle frame read as "Inner store" (at 30% the outermost did). The slide and the rise each cleared the tabs without the other. A tab that rises, or that one inside its container rose under, now starts from where it would be alone, and the container around it rises over it in turn: three names one over the next, each from its own frame's corner. Where that place is a neighbor's, it rises from where it was slid to, as before; with nothing to rise over, nested tabs are slid as they were.

A risen tab also depends on shapes in no container: one dragged to where it rose was drawn under it until the view moved, and then the tab jumped aside. While one has risen, any commit places them again, once a frame, as a pan does.

Turned down: never sliding nested tabs at all (far out every empty frame's title would stack over the outermost).

Gap: G7

### 23c0bb09 Keys and other marked ends at one side of a row each meet it at a place of their own, from whatever tables they come, up to three; more share a place for each mark

2026-12-12

Four rooms drew keys into one row (agents.id, workers.id, a people table's id) and could not tell the lines or the marks apart: keys from different tables were deliberately laid on one point (structure new-2, so alike marks read as one clean mark), which prints the bars and the circle of a nullable and a plain key over each other, and the keys of one table were fanned by the far table while the row's own parting did not know of the fan, so a third line ran through the middle of two.

The row's shape now says all of it: RowGathering (pure, tested) puts the ends at one side of a row, whichever shapes the others are at, in the order their lines leave it (up and back, across, down and back), and gives the marked ones a place and a column each, from the outside in, so the line that turns away first has the nearest mark. Two or three get a line of their own with full or shortened bars; more share a line for each kind of mark and fork after the last column, as a row of many alike reads today. Each side of a row counts by itself, parting covers arriving and leaving ends alike, and the sides of every end are read from the shapes' boxes by the one PartSide rule.

Rejected: spreading every end however many (at four the lines are 6 apart with marks a neighbor's line must cross), and one line a kind of mark at any count (two keys alike would still be one line until they fork, which is what the judges could not follow). The narrow-gap nudge stays by place and not by column: with columns a `||` stands in column 0 with its second bar at 17.5 and the next key's bar at 18, one long stroke. Structure new-2 is reversed on purpose.

Gap: G4

### ca9b6373 A call between two rows of one shape is a loop out of its side and back, its pill and head clear of the card, each loop standing out past what it goes round

2026-12-12

homeroom's cartographer drew one API as three, under names nobody had said, because a call from one endpoint to another of the same API came out as a tiny loop mostly behind its card: both rows are sided right, the curve's least reach bowed 18 points out, and the 39-wide pill sat over the whole line and the head. Nothing in RowBundles considered an arrow between rows of one shape.

Now such a connection says it is a loop (ConnectionBundle.loop: what it goes round, and where it arrives among the unmarked ends at its end's row). It leaves its row level, carries its pill in the start row's own band where every other row's pill sits, turns past it, and comes back level with its head clear. Several nest, each 12 further out than what it goes round (shorter loops inside it, and the pills stacked at the rows it passes), so a call and its callback are two lines one inside the other, each with a head. The room it needs for its label counts whether or not the person moved the label. A key from a table to itself nests the same way. A closed header's two rows are one line and a loop of one line.

Rejected: the judges' loop with the label at the far side (the pill covers the turn when rows are 24 apart, and pills side by side push outer loops far out); ArrowLoops or a stored bend (those are anchors for whole shapes written into the file at the gesture; this is worked out, so it follows when rows move and an arrow drawn before the fix is fixed). Calls between two APIs stacked one above the other are left as they were.

Gap: G32

### 9356c48e An arrow with no marks at a key's row leaves apart from the key again: marked ends at the row's middle hold that place among the row's parted ends

2026-12-12

Gathering a row's ends by side (G4) parted the unmarked ones among themselves only, so a plain arrow from a column that also holds a key (`edge "orders".customer_id -> "Why" channel: none`) was alone there, kept the row's middle, and ran out on top of the key's line. Before G4 the two parted.

Marked ends drawn at the middle (one alone, or more than three alike) are one place among the parted again, and stay. Where the places are odd in number theirs is the middle one, which is where they are drawn: with two arrows below the key, one was drawn on it even before G4.

Gap: G4

### cfb46d0a How far out a loop runs is worked out once for each connection it goes round

2026-12-12

loopStub kept what it worked out of the loops inside a loop and not of the other connections it goes round, so each nested loop asked every pill's stack again for every loop inside it. Moving an API of 60 endpoints with 59 calls among them and 60 writes, that was 1755 of the samples taken (about half of the main thread's); it's 317 now, and the same stubs.

Gap: G32

### 62298400 Join: arrow lines (G4, G32) onto titles (G6, G7, G11)

2026-12-12

### 4f5a5d23 `canvas capture` says a skeleton shows "at most" its shape's name, true at every zoom

2026-12-12

Titles are plates from 20% zoom and bars below it, so "no words but their names" was wrong under 20%. Automation can't
know where Titles draws the line, and needn't: "at most" holds on both sides of it.

### f344323f A restated shape's row says what changed: updated, moved or resized, the first that holds, and the rest in `also`

2026-12-12

Two rooms (all four, in fact) read `moved` on a note whose text had grown and on a table that gained a column: the row said `moved` whenever the bounds differed, size included, and that took the place of `updated`. A rewrite that wraps to another height, which is most of them, read as a change of place only.

`did` stays one word, as every reader of it expects: the first of renamed, updated (a property other than the box), moved (the corner), resized, with the others in `also`, left out when there is only one. Turned down: `did` as a list (breaks every reader), a second row for a shape, and `resized` only for `size:` (a rewrite that grew a note is exactly what hid).

Gap: G19

### a9b2b56e With --reveal the rows say `inView` as the camera leaves it, not as it was

2026-12-12

tideline's cartographer drew with `--reveal` and read `inView: false` on every row, because each row was judged against the view before the camera moved while the warning about shapes outside it was already left out; it twice told the user shapes might be off screen. The camera is now worked out first (`revealing`) and the rows judged against the view it goes to (`DrawResult.judge`); a dry run with `--reveal` says what the real run would, on the board shown, and moves nothing.

Gap: G39

### 57a66a50 A draw says how many shapes it put outside the view as `outOfView`, not as a warning among the real ones

2026-12-12

Both rooms that met "N shapes landed outside the view" on nearly every draw of a board bigger than the window learned to pass over it, which is how a warning that mattered got passed over too; each row already says `inView: false`. The sentence is gone from `warnings`; the answer carries `outOfView`, the count of shapes the run placed (not restated) outside the view as the rows then say it, only when some. With the `--reveal` of the last change the count is of what is still outside after the camera moves. Turned down: dropping `inView: true` from rows (changes every reader), and a member of `on` (that says which board).

`Drawing.apply`'s `reveals:` was read by nothing else and goes.

Gap: G18

### d7d39de4 A connected or deleted arrow's row says the row at each end, and a deleted one its channel

2026-12-12

homeroom's cartographer drew several arrows from one API to one table and read the same line, `A -> messages`, again and again; a dry-run delete of the table did not show which of them would be left pointing at nothing, nor a key's column. Query answers already say the row at an end; draw's did not, though the part is what makes the arrow. A connection's row now has `fromRow` and `toRow` (the row's name as a script writes it after the shape, only for an end bound to one), and a `deleted` row has its `channel`, as a connected one does. Connections says which rows an arrow joins through a new `parts` of the `DrawEdging` point, as it says the ends through `ends`: Draw cannot import Connections.

`from` stays the shape's title, which every reader and `fromId` expect. Turned down: the row in `from` (breaks them), and the query's part names (an endpoint is named by its prefixed path there, which a script cannot write back).

Gap: G36

### f2228a95 A rewrite's row says which sentences of the text it replaced the new text has no sign of, as `dropped`

2026-12-12

agent-forge, moving-day and tideline each overwrote a note with a `text:` that left a clause out (a rejected attempt putting its task back to open, job_id and driver_id, the money rule that a turned-back boat's orders are refunded that night) and the answer said only `updated`, so nothing let the model that did it catch it. A restated shape's row now has `dropped`: the sentences or lines of the old words with no sign in the new, at most three, cut at 60 characters, then `and N more`. A sentence counts as still there when its words appear in order or all appear in any order, so a rewrap or a reorder says nothing and a reworded sentence is named. It is a member of the row, not a warning, so a deliberate cut costs nothing to read past.

Mention text is stored as `@[label](shape:ID)`: Draw must not know that, and an id's pieces would count as words. `DrawTextFormatting` has an optional `plain` that says a stored string as the words a person reads (default the string), which Mentions gives as `@label`, and both texts go through it before they are compared. The CLI's text table never cuts `dropped`, as it never cuts a message. Turned down: a word diff (long, and says most of a reworded text), refusing a rewrite that drops much (blocks a deliberate one).

Gap: G2

### f646c2f7 `draw --brief` says counts and only what needs a look: the rows that came back unchanged, or still need something, or dropped words, and the warnings

2026-12-12

A draw always answered with a row for every statement, about 2.7 KB for eleven notes. moving-day's cartographer sent the answers to /dev/null, and so missed a real overlap warning and a run of `unchanged`. `--brief` (on `draw` and on `rehearse`, each script) answers `counts`, how many rows said each `did` but `unchanged`, then only the rows to look at, and the warnings whole; a part with nothing is left out, and `dryRun`, `on`, `moved` and `outOfView` stay. It is set on the answer once `laterIssues` has added its warnings, so those are in it. Turned down: brief by default (every reader reads the full answer), a `--quiet` that prints nothing without warnings (an agent can't tell nothing to say from not run), rows with `pushedPast` (a push has its own warning).

The manual's passages on what an answer says are reworded for all six of this group's gaps and come out no longer than they were.

Gap: G25

### 90d8cb91 A renamed shape's row says what else changed: `renamed`, and `updated` in `also` when more than its title did

2026-12-12

`sticky-note "A" title: "B" color: red` answered `renamed` and nothing of the color, where the manual says `also` has the rest: the rename, a property too, stood in for every other property. The two are now compared without the one the title is written to.

Gap: G19

### 101bfa29 A dry run with --reveal says `inView` as the run will on a board the window doesn't show, too

2026-12-12

The dry run of a script for a subboard's board said `inView: false` and `outOfView: 1`, and the run itself, which shows that board and goes to the shapes, `true` and none. Where the camera goes is worked out from the shapes and the window alone, so the board shown has no part in it.

Gap: G39

### ed9455f1 `dropped` says the clauses a rewrite lost, and nothing of one that only rewords

2026-12-12

It named every sentence whose words were not all there, so a word changed (`a slot` to `an appointment`), a number, a plural or two sentences made one all read as a loss. Of the 76 times the rooms' cartographers rewrote a note it would have spoken 59, which is how an agent learns to read past it; and where a clause did go from the end of a long sentence, the cut at sixty characters hid that clause and showed the part that was still there. A clause is now gone when at most half of it is in the new text, a word weighing the square of its length (`the` and `its` are in every text) and standing for one that starts alike (`refunds`, `refunded`), and the clause is what's said: 38 of the 76, nearly all of them something the note no longer says.

A color's name is written by a text format too, so `color: blue` on a red note answered `dropped: ["red"]` (and `--brief` listed the row). Only a format that says its words (`plain`) has any, and `wordsKeys` goes by the same, as its comment already said: `measure` no longer takes a subboard's color for its words when it has no description.

Turned down: a list of words too common to count (a language's, and boards are in any), and warning of a number or a status that changed (the new one is there to read).

Gap: G2

### 25cd03cf Join: what the command line answers (G19, G39, G18, G36, G2, G25)

2026-12-12

### 8eaa5457 An API a script draws is as wide as its rows read whole, and its path keeps a least room while its pills give way

2026-12-12

The gap's two-endpoint API came out 420 wide with its first path gone: the app widens an API when a person types the same lines (LineRows' widening) but draw never did, since only the table and enum conformed to Draw's DrawnWhole. The API now does, with the width its paste of OpenAPI already uses, so both rows read method, path, body and response and a run again is unchanged. A size of its own is still kept.

A narrow card (size: 300x, a person's resize, rows past the 760 cap) had the other half of the problem: the pills took their room first and the path got what was left, though the doc comment said the path was cut short first. The path now keeps at least APIStyle.pathLeast (its own width if shorter), and the body's pill, then the response group whole, give way; the row's card still holds them. The choice is a pure function, APIDrawing.shown, so a test asks it without a bitmap.

Gap: G26

### 7929f4bd A frame or database a script draws holds what the same script puts `in` it, on whichever line draws it

2026-12-12

Two rooms were refused `unsupported` for `database "D"` then `table "t" in "D"`, though the manual said a script may name anything else it draws and `canvas apply` does both in one step; one cartographer cut its plan into five scripts. Nothing underneath needed the refusal: the solver already takes a free holder, and membership is by where a shape lands. So `Drawing.contain` now finds the holder among the script's own items (a frame or database, never a subboard, whose board isn't there yet), `DrawBoard` lets such an `in` claim no board of its own, `applyOrder` makes the container before what is in it, and a path through a container the script draws (`"D" > "t"`) is the same. A stand-in an edge puts `in` a drawn frame now seats in it, as for one on the board.

Two statements that name one title in two drawn containers were read as written twice (neither container has an id in pass one): the container they name now tells them apart. A drawn container in itself, or around one it is in, is `circular` as for shapes on the board. Turned down: running the script in rounds on a rehearsal as `apply` does, a second way to do what the solver does; letting a drawn subboard hold shapes, which would draw on two boards. A path through two drawn containers is still refused, as it was (as unknown, not unsupported: nothing here changes that).

Gap: G34

### 637d6bda Notes added to a frame that already holds shapes go on after them and say nothing of a push

2026-12-12

Adding three notes to a frame that held one gave five answers about a push: `pushedPast` on the first and a warning for each of the three (a real one among them, last), and a hint to say `overlap: allow`, which would lay the note over the one it was kept clear of. The positions were right all along: a shape that says `in "F"` and nothing else is given `inside "F" top-left`, which means the next free place from there, so being kept clear of what's there is where it goes, never a deviation from where the script put it. The report was wrong, not the layout.

Such a shape now carries `landsWhereFree` and the push loop skips it, with the shapes that moved along with it; `inside "F" top-left` written by hand is a placement the script wrote and is still warned, as is a shape with a placement of its own. It is one condition in the loop, so another case of a place chosen for the shape can join it. Turned down: putting the list below the lowest shape the frame holds, which changes positions that were right and would waste a hole at the top of a full frame; the owner may want it and it is a small change to the implied clause's target.

Gap: G37

### 390e7a22 A frame, database or other holder too small for what a script puts in it says the size that holds all of it, and the line to write

2026-12-12

Two rooms guessed sizes over several tries (8 extra commands). `frame "Ours" size: 460x600` and three notes `in` it was refused as `"a" is in "Ours", and there's no room left in "Ours"`: the solver holds a list as one box, so it threw for the head alone, which fits by itself, and its hint ("or this smaller") led one cartographer to narrow notes when the height was short. The refusal now speaks of the whole list: `the 3 shapes in "Ours" need it to be 808 tall, and it's 600`, hint `frame "Ours" size: 460x808`. The figure is exact, found by solving again with the holder far bigger on both axes (so a shape too wide and too tall is told both) and reading what every box kept in it needs, including the later members of a list and what the holder already holds ("and what it holds" then: the shapes alone don't make that length). The hint is the line to restate the holder with, as the script writes its kind and name; a holder that can't grow (the view, the board, a point) and a box that went out past the holder's start edge keep the old words.

The second solve runs with the explanation off: with it on, a problem that stays unsolvable for another reason asks again for ever, which a first build did, to a crash. Turned down: only saying "N more" (the reader would add it up), naming every statement (an agent pays for each word; the count says it), and growing the frame, which stays settled.

Gap: G29

### 3b352137 A note a script gives words grows and pushes what's below it down, as a table given rows does, and says so in `moved`

2026-12-12

Two rooms (moving-day, tideline) restated a note with more text and the enum or card below it was left under the note's last lines: the answer said `moved` for the note and nothing else, and tideline's titles still covered the cards above them after the architect asked for room. Tables, enums and APIs already make room as they grow; a note is laid out as tall as its words too, so the gap was that it wasn't one of them, and that the overlap warning exempts a shape lying wholly inside the grown one, which hid exactly this case.

A note can't adopt `MakesRoomAsItGrows`: a person typing in one would push what's below it. So a second capability, `MakesRoomWhenWritten`, makes room only in an agent's step (`Transaction.byAgent`, which `canvas draw` sets; `apply` and the digest place every shape and make no room, a paste isn't an agent's), one rule with the same limits as for a table: read-only shapes stop it, it keeps the gap the shape had, a container whose members it pushes past its bottom grows to hold them (so a frame is no longer only the size it was drawn when what's in it grows: the manual now says it for adding shapes), and `moved` lists what it pushed. A draw's overlap warning for such a shape grown where it is is left out, since what's below moves.

Turned down: every kind making room in a script (a frame resized by `size:` would push the board's shapes), and warning of the overlap instead (with room made there is nothing to say; where the push stops, as for a table, the overlap stays unsaid).

Gap: G23

### 7009dc91 Join: where shapes land (G26, G34, G37, G29, G23)

2026-12-12

# Conflicts:
#	.claude/rules/command-line.md

### 0cfc9d48 A run's layout leaves out the rows it deletes, so the arrow laid in is the arrow drawn and a table takes the room it will have

2026-12-12

Drawing a recorded room again (the agent-forge scripts, in order) stopped a debug build on the assertion in `Drawing.connect`: "goals".repo_id -> "repositories".id "was laid out as another arrow than the one drawn". The third script deletes a row of a table and restates the table with a key's column in the same run. `layOut()` and `provisionalConnections()` read the table as the script's record, with the deleted row still in it (apply takes rows out after writing the shapes), so the key's anchor was a row's share of a taller table than the one it is bound to, and the room the run reserved for the table was a row too tall, which is what its `at` said and what the shapes placed against it were placed by. A release build made the same wrong layout, only without the check.

`withoutRowsDeleted` reads a shape as the run leaves it, and layOut and the provisional arrows use it (also for a table the script deletes a row of and doesn't restate). Turned down: dropping the debug check, which is what found it.

Gap: A1

### 1d07a4c4 A side named on a row's end is where its shape's reference goes, with the channel written or not

2026-12-12

`edge "C"."GET /a" -> "t" channel: reads from: right via: reference` was refused ("from: right: an api has no reads ports"), while the same line without `channel:` drew; the push warning and the manual both offer `from:` for a reference's side, and the refusal's hint, `channel: none`, would have dropped the reads. checkSides asked a row end whether its shape has a port on that side, but an API's ports are on its rows and a row has no sides: the question has no answer there, and the unwritten-channel path never asked it. A row end's side is only ever where the reference goes (and the faces-away warning's), so checkSides leaves a row alone; a side named on a shape as a whole is still refused where it has no port.

Turned down: the judges' second option, a hint saying to place the reference instead. It keeps a refusal for a value the language accepts one word away.

Gap: G16

### af5b4485 share: "C" is accepted where C is the edge's own start, and means the reference another arrow of C already goes into

2026-12-12

The manual says `share: "X"` is for the reference beside X. For a second endpoint of one API, X is the API itself, which was refused as "the edge's own end", so a room had only `share: true` or another shape's name to say what the words already say. The refusal's reason (a shape cannot share with itself) doesn't hold for a start with another arrow into a reference for that end: that arrow's reference is the one beside it, which `hostStandIn` already finds among the run's earlier edges and the board's. A start with no such arrow is still refused, now as every host with none is: "has no reference to ... beside it".

A run again reports the same flags: `sharing(of:)` left the start out of the arrows into the reference, so for a host that is the start the edge would have said `shared: false` the second time. Only `share: true` still leaves the start out (it means another shape's).

Turned down: changing the manual to say `share:` names another shape and keeping the refusal.

Gap: G24

### 921c41ef An endpoint can read and write one table: an edge on another channel is another arrow of the pair, and goes into the same reference

2026-12-12

engineering.md promised that "the same rows on another channel are another arrow", and the homeroom room's agent took SKILL.md's "never draws a second one" as the limit: the second of `reads` then `writes` was refused ("is on reads, not on writes"), and in one script as `duplicate`. Nothing implemented it: an edge meant its pair, told apart only by the edge kind's identity keys (`is`), and the channel is a maker attribute, which an identity key may not be.

A new, small notion beside identity, so nothing about `is:` changes: `drawEdges(tellsApart:)` names the maker's attributes that tell a pair's arrows apart, each with the word that says it tells none (Connections says `channel` and `none`; Draw learns neither). A statement that writes one addresses the pair's arrows that hold it, else the pair's one arrow that holds none (refused as it was: a channel over a plain arrow), else is a new arrow, bent beside the others as any second one is. A plain arrow and an arrow on a channel stay one edge, so `channel: none` over one on a channel is still refused. `delete edge ... channel: reads` takes that one, a bare edge over two is `ambiguous_edge` whose hint says `channel:`, and a document's second edge of a pair is keyed by its channel only where the key is taken, so no key a record holds changes.

Through references, one for both: an edge that is its pair's arrow but for the channel goes into the reference that arrow goes through (the run's earlier edges, then the board's), its row `shared: true`, so an endpoint that reads and writes a far table has one reference beside it, not two. Other rows of the shape keep references of their own.

Turned down: making the channel an identity key (it would trip the host rule, change what "plain" means for `is:` and need the vocabulary to know a maker attribute as a property), and re-channelling the matched arrow in place (it would lose the reads the first statement stated). Not changed: with no `channel:`, an endpoint's row to a table is picked as `writes` even for GET (the manual says to write `channel:`).

Gap: G33

### ef418c45 Join: edges (A1, G16, G24, G33)

2026-12-12

# Conflicts:
#	.claude/skills/canvas/reference/engineering.md

### 85cf0ec1 An endpoint's path with no room past a piece is cut in that piece, so it ends in "…" and never reads as another path

2026-12-12

A path is drawn piece by piece, its parameters in the method's color, and each piece was cut by itself. Where one fitted and
left less than an ellipsis for the next, nothing said more came: `/repositories/{id}/goals` in an API 300 wide read
`/repositories/`, which is another endpoint. The room of each piece is now worked out for the whole path (`rooms`).

Gap: G26

### eb268dc2 delete edge "A" -> "B" channel: none takes the plain arrow, not the pair's arrows on channels, and a hint to delete an edge names its rows and its channel

2026-12-12

With an endpoint's reads and writes of one table two arrows, `delete edge ... channel: none` deleted both: the word that says no channel was read as nothing written, which takes every arrow of the pair. It now takes the arrows that hold none, and says there's nothing to delete where each is on a channel.

The refusals around it wrote `delete edge "A" -> "t" above this line` for an edge between rows, which deletes every row's arrow from A to t (and, with two channels, the other channel's too). The hint now writes the ends with their rows and what the line writes of `is:` or `channel:`. `ambiguous_edge` between two arrows that differ only in their channel says `channel:`, no longer `is:` as well, and a kind whose ports are its rows' is said so ("calls ports on its rows"), where the list of sides was empty ("calls ports on its ,").

Gap: G33

### 3957492d A second channel goes into the reference the pair's first arrow goes through whether or not its line says via:

2026-12-12

`reads` through a reference and then `channel: writes` with no `via:` drew a straight line across the board beside the reference: the rule that the two share one was asked only where `via:` was written. It is asked first now, for an edge not drawn yet that names no reference itself (`share:`, a placement); where the first is drawn straight, so is the second.

And `share:` or a placement on an edge at a row, drawn through a reference already, with no `via:`, was refused as "drawn straight": the look for it left the rows out. It is `unchanged`, as for shapes as wholes. The run's earlier edges of a pair are found by the pair (`edgesByEnds`), not by reading them all.

Gap: G33

### edad380f canvas apply keeps no arrow of a channel its document no longer has, and finds each edge's arrow whatever order the edges are in

2026-12-12

Two arrows of a pair on two channels are two edges of a document, and an apply of one whose edge changed its channel (refused before: "is on reads, not on writes") drew a second arrow and left the first on the board, out of the drawing's record, so nothing would ever delete it. Leaving out the first of two edges did the same, and listing them the other way round drew one of them anew.

An edge whose arrow is on another channel than it writes is deleted and drawn anew, as one that goes through a reference now is. An edge's key in the record is the one the record has for it: its words', or the pair's plain key only where that arrow is this edge's. A record from before has plain keys alone, and they stay. A second edge of a pair into its end's own reference no longer says `share: true` where it writes a channel, which took the first reference in the container for that end, another shape's perhaps.

Gap: G33

### cdb8d890 A row's reads and writes of one table keep their labels side by side where they are slid to the row, not one on the other

2026-12-12

Where several rows of an API go to one table, each label is slid to its row and stands in a stack of its own there. An endpoint that reads and writes the table has two arrows on one path, each a stack of one, so `writes` was drawn over `reads` and the board said only one of them. They stack in the row's band now, as a row's arrows to two tables do (the same walk, over `ConnectionBundle.sharing`, the connections on one path).

Not changed: two labels halfway along lines that run straight down still overlap by a third, as a call and its callback's did.

Gap: G33

### e8b9a192 Join: edges, after someone tried to break them

2026-12-12

# Conflicts:
#	.claude/rules/arrows.md
#	.claude/rules/connections.md
#	Sources/Arrows/ArrowParting.swift
#	Sources/Connections/ConnectionBundles.swift

### 2af47f1c A frame a script draws holds what the script puts in it by every way a script names it: a frame in a frame, a path on any line, a title the board has elsewhere

2026-12-12

`in` a frame of the same script worked for one frame, named by its title, drawn on an earlier line or a later one. Everything else a script may write of it did not, and the manual says any line: a frame in a frame with something in the inner one was refused for room (the outer one was an obstacle to what is in the inner one), `table "D" > "t"` above `database "D"` was refused, and so was an edge or a placement naming `"A" > "Todo"`. Worse, `"Router" in "Sprint 4"` with Sprint 4 drawn there took Router out of Sprint 3, where a frame already on the board would have been given a Router of its own.

The cause is one: the shape was put in its frame as each statement was completed, so what was found depended on the order of the lines. Now it is put there (`hold`) once every title is known and before any placement is read, and the solver takes a box held in a held box as inside both. Also told right: a note called as its frame is (said to be in itself), a frame deleted and drawn again by the script (its contents were refused with the advice to do just that), and a frame drawn locked, which took its contents or not by the order of the lines and now takes them.

Gap: G34

### 0f950622 A frame too small inside another too small says its own size, and one with no title is restated by its id

2026-12-12

The size a full frame says it needs is found by solving again with the frame far bigger, which a frame around it refused, so a frame in a frame fell back to "there's no room left". What holds it is made bigger too, by more at each level, so the inner one is said first and the outer one once that fits. The line to write for a frame with no title named it by what it is, which is no name a script reads: it is the frame's `#id`.

Gap: G29

### dc47e054 An API, a table or an enum that gains rows in a frame is widened as far as the frame has room, never over its side

2026-12-12

As wide as its rows read whole is right on the board and where the frame has room. In a narrower frame it left the shape hanging over the frame's side, with nothing said. It stops 16 inside the side, as anything in a frame rests, and its longest row gives way as one of a size given does. Nudging it whole was the other way: it moves a shape the script left where it was, and cannot work for one wider than its frame.

Gap: G26

### af37b1a4 What making room leaves overlapped or over a frame's side is said and settled: a note or table grown wider, a locked shape below

2026-12-12

Since an agent's words push what is below, a note, table, enum or API grown where it is was taken to make room for itself, so nothing looked at what it was over. Room is made downward alone: one widened over its neighbour said nothing, where it said so before; one widened over a frame's side was left across it, where it was nudged in or out; and a locked shape below, which nothing pushes, was covered without a word. Now the overlap is looked for when the run is laid out and said after the push, of what is still overlapped, and a shape grown in place is put down at a frame's side after the push too. One it covers whole counts, unless it lay on it already.

Gap: G23

### 5b967933 Join: placing, after someone tried to break it

2026-12-12

# Conflicts:
#	.claude/rules/command-line.md

### abe7ce1b The app no longer stops at random as it draws a frame: what a view observes of the constraint index is one key, not three that an optimized build makes one

2026-12-12

Found while agents drew boards on fresh copies of the app: now and then the app was gone before it answered ("closed the connection before it answered"), and macOS's report said KEY_TYPE_OF_DICTIONARY_VIOLATES_HASHABLE_REQUIREMENTS under _NSViewDrawRect. Six reports in one evening, from builds old and new.

ConstraintIndex was observed through three subscripts (observedPlace, observedShape, observedName), each with the body `0`. A key path tells subscripts apart by their getters' addresses, and the optimizer gives functions with one body one address: in the shipped binary all three were at 10000bddc. So the key of a shape's place and the key of the shape were equal, and hashed apart, since one hashes the enum's case too. Observation keeps the keys in a dictionary; whether the two ever meet in it depends on the run's hash seed and on how many frames are first drawn at once, so it stopped the app about one time in twenty on a fresh board with frames. A twenty-line program with the same three subscripts stops every time with -O and never without, which is why no test saw it: they are debug builds.

One subscript over an enum of what is observed cannot be confused. Every other observed class was looked over: none has two keys with one body.

### 46899a08 Join: the crash as frames are first drawn

2026-12-12

### 8621ffcb A table, an API or an enum that gains a long row is widened up to what stands beside it, not over it

2026-12-12

It is drawn as wide as its rows read whole, and since it stopped at its frame's side (G26) the one thing it could still run over was the shape next to it: the script was told the two now overlap, and to place one of them again, which costs a run and moves a shape nobody meant to move. It stops a gap short of what stands beside it, as it does of its frame's edge, and its longest row gives way as it does there. Moving the neighbour was the other way, and is what a person's typing does down a board; a script says where things go, so it moves nothing it wasn't told to.

Gap: G26

### ad4b7b90 canvas draw says the words of an endpoint's or a column's line that nothing reads, once, and a table's rule among its lines is no column

2026-12-12

A room wrote `→ id, student_visible_at` and `→ run id` and a trial made for exactly that question answered `created` with nothing said: a response is one word, the rest of the line is kept after the path, and neither the dry run nor the draw told it. A line such as `unique (a, b)` or `primary key (a)` was drawn as a column named `unique`.

A value writer may now say what its text leaves unread (`DrawValueWriting.notes`); the sentences are warnings on the statement's line, said only when the statement changed the shape, so a script run again says nothing and agents don't learn to skip them. The endpoints writer says them from the same scan the editor draws plain, naming the line by its method and path and the quoted form when words follow a response; the columns writer says a column's unread words (a SQL `references` among them), and a table's rule, which it no longer draws as a column. A table has nowhere to keep such a rule (Paste SQL maps a single-column UNIQUE and PRIMARY KEY onto the column's flags and drops CHECK and a UNIQUE of several columns), so it is warned as not read. Turned down: reading the rest of the line as the response, which would make `(staff only)` a type name and undo the quoted form's decision.

Gap: G35

### 166746c2 A column or value written ahead of every one a table holds that the statement names goes before the first of them, not last, and a key's line over a deleted row says what to do

2026-12-12

A room restated a table to put a new `id` first and it landed last, and its second try, deleting job_id and writing it again, was refused with a hint about an edge the script doesn't have. A new name written before every held name the statement writes had nowhere to go but the end (a decision the unit test stated as "written before every column it has: last"). It now goes before the first held one the statement writes after it, and a statement of several new ones keeps their order there; an enum's values the same. Held columns keep their places whatever order a statement names them in: an agent that restates two columns to change a type would otherwise move them, and Paste SQL would reorder a table. The key's refusal now says "leave the delete out, or the key on this line".

What's still open is the delete-then-write in one script (it needs what a row's delete does to its arrows' references).

Gap: G21

### cc8f8229 canvas draw says a row's unread words once, not again each time the table or API gains a line, and says what to write for them; `constraint c check(…)` is no column

2026-12-12

An agent in a long talk restates a table or an API whole with a line more each time. The warnings were held back only where the statement changed nothing, so every such restatement said every unread word over again, and so did one that only moved or resized the shape: what teaches an agent to skip them. A writer's `notes` is now given what the shape holds, so the words a row holds already aren't said again, and a value the statement leaves as it is says none. A table's rule is kept nowhere, so it is still said whenever the statement changes the columns.

And they say what to write. `→ 200 User, 404 NotFound` was told to quote "User, 404 NotFound"; a line has one response and a JSON item takes more. A line with no method or path, a word where a response's arrow goes, `on delete cascade` after a key, and a rule a column's own line can say (pk, unique, a key) each say it. A line with no method was named by nothing (`endpoints: : "…"`).

A bracket with no space before it hid a named rule: `constraint c check(a > 0)`, as SQL is usually written, was drawn as a column `constraint` of type `c`, where `check(a > 0)` alone and `constraint c check (a)` were told; and a column called constraint (`constraint text unique`) was taken for one. A rule is read from the words with its brackets apart, and only with one.

Gap: G35

### b52d91c5 Join: rows (G35, G21 but for a row deleted and written again)

2026-12-12

### f0aaa3dc A document's new table holds the columns the document writes, and a comma an SQL line ends with is no part of a type

2026-12-12

`canvas apply` makes every shape first and writes what it holds after, so a table's columns were joined onto the `id uuid pk` a new table starts with: a join table of two keys came out with a third column nobody wrote, a row taller than `canvas measure` had said. What the run before made and nothing has written yet is now joined as a script's new shape is, over nothing. A script's `columns:` copied out of SQL kept each line's comma in its type (`text,`), which no reader would take for a mistake of theirs; a script's line drops it. A person's typed line is left alone: there a word nothing reads stays as typed.

Both were found by the one who tried to break the rows group (G35, G21) and are older than it.

### 89663654 A run says in one warning the arrows that run over a shape that isn't their end, and bends nothing

2026-12-12

The rooms drew lines through cards and tables, the answer said nothing and `:invalid, :warned` counted 0, and two cartographers twice reported the lines clear when they weren't: the manual says only a picture shows a crossing. The owner asked for references where lines read badly, not for bends, so this only says it: G3's routing is not built, and nor is a query word (a query never reads where shapes are).

Arrows gives the points along an arrow's visible body (`ArrowGeometry.bodyPoints`) through Connections' `connects(line:)` and `registry.connectionLine`, and PortEdgesPlugin hands it to Draw's `drawEdges(line:)` (`DrawLinePoints`). `LinesOverShapes` (DrawLines.swift) is the one test of whether a line runs over a shape: not an end, a container of one, or a shape overlapping one; `over(from:to:)` asks it of an edge not drawn yet, for the rule that sends long edges through a reference. The warning names the arrows the run drew or changed, and any other that now runs over a shape the run made, moved or resized; at most five, then a count. A real run asks of the committed board, since keys that share a row are fanned only once committed; a dry run asks of the transaction. `canvas apply` asks nothing: the digest's layout is its own.

Gap: G9

### a890e707 The warning of arrows over shapes hears an end moved, says nothing of a line the run had nothing to do with, and names a reference by its shape

2026-12-12

Six recorded rooms drawn again showed three things wrong with it. A run that moved an arrow's end brought its line over a shape and said nothing, as only shapes the run touched were asked about: agent-forge moved "runs" to clear two keys, both still ran over tables, and the answer was silent, which is the gap itself. A table given a column under a line that already crossed it said the line again at every run, which teaches an agent to skip the warning. And half of what it said was "reference at 1577,1725 over reference at 1183,1921", which no script can write or find.

So a run keeps what its statements placed apart from what only grew or was pushed. It says every shape under an arrow it drew, or one with an end it placed, and every arrow over a shape it placed, so one that tries to clear a line hears whether it did; of the rest only what the line was not over before the run, from the board before it, read only once such an arrow is found. Saying only what is new was turned down: a shape moved and still under the line would be silent.

An arrow through a reference is named as the edge is written, and a reference under a line as `the reference to "tasks"`. The hint said `via: reference`, which a drawn edge refuses: it says to delete the edge first. At most five shapes are named for an arrow, as a long line on a dense board runs over dozens.

On 4,000 notes and 400 arrows the check adds about 20 ms of processor time to a run of 55 that moves a shape, 5 to one that moves none.

Gap: G9

### da4c6121 A shape a run renames is said in its warnings by its new title

2026-12-12

What a run says of the board it leaves named a shape from the titles it found at the start: `sticky-note "B" title: "B2"` beside an arrow over it answered `over "B"`, a name nothing has any more, so the script that goes to move it is refused. Both the warning of arrows over shapes and the issues a run brings to others go by the one function, so it is fixed there.

Gap: G9

### 5ec84bb5 Join: crossings (G9)

2026-12-12

### 59538eea The test of what's said of an overlap gives the API a width of its own, now that its rows alone stop short of a neighbour

2026-12-12

Gap: G26

### 82677947 What draw says of a reference names the arrow it stands at the end of, and two that overlap say which shapes to move apart

2026-12-12

A room with two APIs that both read "tasks" got back "the reference to "tasks" and
the reference to "tasks" overlap ... say overlap: allow": two names that are one name,
and a hint an edge refuses. The agent tried it, was refused again, and gave up on
references for that board.

A reference has no title, so it is named by what it stands for and the arrow at it:
`the reference to "tasks" from "Submit"."POST /a"`, by the shape alone where its arrows
leave several rows, and by what it stands for alone where several shapes share it, since
then no one of them is its name. Every message and row goes through the one function
(`standInSaid`), of references the run makes and of those on the board, and one whose
shape is gone says the name it kept instead of a place. The arrows are found by an index
the edges fill, because the solver is handed a name for every free box, and the board's
are read only once a message needs them.

The solver still knows nothing of references: its error carries which boxes it is about,
and Draw, which knows what an edge may say, writes the hint: another side, or, for two
beside two shapes, those two moved apart. Numbering them ("the second reference to
"tasks"") was turned down: nothing on the board has that number.

Gap: G17

### c36e5536 Deleting a row takes the reference its arrow was the last into, and deleting a shape says how many references it leaves standing for nothing

2026-12-12

`delete "C"."GET /old"` took the endpoint and its arrow and left the pill on the board
with nothing on it. A reference has no title, so nothing in a script could take it: one
room wrote a loop of 45 calls that drew an arrow to each leftover and deleted the arrow.
The manual said all along that a reference goes with its last arrow, and `delete edge`
and `delete "X"` did so; the row's arrows went at the commit, where nobody asked.

Now the arrows at the row are read as the delete is resolved, so the reference goes with
them as any other delete's does: in the dry run, refused when locked, said on a row. An
arrow on another board that reached the row through a reference there takes that one
along in the same step. By hand nothing changes: a person who deletes a row may be about
to draw its arrow from another.

`delete "orders"` is the other way round: the references that stood for orders, on this
board and others, stay dashed with their arrows, since orders may be drawn again, but the
agent was told nothing of them. One warning now counts them, names what they stood for
and gives the query that finds them. `:dangling` was the obvious word and finds none of
them, so the query is the one that does: a reference with no edge to what it stands for.
And since a delete refused a reference's id ("name it by the shape it stands for"), it
takes one whose shape is gone, there being nothing else to name it by.

Gap: G20

### a1815479 An edge written again with a place moves the reference it goes through there

2026-12-12

A placement on an edge counted only when the edge made its reference. On one already
drawn it was dropped and the answer was `unchanged`, with no word of why, and a script
can't name a reference any other way, so two rooms deleted and redrew their edges to move
a pill, over and over, each time they moved the card it stood beside.

Now it is restated as a shape with placements is: moved, pushed and said as one, refused
when locked, and left alone by an edge that says nothing of where. It is found by what
tells the edge from the pair's others, so `GET /a`'s is moved and not `GET /b`'s, and
whether or not the edge says `via:` again. One that other arrows run into moves for all of
them and a warning names them: refusing that was turned down, since the agent would then
have no way to move the ones it shares on purpose. An edge with `share:` still takes
whichever reference is there, so its place is no claim on it.

Moving a card still leaves its references where they are: a person may have put them
there, and nothing on a reference says who did.

Gap: G15

### a627e523 Join: references, the first three (G17, G20, G15)

2026-12-12

### 1efa19c6 The manual shows what the rooms missed: an API with no server and endpoint fields in its brackets, a column's plain arrow, an enum after its table, the offset line, and the query for tables nothing writes

2026-12-12

Rooms drew endpoints as notes (tideline), left fields in prose (agent-forge, moving-day), arrowed tables instead of columns (homeroom), put enums first (tideline) and never asked which tables no endpoint fills (homeroom). The tool already did all of it; the pages hid it. Each fix swaps words for an example that runs, and the pages are no longer than they were (kinds.md two words longer, generated): SKILL.md's api example has no server, a field list and a plain-word response, and a writes edge; engineering.md's keys show channel: none between columns, the enum example writes the table first, and "tables no endpoint writes to" replaces the table count. kinds.md's row edges now say `none`, through the generator in KindPagesTests. G22: the origin offset line is written in SKILL.md. Cut to pay for it: the paste-SQL paragraph and some of the endpoint paragraph. The rest of the branch's manual was read against a build and left as it is.

Gap: G1, G22, G27, G28, G31, G38

### 9555b0b9 The manual's sentences about an API's lines and bodies say which pattern is whose

2026-12-12

Gap: G1, G27

### b6855729 Join: the manual (G1, G22, G27, G28, G31, G38)

2026-12-12

### 505f6c86 The references beside a shape stand in a column in the order of its rows, so no arrow runs over another's reference, and they stay in its frame where they fit

2026-12-12

An endpoint that reads three tables through references was the commonest thing the rooms drew with `via:`, and it came out worst. Each reference was put where its own line was clean as if it were alone, then pushed past the one before, so the third landed on the second's arrow, its `reads` over a name (G5). An API in a frame had them strewn outside it, one arrow across another's reference, with nothing said (G10). Agents answered by writing a side and a gap for every reference by hand, one at a time, off pictures.

Now they are placed together, once the run's shapes are: a column on the side the shapes they stand for are on (one on each side where they are on both), in the order of the rows, each as near level with its own as the rest leave it. Lines in one order at both ends can't cross, which is why a column and not a better search for each. The ones an earlier run left are members that stay put, so three edges in three runs read as they do in one. Reach grows with what has to be read: a label's words on one line, all the labels of a row that reaches several, the climb of a tall column. A table that several rows share goes on the side where its arrows cross the fewest others; moving-day's API, four rows onto three tables, was unreadable with them all on one side.

In a frame they go in it where they fit, else wholly outside, said once for the shape with the size that holds them. It isn't grown for them: the size of a frame is the script's. One alone, and a key's, land as they did, and one whose edge says where it goes stays there with the others clear of it.

Arrows met the references badly too. A level arrow into a pill could come in over its top through the one above; a pill now gives its four sides and is met at the near one. Three keys into one ended beside its round end, touching nothing; they keep to the flat of it. An endpoint's read and write of one table through a reference other rows share lay on each other; each now leaves the row on its own, its label after the other's.

The re-landing of a pill covered later in a run is gone with what it repaired: nothing is placed after them.

Gap: G5, G10

### 3f15b9bc Join: the column of references (G5, G10)

2026-12-12

### a88b51e4 A shape's first reference starts its column, so edges drawn a run each read as edges drawn in one run do

2026-12-13

An agent often draws an API's edges one script at a time. The first reference, being alone, went below the shape by the old rule for one by itself; the next ones made a column beside it, and the first one's arrow swooped down through theirs. Eight endpoints drawn in eight runs showed it, and the manual and the change that brought the columns both say the runs read as one.

One alone is now a column of one: beside its row, where the next joins it. One with no room beside the shape in its frame still goes below it there, and a key's goes level with its row as it did.

The test of three edges in three runs asked only that nothing overlapped; it, and one of eight in three orders, now ask for a column a side at most.

Gap: G5

### c074fa34 Where neither side of a shape has room for a column, the references below it keep out from under each other's arrows

2026-12-13

Three APIs side by side leave the middle one no room for a column, and its references go below it one by one. An arrow leaves its row level before it turns down, and the spot was judged by a straight line: the third's ran over the edge of the first's reference, with nothing said. The other references of the shape are now kept clear by the sideways gap shapes keep, so each goes where its curve has room too.

Gap: G5

### c92bd125 The warning of references outside their frame says what puts them in it, which its advice didn't

2026-12-13

It said to write the frame's larger size above the edges. By then the edges are drawn, and no run moves a reference unasked: done as told, the frame grew, the references stayed outside and the answer was `unchanged`. It now says to delete the edges and draw them again with the size, and the test does just that on the board the warning came from.

It also said a half empty frame "has no room for them"; it's beside the shape that there is none, and it says so.

Gap: G10

### 796b0b9a Merge commit 'c92bd125' into join

2026-12-13

### 55d692a9 A column or value deleted on one line and written again on a later one is a new row where the script writes it, with its one key, not refused or lost

2026-12-12

An agent that wants a column elsewhere deletes it and writes the table again with it. The delete was applied after the shapes, so the restated row (joined onto the held one by id) was taken out again: answered updated, the column gone; with a key on the line it was refused with a hint about an edge the script doesn't have. A script is read line by line, so what a later line writes is there when it's done. A value's writer is now handed the shape without the rows earlier lines delete, so the row is new, a key binds to it, and the commit takes only the old row and its key out. A delete after the line that writes it stays refused.

Gap: G21

### 846f4e96 An endpoint written ahead of held ones goes before the first of them, as a column and an enum value do

2026-12-12

A new column or value written first already went before the first held one it writes after it; an endpoint written ahead of two held ones still landed under them, last in its group. APIGroups.place takes the same rule (Rows.after) within the group: after the endpoint written before it, else before the first held one written after it, else at the end of the group.

Gap: G21

### f4a2e064 A shape placed below a table that loses rows in the same script is placed by the table's height after, not before

2026-12-13

A note below a table the script only deletes rows of (no statement writes the table) landed 88 under it, not 40: its frame was read from the board with the rows still in it, though the run's own layout already leaves them out. The shapes the run only deletes rows of are laid out without them and put among the resized frames, which the obstacles and a placement's target read; a run that restates the table as well already got it right.

Gap: E3

### a2f7c434 A row deleted on an earlier line and written again as JSON with the id a query gave it is a new row, not one lost

2026-12-13

An agent reads a table with `canvas query`, deletes a column and writes it back from what
it read, its `"id"` and all. The run takes deleted rows out after the shapes are written, by
their ids, so it took the new row too: the answer said `updated` and the column was gone,
or an edge to it was refused as deleted on line 1. Columns, enum values and endpoints alike.

Draw makes such an id a new one before the value joins what the shape holds, wherever in
the value it stands, so no grammar needs to know of it. Keeping the old id instead would
keep the keys and references at the row too, which is an edit and not a delete.

Gap: G21

### 74f690d0 Deleting a row takes the arrow that reached it through a reference, a key written again goes through one again, and an arrow that has to stay is said

2026-12-13

`delete "jobs".id` with a key into it through a reference deleted the reference and left its
arrow on the board with a loose end, and said nothing of it. Retiring a reference with its
last arrow (c36e5536) deletes it before the rows, and the arrow at a row is found through the
reference. The references a run empties now go after its rows.

A key written again on a `columns:` line has no word for how it is drawn, so one that went
through a reference came back straight, where the gap asks for one reference. The delete
remembers the kind of reference the arrow of each row went through, and the key the value
implies between the same two goes through one too; an `edge` line still says for itself.

A run on another board cannot change the board the window shows, so a key there stays with
no row when the row it names is deleted. The run says how many, rather than nothing. Taking
them would be a change to what a step may write, which is not this gap.

Gap: G21

### 7ee876d0 Join: a row deleted and written again in one script, endpoints in the order written, places by the height after (G21, E3)

2026-12-13

The re-landing pass that went with landing a reference when its edge is read is gone, as the references group left it; what this
group adds there, the frames of shapes that only lose rows, stays.

### 4470c603 A path header written over endpoints an API has takes in those it covers, where it stood empty at the end

2026-12-13

Found by the one who tried to break G21: an agent that groups what's there writes the header and the endpoints again, `/orders` and
then `GET /orders/{id}`, as the manual says (each goes under the longest header it starts with). The endpoints were held already, so
they stayed where they were, and the new header came last with nothing under it. A new header now takes the endpoints it covers
that no header as long does, the same rows with the same full paths, and goes among the headers where a column goes among its
table's: after the one written before it, else before the first held one written after it, else after the group they came from.

### a2ddc231 A reference drawn in the run that deletes rows over its own is placed by the rows left, as it is a run later

2026-12-13

The references beside a shape were placed by the rows on the board, or as the run writes them, with the ones it deletes still in, so
one drawn in the same script as a delete stood a row or more too low. The two groups that met here had each half: which rows a run
takes (G21) and where a row's reference goes (G5).

### b3566e74 An ambiguous edge's hint leaves out what the statement already says

2026-12-13

A reader of the joined fixes wrote `channel: none` between two arrows that each have a channel, and was told to write `channel:` to say
which is meant: what they had just done. The hint now names only keys the statement doesn't hold, and with none left says to delete what
is there first, as it does for any edge that says which it is.

Gap: G33

### f8ccd87b The hint to quote a response of several words keeps its status

2026-12-13

`POST /g → 201 Order Item` was answered with `→ "Order Item"`: pasted as it says, the line loses its 201. A hint is something to paste,
so it holds all the line already had right.

Gap: G35

### 17d63bd8 A title plate as wide as one gets cuts its words there, with an ellipsis

2026-12-13

Zoomed out, a plate stops at 200 points however much board is free past it, but its words were cut only where a neighbour left less room
than that: a title longer than 200 ran out of its own plate onto the dots. It is cut wherever the plate ends before the words do.

Gap: G11

### 9357fe3d Arrows from several rows into one shape each come in at a place of their own down its side, in the order they leave and about a row apart

2026-12-13

The owner sent a picture of one API whose five arrows into a table ended on top of each other, and every board of the six rooms has it somewhere: lines drawn well apart ran into one point, so from halfway on they read as one thick line and nobody could say which head was whose (homeroom's messages took four, flags three).

An unmarked end that comes from a row, at a shape met whole, now has a place there: as near level with its row as the side reaches, at the rows the shape draws, clear of those another line ends at, or where it draws too few, down its side. It's one rule for every shape with a side tall enough (a table, an API, a note, a frame, an expanded reference), and lines from several shapes into one side are placed together, so the far shape works it out, and one that isn't written as lines has a part of the bundles' answer for that alone. Nothing is stored: the places follow a drag, a resize or a new row. Anchors written to the arrows were turned down, since they'd be stale at the next change.

Places alone had lines cross on their way in, a row with two pills turning later than its neighbors: those from one shape now turn together, past the farthest of their pills, and of those that come back to the side they left by, each goes round the ones inside it.

The fan of angles into one point (E8) is kept only for a side too short for a place each (a pill, a folded table). Marked ends, ends at a row, arrows between two wholes and an end a person aimed are as they were. Spacing (Geometry) is the pure half, which a column of references could use too.

Gap: A2

### 483639ed An arrow into an expanded reference ends at its card's side, its head off the card

2026-12-13

The rows a mirror lends were where it draws them, 10 inside the card, so an arrow that came in at one ran over the card's border and its head was lost there (seen where a room's endpoints write to a table through references, set expanded). The rows are lent as wide as the card now, and the entries beside them are at its sides: everything that reads them (a connection's end, the row lit under the pointer, its dots) is better at the card's edge than inside it, so there's one rule and none for arrows alone. Their heights are still where the rows are drawn.

Several into a card with fewer rows than lines come in down its side, which starts under the pill across its top edge: the frame's own top is the pill's, beside which a head pointed at nothing.

Gap: A2

### cc6685a5 A shape moved across an API takes its lines to their places there, as a board opened there has them

2026-12-13

A note under an API, its lines come in from above and so with no place of their own, was not read again as it was dragged beside it: its arrows ended in one spot until the API or an arrow changed, or the board was opened again. It's the same for a note between two APIs taken to one side of both. A shape more than one line ends at is kept to be worked out again as it moves, wherever they come in now.

A row's side had the same hole, from before there were landings: a line alone at its side didn't say where it went, so the note it went to, dragged across to where that row's other lines go, left its line on theirs, their pills in one place. What every line of a row's shape goes to is read now, and one shape with one line still reads nothing.

Found by comparing 400 random moves and undos with the same board opened afresh, which come out alike now.

Gap: A2

### d9f9b2d5 Arrows that come back round to a shape turn out past its side, so none runs down the others' heads

2026-12-13

With a place each, four arrows from an API into a table below or above it whose edge stands out past the API's by about as far as their pills reach all came down one strip beside the table, each through the heads of those above it: in 75 of 1,100 places tried around an API, lines crossed there, and it read worse than the one spot it replaced. They turned where their pills ended, however far out the table's side was. They turn out past that side now, the same step further for each they go round, and in the same 1,100 places none crosses. Where the pills reach further already, as over a table narrower than its API, nothing moves.

Gap: A2

### d8475647 Lines that share both ends, or come back round to one shape, keep clear of each other and of the shapes

2026-12-13

Two flaws the rooms' boards showed once the arrows into one shape had places of their own.

A service that calls another and is called back drew two lines between the same two rows. With the APIs stacked, the inner one bowed in toward their edges and its pill sat on the cards; side by side, a head came in exactly where the other line left, because the row ordered the two by which was drawn first while the lines bowed by their slots; and a pair that ran steeply put one label on the other. So the first of them now runs as one alone does and the rest bow out from it, the row orders them as they bow (the one rule, used for the places down a far shape's side too, where it had a second one of its own), the ends move as a line that comes back does however its chord leans, and labels step along a steep line until they clear.

Several rows' lines that come back round to a table under their API leaned in from where they turned, so one whose row was far from the next's cut across the lines it goes round. They now come in level from as far out as they turn, and the gap before a head is taken off that straight run, which the curve lost before and so met it at a kink.

Counted by moving one shape to about 1,220 places round an API: a call and its callback crossed at 202 of them and had a head on the other's end at 605, and two rows' reads and writes crossed at 23; neither does anywhere now, nor do eight lines from four rows. Rows far apart still cross at 12 places, far to the right and below, where a narrow label turns its line earlier than a wide one beside it. The six rooms' boards are as they were.

Rejected: bowing both lines from the middle and moving the shapes' labels off the cards (the line still ran along the edge); letting a nest step by the rows it goes round: ten rows would turn a line 120 further out, for a fault that squaring the run in removes.

### a9cab298 `via: none` draws an edge straight, however far apart its ends are

2026-12-13

An edge is about to go through a reference by itself when its two ends stand
far apart (the next commit), and whoever writes it may know better: a line
across the board is the point, or the two are about to be moved together. So
there has to be a word for "straight", and it's the one the language has for
"none of these" already, as `channel: none` says no channel. Not `straight`,
which would be a second way to say nothing goes there.

It names no kind, so everything that asks which kind an edge goes through
(the board a run draws on, a measure's references, the refusal of an edge
drawn another way) reads `viaKind`, which has none for it. Between two boards
no line can be straight, and it's refused as any such edge that can't be
drawn, with what to leave out. One that's drawn through a reference already
stays so: how an edge is drawn is never changed by a run that finds it.

Gap: F1

### 8157b1ad An edge whose ends are more than 1,000 apart goes through a reference, beside its start

2026-12-13

"We should use refs more. A little more. There are some long arrows": homeroom had 13 arrows over 1,000 long, tideline five, the
longest 4,552, each a line across the board that says neither where it goes nor where it came from by the time you reach its end. An
agent could write `via: reference` for each, and didn't.

Decided in `Drawing.goesThroughStandIn`, the one place, box to box. How far is known only once the run's shapes are placed, so it is
asked again then, of the edges that don't say and aren't drawn, before the pills are landed: no tile moves for a reference. The end is
stood for, and the start's other far edges to it share the one reference (three rows that read one table were three references).
What nothing can stand for is drawn straight, and nothing is said but by the rows. `put`, `canvas apply` and a measure come out as they
did, and an edge drawn already stays as it is, however far its end goes later.

A reference the run puts there itself is also kept off the run's other straight lines, a place above or below its row where that is
what it takes, and one outside its frame is not warned of: nobody asked for it.

Homeroom now has no arrow over 1,000 (the longest 988), tideline none over 606.

Gap: F1

### be6f4eb3 An edge more than 300 long whose line would run over a shape goes through a reference, where one is clear

2026-12-13

An arrow isn't routed round what lies between its ends, so a long one over a table hides rows and is warned of, and the agent's answer
was seldom the one the warning offers (`via: reference`). Agent-forge-2 kept the worst of it: a knot of keys into `agents`, 420 to 570
long, over `goals` and `repos`.

Asked in `goesThroughStandIn` too, of the arrow as it would be drawn, so nothing else decides. It is only done where it is better: where
the reference would be on something or under a line, or its own line would run over something, the edge goes back to its line and is
warned of as before (`landPills(clearing:)`). A key whose reference has no room beside its row reads worse than the line it replaced.

300 because it is the lowest floor tried (600, 450, 300) at which none of the six rooms has anything worse than before. 450 leaves
agent-forge-2's knot; at 300 moving-day and homeroom are as at 450, and no board has most of its arrows in references. Runs that warn of
a line over a shape: agent-forge 7 to 2, homeroom 3 to 1, tideline 3 to 1, agent-forge-2 3 to 2 (all with the next commit in),
moving-day still 7 of 77.

`share: true` takes the nearest reference for the end, not the board's first: with more of them about, the first was as often beside
another table, and moving-day's PATCH ran up the board to one.

A reference drawn so can be where a later script puts something, which the next commit answers: until then agent-forge-2's C16, and the
skill's "Risks" example, are refused `unordered`.

Gap: F1

### df116182 A reference in the way of a later script gives way where the script would be refused for it

2026-12-13

Nobody wrote where most references are, and an agent can't see what its script clashes with, so being refused `unordered` over one was
a refusal it could do little about: agent-forge-2's C16 put an enum type where the reference to `agents` stood, and lost its whole run
of fifteen tables. The more references draw adds, the more scripts meet one.

A script that is refused is placed again with the board's references out of the way, and each that something then lands on is landed
again in its column, beside its own shape, and says `moved`. Only then: where the shape is pushed past one, as it always was, the
reference stays. One the script names, or one it may not change, stays in the way, and a script refused still says what it first did.

The board doesn't record who put a reference there, so one a person or a `via: reference` put gives way too, where the alternative is
no run at all.

Gap: F1

### cbdf0878 A shape a script moves takes along the references only its own arrows go to

2026-12-13

A reference is beside its shape or it says nothing: moving-day-2's C8 moved `crews`, left its reference to `workers` 850 above it, and
C15 was warned of a line back to it over `jobs`, `bookkeeping` and `job_assignments`. With references drawn unasked, an agent doesn't
know there is anything to bring.

It goes as far as its shape went where the board has room there, else it is landed again beside it, and its row says `moved`. It is out
of the script's way while the shapes are placed, so a shape is never pushed past its own reference, unless its shape comes to rest
where it was: then it stays, in the way of the script's others, and a script drawn again changes nothing. A container takes the ones
beside what it holds. A reference that another shape's arrow goes into stays where both find it, and what a person drags by hand is as
it was.

Moving-day-2's run has two warnings more of a line over a reference (C10 and C11 put a table across one that came along) and no longer
the line across three tables.

Gap: F1

### cb8c7613 A reference draw adds for a far end stands in the column of the side its edge names, one column a side, and under none of the run's lines

2026-12-13

Drawn as an agent would, three things were worse than the same edges with `via: reference`:
- `from: right` on three far edges of an API put their references in a row going out, each arrow over the reference before it, and warned of
  it. A side named is now the column's side, as the layout has it for `via:`. Above and below are landed one by one, as before.
- An API with far tables on both sides, its near tables' lines taking the right one, had two columns on the left at two distances, the
  arrows of one over the other's. The second now joins the first.
- A key's reference is landed alone, level with its row, and that knew nothing of lines: between a table and its neighbor it lay on the keys
  that join them. It goes to the next clean place under no line now, and only where there is none under one. A hundred tables with two
  keys each: 16 arrows over something before, 5 now; three hundred: 28, 5.

The run's straight lines are worked out once for all its references, not again for each.

Gap: F1

### 0dad7a87 An edge that writes `bend:` is the line it says, however far its ends are apart

2026-12-13

`edge "A" -> "B" bend: 300` with B 1,500 away went through a reference 120 from A, and the bend meant for the long line became a loop round
the note. A bend says how the line runs, so the edge has said which way it goes, as `via: none` does. It is also what the warning of a
line over a shape tells an agent to write.

Draw knows no property of an arrow's: the connector names the ones that shape its line (`connects(lineKeys:)`, `DrawLinePoints.shapedBy`),
beside the line itself.

Gap: F1

### 0e61a626 A shape a script deletes takes the arrows that reach it through references on its board too, with the references that leaves empty, as it takes lines

2026-12-13

In the rooms, agents deleted whole tables and drew them again, eight or more times in one room. An edge to a far shape is now drawn
through a reference draw puts there by itself, so deleting the shape left those references behind, dashed and standing for nothing, each
with its arrow: a cleanup nobody had when the same edge was a line, to be found by a query and deleted by id.

Deleting a shape has always taken its arrows. The arrow into a reference on the same board is that arrow, however it was drawn, so it
goes, and the reference with it once no arrow is on it, which is what `delete edge` and a row's delete did already.

What stays is what is not the script's to take: a reference on another board, with its arrows, where another board's reader would find
them gone, and one nobody drew an arrow into, which somebody put there to point. One warning counts those and gives the query that finds
them, as before. Deleting by hand is unchanged.

Gap: F1

### 49bef300 The digest manual no longer tells of a warning the app doesn't give

2026-12-13

A draw counts the shapes it put outside the window (`outOfView`) where it once warned of them, and `canvas apply`, which is what a
digest draws with, says neither, so the line that told a reader to ignore the warning told them of nothing.

### f4d7868b A run asks what its lines run over without working the whole board out again

2026-12-13

A review of these fixes found two edges on a board of 3,300 notes and 6,000 arrows taking seconds on a busy machine, where the same run
had taken a tenth of one: the window can't draw while a run is worked out, so a person would have felt an agent joining two shapes.

Three things were worked out for the whole board and needn't be. Every arrow was asked for its box, to be filed among what a line may run
over, though a line is no obstacle and an arrow's shape is the costliest of any. Every shape was laid out again over the board as the run
leaves it, though all but the run's own stand as the editor has them. And the board was read again for each reference landed, twice, where
once does for all of them.

Two edges 340 apart there cost 0.13 s of the app's time now, 0.49 before and 0.03 before lines were asked anything; a hundred, 0.69, 2.6
and 0.07. What is left is landing the references, which a run that wrote `via: reference` always paid. The benchmark has a line for it,
and measures the thread's own time for both of its draws, as the other budgets do.

Gap: F1

### fe052266 One shape's arrows to one far shape go into one reference, whatever sends them through it

2026-12-13

Five endpoints that write one table through `via: reference` made five
references to it, unless each line but the first said `share: true`. The
agents in the rooms all learned to write that; the one that missed it had a
column of pills that said one thing. And `share: true` took the nearest
reference on the board, so in moving-day a PATCH of the Dispatch API ran up
to the pill beside another table's key while the API's own for `workers`
stood right of it.

Far edges and edges with an `is:` shared already (`hostStandIn`); it's one
rule now, in one run or over several, for an arrow the same way. An edge
keeps a reference of its own where it says so: `share: none` (new), a
placement, or a side the shared one isn't on. `share: true` is for another
shape's, and takes the shape's own first. A program's run (`canvas apply`,
a digest) says itself what goes into what, and comes out as before.

Turned down: a `share: true` by default across shapes, which would draw
long lines over the board to whichever pill came first.

Gap: F2

### 404d3ed6 An edge says how the reference it goes through looks: look: mirror draws the far shape again under it, at scale:

2026-12-13

A pill says a table's name and a script that wants its columns beside the
endpoints that read them had no words for it: `look:` and `scale:` on an
edge were `unknown_attribute`, and a reference an edge made can't be
restated, having no name of its own. The only way was a second reference
with a query for one id, and the arrow drawn to that.

They're the reference's, as `share:` and a placement are, so an edge that
writes one goes through a reference with no `via:` said. The row of one
drawn as a card says `look`, and its `at` is the whole card's, which is
what the next line's `right of` has to clear. An edge drawn already
changes the reference it goes through: in its place where the card has
room there, else landed again in its column.

Draw still knows no kind: a stand-in's kind says which properties are its
look's and how it takes it, told how large the run leaves what it stands
for. The board can't say that itself, since a mirror is laid out from an
original that may be drawn by the same script.

Gap: F2

### 0047bdc9 A reference two arrows or more go into is drawn whole where there's room: each arrow has its own place on it, and the rows they read stand beside the shape they come from

2026-12-13

Five arrows from one API into one table ended on a pill a little larger than
an arrowhead, in a heap. The owner sent a picture of that and asked for "the
expanded reference form to declutter". A card for each arrow was tried on the
rooms' boards and is far too much: twelve round one API. One for each shape
that several arrows go into, and a pill for each lone arrow, reads clearly
better, so the count decides: two arrows make a card, in one run or when a
later one brings the second. `look: pill` keeps a pill, and a pill that two
ran into already is left as somebody has it. A program's run says what it
wants of each itself, so nothing changes there.

A card is up to 480 by 360 where a pill is 40 tall, so it's worth its room only
where there is some. One nobody asked for is a pill again, the one the fewest
arrows go into first, where its column is blocked or its frame can't hold it,
and where the edge's own words place it and it would be refused or pushed: no
script that went in before is refused or warned of for a card.

In a column with a card the one most arrows go into is level with its rows and
the rest go over and under it: the old rule moves pills as one run about the
middle of what each asks, which with one 300 tall bends every line. The side
is the one the lines cross least, the shape's own calls now counted: they loop
out on one side, over every line that leaves there.

Of the six rooms' boards this changes one: moving-day's assignment_workers,
four arrows, is a card. Its job_assignments has four too and stays a pill,
since the agent placed it and a note is where the card would be.

Gap: F2

### d159c207 Three arrows from one shape's rows to another go through its card beside the first, however near: they are told apart there, not in a bundle over the board

2026-12-13

The owner's board had five arrows from one API to a table a short way off: no
line too long for the rule that sends an arrow through a reference, and still a
heap at the table's corner, with the API's own calls through it. It is how many
there are that makes the two not really connectable, not how far, so that is the
next reason in goesThroughStandIn, the one function that decides.

Three, found by eye on the rooms' boards at 2, 3 and 4. At 2 moving-day-2 gets a
card of a table its two lines reach cleanly, and its two pills are pushed up to
make room. At 4 homeroom's Messaging API keeps three lines to messages woven
through those to flags. At 3 that board alone changes, and reads better.

The third may come in a later run, so the two lines drawn before go through the
card with it, and their rows say so (reconnected). One somebody bent or aimed
stays, and lines that were three before the run were left so. Not quite "however
near": a shape level beside the rows already is where the card would stand, and
a copy of it on the other side said nothing (an API of sixty endpoints keeps its
lines to payments and refunds and gets a card of orders). With no room for a
card they stay lines too, as a name beside a shape that is near is no clearer.

A lone pill whose only clear side is the one the card is to take now shares the
column: homeroom's schools went under the lines to flags for it. The card has
Sync API's line behind its corner there, which is what is left to mend.

Four tests of how straight lines run say via: none, as they mean lines.

Gap: F2

### 42d7b0e9 A pill that is to be a card lands in its shape's column where its place hasn't the room, and one that stays a pill stays where it was

2026-12-13

Drawing a second arrow into a board's pill makes a card of it, and four ways of
that went wrong once there was no room for the card right there. A pill folded
back went to its old place even when the run had just put a shape on it: in
agent-forge-2 the goal_status enum covered the agents pill, and its key went
back to a line over three tables, where the build before was clear. One that
went along with the API a script moved became a card at the pill's spot, over
the note beside it. One with no room anywhere moved all the same, a few points.
And a shape pushed past the pill was said to be out of its way when the pill
then left to be a card elsewhere, so the same script again moved that shape.

A stand-in of the board now keeps where it stands or goes to, and the shape it
is beside, for the whole run (ShapeItem.stood). Shown as it is now it goes back
there, shown another way it lands beside its shape like any. A pill a shape was
pushed past stays a pill where its card has no room there and nobody asked for
one: solving the shapes again without it would be a second landing for the
sake of a look nobody wrote.

agent-forge-2, moving-day-2 and tideline end as they did before cards again.

Gap: F2

### 93c0903c A line the run says is to be one, or that is drawn beside a card, isn't gathered into the card, and an arrow gathered has one row

2026-12-13

Three arrows near go through a card, and take the board's lines between the same
two with them. They took too many. A line restated with via: none in the run
that drew the third went into the card anyway, against the words on it; one
drawn straight beside a card, as a script may, was pulled in by the next run
that drew anything there. And a line the run restated for its words, gathered as
well, had two rows: the first said it was updated and through nothing.

A run's own straight lines (via: none, bend:) are left out of the count, as one
a person bent is, and lines beside a card two arrows or more go into are
somebody's choice, as three drawn before the run already are. A gathered arrow's
row is its statement's where it has one, and the statement's words are in it.

Turned down: keeping via: none on the arrow, for later runs to read. A line
beside a card says the same without a property only draw would know.

Gap: F2

### 2c406ef1 A card that grows with the table it shows lands again where it would lie over something

2026-12-13

A card is the far shape drawn again, live, so a script that gives the table six
columns makes the card six rows taller, on whatever is under it: with two cards
in a column, the one below covered half the rows of the one above and the
arrows into both ran together, and nothing said so. Pills, which those were
before, never grow.

The run knows how large it leaves each shape, so the cards of those it makes
larger are measured again there, and one that would now lie over something it
was clear of is landed beside its shape again, as any whose look changes. One
with room stays where it is. Turned down: pushing what is under it down, as a
table's growth pushes the shapes below it. That is for a shape a person put
there, and a reference goes beside its shape wherever there is room.

Gap: F2

### a7a72537 The manual says when an edge goes through a reference in three short paragraphs, not one long one

2026-12-13

Each fix to references added its words to one paragraph of SKILL.md, until it
was a block of 470 words with the rule in the middle. It's the page an agent
reads before its first line, so it says now what happens unasked, then that
nothing need be said of where they go, then what to write to have it
otherwise; the details are in language.md, as they were. One line there still
said a moved shape leaves its references behind, which it hasn't since
cbdf0878.

### 6cdbb029 A second reading of the whole change: what was written twice, judged by the wrong line, or said and no longer so

2026-12-13

Three readers went over the joined fixes as one change and a second pair of eyes tried to refute each finding. These held:

- A reference was placed clear of where a straight line would run, not of the curve the app draws, so beside an arrow that leaves level and turns it could go to the far side of its shape for nothing. Where a line runs is the connector's to say (`drawnLine`), everywhere draw asks.
- `via: none` over an edge already drawn through a reference was answered `unchanged`, so what the script said was dropped without a word. It is refused now, as `via: reference` over a line is, with the statement that does it.
- The advice on lines over shapes said to send them through a reference when they were through one.
- Two copies each of how a name is drawn small (`SkeletonNames`, the core's now), of how ends are spaced down a side (`Spacing.landings`, `places(for:apart:weights:)`), of a straight edge's line, of the rows a run loses.
- Two labels of one row lie 36 apart, not the 30 the column left for them.
- Sentences of the manual, the topic files and comments that later commits had made untrue.

The six recorded rooms draw as before, to the pixel.

### cfe348bd An edge a run piles up no arrows: a reference with no room to be a card on one side is one on the other, past a pill that stands there

2026-12-13

Someone who draws as they listen sends an edge at a time. The second edge into a far shape makes a card of its reference, and the
card needs to stand farther out than a pill: where that had no room on its side, and a pill of another reference stood on the other, it
was refused there too, since the card would lie on that pill. So it stayed a name, and every later arrow ended on the same spot of it.

A column that has no spot by itself on either side now lands beyond the pills that stand nearer, over and under them in the rows' order.
It's the last thing tried: a spot by itself on the other side leaves more room for the arrows to come. Over 240 random scripts cut into an
edge a run, six arrows were piled on pills and none are; 15 ran over a shape and 11 do. Scripts drawn whole, and the six recorded rooms,
come out as before.

A delete asks once which references stand for its shape, not at both ends of every arrow on the board: 100 deletes on 9,700 shapes took
0.36 s and take 0.08.

The manual and the topic files say that a dry run's lines over shapes are a guess where arrows share a row or a side.

### e7808236 The engineering kit after its first eval: 39 gaps fixed (#33)

2026-12-13

An eval of the kit held four rooms, where two agents talk a product through and a third draws it with canvas as it hears them. The rooms and the work on them turned up 45 gaps. These commits fix 39 of them, and the first seven make the kit build and agree with main again after its last merge. The other six are the owner's to decide, in issues 27 to 32.
