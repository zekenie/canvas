# The engineering kit

The engineering kit (`Sources/Engineering`, product): database tables and the databases that hold them, REST APIs, classes, the code between the two,
the types they pass around, and states, what something goes through;
the module and its parts, the kinds and what they keep, the column, endpoint, header and server grammars,
a table's columns and an API's server and endpoints written a line each (what a line offers, its steps), an endpoint's body and responses as types,
the looks at rest and zoomed out, the ways in (the tools and their letters, `/table`, `/api`, `/class`, `/state`, `/type`, `/database`, Create Database, ⇧↩),
what an API does (writes, reads and calls: channels with pills, its endpoints' ports, its card's relations, ⌘L from an endpoint),
how an API changes and retires (Change Method from its chip, Deprecate Endpoint, New Version, Group by Prefix) and an endpoint of its own (the `endpoint` kind,
one row taken out), a class and its methods, a type and its fields (`data-type`, always a type of the file, its fields its JSON Schema),
what calls what (a request drawn row to row), the next thing along named before it's there (⌘L's "New class",
a drag let go on empty board), a state machine drawn as states (and made from a column's values, Create States), `canvas draw`'s `columns:`, `rules:`,
`server:`, `endpoints:`, `methods:` and `fields:`,
⌘V of SQL and of OpenAPI (and the YAML subset it reads), what agents read of it (`:route`, the rows at an arrow's ends, tests inside its lists,
`--ask`'s `<tables>`, `<apis>` and `<classes>`), and what VoiceOver says.

Related: [kits](kits.md), [line rows](line-rows.md), [types](types.md), [plugins and kinds](plugins-and-kinds.md), [titles](titles.md),
[containers](containers.md), [frames](frames.md), [slash commands](slash-commands.md), [context menus](context-menus.md), [command line](command-line.md),
[boards on disk](boards-on-disk.md), [palette](palette.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Kits](../plugin-system.md#kits), [The engineering kit](../plugin-system.md#the-engineering-kit).
The plan is the owner's doc "Engineering kit" (https://claude.ai/artifact/7bkKR1idCbPUmrZT8FVXBf); its K1, "Tables at rest", K2, "Write columns", K3,
"Draw a key", K4, "Keys look right", K5, "Type a key", K6, "Paste SQL", K7, "Change in place", K8, "Rows as items", K9, "Drag rows", K10, "Across boards", K11,
"Fold and find", K12, "Write an API", K13, "Paste OpenAPI", K14, "Connect an API", K15, "A row's Connections tab, and mentions of a row", K16,
"Change and retire an API", K17, "Sixty endpoints", and K18, "Asking", have landed.

## Architecture

- **The module** is one product, in parts (`Package.swift`'s table): `Model` (the kinds' props, `TypeRef`, `KitStyle`, how a row is drawn on the paper,
  `RowText`, `RowMarks`, `KitPaper`, `KitRows`, `MoreLine`, and the file's tables, classes, APIs and databases by name, `KitNames`: what the Tables,
  APIs and Classes parts share, so none uses another), `Grammar` (the line grammars, pure; uses Model), `Tables` (a table and a database drawn, laid out,
  placed and written, and their rows written as lines through LineRows; uses both), `Rows` (what the rows that do something share,
  an API's endpoints and a class's methods:
  the types they name, `RowTypes`, what they write, read and call, `RowLinks`, and which of them an arrow is at, `RowArrows`; uses both,
  and imports Types), `APIs` (the API, the same; uses those three), `Classes` (the class, the same; uses those three, never APIs),
  `States` (the state: its look, its words, its editor, its service and Find's texts; uses Model alone),
  `TypeCards` (the type, the same as the class) and `Readers` (what's pasted:
  the SQL reader, the YAML subset and the OpenAPI reader, and the draw program a paste of each is; uses Model, Grammar, for `APIGroups`, APIs,
  for the width an API's rows show whole at, Tables, for a table's, and TypeCards, for a type's, and the module imports Clipboard for the paste readers,
  Draw for the programs they write and Types for the ordered values YAML and JSON read into) and `Agents` (what agents read: `RoutePattern`, pure,
  and `KitAskFacts`, `--ask`'s blocks; uses Model, Grammar, Tables, for the key index and a key's written target, and APIs, for an endpoint's relations' names;
  the module imports Queries for it).
  One module, not a product for tables, one for APIs and one for classes: an API's grammar will offer tables and its writes reach tables,
  and no product sees another.
  The module's own source (`Engineering.swift`) is the kit (`EngineeringKit`, id `engineering`, "Engineering") and its plugin (`EngineeringPlugin`,
  `engineering`, the first of the kit's five lines at the table's end, before `EngineeringFindPlugin`, `EngineeringAgentsPlugin`,
  `EngineeringCommandsPlugin` and `EngineeringTypesPlugin`, the type's, which needs Types and Find in the list as the rest do not), which joins the kit,
  so all it gives a point a kit switches is the kit's and gone from a file with it off (this is the one list): its tools, their letters (T, A, C, S, D,
  and the type's, Y)
  and Insert items (Insert ▸ Engineering: Table, API, Class, State, Database, Type), `/table`, `/api`, `/class`,
  `/state`, `/database`, `/type` and Create Database;
  Start State, `/start-state` and `/clear-start-state`, Create States and `/create-states`;
  what ⌘L and a drag let go on empty board offer to make (`KitMakings`); Paste SQL and Paste OpenAPI; an API's changes,
  New Version and Group by Prefix (the commands, their Shape menu items and `/new-version`, `/group-by-prefix`);
  and a row's keys in the Keyboard Shortcuts window.
  Its kinds, looks, the title field and its draw words are never switched, nor are Find's rows and agents' words, plugins in no kit ([kits](kits.md)).
- **What its kinds share is named once.**
  A kind drawn as a card on the kit's paper is a `KitCard` (Model): its width is its own, its height what it holds,
  resized by its corners, outlined as its paper, the arrows at it going with it.
  One whose rows are typed a line each is a `KitRowsCard`: it makes room as they grow, its name is typed in its pill, and a mirror doesn't edit it.
  Conform in an extension; the kind writes how it derives and lays out its height.
  How wide one is for its rows to read whole is the core's `ReadsWhole`, asked by every write that widens it (`Transaction.widenToReadWhole`) and by draw.
  What a typed name means is `KitNames`' (Model): a table, an owner, what can be called.
  It is the nearest of those called so, and of those on other boards one a pill can stand for.
  What a line offers is the same shapes (`offered`), each of two alike saying where it is, and a call neither offers nor means the row it's typed at.
  What can be called, written or read is asked of the kinds' ports, never of a list of kinds.
  Props that hold endpoints are `HoldsEndpoints`, those whose rows name types `NamesRowTypes` (Rows): what reads either asks the props, never the kinds.
  Where a caret is in a line's words is `ColumnGrammar.caretWord` (Grammar), which every grammar's offers start from.
- **The kinds**, each complete at version 0 but `table`, at 2 (a column's `type` is its words alone,
  which until version 2 were kept with the enum they named, when the kit had enums),
  what each holds: `table` (`DatabaseTable`: `frame`, `columns`, a `Column` each:
  `id` a `PartID`, `name`, `type`, its words as written, `nullable`, `unique`, `primaryKey`, `default`, `onDelete`, `onUpdate`, `unread`,
  the words its line held that no part reads, kept as written; and `rules`, a `TableRule` each: `id`, `text`, below) and `database` (`Database`: `frame`,
  `ShapeContaining`, a region that holds shapes as a frame does, its hollow hit test and marquee rule Frames').
  Their names are Titles' (`title`).
  A new table holds `id uuid pk` (`DatabaseTable.starter()`).
  A table's frame keeps only its width as its own: the height is laid out from the rows (`LaidOutBox`, 8 above, 24 a row, 12 below,
  and a table's 8 between its columns and its rules, `KitStyle.height(rows:)`, a row's room with none), so a row added or folded writes no box;
  `DerivedProps` keeps the stored height in step where a shape is made from properties (`canvas draw`), so draw places it at its true size,
  and `CustomSizing` takes a resize's or `size:`'s place and width and keeps the height its rows'.
  `api` (`API`: `frame`, `server`, an `APIServer`, `host` and `auth`, one value since its line is written whole, `version`, `deprecated` and `endpoints`,
  one flat list of `APIRow`s, each a header, `PathHeader`, coded `{"id", "header": "/orders"}`, or an `Endpoint`: `id`, `method`,
  `path` under the header above it, `name` (its operationId), `summary`, `authScope`, `parameters` (`PathParameter`s, a path parameter's type by name),
  `body` a `TypeRef?`, `responses` (`EndpointResponse`s: `status`, `type` a `TypeRef?`), `deprecated`, `unread`; schema definitions `api-row` (one of the two),
  `path-header`, `api-endpoint`, `api-server`, `path-parameter`, `endpoint-response`), its height laid out from its server's band (34) and its rows as a table's
  are (`APIRows`).
  `TypeRef` is the words as typed and the shape they name once one matches (an endpoint's or a method's type note), a name not a binding (`ShapeNaming`:
  on any board, kept when its shape goes, renamed by a copy), coded `{"words", "shape"}`, its schema `engineering.type-ref`.
  And `endpoint` (`StandaloneEndpoint`: `frame`, `endpoint`), one endpoint taken out of an API, standing alone (K16, below), and `class` (`CodeClass`: `frame`,
  `methods`, below).
- **Parts.**
  A table's columns and rules are its parts (`PartedShape`, the core's, [plugins and kinds](plugins-and-kinds.md)):
  each by its id and name (a rule's is what it says), "Column" or "Rule", a key's symbol leading a primary key and a "1" a unique column; none stands alone,
  and nothing connects to a rule (`isConnectable` false, so it shows no dots and no arrow takes it).
  Each row's rect is in the kind's geometry (`ShapeGeometry.parts`), as wide as the paper, 24 tall.
- **The grammars** (`Grammar`, pure): `ColumnGrammar` reads a line `name type [null] [unique] [default …] [pk]` (a `?` after the type is null,
  `not null` and `primary key` read too, the grammar's words in any case, a quoted or parenthesized run one word, as SQL writes `numeric(10, 2)` and `'a b'`;
  a quote opens a run only where a word starts (or a double quote right after a dot, a key's `customers."first name"`), so an apostrophe in a name is a letter,
  and a quote or parenthesis never closed is a letter too, the line's other words staying words; `null`, `unique`, `pk` and `default` are read once,
  said again they stay with the unread words, in order; inside a quoted run a doubled quote is SQL's escape, `'it''s a test'` one word).
  A type is read as SQL writes it (U5, R1): its first word and the words SQL's types of several words go on with (`SQLTypeWords`: `double precision`;
  `character`, `char`, `nchar`, `bit`, `national …` `varying(n)`; `time`, `timestamp(p)` `with [local] time zone`, `without time zone`, whole or not at all;
  `interval` and its fields, `to` another; MySQL's `unsigned`, `signed`, `zerofill`), a `?` on the run's last word null and ending it;
  a default that casts to such a type reads it the same way (pg_dump's `''::character varying`); and a name,
  a type or a default in double quotes is the words between them (`"order date"`, `"Order Status"`, a doubled `""` a quote: `unquoted`),
  so a person types SQL's types as SQL writes them and a pasted column's name,
  type or expression of several words has a way to be one word. `scan` says each word's role and range (a type's or a default's run one entry).
  It prints a column back as it reads, `name type null unique default … pk unread` (`print(_:key:)` puts a key's `→ target` before the unread words,
  so a line's first arrow is its key), quoting only a part that wouldn't read back alone (a name of several words, a type no SQL words explain, `varchar(255)
  binary`, a default of several words no cast explains, each in `"…"` with its quotes doubled) and checking the whole line reads back as the column,
  else quoting all three (a column with no type whose first kept word isn't the grammar's own prints an empty type, `""`, so that word isn't read as one;
  the card takes the place of the empty type for a type typed there); `written(type:)` is a type as a line writes it.
  GrammarTests hold every column the SQL reader writes (pg_dump's, MySQL's, quoted names, spaced types) to print a line that reads back as it;
  what it can't place stays in `unread`, a key's `→ table.column` (`->` typed for it) among it as read.
  `key(in:)` says a key's words apart (`KeyWords`: `→` and the word after it, the table, the column, nil for a table alone, and the unread words without them),
  `target(_:)` reads `table.column`, `table` or `"a table".column` (the column after the last dot), and `written(table:column:)` writes one back,
  quoting a table's name and a column's that holds a dot, a space or a quote (`"order lines".id`, `customers."first name"`;
  `written(column:)` the column alone), and `target` reads a quoted column after the dot, so a key to such a column reads back as the row it names.
  `read(lines:)` reads a block, a column a line, each a new id; `merge(_:onto:)` joins what a statement wrote onto what a table holds by name:
  a column it names takes its line, keeping its id, on delete and on update; a new name goes after the nearest column written before it,
  else before the first held column written after it (`later:`, in a join written in pieces),
  else last (`after:` names the one a join written in pieces wrote before); one it leaves out stays.
  Typing, `canvas draw`'s `columns:`, and a paste of SQL join by these, one join for all.
  The tests hold that printing what was read reads back as the same column and keeps every word of the line.
- **Looks at rest** (`KitStyle`, shared, in Model; `TableStyle`, `DatabaseStyle` in Tables, a skeleton's constants beside the full look's):
  the paper #EBEBEB at radius 6 with the note's shadow, the same in both appearances, so its inks are fixed: names 15 points at 35 in, in #111113;
  types monospaced 13 points, right-aligned 14 from the edge, in the frames' grey made to read on the paper at 4.5 (`Swatch.reading`);
  a nullable's `?` after its type in the names' ink (the brief's "at full ink"); in the gutter a primary key's key (`key.horizontal`,
  the frames' gold made a line color on the paper: it measured 2.9) else a unique column's `1.square` in the grey.
  Text is set once a string and role as a Core Text line (`RowText`, kept to 8,192) and drawn from it; a render draws only the rows its clip reaches.
  Title pills: a table's `tablecells`, an untitled one's dimmed "Table"; a database's `cylinder` in a tab on its top edge, as a frame's (`titleTab`,
  its surface and border).
  The database is a region as a frame is: white, or 0.15 grey in the dark, a hairline border (black 12%, white 14%), radius 12, no shadow.
- **Zoomed out** (below the skeleton zoom): the paper square, ringed in black 16% on the light canvas, a bar a name and a bar a type (x-height bars,
  0.52 em a column for names and 0.6 for types, at most 40 columns) in the canvas's text-bar fill; the database its surface and its border's ring,
  its tab over it.
  Where a row is under 3 view points (`KitStyle.skeletonLeastRow`, about 12%, one rule for every kind written as lines: tables, classes,
  APIs and an endpoint of its own; K17 raised it from K1's 2, about 8%) no bars are drawn for the rows, only the paper and the title's bar,
  so a board of thousands of tables costs a card each (`TableBenchmarks`: 10,000 tables, some 4,000 in view at 6%, 20 ms with the bars and 10 without;
  fitted at 10% the frame halved again once the floor passed it, benchmarks.md).
  Their titles are, from 20%, a name plate just above the card where the pill is, in words, and below that a bar (Titles' `title(bars: true)`,
  [titles](titles.md)), never a cover printed over the rows (E8's 30%).
- **Edited**, a table is LineRows' editing view ([line rows](line-rows.md)): its name typed in its pill (Titles' `TitleField`, its first stop;
  `editingFrame` the paper and the pill's row above it), then a line a row and the waiting line.
  Put down by its tool, by Insert or by ⇧↩ (each an editing placement), untitled, the caret is in its name (the pill what it says at rest, dimmed,
  behind the caret, and ringed only while its text has the keys), and an API, which starts with no row, says in its first what goes there, faint (`GET /orders`:
  `APIStyle.firstEndpoint`, LineRows' `firstRowPlaceholder`; gone with a row, and at rest); untitled at rest its pill says, dimmed,
  what its panel's header and its contents row say ("Untitled Table", "Untitled API", "Untitled Database": one name everywhere, U8, structure 9)
  and what's typed joins the step that placed it ("Add Table"), Return going on to its empty row;
  `/table orders` puts down a titled one with the caret on its empty row (T1, panel 2); Return on one selected, a double-click, edits it at its empty row,
  ↑ from its first row back to its name, a name typed again its own step ("Rename Table", `editingStepName`).
- **Whole at rest** (U1): a table is as wide as its columns read whole (`TableDefinition.wholeWidth`: as `ColumnRow` lays a row out, its name,
  a row's gap (`KitStyle.wholeGap`, 24, so a widened row's name never runs into its type: U11, UX walk 4 firstminute-4-4), its type, a nullable's `?`;
  at least a new table's 260, at most `TableStyle.mostWholeWidth`, 560), an API as its rows do (`APIDrawing.wholeWidth`, at most 760; a draw too,
  through `ReadsWhole`): `TableDefinition`, `APIDefinition` and `ClassDefinition` say it (`wholeWidth`), so a committed line widens the shape in its step
  ([line rows](line-rows.md)), and so does a change of an endpoint's method (`EndpointMethods.change`, written as the card's line is,
  through `LineModel.write`),
  and a key column made for a table,
  and the SQL paste makes each new table at it (`DrawPut.Shape.size`, as the OpenAPI paste does an API;
  a table the file has keeps its width unless the paste changes it and its new widest line needs more: then it is widened, `DrawPut.Dimensions.widens`,
  in the Paste SQL step before what lands beside it is placed, never narrowed, U4 paste new-2; its widening pushes what is beside it right in that step;
  one the paste leaves as it was is never widened, whatever else the paste changes, so nothing beside it moves either: pasted again changes nothing, `DrawPut`),
  so a pg_dump's `character varying(255)` reads whole.
  So is a table given a key column by ⌘L (Add Key Column), in that step,
  and what a line or a row put in widens to read whole pushes the cards beside it to the right as a row gained pushes those below,
  in the same step (the core's push: [containers](containers.md); `KitStyle.roomKeptBeside`, 60, kept clear beside; RoomTests' `roomBesideTests`),
  and a table `canvas draw` makes or writes a value of at no `size:` is made as wide where it's narrower (the core's `ReadsWhole`, which a table,
  a class and an API conform to: [command line](command-line.md)) (U5, R33).
  A new API's name pill says "API" dimmed as a table's says "Table".
- **Room below** (U3; the core's push, [containers](containers.md)): the table, the class and the API adopt `MakesRoomAsItGrows`,
  so a step that writes one taller at rest (a column typed, pasted, moved in (cut and pasted, dragged) or dropped, Paste SQL or Paste OpenAPI again,
  draw's `columns:`, `rules:` and `endpoints:`) pushes what's below it in its database (or on the board)
  that its new bottom comes within the reach of down by its growth, and the database grows to hold what the push takes past its bottom,
  pushing on the board in turn.
  Each keeps room below it as it grows (`roomKeptBelow`, `KitStyle.roomKeptBelow`: a row, its waiting line, and the title's pill of the shape below,
  Adornments' row above a shape): a shape it pushes ends at least that far under its new bottom where the gap it had was less,
  so the next table's pill isn't hidden while a row is typed (U7, UX walk 3 apis-1; the edited shape's overflow hiding a pill is the last resort).
  A key typed into a table folded to its marks shows the keyed column at once and pushes by it (a fold's marks read the keys the step drew,
  `KeyIndex.keys(of:in:)`, U7, review R41); rows dragged into a folded table push for every row it shows once they land (the table is unfolded for the step,
  which measures its growth from the frame it had folded, `Transaction.restedAs`, so what's below clears it; a refused move folds it back, review R9).
  A locked table stops it, and the person lays out the rest.
  A database grows only so; it never shrinks to fit.
  A draw's grown table is left to the push (draw's settling skips it), and a shape the same run placed against it (`below "orders" (gap: 20)`) keeps its gap
  (review R11), so one at the bottom of a database grows the database and is never nudged up over the table above;
  `canvas apply` and the digest make no room (their plan has put every shape at the size it will have).
  The reach is in world units, the same at any zoom, never a read of the view: the room kept (`KitStyle.roomKeptBelow`: a row and Adornments' `rowReach`,
  a tab's lift included, over `KitStyle.roomKeptZoom`, 50%) clears a title's row from 50% zoom up (U7, review E1: the row is in view points,
  so a gap left at a lower zoom is the person's own), and the reach without it, `Style.roomReach`, clears one at 84% and up.
  EngineeringTests' `roomTests`; CompositionTests' `makingRoomShippedTests` (the walk's structure steps, Paste SQL again with a table more, Paste OpenAPI again,
  draw's `columns:` in a database and above one, draw's `moved` and its rows, `canvas apply` pushing nothing);
  EngineeringTests' `roomTests` also a column cut and pasted or dragged into a table above another, which pushes it in the move's step.
- **Rows written as lines** (`Tables/Lines.swift`): the table opts in with `lineRows(TableLines())`.
  `ColumnLineGrammar` reads a line through the Grammar part's `ColumnGrammar.scan` (the column, and each word's role and UTF-16 range: name, type, keyword,
  a default's value, the arrow, unread), drawn as the frames draw a focused line: the name in the names' font, the type in code,
  the grammar's words and the arrow grey code, a default's value code, what nothing reads plain; the gutter a primary key's key or a unique column's "1".
  It prints a column as `ColumnGrammar.print` does.
  A line's key (K5): only the first `→` and the word after it (U5, R34: as `canvas draw` reads a line's, `ColumnGrammar.key(in:)`;
  one that names nothing leaves the line no key, a later `→` words) name a key once that word names a table's row on the shape's board:
  the run's reference (printed, or picked from the list), on the whole target or on the column after its dot, else by name (`KitNames.tableNamed(_:besides:)`,
  the board's tables by title, the nearest first (U5, R14: in the table's own container, its database, then out from it, then on its board,
  then on the board shown, each tie by id, the same wherever it's asked: `KitNames.nearest`, over lists kept until `editor.revision` moves);
  a table alone is its primary key's first column), and only where something draws connections (`registry.drawsConnections`).
  The row read is a `ColumnLine` (public: the `Column` and a `ColumnKey`, `.stored` for a column as the board has it, `.none`, or `.to(PartAddress)`),
  and a key read leaves the column's `unread` without its words; a `→` that names nothing stays there, plain.
  Its target is drawn in the link blue's pill (`LineLooks.keyFill`, `keyInk`; `TableStyle.keyPillFill` 0.14), the table's name already as `customers.` is typed,
  and the gutter shows the link while the line has a key.
  A focused line prints the key the line holds, or for a column as stored the key index's,
  `→ customers.id` by the far table's and column's names now (a reference to the row), so a rename follows with nothing written,
  before the words the column kept; a column that has a key shows no key words it kept (typed before the table was made, or aimed elsewhere:
  the board has the one key, whichever writer drew it), in the line and in VoiceOver's help, which says "key to id in customers",
  and the line's next commit drops them (U5, R13); a key written for a column by ⌘L in its row (`KeyPicks.droppingKeyWords`) or by Paste SQL
  (`RowsDraw.mergedColumns`) drops them as it is written, as draw's `columns:` and the card's references do, and the pill is the first `→`'s target only.
 Offers: after a name, or with the caret in a type's words (`timestamp with ti`, `double pre`), SQL's types (Postgres's, the common first: `in` lists int, int8,
 integer, interval, inet first, T2 panel 2), each in one word (`LineLooks.offeredTypes`);
 a spelling of several words only once what's typed has its first word whole and runs into its second (`double p`, `timestamp w`), first,
 a pick replacing the type from its first word (U11, UX walk 4 tables-4-3: scattered letters offered them, `u` listing `timestamp without time zone`,
 and `time` listed timestamptz beside its long spelling; the grammar reads them all); after a type and a space, null, unique, default,
 pk and → (what the line says already left out); right after the `→`,
 the tables on the shape's board Mentions' search finds for what's typed (`candidates(…kinds: [table], admitting:)`,
 nearest and recent first with nothing typed), each one's key columns as `customers.id` with its type and where the table is (`uuid · shop`: its database,
 or its board; Mentions' place, so two alike are told apart; two that say the same, loose on one board, offered once, the one typing binds)
 (a key column is its primary key's or a unique one; all of a table's where it has none), and after `customers.` that table's key columns by name,
 the offer's range what follows the dot; each lit while highlighted (its row's rect: LineRows' light); nothing after `default`,
 a key's target or words nothing reads.
  `->` typed becomes `→`.
 `TableLines` (made with the table and the key index for a session, `TableLines(table:keys:)`) keeps what a line doesn't say (on delete, on update),
 writes its changes itself (`apply`: the columns, then each line's key with its column in the row's one transaction, `KeyArrows.write`:
  the arrow made by `registry.drawConnection(…parts:)`, re-aimed by moving its far end with `movingParts` so it keeps its id and bend,
  or the column's arrows deleted where the line names none; a column as stored writes no key; a key that can't be drawn refuses the commit and the table shakes)
  and names its steps Add Column (a new row, with its key or not), Paste Columns, Rename Column (the name alone changed), Add Key,
  Change Key and Delete Key (the key alone made, re-aimed or taken out, judged against the board's for a row as stored), Change Column, Delete Column,
  Move Column (`TableStyle`).
  Their style is the kit's at rest (`LineLooks`): names 15 points at 35 in, types 13 monospaced.
  `EngineeringLines` gives the grammars to what reads lines as typing does (the tests' corpora).
- **A table's rules** (issue 31, the PR 25 eval's G14: `unique (job_id, number)` was a column called unique): what SQL says of several columns together,
  or of no one column, among a table's lines.
  `unique (…)`, with the `where …` of a unique index that has one, `check (…)` and `exclude …`, each a `TableRule` of `DatabaseTable.rules`:
  an id and its words, `text` (which it reads as).
  A foreign key is its arrow and an index no rule.
  - **The grammar** (`Grammar/RuleGrammar.swift`, pure): one scan of a rule's tokens says what each word is (`roles`: SQL's own, a function or a type, a name),
    and the rest reads that: which lines say a rule (`kind(of:)`, over `ColumnGrammar.rule`, so `check boolean` and `unique text` are columns),
    the one way a rule is kept (`written(_:)`: no constraint's name, SQL's words in lower case, one space and none inside brackets,
    a name out of quotes it doesn't need, a check in one pair of brackets where pg_dump writes two, an open bracket or quote closed;
    written again it's the same, the tests' law), the columns it names (`columns(in:among:)`, a name outside quotes in any case; never a word in a string,
    a function's, a type's or a table's before its dot), `renaming`, `joined` (a block's lines, a rule over several made one,
    to the line that closes its bracket; one nothing closes before another rule stays a line, taking no column after it), `merge` (joined by what each says,
    `folded`; but a column has one list of values, so a check that lists them anew, `listedColumn`: `check (status in ('a', 'b'))`,
    an array's `check (tags <@ array['a'])`, takes the place of the one the table had, under its id, unless the same statement says that one too) and `summary`.
    A list of a column's values is how the kit says an enum: it has no enums of its own (it had a card of values, which the owner cut in 2026-12;
    in four rooms of the PR 25 eval that card landed far from the tables that used it).
  - **In step with the columns** (`Grammar/TableRules.swift`, pure, called wherever either changes: a typed, moved or pasted row (`TableLines.applying`),
    a row taken out of a record (`TableDefinition.removing`), a table made from properties (`DerivedProps`: `canvas draw`), a key column ⌘L adds (`KeyPicks`)
    and the SQL reader). `follow`: a column renamed is renamed in the rules, one deleted takes the rules that name it (unless another column has the name),
    in the change's own step, so one Undo brings both back. `settle`: each name is spelled as its column is,
    and a rule that says what its columns say themselves is their mark and no rule, so nothing is said twice: `unique (a)` marks a, `primary key (a,
    b)` is the table's key, those columns and no others, never null (it stays a rule only while it names a column the table hasn't).
  - **Drawn** (`Tables/TableRows.swift`, where every row of a table is: the render, the geometry, Find and the skeleton ask it): after the columns,
    8 further down (`TableStyle.rulesGap`), a hairline in the gap (`KitStyle.hairline`, an API's) from under the marks,
    where there are both and a line is above it; a rule's words from the names' inset in the types' font and grey (`RowText.Role.rule`, on the names' baseline),
    and where they're wider than the row, on as many lines as they take (the owner, 2026-12: "wrap long rules"; `TableStyle.ruleWrapping`,
    LineRows' words gone over: each line 18 under the last and 16 further in, so a rule isn't read as two), the row as tall, its part,
    Find's marks and its skeleton's bars on each.
    A rule widens the table as a column does, to 460 (`TableStyle.mostRuleWidth`), past which it goes over.
    Zoomed out, a bar a line of a rule.
  - **Written** (`Tables/RuleLines.swift`): the table's rows are `TableLine`s, a column's line or a rule,
    and the rules are LineRows' second block ([line rows](line-rows.md)), so a line that says a rule goes under the columns from wherever it's typed,
    and one that stops saying one goes back up; a column's line written over as a rule deletes the column, its keys with it.
    A rule's line is all grey code, as at rest.
    In its brackets, and after `where`, the list offers the table's columns, those a unique or a key doesn't name yet, quoted where they need it;
    a line whose first word may be a rule's (`unique `, `check `) is offered no type; `->` stays SQL's operator.
    Steps: Add, Paste, Change, Delete and Move Rule(s), Paste and Delete Rows for both, and what went with a column counted after it ("Delete Column,
    1 Rule and 1 Arrow").
  - **Moved**: columns taken to another table bring the rules that name no other column (`carrying`), and leave those it says already (`placing`);
    a rule that names one left behind goes as that column's does.
    Rules alone can be moved into another table and not out onto the board (`takesOut`: a table needs a column).
  - **`canvas draw`** (`RowsDraw`): `rules:` takes lines or JSON (`[{"text": …}]`, or the words alone), joined by what each says;
    a line of `columns:` that says a rule is read as `rules:`' by draw's `elsewhere` hook ([command line](command-line.md)),
    so a schema is written as SQL writes it, and left with a note only where the statement writes `rules:` as JSON.
    What says no rule is refused in `rules:` (a key's hint says where it goes).
    `delete "jobs"."unique (job_id, number)"` takes one out by what it says, and a column's `delete` warns of each rule that went with it.

- **While edited**, a table reads LineRows' layout inputs (`KitRows`): laid out a line taller while the waiting line has the caret,
  the rows after it a line down, in its render, geometry and skeleton, and the row the field draws not drawn.
- **Ways in**, the same for each of the five (the owner, 2026-12: "you can make db tables from the toolbar but everything else you make in some other way"):
  a button in the toolbar, beside the board's own tools; a letter, T, A, C, S and D (`tool(…shortcut:)`); Insert ▸ Engineering; ⇧↩ beside one;
  a right-click on empty space, where it lands (New Table; in an empty database's own menu, New ▸ Table: [context menus](context-menus.md));
  and a command in the bar, `/table`, `/api`, `/class`, `/state` and `/database`, each with a name after it or none (`MakingCommands.swift`, the module's own,
  one way for all of them: `SelectionSlashCommand.atOnce`, its step the tool's, "Add Table"; what the tool places,
  put down beside the selection or in view through `editor.insert(_:named:beside:)` and edited, titled NAME at its empty row,
  or with no name its name typed first).
  They make something new (`makingNew()`, [slash commands](slash-commands.md)), so with nothing selected they head what `/` lists, in the toolbar's order,
  and all but `/database` are about the board they're put on, which the bar names.
  A database's tool puts one down at 640 × 400, least 96 × 64, and its name is typed in its tab (Titles' `NamedAsPlaced`, as a frame's: [titles](titles.md)).
  `/database NAME` ("Create Database") goes round the selection, with nothing selected round every shape on the board in no container, the bar's rule,
  and on an empty board is an empty one in view; named, it isn't edited (`Placement.unedited()`, `place(_:around:…editing:)`).
  Create Database (`.createDatabase`, run when idle, in the canvas's menu of shapes that hold a table, `DatabaseMenuGroup`,
  after Transform's as Create Frame's is, so the two sit together), all through `editor.createDatabase(named:around:)`: the core's `place(_:around:)`,
  32 past them, never under its least size, selected, all or nothing, a locked shape among them shaking; its name typed as it lands.
  ⇧↩ on a table makes a table beside it (the core's insert beside, the table tool's editing placement).
- **`canvas draw`**: `columns:` takes text, a column a line in the grammar (or the columns as JSON: an id given to an item with none,
  and only the members an item names joined onto the column of its name, so a restated column keeps the rest, its on delete and on update unless it gives them,
  and a new row whose id another has is given one of its own), through Draw's value writers that take text (`drawValueWriter(for:describes:…)`,
  [command line](command-line.md)); `canvas kinds` says `lines (name type [null] [unique] [default …] [pk] [→ table.column]) or JSON [{…}]`.
  A line's `→ customers.id` is an edge the value implies (`implies:`, `RowsDraw.keys`): `edge "orders".customer_id -> "customers".id channel: foreign-key` on
  the statement's line, so the column keeps none of its words; a table alone (`→ customers`) is its primary key's row for a table the file has (one the same
  script draws needs its column named, `invalid_value` otherwise); an explicit edge between the same rows is that edge; a line without `→` leaves a key alone,
  and a `→` that aims a column elsewhere than its key is that key re-aimed, as the line and ⌘L's pick do (a column has the one key its line says:
  the run deletes the column's other edges of the `foreign-key` type, `DrawImpliedEdge.replacesType`, but an `edge` the script writes itself stays;
  `delete edge "orders".customer_id -> "customers".id` takes one).
  `→ customers` alone is refused for what is wrong, an ambiguous table's name as any, or a table the file doesn't have yet (name the column).
  A line of `columns:` that says a rule is `rules:`' (A table's rules, below).
  Joined by name, so a run again says `unchanged`.
  A database is drawn with `size:` and its tables `in` it in a later run.
  The canvas skill's `reference/engineering.md` teaches it, its blocks run by SkillTests.
- **Keys** (`Tables/Keys.swift`): a key is its arrow and nothing else, on the kit's channel `ForeignKey` (`foreign-key`, no title so no pill,
  `isOnEveryChannel` false so a subboard takes none, its dots the frames' link blue, its edge type under `arrow`).
  A table's columns take it both ways (`table.partPorts(ForeignKey.self)`): a dot at each end of the hovered row,
  a drag drawing a key bound to both rows ("Add Arrow"), everything it could be let go on outlined (the far tables, for a key; any other shape,
  for a plain arrow from the column: below).
  `KeyIndex` (a service) keeps each table's keys, the far row of each column that starts one, read from Topology's `foreign-key` edges with their parts,
  resolved, so a key into a pill for a table on another board is a key to the column its binding names,
  of that table (`forEachEdge(of:.outgoing…view:.resolved)`), worked out when asked and forgotten only for the tables a change to those edges touched
  (`topology.follow`), all of them on a rebuild or a new file: a frame asks it once a table with rows in view.
  The render reads it for the gutter's link (`TableStyle.linkSymbol`, `linkColor`, the link blue made to read on the paper),
  a primary key's key before it and a unique's "1" after.
  The table and the database adopt the core's `TakesBoundShapes`: deleting one takes its keys ("Delete Table and 3 Arrows"), a column taken out (⌘⌫ then ⌫,
  LineRows' `removeParts`) its keys ("Delete Column and 1 Arrow": LineRows counts even one), a copy of tables the keys among them.
  A key to a column on another board ends at a reference pill for its table, the column on the arrow's binding (K10, the plan's "Through a pill", decided 12:
  the arrow meets the pill whole, Topology reads the column as the edge's end, the key index and the line say `→ customers.id`):
  ⌘L's pick and a typed `→` put the pill down beside the table, or reuse the board's pill for that table in the table's container, in their step (T6 panel 3,
  "Add Column" for a typed one); a move keeps keys that cross through pills ([moving](moving.md), T6 panel 2);
  deleting or moving the column on its board reaches the arrow through the pill in the same step (the core's `removeParts` and `moveParts`,
  [shape references](shape-references.md)).
  A table's pill takes `foreign-key` on its parts, as the table does (`KindPorts.standing(for:)` keeps part entries: [connections](connections.md)),
  so it shows no key dots and no drag ends a key on it; the ways to a key through it are the line, ⌘L and `canvas draw`, which name the column.
  A table takes rows out by id (`PartedShape.removing`, `derive`d to their rows' height) for draw's `delete "orders".x`.
  `KeyIndex` keeps each key's arrows too (`arrows(of:in:)`), for a line that re-aims or takes its key out and a pick that replaces it.
  No `→ customers.id` chip at rest: the frames draw none; the focused line prints the key (above).
- **How a key looks** (K4, `KeyLooks` in `Tables/Keys.swift`, the kit's answer to Connections' `ConnectionLooks`, [connections](connections.md)):
  for an arrow on `foreign-key`, from the column its start is at, a crow's foot at that end (`many`), two bars when the column is unique (`one`:
  it says `unique`, or it is its table's one primary key column; one of two isn't), and at the row it references two bars (`one`),
  a bar and a circle when the column may be null (`zeroOrOne`); the line `KitStyle.keyLineWidth`, 2.5, and ink as every line is (the colors of marks,
  pills and dots elsewhere are Palette's swatches, decided 25).
  A key whose start is at a table as a whole has a plain column's marks.
  Nothing is stored: Arrows asks when it works out the key's geometry, and the column is read through the shapes it is handed,
  so a column made unique or nullable (its line, draw, an undo) redraws its keys' marks with nothing written to them (T3 panel 4, T4 panel 2).
  Every key is a level curve, its ends at its rows' sides ([arrows](arrows.md)).
- **Any software shape joins anything** (the owner, 2026-12: "I can't figure out how to draw arrows between APIs and anything else";
  Connections' `joinsAnything`, [connections](connections.md)): the kit's kinds opt in, so each is joined to any shape, either way round,
  by a drag from a gray dot and by ⌘L, the two agreeing: where the pair has a meaning the arrow is on it or offered it, else it's plain.
  An API's dots are on all four sides, left and right at its server's line, which is the API as a whole (an end let go there is the API's,
  on an endpoint's row that endpoint's); a table's and an endpoint's of its own above and below, their rows' dots keeping the sides; a database's on its right,
  bottom and left, its top edge being its title's tab, as a frame's is; a class's on all four, calls' blue, its left and right at its strip.
  **What's offered, whichever way it's drawn**: writes and reads between an endpoint and a table (from the table, or a column of it,
  the arrow is drawn plain and a pick turns it around: Connections' `channelsTurned`), and between two tables joined as wholes a `key` (`KeyPicks.offer`,
  the kit's own `ConnectionMade` answer, its pill the keys' blue): the pick is ⌘L's on the far table,
  its column added and its key drawn in the plain arrow's place, one step, "Add Key Column", the key selected, one Undo giving back the plain arrow;
  none to a table with no primary key.
  An endpoint drawn to a note, or an API as a whole to anything, means nothing and asks nothing.
  `canvas draw` says the same of pairs, plain with nothing written, but still says `no_channel` for an edge written backwards
  (`"orders" -> "orders API"."GET /orders"`: the hint says which way writes and reads go) or with a row left out (a column to a table, an endpoint to an API;
  but a class takes `calls` as a whole, so an endpoint to a class needs no method).
- **Where a line to a table meets it**: the table's geometry gives its first shown row's two sides as its entries (`ShapeGeometry.entries`,
  `ShapeEntry.sides(of:)`, the core's), so a level arrow bound to the table as a whole (a row's arrow to a table, E8 panel 2)
  meets that row at the side facing it; a table with no rows gives none, and a database none.
  **A line to an API as a whole meets it at its server's line** (`APIDefinition.geometry`: `line`, `APIRows.serverRect`, with `entries` round the frame at it,
  [arrows](arrows.md)), at that line's end beside the API, or at the API's top or bottom for a shape over or under it:
  at a side's middle it would come in beside an endpoint and read as that endpoint's.
  Where other lines end at rows of the table (a key's crow's foot at the next row), the line comes in at the row clearest of them instead (LineRows' bundles'
  `entries`, K17, [line rows](line-rows.md)), so the two don't read as one tangle at the table's corner.
- **VoiceOver** (`x.accessibility`, Titles naming it): "orders, Table, 5 columns" ("5 columns, 2 rules" where it has some), "shop, Database, 4 shapes";
  the title field is "Table name".
- **Folded** (LineRows' folds, [line rows](line-rows.md)): ⌃⌘↑ folds a table to the columns its model marks (`TableLines.marked`: a primary key,
  a column that starts a key, read from the key index, a unique column: T6's products to `id` and `sku`; never a rule,
  which the "+N ›" line counts with the rest, and with no mark its first two columns), a class to its methods that have an arrow, either end of it,
  and an API to its closed headers and its endpoints under none that have one (one rule, `RowArrows`, a service read from Topology's edges with their parts,
  as drawn: folded, what does something keeps the way through it; with no arrow at any, the first two);
  `KitRows` reads `LineRowsLayout.shown` and lays the kind out at the height of its shown lines, draws them and a "+N ›" line (`MoreLine`:
  the names' font in the types' grey, `KitStyle.moreChevron`; zoomed out a bar in the text fill), and puts a hidden row's part rect at that line,
  marked not shown (`PartFrame.isShown` from `KitRows.isShown`), so a key bound to it ends there and the ports,
  the row stepping and a drop on "+N ›" meet the columns that show.
  The key index and `RowArrows` tell the folds which shapes a change to the keys or the arrows touched (`marksMayHaveChanged`),
  so a key drawn shows its column on a folded table at once and one undone hides it; mid-step both read what the transaction has written (`StepArrows`,
  one reading of its log), so a method made in a folded class shows, and pushes what is below it, in the step that makes it.
  `KitRows` also reads `LineRowsLayout.width`: a line typed wider than the table lays it out that wide (T2 panel 3), the stored width kept.
- **Find** (`Tables/RowFind.swift`, `EngineeringFindPlugin`, `engineering-find`, shipped after the kit's plugin,
  a plugin value of its own so a list without Find leaves it out): a text a column (`name type`) and a text a rule, by the row's id,
  marked where the row draws it (`ColumnRow`, the one layout of a column's row the render draws by).
  A class's methods are a text each (`Classes/ClassFind.swift`), as the row reads, `create(order) → Refund`, a type note by its name now,
  read again for every class of the file that names a note a commit adds, removes, changes or reaches elsewhere (`RowTypeUsers`, a service of the plugin:
  which classes name which notes, and say which words, in their rows' types, built from the file when Find first asks and followed by each commit after,
  so it costs what the commit touched), each hit drawn where the row draws those words (`RowText.hit`, which an API's and a table's rows are marked by too).
  A folded table shows the rows with hits while Find is open (T6 panel 4: weight_grams peeking, "+37 ›").
- **Keys listed** (`EngineeringPlugin`'s `keyHint`s, only while the kit is on): ↩, Home or End, ⌥↑ ⌥↓, ⌘⌫, ⇧↩, ⌘L and ⌘↓ in a row, ⌥⇥ on a table,
  API or class (its rows as items) and Space on an endpoint (`kitTests`).
- **Sixty endpoints** (K17, E8): Group by Prefix then ⌃⌘↑ folds an API to its groups, each a closed header with its count (LineRows' fold,
  which closes every header); → or Space opens one (the header selected as an item) and ← closes it, the outline keys.
  The arrows of a closed group to one table draw as one, its pill counting them ("writes · 9"), selected whole and deleted as "Delete 9 Arrows";
  a writes and a reads from one closed group (or one row) to one table bow apart; rows opened into one table fan, their pills by their rows (LineRows' bundles,
  Connections' `ConnectionBundle`, Arrows' drawing of it: [line rows](line-rows.md), [connections](connections.md), [arrows](arrows.md)).
  Keys from any tables into one row meet its side apart, a place each up to three, more sharing a place for each mark (alike or not: Arrows' `fanned`,
  LineRows' `RowGathering`).
  Find finds an endpoint by its method and full path (`APIs/APIFind.swift`, `EndpointText`): the method's hits drawn on the chip,
  the prefix's on the group's header (so a word only in the prefix stops on the header once for each endpoint under it), the rest on the row's path;
  a header with no endpoints by its prefix; a closed group shows the rows hit in their own words while Find is open (`APILines.peeks`),
  the header lit for the rest (E8 panel 3).
  CompositionTests' `sixtyEndpointsShippedTests` hold E8's four panels by real presses and the side cases (a writes and a reads on one path,
  two keys into one row, a whole-table end clear of a key, a reads arrow inside its database).
- **⌘L's picker on a table** (`KeyPicks`, the table kind's `ConnectPicks`): it lists the tables and APIs of the whole file first, then every other shape,
  whose pick is a plain arrow (one on another board reached through a pill for it, `editor.connect`),
  and tables' rows too (the picker lists the rows of a shape on another board a pill can reach).
  Opened on a row being edited (LineRows' ⌘L, [line rows](line-rows.md)) it lists them and, by their paths, the tables' columns (Mentions' catalog rows:
  `orders cust`, `orders.cust`); a column picked is the key's far row, a table its primary key's;
  the pick draws the key in place of any the column had (the plan's `prepare` deletes its arrows), step "Connect".
  Opened on the table, a table picked makes the key column for it (`KeyPicks.keyColumnName`: its name lowercased, its spaces underscores,
  singular by English's commonest endings, `_id`, `_2` after a name the table has; typed as the far primary key's type, a serial's an integer, `keyType(of:)`),
  put after the table's own keys (its primary key's columns and those with a key), its key drawn, one step, "Add Key Column" (`TableStyle.addKeyColumnStep`);
  a table with no primary key is joined plainly.
  The rows of a table on another board are listed by what a pill can reach, whatever the pick admits of the table as a whole (one with no primary key lists its
  columns, as it does on the board shown), and a row of a private table says it "will be made public" as the table's own line does.
- **Paste SQL** (K6; `Readers/SQLReader.swift`, `Readers/SQLPaste.swift`, the module's own `Pasting.swift`):
  ⌘V of SQL is a paste reader of the kit's (`registrar.sqlPaste()`, "SQL", recognizing, a draw put: [clipboard](clipboard.md)),
  so it's gone with the kit off and the pasteboard's text is then nobody's.
  It sniffs `CREATE TABLE` (temporary or unlogged too), any case, in the first 64 KB, or a `.sql` file (its text, files before text),
  and reads when one table reads.
  `SQLReader` is pure (Foundation and Model): a tokenizer (identifiers unquoted and folded to lower case, `"quoted"` and backticked as written, `schema.table`,
  the last two parts of three; strings `'…'`, `E'…'` with backslash escapes and `$tag$…$tag$`; comments `--` and nested `/* */`;
  statements split at the `;`s outside them) and a recursive descent of each statement into `SQLSchema` (`SQLTable`s of the kit's `Column`s, their primary keys,
  `SQLKey`s and rules, in the order they were made):
  `CREATE [OR REPLACE] [GLOBAL|LOCAL] [TEMP|TEMPORARY|UNLOGGED] TABLE [IF NOT EXISTS] name (…)`, a column its name,
  its type to the first word a constraint starts with (as written, lower-cased but for a quoted name, one space between words and none in brackets:
  `varchar(255)`, `numeric(10,2)`, `text[]`, `timestamp with time zone`), then `NOT NULL`, `NULL`, `UNIQUE`, `PRIMARY KEY`, `DEFAULT` (its text as written,
  whitespace runs one space, to the next such word or a comma at depth 0, its first token always taken),
  `REFERENCES t [(c)] [MATCH …] [ON DELETE a] [ON UPDATE a]` (a key, the actions the column's `onDelete`/`onUpdate`, lower-cased),
  each after an optional `CONSTRAINT n`; the table's `PRIMARY KEY (a, b)`, `UNIQUE (a)` and `FOREIGN KEY (a, b) REFERENCES t [(x, y)]` (a key a pair;
  none named: the far primary key's at the same place, `SQLKey.target(primaryKey:)`); a table's rules (A table's rules, below:
  `UNIQUE [NULLS NOT DISTINCT] (a, b)`, `CHECK (…)`, a column's own too, `EXCLUDE [USING m] (…) [WHERE (…)]`,
  and `CREATE UNIQUE INDEX … ON [ONLY] t [USING m] (a, b) [NULLS NOT DISTINCT] [WHERE …]` for a table the same text makes), each once;
  `CREATE TYPE name AS ENUM ('a', …)`, which is no shape: each column typed as it (by its name and schema, else by its bare name in its table's own schema;
  before or after the table) is held to its values by a rule of its table, before the table's own, `check (status in ('a', …))`,
  an array's `check (tags <@ array['a', …])` (`holdToEnums`), and keeps its type's name;
  `ALTER TABLE [IF EXISTS] [ONLY] t ADD [COLUMN] …` and `ADD [CONSTRAINT n] {PRIMARY KEY | UNIQUE | FOREIGN KEY | CHECK | EXCLUDE} …` for a table the same text
  makes (pg_dump's keys and rules).
  A pg_dump's `COPY … FROM stdin;` rows are raw lines to the one that is `\.`, passed over whole (an apostrophe or `/*` in a row opens nothing,
  and the keys written after the data are read); a comma inside brackets (`DEFAULT ARRAY[1, 2]`) holds a column together as one inside parentheses does.
  Passed over without a word: a constraint's name, how it's enforced (`DEFERRABLE`, `NOT VALID`, `NO INHERIT`) and what an index keeps beside it (`INCLUDE (…)`,
  `WITH (…)`, its method), `GENERATED …` (identity too: its `BY DEFAULT` is no default), `COLLATE`, MySQL's `AUTO_INCREMENT`, `COMMENT`,
  `CHARACTER SET` and `KEY name (a)` (a column called `key varchar(20)` stays a column), an index that isn't unique, `LIKE`, and every other statement;
  one that doesn't read is skipped whole.
  A column is nullable unless `NOT NULL` or the primary key says otherwise.
  Its keywords are written in upper case (the audit would read a lower-case `references` as References' kind).
  `SQLPaste` writes the program Draw puts down (`DrawPut`, [command line](command-line.md)'s put): a statement a table, laid out by its keys (paste 02, 03:
  a dump's alphabet ran nine keys through other tables; `SQLPaste.laidOut`, through `ReaderLayout.walk`, which Paste OpenAPI's types share):
  from the one most of the paste's keys name (the first made of a tie), a walk that puts each table's neighbors after it,
  the one with most keys between them first, then paste order (a table that keys to it or that it keys to), so each lands after the table it keys to most;
  then from the most named of those left; then put in a grid four columns wide in that order (`ReaderLayout.grid`, U7, UX walk 3 paste-1 and W-paste-1),
  each table in the cell that keeps its keys shortest and clear: a key between cells side by side, one above the other or corner to corner costs nothing,
  a longer one by how far it reaches and twice by each card its straight run passes under, as does a table put on the run of a key laid already,
  and a table with keys still to lay goes where most of its neighbors can still go round it (orders, which four tables key to, in the middle of them),
  the higher row and then the left column on a tie; the columns aligned, each as wide as its widest (`DrawPut(grid:)`, `DrawPut.columns`,
  which the put lays out), an empty cell kept, so no key's run passes under another card; the rows `KitStyle.roomKeptBelow` apart, more than draw's normal gap,
  so opening a pasted table to type a row covers none of the next one's pill before any push (U11, UX walk 4 paste-4-1:
  Draw's `Put.layOut` reads `Registry.roomKeptBelow`, [placing](placing.md)); each table made as wide as its longest line needs (`TableDefinition.wholeWidth`,
  the Tables part's, which Readers uses: the names' inset, the name, its gap, the type, the `?`, the trailing inset; never narrower than a new table,
  at most `TableStyle.mostWholeWidth`, 560, the cap a commit widens a table to; through `DrawPut.Shape.size`, which a found table ignores,
  so a dump's `character varying(255)` and `timestamp with time zone` read whole, paste 03); a table by its title within its schema's database (`within`,
  `public` none: `billing.payments` is the payments in the database billing, else any payments; a paste makes no database), its columns as JSON (`columns:`,
  every member SQL says: a type of several words, a default written null when none, on delete and on update given for a column that has a key in the paste,
  as SQL says them (none when it says none: a key pasted again without `ON DELETE` has none now), and left off a column without one (it keeps its own), no id,
  no unread words) and its rules (`rules:`, `[{"text": …}]`, only where it has some, so a table pasted again without any keeps its own,
  and an enum given a value since is the table's one list of that column's, changed in place), a type's `public.` dropped.
  A table's keys are the edges its statement implies (`DrawPut.Edge`, on `foreign-key`, re-aiming the column's key as a line's `→` does): to the column named,
  else the far table's primary key's, the pasted table's, else the primary key of the table the put finds (`DrawPut.Edge.toRowOfShape`,
  asked of the far shape when the put resolves its names, so the reading holds only the text and is the same wherever the paste lands and whatever is selected),
  else none.
  So the put finds a table by its title nearest first and file-wide, joins its columns by name (`RowsDraw.mergedColumns`: ids kept,
  so the keys bound to them stay; a new one after the column pasted before it, else before the first held one pasted after it; one the paste leaves out kept,
  unmarked), draws a key that's absent, re-aims one aimed elsewhere, leaves a column's key where the paste says none,
  and leaves out a key whose table or row is found nowhere (the column plain; a key the column had stays, so a paste never removes an arrow it can't aim);
  a key to a table on another board reaches it through that table's pill, as a typed one does (K10).
  Two tables of a paste that both fall back to one title (`auth.users`, `users`, with no database auth) are two shapes,
  each found once (`PutFinding.place(excluding:)`: the second finds the next nearest, else is made).
  One step, "Paste SQL", what lands selected (not its keys) beside the selection; pasted again,
  only what it made or changed is selected and said (Clipboard's put, "Updated Table"; a table counts as changed where its record did or a key that starts from
  it was added, re-aimed or let go, which lives on the arrow), and as it is, "Nothing changed", no step (paste 04).
- **Keys typed, as reviewed.**
  A focused line prints a key's target even when the far table has no name yet, as the pill's placeholder (`Table.id`) standing for the row (its run's
  reference), so editing the column keeps the key; a line that reads a key it prints is never one with none.
  A step's name says what changed on the board: a key's words kept before their table existed read as a key when it does,
  and the first edit draws it ("Change Column").
  A table's name typed in `→` is found as draw finds a title (its whitespace folded), nearest first: on the table's board,
  else anywhere in the file (`KitNames.tableNamed`), and after `→` the offers list the key columns of every table a pill can reach as it is (`FarVerdicts`:
  typing never makes a shape public); a key to a table on another board is written in the row's step with the pill for it (`KeyArrows.write` plans it with
  `StandInRoute.placePill` and puts it down in the transaction; a re-aim moves the arrow's far end, whether it is a row or a pill),
  and a column is never its own key (`→ orders.customer_id` on that column: words, no arrow).
  A locked table writes no key (`TableLines.apply` is false for a read-only shape, and the table shakes).
  Rows of a table with no primary key are in ⌘L's picker from a row, the table as a whole is not (it has no row to key to),
  and Itself is not on the primary key's own row (it would key it to itself).
  The key column's name (`keyColumnName`) keeps `status`, `campus` and `analysis` and singularizes `statuses`,
  `buses` and `analyses`. ⌘L in a row has a key hint ("⌘L in a Row": "Connect the Row"), and the menu's Connect, while a row has the caret,
  opens the picker on the row as the key does.
  A name on another board resolves only to a table a pill can stand for as it is (`FarVerdicts`: public; typing never makes a shape public),
  a reachable twin of a private one winning whichever the file lists first; one no pill can reach stays plain words and the row commits.
  Keys written in one step (Paste Columns) look for a pill the step has put down already and land clear of it: two keys to one table reuse one pill,
  keys to two tables put down two that do not overlap.
  A key whose table is gone (the pill stands for nothing) is not on the line, so editing its column leaves the arrow.
  The caret list says which board a table on another board is on, after its column's type.
- **Rows as items and wholes** (K8; LineRows' `Moves` and Selection's items, [line rows](line-rows.md), [selection](selection.md#items-inside-a-shape)):
  a table's columns and rules are items of their shape, selected on the canvas (a click on a row of the only selected table, ⇧ and ⌘),
  and while edited selected whole with ⇧↑ ⇧↓ (T5 panel 3); ⌥↑ ⌥↓ move them ("Move Columns"), ⌫ deletes them ("Delete Column and 1 Arrow"), ⌘X ⌘C ⌘V cut,
  copy and paste them (a cut counting the keys bound to them, "Cut Columns and 2 Arrows"; a column copied carries the key it starts).
  Taken out (⌘V of rows with a shape or nothing selected, the selection's menu's "Move Columns to New Table", the drag K9 gives), columns are a new table,
  `TableLines.takeOut`: its own `id uuid pk` first (none when the columns taken out already hold the key: one named `id`, or any primary key,
  so a table never has two), then the columns, as wide as the table they came from, untitled, its name typed at once (`takeOutEditsTitle`; T5 panel 4:
  "addresses", then ⌘L customers ↩ its key column).
  Every key bound to a moved column follows it (the core's `moveParts`), and a cut column's key comes back under its id where its paste is a move.
  Dragged (K9, LineRows' `RowDragSession`, [line rows](line-rows.md)): rows selected and pressed past the threshold, or a column by its lead,
  its gutter mark (`TableLines.lead`: a primary key's key, a key's link, read from the key index, a unique column's "1", `KitStyle.leadSide` square on the mark;
  a column with no mark has none, so a press there on an unselected table moves the table), at once, selected or not;
  faded where they are while dragged (`KitRows.faded`, every kind of the kit's rows), into another table before the gap ("Move Column",
  T4 panel 3) or onto the board ("Move Columns to New Table", T5 panel 3, its name typed at once).
- **Paste OpenAPI** (K13; `Readers/YAML.swift`, `Readers/OpenAPIReader.swift`, `Readers/OpenAPIPaste.swift`, the module's own `Pasting.swift`):
  ⌘V of OpenAPI 3 is the kit's second paste reader (`registrar.openAPIPaste()`, "OpenAPI", recognizing, a draw put, after SQL's: [clipboard](clipboard.md)),
  gone with the kit off.
  It sniffs `openapi` as a key (`"openapi"`, or `openapi:` at a line's start) in the first 64 KB of the text, or of a `.yaml`,
  `.yml` or `.json` file (files before text, each file an API), and reads when the root says `openapi: 3.*` (a string,
  or the number YAML reads `3.1` as) and has `paths`; Swagger 2.0 isn't read.
  `YAMLReader` (pure, Foundation and Types; `textKeys`: keys whose plain scalar stays its written text, which the OpenAPI reader asks of `version`, `title`,
  `summary` and `operationId`, so `version: 1.0` is "1.0" and `1.10` stays so) reads a subset into Types' ordered `SchemaValue`,
  as Types' `JSONReader` reads JSON (text starting `{`), so endpoints and fields keep the file's order:
  block mappings and sequences (a sequence at its key's indent too; a mapping in an item at its first key's column), YAML 1.2's core-schema scalars (null, `~`,
  booleans in three cases, integers in decimal, `0o` and `0x`, floats with `.inf` and `.nan`; `yes` a string), keys always strings (`200:` is "200"),
  a key written twice at its first place with its last value, single- and double-quoted strings (escapes, folded over lines, an escaped line break),
  `|` and `>` with chomping and an indentation digit, one-line flow `[…]` and `{…}`, comments, `%` directives and a leading `---`, `...`,
  and plain scalars folded over lines; it refuses whole, with a line (`YAMLError`), anchors, aliases, tags, `?` keys, flow over several lines,
  a tab in an indent, a second document and a line where none belongs.
  `OpenAPIReader` (pure) makes an `OpenAPIDocument`: the API titled `info.title`, else the file's name less its extensions (`billing.openapi.yaml` is billing);
  its `version` `info.version`; its server `servers[0].url` with its variables' defaults, the scheme and a trailing slash dropped,
  and its auth the global `security`'s first scheme as the server line says it (`bearer`, `basic`, another HTTP scheme its name, `apikey` and the key's name,
  `oauth2`, another type its word); its endpoints in the file's order (path items and operations by `$ref` followed, as are parameters,
  request bodies and responses, eight hops at most), each its method, full path, `operationId` as name, `summary`, `deprecated`,
  its scope (the operation's `security`: none said `""`, `[]` `none`, else its first requirement's scopes joined by spaces,
  or its scheme's word where that isn't the API's), its path parameters in the path's order then its query's (the path item's overridden by the operation's of a
  name and place; header and cookie ones lost; a query parameter a path parameter has the name of is dropped, as a parameter is kept by its name alone),
  each typed by a component's name, its `format`, else its `type`, an array's its items' and `[]`; its body (`application/json` first, else a JSON media type,
  else the first) and its responses by status in order, each typed by a component's name (a `$ref` with a fragment names none;
  a pointer into the document that leads back to itself, eight hops at most, names none), an array's items' type,
  or a type made for an inline object named for its operation (`operationId` with a capital, else the method and the path's words, `PostWebhooksStripe`;
  `Request`, `Response`, and the status, capitalized, when several responses are inline; a name taken gets a number);
  grouped by `APIGroups.byPrefix` (the Grammar part's, the kit's one grouping rule, which Group by Prefix runs:
  a header for each first path segment two or more endpoints share, in the order met, its endpoints' paths relative to it, the rest first and whole),
  so E1's three stay ungrouped.
  Its types are each `components.schemas` entry by its name, then the inline ones, converted to 2020-12 (`SchemaConversion`):
  `nullable: true` a `null` type (and `null` among an `enum`'s values; beside no `type`, a `$ref` or an `allOf`,
  the schema wrapped as `anyOf` it and `{type: null}`, and a folded root's own `type` allowing it), `example` `examples`,
  a boolean `exclusiveMinimum` or `exclusiveMaximum` the bound itself, `discriminator`, `xml`, `externalDocs`, `x-` extensions, `$schema`,
  `$id` and a root `title` dropped, a `type` JSON Schema hasn't dropped, `required` held to the names its object's `properties` give (and at the root to fields,
  not `$` directives), so Types has nothing to warn of; a `$ref` to anything but a component's schema is `{}`;
  one into a component's `allOf` part follows the fold (a part that is a `$ref` its target, a part's `properties` the component's own, any other pointer `{}`);
  and a root `allOf` folds: a component `$ref` alone is a type it builds on (`isA`), an object's properties and required join the root's,
  anything else stays in `allOf`.
  `OpenAPIPaste` writes the program: the API alone on the first row (an `api` statement by its title, `server:` and `endpoints:` as JSON,
  every member the file says, each endpoint by its full path and `body` null where it has none, `version:`, and made as wide as its rows need to show whole,
  `APIDrawing.wholeWidth`, at most `APIStyle.mostWholeWidth`, through `DrawPut.Shape.size`, which a found API ignores;
  a response's plain `200` is left off its row beside a type, `APIDrawing.showsStatus`, as E1 draws `→ Statement`, and the card and the words keep it;
  each item says `wholeResponses` so the endpoint's responses are the file's, one it drops dropped, where draw's own lines leave the rest;
  the endpoints are a late value too, each body's and response's type bound to its note by id, never by title,
  so an API titled as one of its types still binds to the type), its types below it four to a row, ordered by what refers to what (`OpenAPIPaste.laidOut`:
  `ReaderLayout.walk` over each type's `$ref`s and `isA`, from the type most named, each after the one that refers to it most,
  so Refund lands between Money and Base), each a statement of the kit's card (`OpenAPITypes`:
  a type note the file has by the name stays a note and is pasted onto; in a list without the card,
  the kind New Type makes, `newTypeKind()`; none without Types, the API alone) by its name, as wide as its fields read whole and as tall as they are
  (a note `APIStyle.pastedTypeWidth` wide; the size of one the file has kept),
  `is:` the names it builds on (by their ids, a late value), announced as Types (`DrawPut.labels`), its `schema:` a late value (`DrawPut.LateValue`,
  [command line](command-line.md)): on a note each property, at any depth, titled as the file keys it where the file gives no title (`OpenAPIPaste.titled`;
  an example,
  default, const, enum or `x-` extension is data, left as written: Types shows a field by its title,
  so a body's field reads `payment_id` as the wire and the table beside it say it, E1 panel 4's `total_cents`, never `payment id`, paste 06;
  the reader's schema stays the file's), written once the put has found or made every note,
  each component `$ref` pointed at that component's type (`OpenAPIPaste.pointed`: `urn:uuid:` and its id, a fragment kept; a component no note stands for `{}`),
  and for a type the file had joined onto what it holds (`OpenAPIPaste.joined`: the held schema's members each where they are with the paste's value in them,
  its properties by name, each held one in place, the paste's new ones after; `required` the paste's and the held one's for a property only it has;
  what else only the held one says kept, and Types' `schema:` writer keeps its `$color` and other directives;
  so the same file pasted again changes nothing and makes no step), printed as Types prints a schema (`SchemaValue.pretty`).
  A card's `fields:` go beside it, read from that schema with each type by its component's name (`FieldWords.whole`): one put down after
  the card that names it has no title in the file yet.
  A type statement admits only a shape that is a type (`DrawPut.Shape.admits`), so a plain note of the name is left alone and a type made beside it.
  Draw's JSON items write a path or a header's prefix with no leading slash from one (`orders` is `/orders`), as a line reads one.
  So the put finds the API by its title nearest first and file-wide and joins its endpoints by method and full path (`APIWords.mergedEndpoints`: ids kept,
  a new one under the longest header it starts with, one the paste leaves out kept), and the endpoints writer binds a body's and a response's words to the put's
  type notes, a pill, never an arrow (its admitting reads what the statement writes, so a note the same run gives `schema:` is a type).
  Several files at once are an API each, a type name they share one note, the first file's schema (a late value of a name written twice is kept as a plain one
  is); two of one title (v1 and v2 of a spec) are two APIs, the later titled by its major version as New Version titles one ("Billing API v2"), else numbered,
  never joined into the first with its endpoints dropped (`OpenAPIPaste.titles(of:)`, U7, review R12).
  One step, "Paste OpenAPI", what lands selected beside the selection.
- **A column's card** (K7, `Tables/ColumnCard.swift`, LineRows' card, [line rows](line-rows.md)): ⌘↓ in a column's line shows `TableLines.card`:
  its header the column's name and its mark (key, link, "1"), and type, references, null, unique, primary key, default, on delete and on update,
  every one whatever the column (`TableStyle.typeLine` …).
  Each line writes the column as its line would say it: a type or a default is printed into the line and read back through the column grammar
  (`ColumnCard.retyped`, `defaulted`, `normalized`), so `uuid?` is a nullable uuid, `uuid null` sets null, and words the grammar can't place stay unread;
  on delete and on update kept.
  The type (`ColumnTypeGrammar`) offers what the line offers after a name.
  References (`ColumnReferenceGrammar`, a `ColumnReference`: a row or words) reads the key index,
  the far row by its names now (`accounts.id` after customers became accounts, T4 panel 1), and writes the line's key: a row names the key,
  made or re-aimed (the same arrow) or kept where it's the board's, emptied it's taken out, and words that name no row stay the line's `→ words`, no arrow;
  it offers what follows `→` in the line.
  Null, unique and primary key are toggles; on delete and on update choices of SQL's actions (`TableStyle.keyActions`: no action, restrict, cascade, set null,
  set default; none held shows no action, faint).
  Steps: Change Column, Add Key, Change Key, Delete Key, and Change Key Action when only on delete or on update changed (`TableLines.onlyKeyActions`,
  `TableStyle.changeKeyActionStep`).
 A references line read as the line's `→` reads it: a typed arrow is not part of the target, the first word after it is,
 the other words stay the line's own once (`ColumnReference.row(_, rest:)`).
 Its pill (a key's target) is the hue made for the canvas, following the appearance (`LineLooks.cardKeyFill` …),
 since the bubble follows it where a table's paper does not.
  A key hint, "⌘↓ in a Column": "Show the Column's Details".
  A rule has no card: its line says all of it.
  The line's label `references` is spelled as References' plugin id, so it is one of the audit's ordinary words ([build](build.md)).
- **An API's lines** (K12; `Grammar/EndpointGrammar.swift`, `APIs/`).
  The Grammar part's `EndpointGrammar` reads a row (`scan`: each word's role and UTF-16 range, the path's parameters' ranges):
  a line whose first word is a method (any case, printed in capitals: GET, POST, PUT, PATCH, DELETE, HEAD, OPTIONS, TRACE) is an endpoint,
  `METHOD /path/{param} [(Body)] [→ [status] [Response]]`, each bracketed part left out as it may be (a status three characters, a digit then digits or X,
  or `default`; a body a bracketed run, one typed open running to the arrow, so a name of several words is whole as it's typed; after `→` a status,
  a type or both, a type of several words quoted, and one a status would read, `Default`, `404`, quoted too, U5, R36); a path alone with no method is a header;
  anything else an endpoint with what it can't place unread, in order, so printing loses no word (`losses`, the corpus in `apiTests`);
  `canvas draw` says those words, a sentence a line, with what to write, when the statement changes the rows and the endpoint doesn't hold them already
  (`APIWords.unread`, from the same `scan`).
  `ServerGrammar` reads the server, its first word the host, the rest how a client signs in as written (bearer, basic, apikey NAME, oauth2 its schemes).
  `APIGroups` is the grouping every writer of whole paths shares: a group is a header and the endpoints after it up to the next, membership by order,
  a member's full path its header's prefix joined to its own (`/orders` and `/{id}` is `/orders/{id}`, `/` alone the prefix itself),
  a whole path put under the longest header it is under by whole segments and that says it back (`fits`: `/orders/` isn't under `/orders`,
  where `/` would say `/orders`, nor is `orders`, with no slash, U5, R17 and R35), at that group's end and written relative to it,
  else at the top after the endpoints under no header; joined by method and full path (`index(of:_:in:)`, one pass).
  What changes the rows keeps each endpoint's full path where the change isn't about it (`regrouped`): a header taken out alone (⌫ on its emptied line,
  draw's `delete`, retyped as an endpoint) leaves its endpoints the full paths they had, written relative to the header they fall under where that covers them,
  whole under none, else put where a whole path goes; a header moved (⌥↑ ⌥↓, `movingGroup`) takes its endpoints, past the group it passes;
  an endpoint moved across headers keeps its own path (a file between folders) but one that leaves every group takes its prefix along;
  only retyping a header moves its members' full paths with it.
- **Written as lines** (`APIs/APILines.swift`): `APILines` is the API's `LineModel`: its server LineRows' fixed first line (`LineFixedLine`:
  placeholder "server", step "Change Server", the schemes offered after the host), its rows `endpoints`, a header's role `header` (`isHeader`,
  so a fold can close it), each member's line and a header's prefix indented past the chevron (`indent`),
  the "›" on the row with the caret (`showsCardChevron`).
  `APILineGrammar` draws the method in its chip, the path in code with its parameters in the method's color,
  a body's and a response's type in the type's pill (dashed while it names no type note), brackets, the arrow and the status grey;
  it offers the methods at a line's start, for a path's segment the file's tables by name (lit) and what the API's other paths go on with past what's typed (E2
  panel 1: `refunds`, table; `refunds/{refundId}`, path), and after `(` and after a response's status the file's types, nearest first, each in its color's chip,
  then "New type X" last, an action, highlighted (`LineOffer.action(_:_:isDefault:)`) while no type's name is or starts with what's typed, case aside,
  so a path's stem ranking NewRefund first never takes Return from the type being named (apis 16, 17; E3's "nothing else is called so");
  the caret come to the end of a dashed name (↑ onto the row, ⌘→) opens its offers again (LineRows' field, [line rows](line-rows.md)),
  so the type is a Return away (apis 18 to 21).
  A commit joins the line onto the row (`merged`): what only the card says (name, summary, scope, parameters' types, responses past the first,
  deprecated) stays.
  A full path pasted into an API with headers goes under the longest header it starts with (`placing(pasted:)`), the block still one Paste Endpoints;
  a header that comes with its endpoints goes in whole where a group can stand without taking another's endpoints (at the first header from where it was wanted
  on, else at the end).
  Every move of its rows keeps each endpoint's full path, as the line editor does, through the model LineRows' moves go through (K9;
  the K8 and K12 landings met in the merge): an endpoint moved (`applying(.move)` in a line,
  `reordering` for rows selected as items or dragged) under no header takes its prefix along,
  under a header that covers its full path writes the rest of it (so ⌥↑ above the first header and ⌥↓ back is exact), under another header keeps its own path,
  as a file moved between folders; those a header lands among or leaves keep their full paths; a header moves with its group (⌥↑ ⌥↓ pass a whole group),
  and the first header, with endpoints under none above it, goes up a row a ⌥↑ (`APIGroups.adoptingAbove`):
  the nearest of them its prefix covers becomes its first endpoint, written relative to it, those it doesn't cover stay above it,
  and with none it covers it stays (UX walk apis 31 to 33); a header put in among rows (`applying(.add)`: typed,
  or pasted with its endpoints) regroups them as a header taken out does (`APIGroups.regrouped`): each endpoint after it keeps the full path it had,
  written under it where it covers it, and one it doesn't cover (`GET /customers/…` under `/orders`) goes where a full path of its own goes (`APIGroups.place`),
  never adopted, all in the one step, Add Path Prefix (apis 28 and 29: the stored full names were once doubled, `/orders/orders/{id}`);
  draw's header (`mergedEndpoints`) goes last, among no rows; draw's endpoint goes in its group by the columns' rule (`place(_:in:after:before:)`:
  after the one written before it, else before the first held one written after it, else last); what moves out (a cut, a copy, a take-out,
  a drag) is the rows as they stand alone, each endpoint its full path and a header taken with its endpoints still theirs,
  and goes into another API as a paste does (`placing`).
  Taken out (⌘X then ⌘V on the board, the selection's menu's "Move Endpoints to New API", a drag onto the board) they are a new API (`APILines.takeOut`:
  served where it was, as wide, untitled, its name typed at once, `takeOutEditsTitle`); one endpoint alone is an endpoint of its own ("Take Out Endpoint", K16,
  below).
  The line's chip is the chip at rest, its padding and corners and all (`style.chipPadding`, `APIStyle.fieldChipPad` = `chipPadding`:
  the field leaves that room before the method, so its rounded left end is drawn where the resting chip's is; U11, UX walk 4 apis-4-1;
  [line rows](line-rows.md)).
  An endpoint's lead is its method chip (decided 21; `APILines.lead`, `APIDrawing.chipRect`): a press there drags the row at once,
  a click pops its method menu (K16, below).
  A row's VoiceOver label counts it among its own kind ("Path Prefix 1 of 2", "Endpoint 3 of 7").
  Steps: Add Endpoint (Add Path Prefix for a header), Paste Endpoints (Paste Path Prefixes where every row is a header), Change Method (the method alone),
  Add Path Prefix too for an endpoint retyped as a header (the rows after it keep their full paths), Rename Path Prefix (a header retyped:
  its members' full paths follow, nothing else written, E5 panel 1), Change Endpoint, Delete Endpoint, Delete Path Prefix,
  Delete Endpoints (Delete Path Prefixes where every row is a header, as `headerNoun` names a block of headers), Move Endpoint, Move Path Prefix.
- **Bodies are types** (`Rows/RowTypes.swift`, which a class's arguments and returns and a type's fields go by too, decided 24: a pill, never an arrow):
  a body or a response is a `TypeRef` to a type of the file (the kit's card, or a type note);
  its words bind to the run's reference (printed or picked) where that is a type,
  else to the type of that name nearest the API (`TypeIndex.types(named:)`: on its board, else the file's first); the words are the whole name,
  a body's bracket and the card's lines taking every word and a response's quoted after its status.
  Words written before their type was made, or a type made another way since, are bound at rest (`resolved`: the type called so),
  and so are words whose stored note is no type now (deleted and made again, or a ref copied from another file:
  the stored shape is used only while it is a type, U5, R18), so the pill is solid and a printed line carries its note.
  A type's likelier offers come first among those a typed word matches alike: the types the API names already,
  those with a word of the path's last segment in them (`refunds` offers NewRefund before NewOrder).
  The pill reads Types' name now (`TypeChips.label(forType:named:in:onPaper:)`, the light appearance's roles on the paper) in one blue,
  as every type's name on the kit's cards is (`RowTypes.typeLook`, `typeColor`: an editor colors all type names alike, and what tells two apart
  is what they're called), but for a type given a color of its own (`TypeIndex.hasOwnColor`), which is named in that;
  it is
  dashed with the words while they name none (E3 panel 2).
  "New type Problem" (`LineAction`, done by Return, or Tab, which picks either) makes the type, a card of the kit's
  (`editor.newType(named:of: TypeCard.kind, besides:givingType: false, editing: false)`: no instance of anything, put down settled,
  nothing selected or edited) beside the types the API names on the board shown, else beside the API,
  and the words stand for it as the line or card line is written, one step, "New Type", the caret kept (E3 panel 3).
  Without Types every type is a dashed pill and none is offered.
- **An endpoint's card** (LineRows' card, K7): ⌘↓ in its line or a click on the "›" at its row's right: name, summary, auth (its scope, code),
  a line a path parameter of its full path, its header's prefix's first (`{workspace}` under `/{workspace}`, then `{id}`, its type;
  a type set keeps the parameters in the full path's order, and the types a body or response offers rank by the full path's stem, U5, R16),
  body (`TypeNameGrammar`), responses a line each (`ResponseGrammar`: `201 → Refund`, `409 Problem`, `→ Order` for a type alone, the arrow optional,
  Return after one opening another, the types offered after the status, "New type X" last; the body printed with its arrow as the frames draw it),
  the card 360 wide (`LineCard.width`) and only the field with the keyboard slid to its caret, its method, a choice ("Change Method"), and deprecated,
  a toggle ("Deprecate Endpoint", K16).
  The header names the endpoint by its method and full path.
  A header has no card.
  Key hint "⌘↓ in an Endpoint".
- **An API's full page** (`api.fullPage()`, LineRows' page, [full page](full-page.md)): ⌘↓ on the API opens every endpoint written out in the window,
  the server and auth over them, each endpoint its path whole and its card's lines.
  `APILines.pageHeading` prints a row with its header's prefix and takes it off again as it is kept (`kept(_:under:)`), so a path typed whole under
  `/orders` is stored `/{id}`; the list says the short one, under the prefix.
  What a row is under is read once for all of them (`APIPaths`).
  A relation's target is a pill, on the page and in the card, and ⌥⌘↩ or a double-click goes to it.
- **An API at rest** (`APIDefinition`, `APIStyle`): the table's paper; the server line (the host in grey code, "server" faint and slanted while there's none,
  a lock and the auth at the right, a hairline under it); a row 24 apart: a header (a chevron, down while open, right while a fold closes it;
  its prefix in code; its endpoints' count at the right) or an endpoint (its method in a chip, bold white caps,
  the frames' hue made dark enough for white text at 4.5, `APIStyle.chipFill`; its path in code, its parameters in the hue made to read on the paper at 4.5;
  its unread words after; at the right its body's pill, `→`, the first response's status (not a plain `200` beside a type, which says it:
  `→ Statement`) and type's pill, laid from the right; the pills give way before the path's least room, `APIStyle.pathLeast` (its own width, if less):
  the body's first, then the response's, `APIDrawing.shown`), a member indented 18.
  While a header's prefix is typed its chevron and count stay, the band behind the line with the caret a little clear (`APIStyle.bandAlpha`, E5 panel 1);
  the "›" takes its room when the shape is laid out as wide as the line.
  Zoomed out: the paper, a bar for the server and a bar a row (a path's, a header's prefix) in one fill, each method's bar in its chip's color,
  one fill a color (K17, E8 panel 4); under 3 view points a row, the paper alone.
  Its parts are its rows (`PartedShape`): an endpoint by its method and full path ("POST /orders/{id}/refunds", a `.chip` lead, standing alone,
  kind word "Endpoint"), a header by its prefix ("Path Prefix").
  VoiceOver: "orders API, API", its value "7 endpoints"; a row "Endpoint 2 of 7", its line the value, its help "POST /orders/{id}/refunds, createRefund";
  the server's line "Server".
- **Ways in to an API**: the API tool (`curlybraces`; an editing placement: untitled, the caret in its name, Return to its empty row, E1 panels 1 and 2),
  `/api [NAME]` (with no name the board's and " API", `editor.accessibleBoardName`, E1 panel 3; titled, edited at its empty row; "Add API"),
  ⇧↩ beside an API (the core's insert beside, "New API Beside").
- **`canvas draw`** (`APIs/APIWays.swift`): `server:` takes its line (`"api.shop.dev/v1 bearer"`),
  `endpoints:` lines with whole paths (a path alone a header) or JSON items with the card's fields (a header `{"header": "/orders"}`,
  a type as words or `{"words"}`, a method in any case), joined onto the API by method and full path (`APIWords.mergedEndpoints`): a header by its prefix,
  kept where it is, a new one among the headers as it is written, with the endpoints it covers that no header as long does (`APIGroups.adding`);
  an endpoint read over the one it names (its responses replace the held ones in order, the rest kept; a line's endpoint leaves its card's members alone,
  and a body it doesn't give is taken out), or put under the longest header its path starts with, else at the top; a new id where another row has it.
  A type's words that are a note with a schema in the file (the same script's too) are bound to it, a name two answer to refused (`ambiguous_title`).
  Run again, `unchanged`.
  `canvas kinds` says each takes `a line (host[/path] …)` and `lines (METHOD /whole/path/{param} …)`.
  The skill's `reference/engineering.md` teaches it.
- **What an API does** (K14; `Model/Relations.swift`, `Rows/RowLinks.swift`; arrow-look 2.1-2.3, decided 6, 10, 25; a class does the same, below):
  three channels the kit declares, each a connection's relation with a title, its pill on the line (Connections' `ConnectionPillsPlugin`;
  `calls` says nothing on one line, `isSaidOnLine`) and its row in the one release list: `Writes` (`writes`) and `Reads` (`reads`),
  from an endpoint's row to a table as a whole (`isOnEveryChannel` false: a subboard, open to every channel, is no table), and `Calls` (`calls`),
  to an endpoint's row, a method's, or a class as a whole (`isOnEveryChannel` false: a subboard, a note or a frame is called by nothing,
  so a card's line can always say where a call goes), which any kind with dots may start (`anyKindMayStart`: a note, a frame, a subboard,
  as E5's storefront calls the API) and an endpoint, a method and a class start as well.
  An API's rows have ports on all three (`partPorts`, calls first so the dots are calls' blue and a drag onto another endpoint calls it,
  writes and reads `.source`), a path-prefix header none (its part frame isn't connectable: no dots, no end let go on it, [connections](connections.md));
  a table takes writes and reads on its sides as a target, starting none there.
  A drag from an endpoint's dot onto a table draws the arrow plain from the row to the table, and the release list offers writes and reads (E4 panels 2 and 3),
  a pick "Change Relation"; onto another endpoint it is calls at once.
  **Tints** (`KitStyle.writesTint`, `readsTint`, `callsTint`, the same in both appearances, each its channel's dots too):
  Palette's swatches of the frames' hues (reads #3A9E4F, writes #D23D86, calls #2C72DB) made dark enough for white words at 4.5 (`Swatch.reading`),
  which reads at 3 on both canvases (the Connections tab lights' rule); calls' blue was the accent's own hue (1.4° off the system blue),
  so it is turned 16° off it toward cyan (`KitStyle.accentClearance`), clear of Find's orange as the other two are: the lights audit,
  held by EngineeringTests' `relationTests`.
  **⌘L from an endpoint** lists first what it writes, reads or calls, the file's tables (whole), endpoints and methods (of any API or class, on any board,
  found by their own name and by their path through their API, `stripe ref`) and classes, then every other shape,
  which a plain arrow joins (the picker's own rule, Connections' `Reach`; the kit says nothing of it); never a column or a header;
  a pick is "Connect" (to a table: plain, and the release list asks writes or reads; E7 panels 4 to 7);
  an endpoint on another board is reached through a pill for that endpoint (K10's row pills), which draws the method's chip as the row does (References,
  from `PartLead.chip`'s color); from the API as a whole the same list, every pick plain, and Itself; from an endpoint of its own, that endpoint's row.
  **The card's relations** (`APILines.card`, its last line, "relations"): a list of lines (`RowLinkGrammar`, LineRows' `list(_:grammar:get:writing:)`,
  written apart from the row), `writes refunds`, `reads payments`, `calls Stripe API.POST /v1/refunds`, the relation's word in its pill,
  read from the arrows leaving the row on the three channels, those on the board shown only and each once (Topology's edges, resolved through pills:
  `RowLinks.held`; an arrow on another board from a pill of this row is that board's, and one carrier a pill that finds several shapes carries is one line) and
  printed with live names, standing for what they name; offers: the three relations at a line's start,
  the file's tables after writes and reads (`KitNames.tables`, nearest first, each with its board as Boards calls it, the board shown's too, lit:
  `refunds  shop`), what can be called after calls (the file's endpoints, with their API, its methods and its classes, lit; never the row itself);
  a line left changed writes the arrows, one step named by what changed (`RowLinks.write`):
  one made "Connect" (to a shape on another board through a pill there, reused or put down beside the API: typing never makes a shape public),
  its relation alone changed "Change Relation" (the arrow kept), re-aimed "Change Connection" (the same arrow bound anew at its far end: its id, label,
  color and bend kept, on the line's relation; two lines alike make one arrow), taken out "Delete Arrow";
  words that name nothing make no arrow and print nothing, and a line edited into words that read to nothing refuses (the shape shakes,
  the typed words stay) while a value would go with it: a mistyped name never costs an arrow.
- **Rows across boards keep their arrows** (K14): rows cut or copied on one board and pasted into a shape on another bring their arrows back through pills there
  (Connections' `reachingFarEnds`, which LineRows' landing asks: a key to a column through a pill for its table,
  a call through a pill for the endpoint it calls), only an end no pill may stand for being left out; a paste out on its own, into a new shape,
  does too (the pill lands against the new shape's planned box: `placePill(planned:)`).
- **What agents read** (K18; the module's own `EngineeringAgents.swift`, `EngineeringAgentsPlugin`, `engineering-agents`, shipped after `EngineeringFindPlugin`,
  after Queries, and in no kit: words never switch, so a file with the kit off is asked about its tables as one with it on; `Agents/`):
  `:route("POST /orders/{id}/refunds")`, a `reads: .file` text word (argument `route`, `RouteWord`),
  is the APIs with an endpoint of that method and whole path (`RoutePattern`: an optional method in any case,
  then one path whose segments are words or parameters; a parameter matches a parameter of any name and never a word,
  a query string and a trailing slash are no part of it, words with no path or two paths make no route and are refused as `bad_argument`
  (`RoutePattern.refusal(of:)`, through the point's `refusing:`), a parameter inside a segment (`{name}.json`,
  `{year}-{month}`) is anonymous too and an endpoint with no path yet matches no route; an endpoint's whole path is `APIGroups.fullPath`,
  so the header it's under counts), each row's member `routes` the whole names it matched; an endpoint taken out of an API (the `endpoint` kind,
  K16) matches by its one endpoint's method and path, which is whole, and is the row (`RouteWord.routes`).
  The kinds' parts are named for queries (`queryPartNames`: a column by its name, a rule by its text, an API's row by its whole name, a method by its name,
  an `endpoint`'s one row by its method and path as its API named it, read off the record),
  so a connection's end bound to a row says `"row"` ([queries](queries.md)).
  It says which stand alone too (`standAlone:`: an API's endpoints, not its prefixes, a class's methods, and an `endpoint`'s one row;
  a column and a rule are read with their shape), so `:downstream-of`, `:upstream-of` and a hover follow one request row to row:
  from `POST /refunds` to the table it writes and the endpoint it calls, and no further along the table's keys,
  which a hover on the table follows (CompositionTests' `requestPathShippedTests`, `RequestPathShippedTests.swift`; [neighbors](neighbors.md#the-hover)).
  A column reads as its name (`Properties(readsAs: "name")`), a `TypeRef` as the name of the type it names now (`namedBy: "shape"`, `x-canvas-named-by`,
  the names read before the test holds: a rename changes what `[endpoints.body=…]` finds, with nothing written to the APIs) and its words only where none,
  a rule as its text (KindSchema's `x-canvas-reads-as`), so `table[rules^="check"]` and, for a value a column may hold,
  `table[rules*="paid"]` read as a person means them.
  `--ask` is told three blocks (`KitAskFacts`, `queryAskFact` tags `tables`, `apis` and `classes`): `<tables>`,
  a table a line in file order (`orders (in "shop"): id uuid pk; customer_id uuid → customers.id`, each column its name, type, `null`, `unique`,
  `default` (the word, never its value) and `pk`, never a word it kept unread,
  and its key from the key index written with the target table's name as the block names it (`#` and the id for an untitled one),
  then each rule as its kind and the columns it names (`RuleGrammar.summary`: `check (status)`, never a value in it); the database it's in by title,
  only where the container is a Database; an untitled table `#` and its id); `<apis>`, an API a line (its title, its server as `ServerGrammar` prints it,
  `deprecated`) and its endpoints a line each (`- ` and `EndpointGrammar`'s line with its whole path,
  a body's and a response's type as the card names it now (`RowTypes.printed`), no unread words, a row with no path yet left out, then `; writes "refunds"`, `;
  reads …`, `; calls "billing API" POST /v1/refunds` from its row's outgoing edges, in that order whatever order the index holds them in, and `;
  called by …` from its incoming calls, each once); an endpoint taken out of an API is an API of one route, `createRefund (endpoint)` and its line,
  written by the one helper an API's rows are (`KitAskFacts.line(of:in:)`); and `<classes>`, a class a line,
  with what it does as a whole where its arrows name no method, and its methods a line each the same way (`- create(order, amount: Int) → Refund;
  writes "refunds"; calls "PaymentsGateway" refund; called by "orders API" POST /orders/{id}/refunds`), one with no name yet left out;
  each block ranks the shapes that share a word with the question first (`KitAskFacts.words`: letters and digits, `customer_id` two words), then file order,
  at most 8,000 characters (`blockLimit`, as `<fields>`), whole shapes while they fit with a last line naming the rest (`and 3 more tables: …`),
  one shape too long alone keeping the lines that fit and `- and N more`, and a first line too long itself (a table of hundreds of columns) cut at a `;
  ` with its name kept and `; and N more`.
  Names, types and paths only: never a note's text or a value.
  `Shipped/ask-prompt.txt`'s "Tables, APIs, classes and states" section teaches the four relations and their direction, and that a question about a column,
  an endpoint or a method finds its table, API or class (`table[columns.name=…]`, `:route`), or the endpoint where it is taken out on its own (kind `endpoint`,
  which `:route` finds too: U10), or its arrows (`arrow[channel=…]`).
- **Changing and retiring an API** (K16; `APIs/APIChanges.swift`, `APIs/EndpointDefinition.swift`, `APIs/EndpointLines.swift`; E3 panel 4, E5 panels 2 to 4,
  E6 panels 2 and 3; decided 20 and 21).
  **Change Method**: the method chip is the row's lead, so a click on it pops the method menu (`EndpointMethods.popUp`: GET, POST, PUT, PATCH, DELETE as chips,
  `chipImage`, and the one it has if another, the current checked and highlighted so Return keeps it, hung from the chip, `editor.popUpMenu(…, highlighting:)`;
  a locked API shakes and pops none), a drag on it takes the row out or into another API; its keys are the card's method line (a choice, before deprecated),
  Change Method ▸ in the selection's menu for endpoints selected as rows or an endpoint of its own (`RowsMenuGroup`, beside Take Out Endpoint,
  the method they all have checked), Space on a row selected, or on an endpoint of its own selected whole (Selection's lead press, `pressWhole`,
  the chip's menu; the Keyboard Shortcuts window lists it, "Space on an Endpoint", `keyHint(…, while: .canvas)`), and typing over the method in the line,
  each announced by the line's write or the menu's; every one is "Change Method" (`EndpointMethods.change`, or the line's `onlyMethod`).
  VoiceOver hears the chip as a button after its row, "Method, PATCH" (`LineModel.leadAction`, Selection's `leadTitles`).
  **Deprecate Endpoint**: the card's deprecated (Space), one step named by what changed (`onlyDeprecated`: "Deprecate Endpoint",
  and "Undeprecate Endpoint" turned off); a deprecated row draws its chip hollow, its edge and caps in the method's color at `APIStyle.deprecatedChipAlpha`
  (55%), and the rest of its words at `deprecatedAlpha` (45%, `APIDrawing.fading`: one layer the size of the row, none again inside an old version,
  which fades its content once); zoomed out its bars are faint (the row's in an API's skeleton, an endpoint's); VoiceOver hears it ("POST /x, createRefund,
  deprecated" on its row, "deprecated" in an API's or an endpoint's states); the arrows into it are as they were, ink and unmarked (no check of any kind).
  While a row is edited its line shows the chip filled until Escape: the line is read from its text alone, which knows nothing of the row's flag,
  and what the card toggles is written as it is toggled.
  **New Version** (`/new-version`, Shape ▸ New Version, `.newVersion`; said once, the bar's words where `/new-version` ran it, `isSayingStep`;
  `editor.newVersion(of:)`): one step, the API deprecated (an old version: everything on its paper at 45%, the paper and its title pill as ever,
  its skeleton's bars too), and a copy put beside it, on the side of the old one that faces what the arrows copied onto it reach, or below it,
  never its far side, so its writes and reads never cross the old version's rows (`PlacingStyle.sides(of:facing:)`, U7, UX walk 3 evolve-1);
  where Insert puts one only with no arrows copied; selected, its title's trailing `vN` bumped else " v2" added (`APIVersions.bumpedTitle`; untitled, "v2"),
  its server's trailing `/vN` bumped (`bumpedHost`), its version's first number bumped and the numbers after it 0 (`bumpedVersion`: 1.4 is 2.0, v2 is v3),
  its rows under their ids; each arrow that starts at one of its rows (Topology's edges on the board, `isConnection`,
  the source part one of its rows) copied onto the copy's row, its far end as it was, and the arrows into the old one left (a storefront still calls v1).
  Several APIs at once place each copy clear of the copies before it (`Surroundings.near(_:avoiding:)`, Draw's).
  The twins hold the same row ids, so a cut's paste decides it is a move not by some shape holding the rows but by the shape they were cut from or the one a
  first paste put them in (LineRows' `RowCuts`).
  A locked API refuses it, and shakes.
  **Group by Prefix** (`/group-by-prefix`, Shape ▸ Group by Prefix, `.groupByPrefix`; `editor.groupByPrefix(_:)`, `APIGroups.groupedByPrefix`):
  the endpoints by their full paths, in order, through `APIGroups.byPrefix`, the kit's one grouping rule that Paste OpenAPI runs (a header for each first
  segment two or more share, in the order met, the rest first and whole; a header says back every full path under it,
  its prefix the segment with a slash after it where more of its paths end in one, Django's `/orders/` and `/orders/{id}/` under `/orders/`,
  and a path it can't say, `/orders/` beside `/orders`, `orders` with no slash, stays whole, so `/orders` and `/orders/` stay two endpoints through a paste, U5,
  R17 and R35); one that changes nothing makes no step and says "Nothing to group" (U8, R55); a header of a prefix the API had keeps its id,
  one no group has goes (`removeParts`); an API it changes nothing in (E1's three) makes no step;
  VoiceOver hears the step and how many groups ("Group by Prefix, 7 groups").
  **The `endpoint` kind** (`StandaloneEndpoint`: `frame`, `endpoint`, an `Endpoint` with its path whole and the id of the row it was; complete at version 0,
  `endpoint.v0.json`): one endpoint taken out of an API (a drag by its chip onto the board, the selection's menu's "Take Out Endpoint",
  ⌘X then ⌘V with a shape or nothing selected: `APILines.takeOutShape`, `takeOutStep`), so what was bound to the row is bound to it, and it's selected whole;
  several are still a new API.
  Titled by its endpoint (a derived title, `EndpointStyle.title`: its name, else its method and path, bars zoomed out), no tool, never typed into;
  drawn as the row's card open on the kit's paper (`EndpointCard`: the chip, the full path, a lock and the scope; a hairline,
  a line a path parameter's type and the body; a hairline, a line a response), its one part its row on its first line (an arrow to it meets that line),
  with a row's dots and ⌘L picks (`EndpointPicks` reads either kind), listed among the file's endpoints for a card's calls.
  It is written as lines for moves only (`EndpointLines`, `goesWithItsRows`): its row is an item, its chip its lead (the same menu;
  dragged onto an API it lands as a row under the longest header, "Move Endpoint", the shape gone with its row, `APILines.takesRows`),
  its row cut or deleted takes the shape.
  Its one part is all it is (`PartName.isItsShape`), so it is mentioned as its row: the `@` picker lists its row (by its name too),
  draw's `@[createRefund]` writes the row, and a mention of the shape as a whole is drawn as the row is (the chip and the path); put back into an API (dragged,
  a cut's paste, `moveRows`), every mention of it, as a whole or at its row, on any board, and a pill for it, name its row there ([mentions](mentions.md),
  [line rows](line-rows.md), U10).
  VoiceOver: "createRefund, Endpoint", its value "POST /orders/{id}/refunds".
  **Deletes**: an API and an endpoint take their bound arrows (`TakesBoundShapes`), as tables do:
  ⌫ on an endpoint's row "Delete Endpoint and 3 Arrows" (LineRows' `removeParts`, which reaches arrows through a pill for the row on another board too),
  ⌫ on an API "Delete API and 3 Arrows" (the arrows on its board); a pill for one of its rows on another board then stands for nothing,
  dashed (References' missing look), its arrow kept (E6 panel 3).
- **A class** (the owner, 2026-12: "it's missing an obvious thing: some collection of methods that can have arrows just like API services are;
  API to class to another class to a database, from Rails to NestJS to microservices"; `Model/CodeClass.swift`, `Grammar/MethodGrammar.swift`, `Classes/`):
  the `class` kind, a name and its methods (`CodeClass`: `frame`, its width alone its own; `methods`, a `ClassMethod` each: `id`, `name`, `arguments`,
  nil where its line writes no brackets, a `MethodArgument` each (`name`, `type` a `TypeRef?`), `returns` a `TypeRef?`, `summary`, only its card's,
  and `unread`), complete at version 0.
  **One kind for all of it**: a controller, a service, a model, a job, a module, a gRPC service and a consumer are each a class,
  and nothing on the card says which, since the name does and a mark would be a choice asked for at every one; it holds no fields,
  since a class's data is a table's or a type's.
  Not built: code pasted, fields, a role.
  - **The grammar** (`MethodGrammar`, pure): `name[(argument[: Type], …)] [→ Type]`.
    People write a method as their language does, so the words are taken as they come: the name is everything before the brackets (`self.find`, `async run`,
    `Refunds::Create.call`, `cancel!`), what it gives back follows `→`, a colon after the brackets (TypeScript, Kotlin, PHP) or `returns` (gRPC),
    a Ruby keyword argument's colon types nothing, a declaration's closing punctuation is left out,
    and words between the brackets and the arrow are kept (`unread`: `throws`).
    It prints back losing no word (`methodGrammarTests`, a corpus of languages held to the no-loss law),
    `normalized` is a method as its line would read it back (what `canvas draw`'s JSON keeps), and `merge` joins by id, else name.
    `TypeWords` finds the one name in a type's words (`Refund` in `Promise<Refund[]>`, `List[Refund]`, `*Refund`), so that is what names a type note,
    and a rename is written in its place.
  - **At rest** (`ClassDefinition`, `ClassStyle`, `MethodRow`): the kit's paper; a strip of 16 at its top, the class as a whole,
    where an arrow to it comes in (`ShapeGeometry.line`; all of a class with no methods, which is that strip under its name, 32 tall),
    and a band of 10 over the rows; then a method a row, 24 apart, in code: its name in ink, what it takes in grey (an argument's type in its note's ink),
    and at the right `→` and what it gives back, a type note's pill else grey words.
    Where a row is longer than its class is wide, what it takes is cut first, then what it gives back goes, and its name last (`MethodRow`, which the render,
    Find and `wholeWidth` all lay out by); its methods make it as wide as they read whole,
    what each gives back measured as the pill it would be in too (`mostGiven`), so a type note that comes after cuts nothing, at most 620 (`mostWholeWidth`),
    260 at least.
    Its pill is ink on the secondary grey with a cube.
    Zoomed out, a bar for a name and what it takes and one at the right for what it gives back.
  - **Its methods are its parts**, each standing alone (`PartName.standsAlone`: a plain arrow ends at it, a pill on another board is for it,
    a hover follows it) and, unlike an endpoint, **read with its class away from it** (`isReadWithShape`, the core's): `RefundsService.create` in a mention,
    a pill and the `@` picker, "create in RefundsService" to VoiceOver, since `create` alone says nothing.
  - **Written as lines** (`ClassLines`): a method a line, code as at rest; offers after a colon in the brackets and after the arrow, the file's types,
    then "New type X" last, offered where the name looks like one of the person's own (a capital, and no language's:
    `TypeWords.looksLikeTheirs`) and never Return's by default (most types a method names are the language's, so a list of nothing else opens with none lit,
    [text editing](text-editing.md)); the first row of an empty one says "method", faint (`firstRowPlaceholder`).
    Steps: Add, Rename (the name alone), Change, Delete, Move Method, Paste and Delete Methods.
    Taken out onto the board, methods are a class of their own, its name typed at once; into another class, rows of it, with their arrows.
    **Its card** (⌘↓): its summary, and `relations`, a line each, `calls PaymentsGateway.refund`, written as an endpoint's are (`RowLinks`).
  - **Ways in**: the Class tool, C and Insert ▸ Engineering ▸ Class (untitled, its name typed first, Return to its first row), `/class NAME` (titled,
    at its first row; also found as `/service`, `/controller`, `/model`, `/job`, `/worker`, `/repository` and `/handler`, `SlashCommand.otherWords`,
    listed as `class`), ⇧↩ beside one, and ⌘L and a drag from anything that calls (below).
    `canvas draw`'s `methods:` (`ClassWays.swift`): lines, or JSON items for a summary, joined by name; a line says all a method takes and gives back,
    so one written again without them loses them, and a name two methods have (an overload) is joined in order.
  - **What calls what**: a class takes `calls`, `writes` and `reads` at its methods' rows and as a whole ([connections](connections.md),
    a channel on the rows and on the shape as a whole): `calls` either way, `writes` and `reads` from it to a table.
    So a drag from an endpoint's dot onto a method is that method's call, onto the strip the class's,
    and where which method isn't known or doesn't matter (an app's entry point, an SDK, an event's consumer) an arrow still says what calls what.
    **One call says nothing on its line** (`Calls.isSaidOnLine` false): an arrow from code to code means a call unless it says otherwise,
    and on a request six cards deep the word was on every line; several drawn as one say "calls · 9", and a person's label ("later") stands alone.
    Decided from renders of a Rails, a NestJS and a microservices board; the owner has the choice still.
- **A state** (the owner, 2026-12: "the software engineering kit is missing a state machine"; `Model/MachineState.swift`, `States/`):
  the `state` kind, one step of what something goes through, an order's `pending`, `paid`, `shipped`: `frame`, its place alone its own; `text`,
  what is so while something is in it; `start`, whether a thing begins in it; and its name, its title.
  A machine is its states and the ordinary arrows between them, an arrow's words what moves it on (a method's pill among them, as in any text).
  Before it, agents drew a status's life as sticky notes, which said neither where it began nor where it ended.
  **One small shape, not a machine that holds states and lays itself out**: a frame holds them, as it holds anything, and a person arranges them.
  **Nothing checks the states against a column's values** (the owner's choice, 2026-12): a machine may say more than the column does, or less.
  - **At rest** (`StateDefinition`, `StateStyle`, `StateWords`): a card on the kit's paper with rounder corners, as big as its words
    (`LaidOutBox` from the record alone: no size of its own to drag), its name in it (15 semibold) over its words (12.5, over onto more lines past 220).
    Its name is said on it, so it has no title pill, zoomed out no cover, and Titles' own Find ring stays off it (`titlePillLook`, `hidesPill`).
    A start has a dot and a short arrow at its left; an end has a ring round it, and its outline when selected goes round the ring.
    Both are drawn past its frame, within the core's drawing pad: arrows meet the card, never the ring.
  - **An end is worked out, never set** (`StateMachine.isEnd`, a service over Topology): an arrow comes in from another state and none goes out to another.
    One to itself, to a note or to a table is no way out, and a state nothing reaches is not an end, so one just put down has no ring.
  - **A start is said** (`StateStart.swift`): Start State, checked, in a state's menu and the Shape menu, and `/start-state`,
    or `/clear-start-state` where all of them are one;
    of several, on for all while any isn't, else off, one step, "Make Start State" or "Clear Start State".
    A machine may have several, or none said.
  - **Written in place** (`StateEditor`): one text view, its first line the name and the rest its words, each set as the render sets it.
    Return goes from the name to a line for its words (the card keeps room for it while the caret waits there: a layout input, `state-words-wait`),
    and from there it's done; ⌥Return breaks a line of the words; ⇧Return is a new state beside it, Tab and ⇧Tab the next and the one before, as a note's.
  - **Ways in**: the State tool, S and Insert ▸ Engineering ▸ State, `/state NAME` (also found as `/status`, `/step`, `/phase` and `/stage`), ⇧↩ beside one,
    and ⌘L from another (below), where a name alone is the next state.
    `canvas draw` writes `state "paid" text: "Card charged" start: true`; it is as big as its words, whatever `size:` says.
  - **Create States** (`ColumnStates.swift`): of a column whose check lists its values (`RuleGrammar.listed`: `in (…)`, `= any (array[…])` and `<@ array[…]`,
    with a dump's casts), a state for each, in their order, in a row or, past five, in rows.
    The column's default, where it is one of them, is the start.
    They go beside the table (or the database it's in), in the region a plugin claims (`registry.enclosesByDefault`, Frames' frame: [editor](editor.md)),
    called "Life of orders.status", all in one step, the region selected; with none claimed they are bare, and selected.
    No arrows: a list says no order, so those are the person's.
    Offered on the column or its rule selected as a row, or on a table with one column listed; done once, nothing held to the column after.
    Asked again while a region on the board is still called that and holds one of the column's values, it selects and shows that one: no second frame, no step.
    States stand `StateStyle.besideGap` (170) apart, room for a move's words, and `belowGap` (72) in rows.
  - **Agents** read it as any shape: `state[start=true]`, `state:edge-from("paid")` for what comes after paid, `state:edge-from(state):not(:edge-to(state))`
    for the ends; `--ask`'s prompt says so in its section on the kit, with no block of its own.
- **A type** (the owner, 2026-12, of type notes among the kit's cards on a board of a change: "the object type nodes don't look like they fit in at all …
  it needs to look developery like the others"; `Model/TypeCard.swift`, `Grammar/FieldGrammar.swift`, `Grammar/TypeExpression.swift`,
  `Grammar/TypeCardSchema.swift`, `TypeCards/`, `EngineeringTypes.swift`): the `data-type` kind (`type` is JSON Schema's word, in every module),
  called Type wherever a person reads it, a name and its fields (`TypeCard`: `frame`, its width alone its own; `fields`, a `TypeField` each:
  `id`, `name`, `optional`, `type`, `names`, the types of the file its words name, `limits`, `default`, `summary`, only its card's, `modifiers`,
  `note`, `diff` and `was`), complete at version 0.
  **One kind for all of it**: an interface, a struct, a DTO, a payload and an enum are each a type, and nothing on the card says which.
  A type note stays what a type is on a board that is not of code: words for people, and rows in words.
  - **It is always a type of the file** (Types' `isAlwaysType(color:)`, [types](types.md)):
    it holds `schema` from when it is made and Remove Type is not offered,
    so what names, checks and asks of a type (a method's words, `is:`, Find, `--ask`'s `<fields>`) reads it as any other.
  - **Its fields and its schema say one thing** (`TypeCardSchema.keep`, a `keepsPropsInStep` rule: [properties and schemas](properties-and-schemas.md)).
    A write of its fields writes the schema (`written(_:before:onto:)`: over the one held, so a pattern,
    an example or a directive that only the schema says stays,
    a renamed field's by its row's id); a write of the schema (the JSON editor, `schema:`, a paste) reads the fields from it (`rows(of:held:naming:)`:
    each row's id and mark kept by name, and one name gone and one come is that field renamed). Where one write changes both, the fields win.
    A schema that is no JSON for a while leaves the fields as they were.
    What no schema says stays in the fields: a comment among them, a default that is code (`now()`), `readonly` but as `readOnly`.
    A type's words the schema can't say (`Page<Order>`, `(a) => void`) are its `$comment`, so they come back.
    An enum of strings and numbers is a row a value; one with `null` or `true` among them is one line (`= "a" | null`), as neither is a value's row.
    A value or another name among fields is said by no schema, so it stays where it is (`keepingUnsaid`).
    Two types one field names never have the same words there (`Order`, `Order 2`), or both would be read as the first.
  - **The grammar** (`FieldGrammar`, pure): `[readonly] name[?] [Type] [≥ n] [≤ n] [= default] [// what it's for]`; a value of an enum alone (`"open"`, `404`);
    `= Cat | Dog`, another name for a type; `// words`.
    Taken as any language writes it (`total: number;`, `private final String name`, `note String?`), printed one way, no word lost
    (`fieldGrammarTests`, a corpus). `TypeExpression` reads a type's words as the schema that says them (`string[]`, `[]string`, `List[str]`,
    `Map<string, int>`,
    `"a" | "b"`, `Optional[int]`, `{ city: string }`) and a schema as the words.
  - **A field of a field** keeps its whole name (`address.city`), its rows after its parent's (`grouped`), and is shown and typed by its last part, in under it
    (`places(of:)`, 18 a step, a thin line beside them). A line opened between two members, or begun with a dot, is a member;
    after the last one a new line is the type's own. A parent renamed renames its members, deleted takes them, moved goes with them
    (`renamed`, `without`, `moved`).
  - **At rest** (`TypeCardDefinition`, `TypeCardStyle`, `FieldRow`): the kit's paper and a field a row, 24 apart, in code: its name in ink, a grey `?`
    after one that may be left out, and at the right its type in grey, a type of the file in the one blue, a value in rust (`literalInk`), limits grey,
    ` = ` and a default in ink. `// words` first are slanted, a line under them.
    Its pill is ink on the secondary grey with braces (its color is the kit's, not one of the palette's: `isAlwaysType(color:)`), green or red when it's marked.
    A row longer than the card cuts its type first; its fields make it as wide as they read whole, at most 560, 260 at least.
  - **Written as lines** (`TypeCardLines`): a field a line, its type after its name as it is typed; after a name the plain types and the file's types, then
    "New type X" (as a method's are offered); the first row of an empty one says `field type`, faint.
    **Its card** (⌘↓): what it is for, and what is to become of it.
    Lines pasted are fields: a declaration whole (`export interface Order { … }`), on one line or many, its doc comments their fields',
    what's in braces in under.
    An enum pasted is its members' values (what each is set to, else its name), and `type Status = "open" | "paid"` its values,
    `type Pet = Cat | Dog` the one line `= Cat | Dog` (`lines(ofBlock:)`); a line `type Kind = "a"` alone is a field called `type`.
  - **Ways in**: the Type tool (its icon `curlybraces.square`, as the API's beside it has the bare braces), Y and Insert ▸ Engineering ▸ Type
    (untitled, its name typed first, Return to its first row), `/type NAME`
    (also found as `/interface`, `/struct`, `/schema`, `/dto`, `/enum`, `/record`, `/object` and `/payload`), "New type X" in any row of the kit, ⌘V of OpenAPI.
    `canvas draw`'s `fields:` (`TypeCardWays.swift`), lines or JSON items, joined by name; `schema:`, Types' own, says the same as JSON Schema.
    No row of it has a dot: what it is made of is named in its fields, never an arrow (decided 24), and an arrow drawn at it is at the type.
- **Changes marked** (the owner, 2026-12: "indicate that a member of a class or an api is being added removed or modified"; the doc
  "Diffs in the engineering kit", https://claude.ai/artifact/5s9nkrQZBZWgXS3UkGQz5R): a board says a change before it's made.
  `Diff` (`Model/Diff.swift`) is `added`, `removed` or `modified`, or nil for what stays.
  A mark is set by hand, by a paste or by an agent; nothing works it out from two versions (rejected: a diff of two boards, which would need both).
  - **What takes one.**
    Every row: `ClassMethod`, `Endpoint`, `PathHeader`, `Column` and `TableRule` each hold `diff` and `was`, what its line said before (`Diffed`).
    A card as a whole (a table, an API, a class, a state, a type, an endpoint standing alone) and an arrow hold the property `diff` (`DiffProperty`), which
    every kind that holds a channel opts into.
    Never a database, and never a type note's fields, which are Types'.
    An endpoint standing alone is its row, so its property and its row's mark are kept in step (`keepsInStep(DiffProperty.keepRow)`), and one taken
    out of an API, or put back in one, keeps it.
  - **The sign** (`Grammar/DiffLines.swift`, pure): `+`, `-` or `~` and a space at a line's start, read off it before any grammar reads the rest,
    so typing, a paste and `canvas draw` can't disagree.
    With no space it is the name's (`+create()`, as UML writes a public method).
    `DiffGrammar` wraps each of the kit's line grammars in it: the sign in the row's margin, a line through a removed row's words.
    A removed and an added line of one name are one modified row (`paired`), what it was the removed line; a block with `@@` is read as git writes one,
    the names over each file's hunks left out, `diff --git` before them or not.
    A JSON item's name with a sign before it says its mark too (`DiffLines.unsigned`).
    A draw warns of signs its script likely didn't mean (`DiffLines.notes`, `Grammar/DiffNotes.swift`, each writer's `notes:`): one with no space
    after it, and a row to take out or change that the card hasn't, with the name most like it; nothing is refused, and it's said once.
    What tells a row from the others is its name (`DiffedLines.names(of:)`): a method's, an endpoint's whole path and method, a column's, a rule's
    (`RuleGrammar.name(of:)`).
  - **What it was.**
    `Diffed.written(over:given:)` keeps the first thing a modified row's line said, through every edit, and drops it once the line says that again.
    A change the line can't show leaves `~` with nothing under it.
    A key is its arrow's, so a column's `said` leaves it out: a key given to a modified column is an arrow marked added (`KeyArrows.write`), and one
    moved elsewhere is in `was` (`customer_id uuid → customers.id`).
    A rule that is a column's own mark (`+ unique (email)`) marks the column modified (`TableRules.settle`).
  - **How it looks** (`Model/DiffDrawing.swift`, `DiffStyle`): a row on its mark's paper, its sign in the margin so nothing on it moves, a removed
    one struck through and faint, what a modified one was on a line of its own under it, 20 tall (`roomUnder`, LineRows').
    `KitRows.draw` is the one drawing of it, for a table, an API and a class.
    A card marked whole is on the mark's paper, its title's pill in the mark's ink with the sign in its symbol's place; its rows need nothing.
    Zoomed out the papers stay, a little stronger, and farther than any row has a bar the marked rows alone are drawn (`DiffPapers`,
    `MarkedShapes`: only the cards known to have some are looked at).
  - **An arrow's mark is worked out, never stored** (`ArrowMarks.swift`): one at a row or a card that goes goes with it; else it says what it says
    itself; else it's new with a row or a card that is.
    Read through a pill for a card on another board.
    The sign starts its pill (`+ writes`, Connections' `ConnectionSigns`), alone where its channel goes unsaid, and one that goes is faint
    (`ConnectionLook.isFaint`); lines stay ink.
    Arrows drawn as one say a mark only where they all have it (`ConnectionBundle.bundled`).
    The service keeps nothing of an arrow: what a commit marks, on whichever board, has the arrows at it and at its pills laid out and their pills
    made again.
  - **By hand** (`Marks.swift`): Mark as ▸ Added, Modified, Removed, and No Change, for the rows selected, for cards and for arrows, one step for
    all of them (`editor.markRows(_:of:as:)`, `editor.mark(_:as:)`); it's in the Shape menu too.
    An arrow whose mark is its end's isn't offered one.
    A row's card has a `diff` line, and a `was` line while it's modified.
  - **Folded** a card shows its marked rows whatever else it hides (LineRows' `staysShown`), under their closed headers.
  - **Apply Changes and Discard Changes** (`ApplyChanges.swift`; `.applyChanges`, `.discardChanges`, in Edit and in the menus): applied, what's
    removed goes, the arrows at it with it, and the marks come off what stays; discarded, what's added goes and a modified row's line is read back
    as what it was (`asItWas`), joined onto it as a typed line is, so what only its card says stays.
    Of what's selected (rows; cards with what's inside a frame or a database; an arrow with both ends among them), or of the whole board
    shown with nothing selected (`MarkedScope`), in one step; a locked card stays and shakes, and an arrow that starts at a row of it (its key) stays with it.
  - **`canvas changes apply|discard`** (`ChangesCommand.swift`, `EngineeringCommandsPlugin`, on Automation): the same two for an agent, of every
    board of the file, or of the shapes `--shape` names (`AutomationContext.shapes(named:)`) and what's inside them, a subboard's board too.
    `MarkedScope(_:in:)` is the one scope, and `editor.settle` the one that does it: run on a copy (`editor.rehearsal()`), a board at a time,
    and taken in with `editor.adopt`, so it's one step across boards, the window stays, and `--dry-run` is the same run not taken in.
    A card being typed in is finished first, as a draw does.
    The answer names each shape from the file as it was, a card's with its marked rows as a script writes them.
  - **What agents read**: `class[methods.diff="added"]`, `table[columns.diff]`, `[diff="removed"]`; `--ask`'s blocks say it in brackets.
    An arrow at a marked row says nothing itself in a query: its row's end does.

- **The next thing along** (`KitMakings.swift`, what the kit says for Connections' `ConnectMakings`, [connections](connections.md)):
  a request is drawn by naming what comes next before it's there.
  From a method, an endpoint or any of the kit's shapes, ⌘L and what it's called: `RefundsService.create` is "New class RefundsService with create",
  or "New method create in RefundsService" where the file has a class called so (on any board, through a pill),
  `Stripe API.POST /v1/refunds` an API with that endpoint or that endpoint of it, a name alone a class, a table, an API and a database,
  likeliest first (a name ending in API an API; a capital a class; small letters a table only where the word is a table's, plural,
  with an underscore or `people`, `children`, `data`, `media`, else a class; a table first from a table or a database; a database last,
  first where the name says one: ends in `db` or `database` as a word, or is `postgres`, `mysql`, `redis` and the like; never with nothing typed,
  joined by a plain arrow as a table is and the keyboard given back), never one there already by that name (an API is called so with its "API" or without it:
  `Stripe`).
  `KitMakings.called` tells the list what is there and called so, which it puts first, and each making whether what's typed is the whole of it
  (`ConnectMaking.isWhole`, a call on something named or a name alone as its kind is called),
  so a model isn't drawn to its controller that begins with the same letters.
  What's typed is read as a call is written in the person's language (`CallGrammar`, pure: whose it is and what of it is called, parted by the last dot or `#`,
  a `::` before a small letter, or PHP's and C++'s `->`; its arguments and what it gives back; `self.`, `this.`, `$this->` its own class's: `CallWords.isOwn`),
  and the method or endpoint it calls is looked for by its name, however it was written (`KitMakings.called`, the owner in any case):
  `RefundsService::create(order)` highlights `create`, with nothing made beside it, an overload or other arguments being its line's to say.
  From a state a name alone is the next state, first, whatever it looks like, and with nothing typed "New state" is first;
  words with a space before a bracket are a name too (`shipped (partial)`), where from anything else they're a method and what it takes;
  from anything else no state is offered.
  One called so in another frame is another machine's (an order's `failed`, a refund's), so what the name means is a state in the same container,
  or one joined to it by moves or beside one that is (`KitNames.owner(called:_:near:)`); its own name makes nothing: it is the loop, Itself.
  The next stands `besideGap` off and stays in the frame its source is in, which grows for it (`ConnectMaking.staysWithSource`),
  and an arrow back past a state goes round it ([arrows](arrows.md));
  what is made is selected, not edited, so ⌘L names the one after it.
  A call with no name before it makes a class of no name yet with that method, or, from a method, a method of its own class.
  A shape as a whole is offered no row of its own.
  Return makes it and joins it in one step ("New Class", "New Method", "New Table"), then the keyboard goes on in a class or an API at the row just made,
  its arguments next, and stays where it was for a table, the next call of the same method typed after; a table from a column is keyed to it.
  A table put down before it's named is keyed from a column called `key_id`, and naming it there calls the column by the name as it's typed (`customer_id`),
  in the naming's one step (`KeyPicks.rename`, from LineRows' `firstNamed`: [line rows](line-rows.md)); a name given later changes no column.
  The same list opens where a drag from a row is let go on empty board.
  C2 and C3 of the storyboards: a request from an endpoint to its table in a dozen presses beyond typing, no placing.
- **Mirrors** ([references](references.md), main's reference mirrors merged in): a table,
  a class or an API shown by a mirror is drawn by its own kind through the mirror's transform (with the rows its fold shows,
  a closed group's bundle drawn by its lead alone, never its members) and quieted; it is never typed into through the mirror (`editsThroughStandIn` false:
  the line editor reads and writes the board shown only, so Return and a double-click on it do what they do for a mirror that opens nothing;
  type in the original on its board), and it lends its rows where it draws them, so a key through the pill for a table, once the pill is expanded,
  meets the row drawn in the body at its side.
  An arrow is let go on a row there as on the row itself: a call on an endpoint or a method, a key on a column ([connections](connections.md)).
  Expanding a pill in a database pushes what is below it down (`MakesRoomAsItGrows`).
  CompositionTests' `mirrorEngineeringTests` (`MirrorEngineeringTests.swift`) hold a table's, a class's and an API's.
- Not built: a query parameter's line in an endpoint's card (Paste OpenAPI keeps them in `parameters`, after the path's; the card shows the path's);
  an endpoint of its own drawn by `canvas draw` (no tool places one: a person takes it out of an API) or edited in place (its kind has no editing view;
  its card is drawn open).
- **A row as the panel's subject, and the kit's lights** (`RowPanels.swift`, the module's own, K15).
  A row of a table or an API selected as an item, or with the caret, is the panel's subject ([detail panel](detail-panel.md)):
  an endpoint shows its Endpoint tab, a method its Method tab and a column its Column tab (`EndpointTab`, `MethodTab`, `ColumnTab`, first),
  each the row's card's lines as the card prints them (LineRows' `editor.lineRowCard(of:)`), read-only (the card, ⌘↓ in the row, is where they're written;
  a line holding nothing says "—"), and its Connections; a path prefix has no Endpoint tab and a rule no Column tab (`when: \.isConnectable`).
  The Connections of a row are the kit's lights, a row's alone (`EngineeringLightsPlugin`, id `engineering-lights`,
  a plugin value of its own after Types' lights in the shipped list, not in the kit: lights never switch): Calls It (`:edge-to(R, calls)`),
  Calls (`:edge-from(R, calls)`), Writes and Reads (`:edge-from(R, writes)`, `reads`) for an endpoint or a method, Keys To and Keyed By (`:edge-from`,
  `:edge-to` of `foreign-key`) for a column, each in its relation's tint (a key's, `KitStyle.linkBlue`), written from the channels' ids,
  given the row as `#S::part(R)`, and each shape listed with the rows of it the arrows are at under its name (the light's `caption`: "orders API",
  then "POST /orders/{id}/refunds"); with Mentions' Mentioned By after them, E6 panel 1's lists ("Calls it, Writes, Reads, Mentions it":
  Mentions keeps its title, Mentioned By).
  No Issues tab and no checks.
  Engineering imports Neighbors for the lights.
  A note's mention of an endpoint (`@[POST /orders/{id}/refunds](shape:…/row:…)`) shows the method's chip and the full path,
  and follows a rename of the path or its header (E5 panel 1: [mentions](mentions.md)).
  EngineeringTests' `rowPanelTests` (`RowPanelTests.swift`) hold the lights, the tabs and what they hold, and the subject by an item and by the caret;
  CompositionTests' `rowPanelShippedTests` E6 panel 1, the list by keys and E5 panel 1.

## Testing

- States: EngineeringTests' `stateTests` (`StateTests.swift`: a round trip, its size, ends over straps, the dot and the ring in bitmaps light and dark,
  its editor held to its render, the keys, Start State, VoiceOver, the values a rule lists, Create States with no region claimed),
  and CompositionTests' `stateShippedTests` (`StateShippedTests.swift`: a machine named by ⌘L with arrows, the same name in two frames,
  Create States in a frame and asked again, the frame grown for the next state, a move back round the state between, `canvas draw` and `canvas query`).
- Changes marked: EngineeringTests' `diffTests` (the sign, blocks and git's diffs, what a row was, its rects, folds, pastes, the card, bitmaps, VoiceOver)
  and `markTests` (Mark as ▸, whole cards, connections by straps, Apply and Discard), both on `KitBench`; CompositionTests' `diffsShippedTests`
  (arrows' pills and faint lines, through a pill for another board, in a closed group, a typed key, far zoom, `canvas draw` and its warnings,
  `canvas changes`).
  GalleryTests' states `Diff1` to `Diff6` (`GalleryDiffs.swift`) render it.
- EngineeringTests (over `kitPlugins()`: the platform plugins the kinds fill, the kit's plugin and CanvasTesting's freezing; the kit on unless a test says):
  `grammarTests` (each part of a line, unread words, a read printed back keeping every word, a block, the join by name and by text),
  `modelTests` (the report's lines, a round trip of every member, the laid-out height and stored width, sizing, parts and their rects, VoiceOver),
  `lookTests` (light and dark bitmaps: the paper, the key, the 1, ink names, grey types, the `?`, a database, an untitled table's pill,
  zoomed out the bars and the title bars), `commandTests` (the five letters, gone with the kit off; the five commands heading the list with nothing selected,
  each with a name and with none; `/table` on an empty board and beside a table, `/database` round three shapes, round every shape,
  on an empty board and round a locked one, Create Database's item and its name typed, ⇧↩ beside a table),
  `titleFieldTests` (the tool and a click naming one in Add Table, Return to its empty row and again ending, its name typed again in Rename Table, Escape,
  a blank name, an API, the field on the pill's row at 100% and 200%), `kitTests` (off: every way in gone, New Version and Group by Prefix as commands,
  menu items and typed too, the shapes kept, renamed in place; on in one step),
  `rowItemTests` (a fold hiding a selected column moving the items to "+38 ›" and an unfold giving it back, one Escape to the table;
  columns taken out as a new table, its `id uuid pk` first, as wide, untitled, its name edited, one Undo) and `cardTests` (a column's card on `KitBench`,
  where nothing draws arrows: its lines and values, its header and its place, VoiceOver's name; null and on delete each one step,
  Change Column and Change Key Action; the type offered, one of the person's own, `int?` a nullable int; a default; references naming no row kept as words)
  and `lineTests` (on a real canvas in an unshown window, `KitBench`: the column grammar's corpus held to LineRows' no-loss law;
  T2's offers after `total_cents in` and after a type, Return committing over a highlighted word; ten lines pasted, one step; ⌥↑ ⌥↑ on price_cents, one step;
  Rename, Change and Delete Column; VoiceOver's group and rows).
- What the whole-branch review found in the grammars and the model (U5):
  EngineeringTests' `grammarTests` (SQL's types of several words and a casting default read as one part, quoted names, types and defaults with doubled quotes,
  a print quoting only what wouldn't read back alone, every column the SQL reader writes from a pg_dump and MySQL's DDL printed and read back equal,
  and every column the card can make (`EngineeringLines.cardRetyped`, `cardDefaulted`, `cardNormalized`), a key's target with a space, an empty type),
  `wholeLineTests` (`WholeLineTests.swift`, on `KitBench`: only a line's first `→` in the pill; two tables alike offered once; a key to a spaced column renamed;
  a type cleared in the card and a quoted default; SQL's multi-word types offered; a pasted column of several words renamed on its line keeping every word,
  Rename Column; SQL's types typed whole; the card writing a type and a default of several words whole) and `apiPathTests` (`APIPathTests.swift`:
  a card's line for each parameter of the full path, its header's first, a type set keeping the order; `byPrefix` and `place` saying every full path back,
  `/orders/` beside `/orders`, Django's slashes, no slash; a paste of OpenAPI with `/orders` and `/orders/`; a response type a status would read quoted;
  Paste Path Prefixes and Delete Path Prefixes); CompositionTests' `wholeLineShippedTests` (`WholeLineShippedTests.swift`, in a board's window:
  a pg_dump pasted twice and two columns renamed on their lines, every column as stored and the enum a rule; a key's words typed before its table dropped by ⌘L,
  said once by a key drawn to their row, left after one drawn elsewhere and never re-aiming it, and only a line's first `→` read;
  draw's long lines and Add Key Column widening; two `users` in two databases keyed to the table's own and offered with their places;
  a body's type whose note was deleted and made again bound at rest; draw's paths with no slash; draw widening what it writes rows to, never narrower,
  an explicit size winning, no rows no widening; a key to a spaced column renamed).
- CompositionTests' `rowItemsShippedTests` (T5 panels 3 and 4 by real presses through a new board's window: ⇧↓ from street to country while customers is edited,
  ⌘X "Undo Cut Columns", ⌘V with nothing selected a table of them with its name typed, "Undo Move Columns to New Table", ⌘L customers ↩ "Undo Add Key Column",
  and the Undos back; a table's row clicked once it's selected is an item, ↓ ⇧↑ ⌥↑ and ⌫ on rows, "Undo Delete Column and 1 Arrow" bringing it back selected,
  Escape to the table; ⌘C carrying the column's key, ⌘X counting it, ⌘V into another table's selected row a move with the key back under its id) and a table's
  rows on the canvas in `keyMeaningsShippedTests`.
- Drags (K9): EngineeringTests' `rowDragTests` (`RowDragTests.swift`, on `KitBench` by the harness's pointer: T4 panel 3,
  status clicked then dragged between qty and price_cents, the faded row, the drop line, the hint, "Move Column", one Undo; T5 panel 3,
  ⇧-click from street to country dragged onto the board, "Move Columns to New Table" under the pointer, its name typed;
  a column dragged by its key mark and none by an unmarked one; an API's endpoints by ⌥↑ ⌥↓ as items keeping full paths and moving back exactly,
  a header's group; taken out from the selection's menu with their full paths and the server, a header alone taking its group;
  copied and cut into another API under its header, and onto the board a new API; dragged by the method chip into another API, the line drawn where it lands;
  a header selected alone cut and copied with its group; a path prefix with nothing under it named "Move Path Prefix" and "Cut Path Prefix";
  zoomed out the faded bars of the rows taken, and no lead) and CompositionTests' `rowDragShippedTests` (`RowDragShippedTests.swift`,
  through a new board's window with real mouse events and presses, each Undo as Edit ▸ Undo says it: T4 panel 3 with the mouse,
  T5 panel 3's band dragged onto the board, an API's ⌥↑ ⌥↓ and ⌘X then ⌘V on the board, an endpoint dragged by its chip into another API,
  endpoints cut and copied into another API, a header cut alone and put on the board with its group, the selection's Move Endpoints to New API).
- CompositionTests: `engineeringShippedTests` (T7's panels 1 to 3 by real presses on a new board's window, `/table customers ↩`, `email text unique ↩`,
  `name text ↩`, ↩ on the empty row, ⇧↩, `orders ↩`, each step's Edit › Undo title; the first minute by the keys,
  a table and its columns no more presses than clicks; T1's cold first minute: the kit off, File ▸ Kits ▸ Engineering, its tools' buttons,
  Insert ▸ Table with the caret in its name, Return to its empty row and again, ⇧↩ beside it; `columns:` joined by name and unchanged again;
  JSON columns with a type as its words; `rules:` listing a column's values anew in place; `delete` of a class's method and an endpoint by its whole name,
  its arrow with it; a database holding what's drawn in it; tables of different heights side by side in one, the taller slid down to its inset and said:
  Draw's slide, [command line](command-line.md)), the fixtures, SchemaTests, KindPagesTests, `kitsShippedTests`, the census board's table and database,
  a table's row in `keyMeaningsShippedTests` (every key from its second row, `line-return` named, ⌘↓ a level in, to its card),
  `rowCardShippedTests` (`RowCardShippedTests.swift`, a board window with real presses: T4 panel 1, customers renamed accounts and ⌘↓ on orders.customer_id,
  references accounts.id, on delete restrict and null each one step with the key kept and the line printed again, Escape back to the line;
  references re-aimed from the card, Change Key with the same arrow, emptied, Delete Key, a table named, Add Key, Return giving the row back),
  and the shipped pins.
  BenchmarkTests' `lineBenchmarks` (`Budget.lineKeystroke`, [benchmarks](benchmarks.md)).
- Folds and Find: EngineeringTests' `foldTests` (`FoldTests.swift`: T6 panel 4 by the model, products folded to id and sku with +38,
  a hidden column's rect at the +N line, unfolded as it was, the hidden columns not shown parts (`isShown`, `shownFrames`, a drop at +N,
  the dot on a column after hidden ones, none at +N); a key keeping its column, drawn and undone, a key's end on a hidden row;
  a commit keeping the fold and editing showing every column; ⌘F weight peeking weight_grams with +37 and the mark on its row, let go as Find closes;
  the +N line of a real table clicked, walked by ⌥Tab among the table's parts and opened by Return and Space;
  T2 panel 3's long line widening the table and back) and `tabTests` (`TabTests.swift`:
  a table at a database's top-left at 30%, its title bar past the database's tab, light and dark, and its pill clear of it at 100%,
  its name typed where the pill was: [adornments](adornments.md)).
- Keys' looks: EngineeringTests' `keyLookTests` (`KeyLookTests.swift`, over straps: a plain column's crow's foot and bars at 2.5,
  T3 panel 4's unique and nullable columns, a table's one primary key and one of two, another channel or none answered nil, a key from a table as a whole,
  and a table's entries at its first row, none for an empty table); CompositionTests' `keyLookShippedTests` (`KeyLookShippedTests.swift`,
  real arrows from `canvas draw`: T3 panel 4's marks, level and 2.5 wide, the key leaving and entering the facing sides;
  a column changed in place redrawing its key's marks with the key unwritten and Undo putting them back;
  an arrow from a row to a table as a whole meeting its first row with no gap; the Shape menu leaving Toggle Arrowhead out for a key).
  BenchmarkTests' `levelArrowsFrame` and `levelArrowsSlack` ([benchmarks](benchmarks.md)).
- Keys: EngineeringTests' `keyTests` (`KeyTests.swift`, a strap from CanvasTesting as the connector on `foreign-key`, since Arrows is a product:
  the channel on a table's rows both ways and on nothing else, the link mark in bitmaps and gone with the key and back on undo,
  the index following a key moved to another row and the far row's rename, a table deleted with its keys either way and one undo,
  a row taken out by id with its key); CompositionTests' `keyShippedTests` (`KeyShippedTests.swift`: draw's rows by name,
  a run again unchanged and another pair of rows another key, `unknown_row`, `delete "orders".customer_id` and its rows,
  T5 panels 1 and 2 by real presses with their Undo titles, copies keeping the key between copied tables, ⌥Tab's parts and VoiceOver by rows)
  and `keyPointerTests` (T3 panel 2 through the app's canvas view with mouse events: the dots on the hovered row only, payments, orders and a note outlined,
  payments.id lit, the key drawn row to row, "Add Arrow").
- A table's rules: EngineeringTests' `ruleGrammarTests` (`RuleGrammarTests.swift`, pure: which lines say a rule,
  a corpus of Postgres's and MySQL's written one way and written again the same, the columns each names and doesn't, a rename, the marks,
  what may be said of one, the join, a name's place at the caret, and `TableRules`) and `ruleTests` (`RuleTests.swift`, on `KitBench` and headless: the layout,
  hairline and pixels in both appearances and zoomed out, typed from the waiting line and from a column's, a key lost with its column,
  following a rename and a delete with one Undo, items, the take-out refused, rules that go along or stay in a move, the offers, the width and its cap,
  a long rule gone over (the field breaking it where it's drawn broken at any width, its ink where it was at rest, ↑ and ↓ through its lines, a drop under it,
  a fold's +N line under it, Find's mark on its second line), a pasted block, the fold and Find, and the no-loss law over `EngineeringLines.table`),
  the SQL reader's and paste's own, AutomationTests' `drawValueWriterTests` (the `elsewhere` hook, over a fixture),
  and CompositionTests' `engineeringShippedTests` (the same through `canvas draw`: lines and JSON, a run again `unchanged`, refusals, a delete and its warnings)
  and `queryKitBoardTests` (found by their words, and `--ask`'s `<tables>`).
- Paste SQL (K6): EngineeringTests' `sqlReaderTests` (`SQLReaderTests.swift`, pure: a column's every clause and type spelling,
  REFERENCES with its actions and alone, the table's constraints and a key of two columns, enums as rules, by schema and as arrays,
  a pg_dump file with its ALTER TABLE ONLY keys, functions with `$$` bodies, SET, COPY, OWNER TO, indexes, triggers and grants, names quoted and folded,
  comments and strings holding `;`, what's passed over, and the sniff) and `sqlPasteTests` (`SQLPasteTests.swift`,
  through `SQLPaste.program` and Draw's `put` over `kitPlugins()` and draw's names:
  T1 panel 4's program and landing, pasted again in place with ids kept and a new column placed, a database's path before a bare title and no database made,
  an enum a rule of its table and the rule changed in place by a paste again, four to a row, a key's row from the column, the pasted primary key,
  or the file's asked at the put, or none, two schemas' tables of one title found once each, a key pasted again with no action, and a locked table no match);
  CompositionTests' `pasteSQLShippedTests` (`PasteSQLShippedTests.swift`, a new board's window, the test's pasteboard and real ⌘V presses:
  T1 panel 4 with its key drawn and one Undo, "Undo Paste SQL"; pasted again, the key's arrow and every column's id kept; a key re-aimed and kept;
  an enum a rule of its table; a key to a table drawn since the same pasteboard was last pasted; a key kept where the paste's name finds nothing;
  a key to a table on another board through its pill, the same pill and arrow pasted again; `.sql` files before their names as text;
  SQL that reads as nothing saying "Nothing to paste"; a schema wider than the view zoomed into it, and the announcement's counts; the kit off).
- Keys typed (K5): EngineeringTests' `typedKeyTests` (`TypedKeyTests.swift`: a key's words read apart and written back, the key column's name, and,
  where nothing draws connections, `→ cus` offering customers' key columns lit and a picked key's words kept as words);
  CompositionTests' `typedKeyShippedTests` (`TypedKeyShippedTests.swift`, a board window with real presses: T7 panels 4 to 7, `customer_id uuid -> cus`, Tab,
  ↩ "Undo Add Column" with the key, ↩, ⌥⇧Tab back to the key past the corner handles, one Undo taking both; T3 panel 1, `→ customers.` offering id and email,
  the row lit, "Undo Add Key"; a key re-aimed "Change Key" (the same arrow), taken out "Delete Key", a `→` naming nothing "Change Column" kept as words,
  each Undo back; the rename followed in the line and VoiceOver; ⌘L in a row, the line written first, tables and columns listed before any other shape,
  `customers.em`, the keyboard back on the line printed with its key, "Undo Connect"; ⌘L on a table, T5 panel 4's "Add Key Column" and its one Undo;
  T3 panel 3's products by database; draw's implied keys, `unchanged` again, and `delete edge` with row ends).
  BenchmarkTests' `rowCatalogBenchmarks` (500 tables of 10 columns: the `@` picker under `pickerKeystroke`, ⌘L's picker on a row under `connectPickerKeystroke`,
  `→ cu` in a line under `lineKeystroke`; the first keystroke after a commit reported, unbudgeted, as the picker's own benchmark reports it).
- Changing and retiring an API (K16): EngineeringTests' `apiChangeTests` (`APIChangeTests.swift`,
  on a real canvas in an unshown window with straps as the connector: Group by Prefix over E8's sixty endpoints and E1's three (no step), a header's id kept;
  E5 panel 2, a click on PATCH's chip, its menu, PUT picked, Change Method; the card's method line, Change Method ▸ for a selected row and Space on it,
  each Change Method, and VoiceOver's "Method, PATCH" after its row; Deprecate Endpoint and the hollow chip in bitmaps, the call into it kept;
  `/new-version`'s names, rows, copied outgoing arrows and kept incoming ones, the bumps, the faint old version and a locked API refused;
  Take Out Endpoint from the menu, by a drag by the chip (the ghost an endpoint's card) and by ⌘X ⌘V, its arrows following;
  an endpoint dragged and pasted back into an API; Delete Endpoint and 3 straps, Delete API and 4; the endpoint's look and parts,
  zoomed out to bars (light and dark, no cover, retired fainter), the deprecated row's words and bars fainter and faded once in an old version,
  what VoiceOver hears of a retired row, API and endpoint, Space on an endpoint of its own, New Version of two neighbours at once,
  and a cut after New Version still a move with its arrow's id, a second paste of a cut a copy) and CompositionTests' `apiChangeShippedTests`
  (`APIChangeShippedTests.swift`, a new board's window with real presses and the mouse, each Undo as Edit says it: E5 panels 2 to 4,
  E6 panels 2 and 3 with the pill dashed and its arrow kept, E3 panel 4 by the mouse, Shape ▸ Group by Prefix), and the endpoint fixture.
- Classes: EngineeringTests' `methodGrammarTests` (`MethodGrammarTests.swift`, pure: a corpus in eight languages read, printed and read again with no word lost,
  the join by name with overloads, a type's name in its words), `classTests` (`ClassTests.swift`, on `KitBench`: the round trip, the parts, the strip,
  `/class` and its first minute by the keys, each step's name, the card, a commit widening it, rows copied, cut and taken out, light and dark and zoomed out,
  the placeholder) and `callGrammarTests` (what the words typed for a call name); CompositionTests' `classShippedTests` (`ClassShippedTests.swift`,
  a new board's window, real presses and the mouse: the storyboards' request written down by the keys and by drags let go on empty board,
  each step named and undone, a method made in a class here and on another board, what's offered and what isn't, a fold keeping the way through, Find,
  and a method's panel and mentions), `relationTests` and `softwarePairsShippedTests` with a class among the kinds, the fixture `class.v0.json`,
  and the Gallery's `classStates` (`GalleryClasses.swift`, files `Class1-` to `Class4-`).
  PlacingTests' `nextAlongTests` hold where what's made lands.
- Types: EngineeringTests' `fieldGrammarTests` and `typeCardSchemaTests` (`FieldGrammarTests.swift`, pure: a corpus of lines as languages write a field,
  read, printed and read again, fields of fields wherever the lines come, a declaration pasted; a type's words as JSON Schema and back,
  a schema as rows and the rows writing it as it was, a field renamed keeping what only the schema says, a row's id and mark kept);
  CanvasTests' `keepsInStepTests` (`keepsPropsInStep`) and TypesTests' `alwaysTypeTests` (`AlwaysTypeTests.swift`, a kind of the test's own);
  CompositionTests' `typeCardShippedTests` (`TypeCardShippedTests.swift`: written down by the keys, a parent renamed, "New type" from a method,
  a declaration pasted, drawn again by fields and by JSON Schema, a note that is one, Find, VoiceOver, its other names, a change applied),
  `pasteOpenAPIShippedTests` (its types are cards, a note the file has stays one), the kit's own sweeps with a type among the kinds,
  the Gallery's `typeCardStates` (`GalleryTypeCards.swift`, files `TypeCard1-` to `TypeCard6-`) and the fixture `data-type.v0.json`.
  BenchmarkTests' `typeCardBenchmarks` hold a screenful drawn and a field changed among 500.
- Paste OpenAPI (K13): EngineeringTests' `yamlTests` (`YAMLTests.swift`, pure: order, a sequence at its key's indent, the core schema's scalars,
  keys as strings and one written twice, quoted strings over lines, block scalars and chomping, flow on one line, comments, `---` and directives,
  plain scalars folded, and every refusal) and `openAPIReaderTests` (`OpenAPIReaderTests.swift`, pure: the widths a paste makes an API,
  a status left to its type, nullable, `allOf` pointers, a looping `$ref`, versions written as numbers, the time of a big spec,
  E1 panel 4's billing.openapi.yaml, the same as JSON, what isn't read and the sniff, a 3.0 JSON file's server variables and API key, scopes,
  `none` and another scheme's word, path and query parameters, `$ref`'d bodies and responses, inline types and their names, the conversion, `allOf`,
  `$ref`s out of the document and into a component's part, `pointed` and `joined`, and `byPrefix` over E1's case and E8's);
  AutomationTests' `drawPutTests` (late values, admits); CompositionTests' `pasteOpenAPIShippedTests` (`PasteOpenAPIShippedTests.swift`, a new board's window,
  the test's pasteboard and real ⌘V presses: E1 panel 4 as a file, the API and its two types at once, selected, the API above, its bodies bound,
  no issue on any, one Undo, "Undo Paste OpenAPI"; a 3.0 file's `$ref` by id, `allOf` as `is`, an inline type; pasted again in place, endpoints' ids kept,
  one by hand kept, a type's properties joined and its color kept; a plain note of a type's name left alone; the kit off;
  the same file pasted again changing nothing, Undo and Redo of a paste and of one again, a response the file dropped dropped, two files,
  landing beside a selection with Tab and Shift-Tab over it and the announcement, an API titled as one of its types, a text with no title,
  types as tall as their fields), and a big spec's time (500 endpoints and 300 schemas).
- APIs (K12): EngineeringTests' `apiTests` (`APITests.swift`, on `KitBench`, no Types: the endpoint and server grammars' corpora held to the no-loss law,
  a line's parts, `APIGroups`, every member round-tripped and a body renamed by a copy, the parts and VoiceOver, `/api` named by the board,
  E7 panels 1 and 2 by the keys with the dashed pills, E2 panel 1's offers lit and Tab, E2 panel 4's four lines one Paste Endpoints,
  headers and E5 panel 1's Rename Path Prefix with six full paths following, Change Method, Add Path Prefix and Change Endpoint,
  the server line and its schemes, the card by ⌘↓ and by the "›", its name written and kept through a line's commit, and bitmaps light and dark: the paper,
  the chips' colors and the skeleton's bars); CompositionTests' `apiShippedTests` (`APIShippedTests.swift`, a board window with real presses:
  E7 panels 1 to 3 with their Undo titles and ⌘L's picker on the row, E1's first minute through Insert,
  E2 panel 2's `(New` offering the types and "New type New" last, a type's pill solid and a rename followed,
  E3 panels 2 and 3's "New type Problem" in the card with the caret kept, one step and one undo, and `canvas draw`'s `server:` and `endpoints:`),
  the fixture `api.v0.json`, KindPagesTests and SkillTests.
- Keys across boards (K10): CompositionTests' `acrossBoardsShippedTests` (`AcrossBoardsShippedTests.swift`,
  the shop on the root and statements on billing's board): ⌘L from a row to customers.id (a pill for the table beside the start, the column on the binding,
  read as a key to the column, a second key reusing the pill, undone with it), the picker listing the far table's columns,
  a table's pill taking keys on its parts and no dots, T6 panel 3 typed by real presses (the pill and the key in "Add Column", one undo),
  deleting customers.id on the root reaching billing's key, T6 panel 2 (`/move-to billing`) and orders moved,
  and draw's edge and delete edge by row on another board; KeyShippedTests' table dropped on a subboard's row keeps its keys through a pill.
  The same suite holds the reviewed edges: a draw `delete` from a board that is not shown leaving the shown board's key bound to its pill,
  the report naming a key taken on another board, two keys to one far table in one Paste Columns step (one pill; two tables, two pills side by side),
  a typed `→` to a private table (plain words, no shake) and to twins (the reachable one), a key kept when its table is gone,
  a stored key reopened as `→ customers.id` (many to one, "id in customers"), re-aims to and from a pill, the caret list's far offers with their board,
  ⌘L by keys to a far column, and the picker over a table with no primary key and a private one's "will be made public".
  CompositionTests' `rowPillShippedTests` (`RowPillShippedTests.swift`, a ledger kind in the shipped list) holds ⌘L,
  a move and `canvas draw` through a pill for an entry that stands alone; ArrowPortsTests' `rowPillArrowTests` a drop on a pill for a row (the row on the
  binding) and on a table's pill (nothing); AutomationTests' StandInRouteTests `existing` matching on a row.
- What agents read (K18): EngineeringTests' `agentTests` (`AgentTests.swift`, the kit's plugins with Queries, titles' names and `EngineeringAgentsPlugin`,
  no connector: a route read and matched, `:route` by whole path under a header with its `routes`, by another parameter's name and no method,
  `readsOnlyTheFile` and its vocabulary entry; tests inside `columns`, `rules` and `endpoints`, a body read as its type's words, a column as its name;
  `<tables>` and `<apis>` as written, ranked by the question, and past 8,000 characters; an endpoint taken out found by `:route` and listed in `<apis>`);
  CompositionTests' `queryKitBoardTests` (`QueryKitBoard.swift`, the shipped plugins and connector on a board document through `canvas` as built: rows at keys',
  writes' and calls' ends, `:route`, list tests, relations; `--ask`'s request holding both blocks with keys and relations;
  a row taken out by `moveRows` found by `:route`, its arrows' ends naming its row, `<apis>` listing it with its write and call;
  the file holds one of its own besides, `exportCustomers`, reading customers)
  and the cases k01 to k14 (k13 and k14 ask for that endpoint by its route and by what it reads; [queries](queries.md)).
- What joins what: CompositionTests' `softwarePairsShippedTests` (`SoftwarePairsShippedTests.swift`): every pair of a note, a subboard,
  a frame and the kit's kinds, either way round, by a drag from each dot and by ⌘L with both selected and with one,
  written out as a table a person reads (the pairs of the first three as they were before the kit's opted in); a table,
  a column and a pill drawn to an endpoint and turned around; the key offered between two tables and taken back;
  an API met at its server's line from either side and from below, with calls at its endpoints and through an expanded pill; the picker's order;
  and an expanded reference held to its original: every kind onto a row of every kind with rows, one row of it to another,
  its name and its original's line, and ends moved onto its rows by hand and by the keys.
  Change it there first.
- What an API does (K14): EngineeringTests' `relationTests` (`RelationTests.swift`, no connector: the three channels declared and titled,
  `calls` unsaid on one line, an endpoint's row's dots calls first then writes and reads, a table taking writes and reads whole with no dot, a header no end,
  the tints' contrast and the lights audit (white at 4.5 on each, 3 on both canvases, 15° and more off the accent's hue, clear of Find's orange,
  near the frames' hues), the card's connection line read, printed and read back through a rename, and its offers);
  CompositionTests' `apiConnectShippedTests` (`APIConnectShippedTests.swift`, shipped: E4 panels 2 and 3 by the pointer through the app's canvas view,
  a drag from an endpoint's dot onto payments drawn plain from the row, the list's writes, reads, rule and Plain arrow,
  reads picked as "Change Relation" with its pill in reads' tint, one Undo plain and two none; E4 panel 1 in a board window's card,
  `writes ref` offering refunds, Tab and Return "Connect", reads in its place "Change Relation" keeping the arrow, emptied "Delete Arrow"; E4 panel 4,
  ⌘L on an endpoint, `stripe ref` finding Stripe API's POST /v1/refunds on another board, Return a pill for that endpoint and the calls arrow, one step,
  the pill's POST chip in its blue light and dark; E7 panels 4 to 7, ↑ ⌘L `ref` ↩ ↩ Escape, each Undo title; and a column, and an endpoint,
  cut on the root and pasted on another board (into a table or API there, and on its own as a new shape), their key and call back through pills;
  a typo in a line keeping its arrow and words, a changed line re-aiming the same arrow, an arrow of another board not in the card,
  an edge to a subboard or from or to a header refused and ⌘L on a header shaking).
- Sixty endpoints (K17): CompositionTests' `sixtyEndpointsShippedTests` (`SixtyEndpointsShippedTests.swift`, E8 through a new board's window:
  sixty endpoints drawn and grouped by `/group-by-prefix`, ⌃⌘↑ with nothing selected, the tables set beside the folded API; panel 1,
  seven closed headers with their counts, four pills counting their bundles, sixteen members hidden, the refunds bundles in two slots,
  the lead said as "9 arrows", a click on its line selecting nine and ⌫ "Delete 9 Arrows", one Undo; panel 2,
  ↓ to /refunds and → opening six rows each with its pill, fanned into one point, each pill nearer its row, ← bundling them again; panel 3,
  Find's texts an endpoint's method and full path, eight hits, the two /orders rows hit in their own paths peeking, /refunds closed,
  its six hits drawn on its header; panel 4, the method bars' colors at 30% and none at 10%;
  a writes and a reads on one path bowed apart with their pills apart; two keys into one row meeting it apart at angles of their own;
  a whole-table end at a row other than the key's, on the side its other end is; a reads arrow at a database's left inset inside it; G32:
  a call between two endpoints of one API a loop outside the card with its pill and head clear, a call and its callback two lines inside one another,
  the room's pills on no other, a call inside a closed group, the answers the same on a board not shown).
  EngineeringTests' `lookTests` holds the 12% floor.
  Bundles themselves are ArrowsTests' (`bundleTests`), the folds LineRowsTests', the units SelectionTests'.
