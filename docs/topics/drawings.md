# Drawings and `canvas apply`

What a program drew on a board's file, kept so it can see a person's changes and take another pass; `canvas apply`, a whole document drawn by key in one step;
`canvas measure` of a document; `canvas draw --drawing NAME`; and the words that read a drawing (`:drawn-by("NAME")`, `:changed("NAME")`).
The contracts between the layers (the app, the render layer, ingest) are the Claude Doc "Drawing in layers" (its Contracts tab).

Related: [command line](command-line.md) (`canvas draw`, `measure`, `rehearse`), [editor](editor.md) and [undo](undo.md) (a rehearsal and `adopt`),
[properties and schemas](properties-and-schemas.md) (file values), [queries](queries.md), [digest](digest.md) (the render layer, which writes documents),
[ingest](ingest.md) (the lens, which writes graph documents) ([every topic](../../CLAUDE.md#map)).

## Architecture

- **The document** (Draw's `Document.swift`, `DrawDocument`): JSON with `drawing` (the drawing's name), `nodes` (each `key`,
  unique and the same from run to run; `kind`, one `canvas kinds` says is drawable; `in`, the key of the node holding it, whose kind holds shapes or a board;
  `props`, attributes as `canvas draw` takes them, as JSON; `place`, where its room goes: `at` from its frame's top-left, else its board's origin, any number,
  and `size`; `held`, below) and `edges` (each `from` and `to`, keys;
  `fromRow`, `toRow`, the row of that end by the name a script takes after the dot, else the shape as a whole;
  `key`; `props`, the arrow's attributes; `place.bend`, how far the arrow bows, as `bend:` writes it;
  `place.pill`: `{at, in}` makes the pill an edge goes through, `size` has it show what it stands for that large,
  `{share}` draws into the pill that node's own edge goes into, for any node of the board, in whatever frame,
  `for` the end it stands for, the `to` end unless it says;
  `place.behind`, true or false: whether its arrow is painted behind the shapes it passes, left as it is where the document doesn't say).
  `place.behind` is written on the edge as the edge maker's own attribute (`DrawLinePoints.behind`, an arrow's `behind`), so a program that lays boards out
  names no attribute of an arrow; the edge's `props` giving that attribute win.
  `layout` (anywhere) is the render layer's and read here by nothing.
  `place.held` on a node, a list of `at`, `size` and `in`, says where a person put the shape: it is written so the rest of the document agrees, and is
  not the document's. For a shape the file has, a held `at` or `size` leaves it as it is (one held `size` is as wide as it was however long its lines get,
  and as tall as what it holds, where its kind works that out), and a held `in` is what holds it in the file (another board
  too, where `place.at` of a node is then from that holder's top-left); none of them counts as said in the record (`DrawnState.Said`), so each still reads
  as the person's, run after run, until a document says it without `held`. For a shape made now (new, deleted by a person, drawn anew as another kind)
  `held` says nothing. Any other word, or `held` on an edge, is refused; `canvas measure` pays it no mind. A node held on a board its edges' other ends
  aren't on needs their `place.pill`, as any edge between boards does.
  Where a value names a shape (a type in `is`, a mention), a node's key names it, before any title.
  A text attribute given an object or a list takes its JSON text (`"schema": {…}`).
  A script is read a line a statement and a line ends at any character Swift calls a newline, so a text's line and paragraph separators (U+0085, U+2028,
  U+2029) are written `\n` and JSON text's as its escapes (`DrawDocument.quotedLiteral`, `jsonOnOneLine`).
  Read with every problem said at once, by key (or `edges[i]`): `DocumentError` (`refusals`, each `{key | edge, reason, message, hint}`),
  which Automation says with `key`, `edge` and `refusals` in its data.
- **`canvas apply`** (Automation's command, `ApplyParams`: `document` on standard input, `--dry-run`, `--on NAME`;
  Draw's `apply(document:dryRun:on:program:in:)`, `DocumentApply.swift`): the drawing by its name, updated by key on every board it reaches,
  in one step (Edit › Undo Draw), all or nothing.
  A row that stands alone (a class's method) is stood for by a pill of its own, so two methods of one card are two pills; any other row is on the arrow's
  binding. Rows are part of an edge's key in the record (`edge a."draw" -> b.save`), so two calls between one pair are two arrows from run to run,
  and an edge that names none keeps the key it had. A row the shape doesn't have is refused by the node's key and the edge's place, `unknown_row`,
  in `draw`'s words (`checkRows`, once every shape holds what the document gives it).
  It reads the drawing's record (`DrawRecords`, below): a key it has keeps its shape (the same kind, on the board the node goes on; a shape the node can't be,
  another kind or on another board, is deleted and drawn anew), any other key gets an id picked here; two edges of one key (a key given twice,
  or one that is another edge's key worked out) are refused by place, `duplicate`, since the record keeps an arrow by its edge's key;
  the drawing's shapes whose keys are gone are deleted (a subboard whose board holds a shape the drawing didn't make is refused),
  arrows and the pills they empty by id, but for what a `canvas draw --drawing` run joined to it (keyed by its own id, `RecordKey.joined`),
  which no document names and which stays, in the record too.
  Its top goes on the board `--on` names (a subboard by its title, a path or `#id`), else where the drawing was drawn, else the root.
  Then it is drawn on a rehearsal of the editor (`editor.rehearsal()`, [editor](editor.md)) in `draw`'s own runs, a board at a time (the top first,
  then each board whose holder is drawn), in an order only the app knows: deletes (a shape on a board another deleted shape takes with it,
  a subboard's at any depth, goes with that one and is no delete of its own); every node made or moved, what holds shapes before what it holds (a run a depth),
  named by its id (`DrawOptions.reserved`: a shape statement named `#<id>` the file hasn't makes a shape with that id) and placed exactly (`DrawOptions.places`,
  by the statement's line: its room's top-left, never solved, pushed or pushing); then every node's properties, one statement a node, a run a board,
  each saying its size and exact place again (what a node holds can lay it out otherwise than the shape it was made as: a type's instance has rows,
  and a relationship type is a pill about the middle of a box its words make taller, so it is placed again by the frame it is laid out in),
  its title written by `title:` (`DrawOptions.program`: a program's titles are what it calls shapes, never names, so a duplicate beside it is allowed),
  a value's key found by `DrawOptions.keys` (`DrawTextLookup`: a key before a title), and a run refused only for naming a node whose own properties aren't
  written yet (`DrawError.lookedFor`: a type before its schema) drawn again without those statements, which wait for a later round,
  so types come before their notes on whatever board; then each pill's shape checked for what its kind of pill needs (Topology's `standIns`: public),
  a shape that is private refused, naming the node's key and the edge, its hint saying making it public is the user's call, never made so here; then the edges,
  a run a board (the near end's), pill makers before the edges that share their pills (`via:` with the kind that can stand for the end, `in` the pill's frame,
  its place exact; `share:` the host's id, the near end's for a `share` that names an end of the edge), straight arrows last;
  then each pill shown and put as the document says (`placePills`: with `place.pill.size`, showing what it stands for whole, as large as fits that
  in its own proportions, which the kind that stands in answers, Topology's `StandIns.showCard` with `.fitting`, a reference a mirror;
  without it, by its name again where the drawing had it whole; then into the frame `place.pill.in` names, or onto its board, with the room it takes
  starting at `place.pill.at`, since a run that finds an edge drawn already places nothing; the edge's `did` then `updated`); then,
  where an edge goes behind the shapes, the drawing's
  containers put under its other shapes on each board (`stackContainers`), each with what it holds, as an arrow behind the shapes is over the containers
  under its ends and so over a card lower than those (a redraw's new frame came in on top of the cards there);
  a person's shape stays where it is in the stack, and what is so already isn't touched; then a dry run of every node as it is,
  for what each still needs (`problems`); then every issue of the drawing's own shapes as the copy leaves them (`sayIssues`: each node's,
  then each edge's arrow's and pill's, once); then the drawing's record, written in the rehearsal.
  A row the drawing's last document wrote and this one doesn't is taken off (`takeRows`, after the properties): rows written a line each join what a
  shape holds, so a row left out of a statement stays. The record keeps the ids of the rows the document wrote (`DrawnState.rows`), found by name among
  those of a shape drawn from the node alone (`registry.parts(of:)`), else (a header) by all they say but their id, for any property a value writer
  writes; a row a person added, or changed since, stays.
  A `canvas draw --drawing` run that joins a shape keeps the ids it had, as it keeps what a person changed (below).
  What the document places (a node's `place.at`, one a person `held` included, and a pill's `at`) is never nudged (`DrawHolding.swift`).
  It is in the container the document says, or, where that is none or a person's own container is in between, in the innermost container
  that isn't the drawing's and holds more than half of it.
  That container grows to hold it whole (`Settlement.gap` past an edge it hung over), moving nothing and never shrinking, for what a run made, moved
  or resized alone, so an unchanged document changes nothing; a locked one refuses (`read_only`). A drawing's frame is held so too, and takes in and
  lets out what isn't the drawing's as any frame put down does (`settle(container:leaving:)`). A person's `canvas draw` script is put down as ever.
  A frame grown over another placed shape takes it in during the same run, round again until nothing changes, so the next run agrees.
  A person's container goes where the document has all it holds of the drawing's (`DrawCompany`): where that is another container than it is in
  (a band that comes round it, their frame with another key) or the board itself, it goes there just before those are drawn (`takeAlong`),
  as far as they go, or round where they go when they don't go alike, with what else is in it. Where they part it stays, and those leave it.
  Until it has gone, what the run puts down where it stands (the frame it goes into, say) isn't in it (`DrawExactly.leaving`).
  One that is locked can't, and the run is refused, naming it.
  One that holds nothing of the drawing's is as any loose shape of theirs: a container of the drawing's put down on it takes it in or nudges it out.
  A property the last document gave a node and this one doesn't is taken off again (`takeUnsaid`, by the record's `gave`), unless a person changed it:
  the shape is as one drawn from the node alone has it, a type's `schema` too, and a lock the document gave (one a person put on, or a locked frame
  round it, refuses). Its title stays (the name it is known by), and its box, where the document stops saying a size; rows are `takeRows`',
  and an edge's properties are not taken off (an arrow keeps its bow).
  The record is the base a later run compares three ways (`DrawnState.keeping`, in `writeRecord` and `Draw.join`). What this run's document says
  (`DrawnState.Said`: a node's properties, rows, place, size and frame, an arrow's properties, a pill's `place.pill`) is kept as the run leaves it.
  A pill's frame and place are compared the same three ways (`placePills`): the record keeps what the document said last
  (`DrawingRecord.Shape.said`), and the frame and each number of the place go where the document says where that differs, else stay as the file
  has them, so a person's move outlasts a redraw and stays in `:changed`. (A node goes where `place.at` says each time unless `place.held` says.)
  It stays with whatever frame the file has it in, wherever the run puts that, though the run let go of it on the way (its frame came out a row
  shorter) or another frame took it in (one that came where it was).
  Where the run took that frame from the board (the document drops it, or has it on another), the pill goes where the document says; a locked one stays.
  Of the rest, what a person had changed and the run left as it was (a row of an array by its id; each number of the box, a position from its holder,
  which the run may have moved) keeps the value recorded before. So a person's change is where the shape differs from the record, `:changed` names it,
  and it stops being one as soon as the document says the same; a kind a person turned, once the document says that kind.
  An edge whose arrow a person deleted is drawn into the pill the record has for it, where that stands for the edge's end and row still
  (`DrawOptions.standing`), so its look and its lock stay and it is the one pill; `place.pill.at` moves it, as it moves a pill with its arrow.
  A pill of the record's that no arrow runs into once the edges are drawn goes (`dropForsakenPills`), unless locked or read-only: then it stays,
  in the record.
  A pill that isn't in the record is a person's (`isPersons`): an arrow of the drawing they aimed at it stays there, where it stands for the edge's
  end and row, and no run moves, records or deletes the pill.
  A pill goes only when no arrow that stays runs into it: one a person drew into the drawing's pill keeps it, and it is the person's from then on
  (out of the record, and out of `deleted`, which names only what went).
  A locked or read-only arrow or pill the document drops refuses the run (`read_only`), as such a node does, so nothing goes.
  So does a pill the document says another place for while it's locked, or in or bound for a locked frame, as a locked node whose place changed does:
  kept as said though it couldn't move, it would never move.
  Where a person aimed the arrow of a group's maker at a pill of theirs, the group's own pill is still the drawing's (`ownPills`): the maker's
  `place.pill` places it, the record keeps it under the maker's key, and a new edge that shares goes into it (`DrawOptions.standing`).
  The document's rows then stand in its order, a person's after the document's row it followed, at the end where that one is gone.
  An edge the drawing drew otherwise than the document draws it now (straight where it goes through a pill now, through one where it is straight now,
  from another board, at a node drawn anew, whose old shape a pill would go on standing for, or into a pill its group doesn't keep) is deleted first,
  with the pills it empties, and drawn anew, since `draw` keeps an edge as it was drawn (`via:` over one drawn straight is refused).
  An arrow keeps its bow where the document no longer says `place.bend` (as it keeps `place.behind`: a pair drawn both ways is bowed by `draw` itself);
  `bend: 0` straightens it.
  The edges through pills come in groups, one a pill: the edge that makes it (no `share`) and those that share it,
  by the node they are beside, the end it stands for, that end's row where the row has a pill of its own, and which end that is;
  two edges that make pills are two groups, but where `draw` puts them into one (the same rows told apart by a channel; an edge with an `is`, into its
  near end's). Which of a group the plan calls its maker is the plan's to pick,
  so a group keeps the pill its maker's arrow runs into, whichever it picks (a pill is the group's whose edge the record keeps it under,
  else the first group whose maker runs into it), and an arrow in another group's pill (a group the plan split, merged or gave another host) is drawn anew.
  A pill a group keeps is kept when the edge the record has it under is gone.
  The record keeps a pill under its maker's key, and a pill the drawing deletes takes the drawing's other arrows into it, whose edges are drawn anew too.
  The editor takes in what the rehearsal did as one step (`editor.adopt`, [undo](undo.md)); a file changed meanwhile is refused (`busy`),
  and a dry run takes nothing.
  The answer (`DocumentResult`): `nodes` (`key`, `did` created, updated or unchanged, `id`, none for a dry run's created, `at` its room,
  `overrode` what a person had changed since the drawing last wrote it that this changed again, `problems`), `edges` (by place in the list, `did`,
  the arrow's `id`, `via`), `deleted` (`key`, `id`: a node's, and an arrow or a pill drawn anew), `warnings` (by key or edge:
  what a run said that is no issue of the drawing's own shapes, a push, a near miss, an issue it brought to a shape that isn't the drawing's (on the key of the
  node whose statement brought it, the shape named in its message), then the issues of the drawing's own shapes as the drawing ends, each once,
  its key in quotes leading its message, and none of what a node still needs, which its `problems` say;
  what a phase said of the drawing's own shapes is left out, since a later phase may mend it (a relationship's row is empty until the edges are drawn),
  and so is a phase's count of more shapes: `DrawWarning.about` says which shape an issue is of, and neither it nor `countsMore` is on the wire), `on`.
  A refusal anywhere is the run's own, its lines mapped to keys and every `#<id>` of the document's said as its key.
  A run of `apply` draws on the board it says and no other: the same two shapes joined through a pill on another board are no reason to draw it there,
  so one link is drawn on every board it is put on (`draw(parsed:)`, a program's run with `DrawOptions.board`).
- **`canvas measure` of a document** (`DocumentMeasure.swift`, `measure(document:on:program:in:namesBeyond:)`;
  Automation's `measure` takes one when its text starts with `{`, `MeasureAnswer`, and `--on`, a document's alone, the board apply will draw it on,
  else where the drawing was drawn, else the root: the names of what holds that board start every pill's place, so a pill is as wide as it is drawn there;
  the measure's scratch board runs a clock that never moves and holds the document's nodes before their adornments are read,
  so a type's chips say the document's own type): every node a statement named by an id picked for it, with every property,
  measured by `measure`'s own drawing (`measured(script:…options:)`), so a type's schema, `is` by key and the ends size it as a draw does; `nodes[key]` (`size`,
  its room; `above`; `titleWidth`, Adornments' `adornmentLeastWidth`, how wide it must be for its title's pill or tab and its chips to show whole;
  `rows`, for each row an edge names, its middle from the top of the room;
  `level`, for a kind that has a place for an arrow to it as a whole, read off its geometry's `entries` as the arrows read it: `y`, how far down its sides that
  place's middle is (a class's or an API's own line, a table's first row), and `always`, whether every arrow to it as a whole is drawn level (it has a `line`
  of its own), or only one to a row, a pill or a shape of which that is true);
  `pills`, one for each thing a pill would stand for (`target`, and `row` where the app makes a pill for a row of its own), `from` the key of the node
  holding the pill, `size` the room it takes, which `place.pill.at` is the top-left of (`.written` seats from the document's own chains,
  with a person's containers that the file has round the drawing's shapes and the run leaves round them among them, `theirs(round:)`, as the drawn
  pill names those too;
  what has no title is called as a drawn pill calls it, `drawLabel`: by its words, else "Untitled" and its kind):
  where edges say `place.pill` (with or without `at`), those pills, held by `place.pill.in`, else the board of the end beside it, and with a
  `place.pill.size` the room of the thing shown that large; where no edge says one, a pill for each end a pill can stand for, held by what holds
  the other end;
  `edges` the app would refuse, by place: a row the shape doesn't have, and what the edge maker refuses over the two ends alone, rows and all
  (no channel), for an edge with `place.pill` its end through the pill asked as the pill that would stand there, and without one only between
  shapes on one board; asked once for each pair of kinds, rows, pill end and attributes; `lines`,
  the pairs of edges the app draws as the halves of one line through a node (Draw's `DrawLines`, which Types fills:
  a relationship type with one end on each side whose far ends are two shapes, drawn as one arc through it, `ArrowThrough`), each `{through, edges}`,
  the node's key and the two edges by place, the one into the node first, left out when there are none; `constants`; `warnings` by key; and,
  with `--tightness` (Automation's, a document's alone), `tightness`: how alike the two notes of each link are (`DocumentLinks.swift` reads the pairs and each
  note's title and words, `DocumentTightness.swift` is the answer's wire type, Automation's `Tightness.swift` asks the embedding model:
  [command line](command-line.md), the measure bullet, which owns Draw's files).
  A pill's path names an untitled container by what its kind is called, as the app does.
- **Records** (Draw's `DrawRecords.swift`: the point `DrawRecords`, at most one, `registrar.drawRecords(read:write:names:isKeptAside:)`,
  the last saying whether the file holds its drawings in a form this build can't use (Drawings: `file.keptFileValues` has `drawings`),
  when `apply` and `draw --drawing` are refused, `drawings_unreadable`;
  and the values `DrawingRecord` (its `board`, `root` or the owner's id, and `shapes` by id) and `DrawnState` (a shape as the drawing last wrote it: `kind`,
  `props` (its own and added values, as `record.propertiesJSON` holds them, less where it is), `board`, `container`, `box`;
  `changes(from:)` says how one differs: `kind`, `board`, `frame`, `moved`, `resized`, then each property by name)).
  Drawings (platform, an engine, `Sources/Drawings`, on Canvas and Draw) fills it: `DrawingsPlugin` declares the file value `DrawingsProperty` (key `drawings`,
  `DrawingRecords`, every drawing by name), shipped after the draw engine's words.
  Nothing is kept on a shape, so a copy of a drawn shape isn't the drawing's; a shape the file no longer holds stays in the record (what the drawing made that
  is gone).
  A state says the version its kind's properties are at (`version`, and `added` for an added value's, if it isn't 0),
  since a later build may read it: where one differs from the shape now, `changes(since:of:reading:)` reads it as that build's board would be
  (`BoardCodec.decodeRecord(properties:…)`) and compares again, so a member added since, or renamed, is no one's change.
- **One shape, asked from outside** (`editor.drawing(of:)`, Drawings' `ShapeDrawing`): the drawing that made a shape, its record,
  and how the shape differs from what was written (`changes`, `isAsDrawn`), for a module that must know before it takes a shape away.
  Nil for a shape no drawing made, one this build can't read, and while the file's drawings are kept aside;
  of two drawings that wrote one shape, the one it differs from least.
- **The words that read a drawing** (Drawings' `DrawingQueriesPlugin`, id `drawing-queries`, after Queries' selection words in the shipped list;
  both take the drawing's name and read the file alone, `reads: .file`): `:drawn-by("NAME")`, the shapes the drawing made that the file holds,
  each row with `key` (its key in the drawing, `#<id>` for what a draw run joined) and `in` (the key of the drawing's shape that holds it: its frame,
  else the shape whose board it is on), and in the answer's `absent` what it made that the file no longer holds (`{id, key}`); `:changed("NAME")`,
  those of its shapes that differ from what that drawing last wrote (`DrawnState.changes(since:of:reading:)`, read with the shape's kind as it is now),
  each row with its `key` and `in` as `:drawn-by`'s and `changed` saying how.
  Taking them up costs the main actor O(1) (`DrawingsFact`: the file, a value, and every kind's schema, a table the registry keeps, `registry.memo`;
  its revision, for a standing query, is `DrawingsRevision`'s count, a service of `DrawingQueriesPlugin`'s that moves with each commit that writes the file
  value and each file put in place: [queries](queries.md), Standing queries); a drawing's shapes are read off it, in `seeds`, `matches`,
  `rowMembers` and `absent` (`Drawn`), one drawing at a time, so a shape two drawings hold is judged by each against what that one wrote.
- **`canvas draw --drawing NAME`** (`DrawParams.drawing`; Draw's `draw(script:…drawing:in:)`): a real run joins the drawing:
  every shape a row names that the board still has, every arrow and pill it drew (a row's `arrow` and `standIn`, never said),
  kept in the record with what it now is, keyed by `#<id>` where the drawing has no key for it, in the run's own step;
  a row deleted by its id goes off the record; a dry run keeps nothing; `no_drawings` with nothing that keeps them,
  and `drawings_unreadable` (as `apply` is) while the file's are kept aside, a newer build's: a drawing it has would be drawn again beside itself.
- **What the core lends** ([editor](editor.md), [undo](undo.md)): `editor.rehearsal()` remembers the editor and file it was made from (`rehearsed`),
  and `editor.adopt(_:named:byAgent:)` takes in what a rehearsal committed as one commit and one step:
  `DocumentDelta(from:to:on:)` (the board shown shape by shape, every other board whole, the entries that didn't read as boards,
  the file's values) applied as undo applies a step, but as a new step (`willCommit`, `commit(_:changes:applying:)`, `didCommit`), `byAgent`; false,
  changing nothing, for a rehearsal of another editor or a file changed since.
  Admission is asked on the rehearsal as on the editor: `EditorService.rehearsalDidBegin(from:in:)` lets Constraints give the rehearsal's index the source's
  answers, so a move `apply` or `rehearse` draws into a place that refuses it is refused (`cannot_contain`), as `canvas draw`'s is; `adopt` itself asks nothing.

## Testing

- AutomationTests' `applyTests` (ApplyTests.swift, over tiles and pens, with a records plugin of the test's own, `TestDrawings`):
  made by key where the places say (negative too) in one step and taken back by one undo, the record by key; a pen's shapes from its top-left; again unchanged,
  a label updated, a key gone deleted, a tile outside the drawing untouched; a dry run; every refusal of a document by key at once (an `in` naming no node,
  a key twice, a kind with no tool, `in` a shape that holds none, a ring, no drawing name); a draw refusal by key; `no_drawings`;
  `draw --drawing` (kept by id in the run's step, a dry run keeping nothing), and what it joined to a program's drawing kept through that program's next apply;
  `measure` of a document by key.
- DrawingsTests' `shapeDrawingTests` (`editor.drawing(of:)`, over fixtures and `DrawingsPlugin`): as drawn, moved, a copy, a person's,
  one gone, and two drawings of one shape.
- CanvasTests' `adoptTests` (RehearsalTests.swift): what a rehearsal did on every board and to the file's values as one commit and one step,
  undone and redone whole; a board it made coming and going whole; another board shown; a file changed since, another editor's rehearsal, none at all;
  a rehearsal that did nothing.
- CompositionTests' `applyShippedTests` (ApplyTests.swift, the shipped plugins: a type, a frame holding a note of it typed by key with a value,
  a note mentioning it by key, an arrow: where they go, the record, one undo; again unchanged, a text updated, a key gone deleted with its arrow,
  a note outside the drawing untouched; a dry run; a person's move said in `overrode`; refusals by key; a type on a subboard's board and its note on the root,
  the type written first), `applyRedrawShippedTests` (a pill moved in its frame and then out of it, the same pill, one undo;
  an edge drawn straight drawn anew through a pill and back, the pill it left deleted; a node moved to another board drawn anew with nothing left standing for
  the shape that went; the drawing's issues said once as it ends, every time, and one it brings to a person's note on the node that brought it;
  a run's warnings on the wire only their line, message, severity and attribute) and `applyReviewTests`' measured lines (a relationship type with one end on
  each side named, one with two ends on a side and one related to itself not, and the two halves `apply` draws lying on the circle through the three middles,
  bent, the lone ends straight), `kindsAttributesTests` (contract 1: every added property a language may write is in `canvas kinds`),
  `drawingQueriesTests` (`:drawn-by` rows' `key`, `in` and `at`, `absent` for what a person deleted, `:changed` saying moved and text,
  nothing for another drawing's name; what an earlier build recorded read as its boards are, so a member renamed or added since is no one's change;
  `apply` and `draw --drawing` refused, and nothing drawn, while the file's drawings are kept aside);
  the drawings value among what PersistenceTests hold of every shipped file property, its record and its fixture.
