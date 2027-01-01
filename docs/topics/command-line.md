# The command line

The `canvas` command line: the wire (CanvasRPC), the CLI, `CommandServer`, Automation's commands (`draw`, `rehearse`,
which draws several scripts on a copy of the file, `show`, `kinds`, `measure`, which reads a board's types, `capture`, which takes a picture of a board,
and `undo` and `redo`, the app's own run for an agent),
Draw (platform, an engine), the engine under `canvas draw`, with its language and its points (`is:`, a note's values joined member by member,
what each shape's values still need), and the canvas skill that teaches them.

Related: [queries](queries.md), [adornments](adornments.md), [language models](language-models.md), [properties and schemas](properties-and-schemas.md),
[shape references](shape-references.md), [containers](containers.md), [titles](titles.md), [connections](connections.md), [validation](validation.md),
[boards in a file](boards-in-a-file.md), [digest](digest.md) (the skill built on `canvas measure` and `share:`),
[types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The command line](../plugin-system.md#the-command-line), [draw](../plugin-system.md#draw).

## Architecture

- The command line (`canvas`, for agents first, people too; `docs/plugin-system.md`, "The command line"): agents never read or write a board's file,
  only run `canvas`, which asks the running app.
  The wire is CanvasRPC (layer `wire`: knows no canvas, plugin or AppKit): JSON-RPC 2.0, a message a line,
  over a Unix-domain socket only this user can reach (`~/Library/Application Support/InfiniteCanvas/canvas.sock`, or `CANVAS_SOCKET`;
  the app that holds `canvas.sock.lock` listens, so a second app gives up and a crashed one's socket is taken over); `CommandSpec`,
  a command's description with its params as a JSON Schema, and how params are spelled as arguments (`spec.params(from:)`, `usage()`, `help()`);
  the blocking `RPCClient` and the `RPCListener`, which answers each request as a main-actor task of its own (its `Handler` is async;
  `init(path:synchronous:)` wraps one that answers at once), a connection's answers in the order its requests came,
  and cancels the requests with ids still running once its client hangs up (never notifications);
  and holds an activity of the process's for each request from its line read to its answer written (`Answering`: `ProcessInfo.beginActivity`, user-initiated,
  idle system sleep still allowed), so macOS doesn't nap the app while a client waits: an app whose windows can't be seen is napped (App Nap:
  its threads at a low priority, its timers put off) and stays napped while it works, an app an agent drives is in the background as a rule,
  behind the terminal or the app the agent runs in, and napped it answered six times slower (2026-11-05,
  a worktree's build hidden on a socket of its own with this repository's ingest open, 13,577 shapes: `canvas apply --dry-run` of that drawing,
  every verdict `unchanged`, 21 to 25 s napped and 4.2 s holding the activity, an unchanged `ingest` 74 s and 28 s; the main thread at priority 4 napped,
  28 while it answers, and 4 again within half a second of the answer).
  One a request, so requests answered at once hold one each (the app's server answers a query while another waits),
  each ended however its request ends (an answer, an error, a line that isn't a request, a client gone, `canvas` timing out among them;
  a notification's once it has run), and none outlives its answer, a cancelled command running on included,
  so the app naps again when idle (`RPCListener.activitiesHeld`, debug builds, counts them).
  `canvas` is CanvasCLI (layer `cli`: the wire only, never the app) and knows no command but `help` and `install` (below, the bullet after this one):
  each other run asks the app (`describe`) and makes the commands, their arguments and their help from what it says,
  so a plugin's command needs nothing of `canvas`, and it refuses an app of another `RPC.protocolVersion`.
  Results go to standard output (JSON when it isn't a terminal, text for people, `--format`), errors to standard error with a `reason` and a `hint`,
  and it exits 0 done, 1 the app couldn't, 2 usage, 3 unreachable.
  The app's end is CanvasUI's `CommandServer`, started by the app: `status` (which says `build`, the app's build id: below),
  `boards` and `new` are its own (`boards` lists each open file: its id, name and file, which is in front, whether it's edited, what its window shows, `shapes`,
  the board shown's, `fileShapes`, every board's, `CanvasFile.shapeCount`, and `view`, the room its window has for a board fit into it,
  `[width, height]` in points (`CommandServer.fitRoom(of:)`: what a first visit fits the root board's shapes into,
  the part of the view the window's chrome leaves clear (its title bar's row, and the sidebar and the inspector while they show:
  `coveredEdges`) less `CanvasEditor.firstVisitInset` on every side, and the same whichever board of the file the window shows,
  so a tool that asks twice plans the same; left out while the window has no size), which is what a tool that lays a board out shapes it for
  ([digest](digest.md)); `new <file>` makes a new, empty board's file through its document, saved as Save As saves one (`BoardDocument.newFile(at:)`),
  never as JSON, shows it through the server's `show` (the app's document controller; a test gives its own) and answers as `boards` lists it,
  refusing a file that's there already (or a folder as written), or that a board open is or another `new` is saving (`file_exists`),
  a known type's extension (`.txt`, a `UTType` that isn't dynamic; `invalid_params`), any other ending getting `.canvasboard`
  (`BoardConfiguration.fileExtension`) as the Save panel adds it (`Sprint 3.2` is `Sprint 3.2.canvasboard`),
  a folder that isn't there (`no_folder`) and a save that fails (`cannot_save`)), and it runs the rest on the board a request names (`--board`: its number,
  `BoardDocument.number`, its file, or its name) or the one in front, and there on the board inside the file that its window shows (`editor.board`:
  `boards` names it, `shows` and `showsPath`, root first, as `BoardID`s, and `status` the front one's, `frontmostShows`; no command addresses another yet),
  so a command's change is an undo step on that board; each command runs in a task kept against its board, and a client gone is answered `cancelled`,
  a board closed (`BoardDocument.close()`) `board_closed`, at once, the task cancelled and what it returns later dropped (every command, `draw` included,
  runs a main-actor hop after its request, so one cancelled before it starts never runs).
  Every other command is Automation's (platform, agent commands, which the app's server reaches through the host's slot for commands,
  [host slots](host-slots.md):
  `AutomationPlugin` fills it, `registrar.hostCommands`, with `automationCommands` and `runAutomationCommand`,
  and the app starts its server on `CommandServer.Commands(registry:)`, `registry.hostCommands`, async, as `Registry.runAutomationCommand` is):
  `registrar.automationCommand("name", "summary", params: P.self, positionals:, examples:) { params, context in … }`,
  its params a `SchemaDefined` list (each property an option, `fooBar` as `--foo-bar`; `x-value-name` for help), checked and decoded before it runs,
  its output anything `Encodable`, answered in the turn it's asked in; or, for one that waits (a model, a query), `runAsync:` (write the label out:
  a trailing closure that doesn't await picks `run:`), its output `Encodable & Sendable`, written as JSON and freed off the main actor
  (`AutomationCommand.encoded`, `@concurrent`; a `JSON` output passes through, and what the core writes is one: its `JSONValue` is the wire's `JSON`),
  a long wait looking at `Task.isCancelled`; its errors `AutomationError(_:reason:hint:)` (with `line:`, `column:` and `length:` in characters, `statement:`,
  `errors:`, and `details:`, whose members join the error's data under names of the command's own, never one of the error's),
  a board command's changes through `context.board()`'s `transact`.
  The registry refuses a name `canvas` can't type or that's kept (`RPC.reservedCommandNames`: `describe`, the server's `status`, `boards` and `new`,
  `canvas`'s `help` and `install`), a param named `board` or like `canvas`'s own options, and two commands of one name.
  A param that is one of a few words (a `SchemaCases` enum) may say what each is and when to take it (`schemaDescription`, a `description` beside each
  `const`; `CommandArgument.choices`), and help lists those under the options, a line each (`--style is one of:`): what an agent chooses by.
  A command's options may come before its name (`canvas --board 2 draw - < plan.txt`); text whose schema says `"x-stdin": true` is read from standard input when
  given as `-`; text whose schema says `"x-path": true` (`new`'s file) is a file named from where `canvas` runs, which it sends whole (`CommandArgument.isPath`,
  `Invocation.absolute`; an older `canvas` sends it as typed, and `new` refuses a file not named from `/`); an error about a script or a query carries `line`,
  `column`, `length` and `statement`, which `canvas` prints as `line L, column C: …` with carets under the columns (`Invocation.caret(under:column:length:)`),
  and several at once `errors` (protocol 2, which a param's `"x-timeout": N` and an error's `column` and `length` keep: an older `canvas` passes over them);
  a param whose schema says `"x-timeout": N` has `canvas` wait up to N s when it's given (`CommandArgument.waits`: a call waits `--timeout`,
  else the longest such, else `RPC.defaultWait`, 10 s; help says "(waits up to N s)"; `canvas query` is refused `too_slow` at 8 s,
  `QueryBudget.commandDeadline`, whatever the file, before that runs out: [queries](queries.md));
  CommandServer adds `board: {id, name, shows, showsPath}` to a board command's object result, as `boards` lists it,
  read in the command's own job just before it runs (so `draw`, which doesn't wait, names the board it drew on, whatever the person did since the request came);
  a command that knows better where it worked says `shows` and `showsPath` in a `board` object of its own, which the server completes (a query:
  the board shown as it took up the file, `QueryResult.shown`, since it may wait for answers to settle or on a model).
  Automation's own: `draw`, `show`, `kinds` and `measure` (below, after the stand-ins), `rehearse` and `capture` (their own bullets, below), and `apply`,
  a program's document drawn by key on every board in one step, with `measure` of a document (and its `--on`,
  the board apply will draw it on) and `draw --drawing NAME`, which joins a run to a drawing ([drawings](drawings.md)); the engine of the first,
  third and fourth is Draw, an engine (`Sources/Draw`: `draw(script:dryRun:reveal:program:in:)`,
  `measure(script:program:in:namesBeyond:)` and `kinds(named:schema:in:)`, throwing `DrawError`,
  which says the six fields of an error a script has and no wire code), and each command resolves its board, calls Draw,
  and says a `DrawError` as the wire's `AutomationError` (`AutomationError.init(_: DrawError)`, nested `errors` too; `DrawParams`,
  `MeasureParams` and `ListKinds` are Automation's, in `Params.swift`).
  `draw` reads a script in a language after reladraw's (`THIRD_PARTY_NOTICES.md`), one statement a line:
  a shape named by its title (a title the board has restates that shape, any other makes one; a shape with no title is named by its id, ids as names, below),
  with attributes by its kind's schema and placements against shapes already named, never coordinates; an edge; a delete; a group or an ungroup (below);
  a style.
  DrawScript reads it (`Script(parsing:)`) and places it (`LayoutProblem.solve()`, its obstacles,
  every board shape with a solid that the script doesn't move or delete (`ShapeContext.solidBounds(of:)`, the core's rule:
  its bounds where its geometry is closed, finite and not flat, never a shape kept aside; what a container the script moves holds met where the container takes
  it, never where it is now, `LayoutProblem.Free.carries`: moved as far as the innermost such container moves and kept clear of by a bound against that
  container, so containers can trade places in one run, and `board`'s box leaves it out as it leaves out what the script moves),
  filed once a run in DrawScript's `ObstacleGrid` (boxes only, in paint order, so a plugin that speaks no wire places shapes among others the same way,
  as Moving's `/move-to` and `/move-near` do, [moving](moving.md); Draw's `ObstacleIndex` fills it and keeps each obstacle's shape beside it),
  and each answer kept, so a draw costs what's near what it places: `./build.sh bench` holds 20 notes pushed along rows of 10,000 shapes to 150 ms);
  Draw's `Drawing` resolves it against the board shown as the run starts (new shapes from `placement.shape(at:)`,
  attributes through `registry.shape(_:setting:)`, JSON held to the kind's schema first, `registry.schemaViolations(of:kind:)`,
  so a member its type hasn't is `invalid_value`, not dropped; a property whose schema says `readOnly` (`Property.readOnly()`) is no attribute
  (`KindVocabulary.isAttribute`: written, it's `unknown_attribute`, and `kinds` leaves it out),
  and a string whose `format` is `x-canvas-query` is asked of the query engine once read (`DrawQueries.swift`: `editor.queries?.checkStored`,
  syntax and vocabulary, and no word that reads the editor (`:selected`, `:current-board`: `query: “:selected” can’t be used here.`),
  since the query is stored to run later, so a bad one is `invalid_value` with the engine's own message and hint and nothing is drawn;
  without QueriesPlugin it isn't checked; Draw uses Queries, and the format names no kind); an object value replaces its whole property;
  a size the kind derives from what's set, a note's height, is the one it's placed at, and `size:` with a width alone (`300x`,
  DrawScript's `Size` with no height) builds the shape at that width first and puts what the kind derives in step there whether anything's set or not
  (`registry.derived(_:)`, the core's), so a note is that wide and as tall as its text there in one run, and any other kind keeps its height;
  a whole `size:` (`300x200`) is given as a resize by hand gives a frame (`registry.sized(_:to:giving: .both, in:)`, the core's `CustomSizing`),
  so a note keeps the height as the least it is (typing never takes it under) and is as tall as its words past it, never cut off,
  and any other kind is that size; a `size:` under the smallest its kind's placement draws (`Placement.minimumSize`, the one place a kind says it:
  a frame's 96 × 64, which the Frame tool's drag, resizing and Create Frame read too) is `invalid_value`, as one over 100000 is,
  with the size to write (a shape restated at the size it is already changes nothing, and goes through); `view` is where the camera is headed,
  `editor.cameraTarget`, the part of the view the host leaves clear, `unobscuredViewport`, as `--reveal` fits into; `origin` is the board's (0, 0),
  a fixed box with no size, `PlaceWord.origin` and `Target.Box.origin`, which ties a shape to the board as `board` and `view` do and is no obstacle and no zone:
  what a layout worked out elsewhere is placed from, with no shape drawn to measure from, as canvas-digest places every board ([digest](digest.md))) and applies
  it in one `editor.transact("Draw")`, one undo step, marked `byAgent` (deletes, each shape's with every connection bound to it, a subboard's with its boards,
  said in a warning, unless one holds a locked shape, and a container's (a frame's) letting go of what it holds, the core's; shapes,
  each after what it's drawn inside, on or in, a restated container before what it holds, and raised above it,
  or a zone it sits in where it lands (`Solver.isZone`: an obstacle that wholly holds the shape where it already sat,
  a shape it's placed against at twice that one's area, where it lands and another shape too at twice its own, or the view it's placed against or drawn in;
  a shape the script places counts as held only when it's there for a reason of its own, `Solver.counted(by:in:)`,
  so two new shapes never hold each other on an empty note), while writable (`transaction.isReadOnly(_:)`: a shape in a locked frame,
  or on a locked subboard's board, is read-only), each put down as by hand once every one is where it goes (so none is judged against where a shape the run
  moves was), one by one, those holding no shapes first, then the containers, new, placed or resized: settled by the in-or-out rule (`transaction.settle`:
  wholly in or out of a container whose edge it's over, nudged, and said, glided after a real run, `editor.glide`;
  a container put down taking in what it lands on, also said; a read-only container refusing the run, `read_only`),
  a container placed elsewhere taking what it holds along (`translate`), which is never in its way (`LayoutProblem.Free.carries`),
  and a placement against what it takes along `unsupported`, while a container's edge is no zone's to warn about; and the edges against `transaction.shapes`,
  made before that put-down so it judges by a transaction that holds them (`Drawing.layOut()` laid the same arrows in for the rooms); anything wrong,
  or `--dry-run`, throws out of the body, so nothing commits and no step opens); a real run ends a person's typing only once it's placed,
  has been applied once and thrown away without an error, and changes that shape, and waits out a drag or a press held (`busy`, `undoHistory.isPressHeld`:
  what commits during a press is its step's); its result is rows by line and title, with the id of each shape the file has (`id`, below), and warnings,
  among them names (`ShapeNaming`: a note's mentions) of shapes that aren't in the file or are on boards the app can't show, as the result lists them,
  since a script wrote them.
  Shapes put in a container that keeps a line ([containers](containers.md): an [inbox](inboxes.md)) are placed by the line (`DrawInLines.swift`):
  those a statement puts `in` one, or, with no `in`, `below` or `above` something that stands in one.
  `layOutLines`, the last of `layOut()`, writes each line the script changes as it will be (what stays, less what goes, plus those put in:
  first, together, as written, or by the neighbor named), innermost first, and gives each shape put in a `LineSlot`, its room from the container's corner,
  the container its size, and what stays where it moves to (`lined`), so what's placed against any of them is placed against where it ends up.
  One that comes in from anywhere else, its statement writing no `size:`, is first the size its kind is in a line (`fit(_:toLineIn:reading:)`, the core's
  `registry.fitted(_:to:)`: a note as tall as its words), so the line is laid out by what the commit leaves; a written `size:` the commit states
  (`transaction.givesSize(_:)`), so it stays.
  One put by something in a run (those first, or those under one shape) is of that run, so the next of it comes after.
  A container placed by what it holds, at any depth, gets no slot from that, so it is refused as any that is.
  `place()` pins a slotted shape there, whatever it says of where, and it is never `no_room`; the commit stands them in order (`standUp`, `Transaction.stand`)
  before the rest is put down, and a refusal is worded as settling's is (`refusal(of:by:settling:since:in:)`).
  A placement a line doesn't go by, and a `size:` on such a container, is left out with a warning.
  To the solver such a container is no region (`LayoutProblem.Obstacle.isRegion` false): never a zone but for what sits in something it holds.
  DrawScriptTests' `solverTests` hold that, CompositionTests' `InboxShippedTests` the rest.
  A shape bound (`ShapeReferencing`) to one not on the board is refused.
  A kind whose title is only derived (none shipped; Titles keeps the API) can't be titled by a script, and is renamed by what it's derived from (`renamed`);
  a type is a note drawn with `schema:` (Types' added property, an attribute as every added property is), named by its title.
  It never names a board: it draws on the one what it names is on (a title names a shape on any board of the file the app can show, the board shown's first;
  a new shape goes on its placements' targets' board, or the one `in "X"` names: the board X holds (a subboard's), or,
  for X a container on its board (`ShapeContaining`: a frame), that board, the shape kept within X as `inside` keeps one (`LayoutProblem.Free.holder`,
  `no_room` if it can't be, except that a shape placed by a lone direction (`right of`, `left of`: centered on its target across; `above`, `below`:
  along) that would cross X's inner edge only on the axis the direction leaves free is slid along that axis until it is inside, keeping its side of the target,
  and a warning says so (`"n2" was slid down to stay inside "f1"`: the solver's `Solver.slide`,
  which holds the centering from one side only and `LayoutSolution.slides`); it stays `no_room` when the shape can't fit X on that axis at all,
  when the shape has more to say on the axis (a corner, an alignment, a direction against several shapes that move apart:
  those are settled as region alignments, never as the centering the slide gives up), or when a trial solve with the slide's edge still finds the bounds
  contradicting (a list held across: the refusal then names X, as before the slide); a slid shape is then separated from siblings as any shape is (slid,
  then pushed, both said), and drawn again it is `unchanged`.
  A shape a direction sends toward X that stops short of it (`in "F2" right of "A"`, A in the frame before F2: the gap past A ends between the two)
  goes on that way until it is inside, as a gap is a minimum, and the same warning says so (`Solver.goOn`: X's edge, the gap in, is one more bound the way
  the direction's is, kept only where a trial solve of it leaves X where it was and the shape inside; never for a shape an alignment fixes on the axis,
  nor for one out past the far side, which is too big for X or sent away from it).
  Shapes placed alike `in` different containers are a list in each, never one across them (`Solver.findLists`), so one that goes on takes none out of its own.
  Every slide is tried before any shape is refused, as one may be out only because a shape it lines up with, further down the script, is.
  A shape that no size of X would hold, as what it's placed against lies past the edge it went out by, is `no_room` naming the placement
  (`"N" is in "F2", and left of "A" puts it outside "F2"`: `Solver.sentOut`), never told to make X bigger.
  With no other placement, and not in X already, against its top-left, 40 in,
  a clause written `in "X"`, the next free place from there, so what it is kept clear of is no push to say: `ShapeItem.landsWhereFree`),
  `no_room` when it doesn't fit, saying what all that goes in X needs of it (`Solver.holderNeed`: the list whole, with what X holds,
  solved again with X far bigger) and the line to restate X with, `Holder.restating`, as the script writes it; and in X once put down,
  `read_only` for a read-only X (a locked frame, or a subboard whose board is read-only: its own lock, or a lock above it,
  `"X" is read-only (locked, say), so nothing goes in it`), `unsupported` for a subboard the script draws (a frame or a database it draws holds what the same
  script puts `in` it, on any line: `Drawing.contain` finds it among the items, `applyOrder` makes it first), `circular` for the shape itself or one it holds;
  else the board shown), read through the core's `editor.reading(of:)` (`BoardReading`: shapes, a `ShapeContext` and paint order,
  the view it would be shown with, and `isBoardReadOnly`) and committed with `transact(on:)`, the window staying put (`--reveal` shows it);
  a board that's read-only (a locked subboard's, and every board under it) takes nothing new: a new shape that would land there,
  by its placements' targets or on the board shown, is `read_only` (`"N" would go on "Plans"'s board, which is read-only (locked, say)`,
  `FileNames.named` naming the board, each statement's first problem, found as the run starts, so a dry run says it too, with nothing changed and no step),
  and so is a new edge (`edge "A" -> "B" would go on …`, found as it's applied, in `connect`);
  changing or deleting what's on it is refused as any read-only shape's is (`target.isReadOnly`, `transaction.isReadOnly`),
  and a restatement that changes nothing is `unchanged`; one run is one board (`several_boards`, but for an edge between boards, next),
  its result's `on` says which, and a delete can't take the board shown or one above it (`board_shown`).
  `canvas show <name>` or `--root` (Automation's) moves the window; the name is a title, or an id or a path as a script writes one (below, Paths as names).
  `canvas undo` and `canvas redo` (Automation's, `Undo.swift`, no params) are Edit › Undo and Redo run for an agent: `editor.undo(byAgent: true)`,
  whose commit is an agent's (`ChangeSet.byAgent`), on the file's one history, so the step is the newest whoever made it, as ⌘Z's is.
  The answer is `{undid | redid: {name?, byAgent}, board: {shows, showsPath}, canUndo, canRedo}`: the step as the core's `UndoStep` says it
  (byAgent when every commit in it was an agent's: [undo](undo.md)), and where the window is, since a step made on another board shows that board first.
  Refused `busy` while a press is held or a session runs, and while a shape is edited (`editingShapeID`), since ending the editing would close the typing
  as the newest step, which the undo would take back; `nothing_to_undo` and `nothing_to_redo` with none.
  AutomationTests' `undoCommandTests`.
  A kind whose name is which thing it stands for (`DrawNaming.isOneOnBoard`: Titles' `title(writtenTo:)`) has one shape of a name on a board
  (`DrawOneOfAName.swift`): a statement naming it again, in any container, against any anchor or by a path, updates it where it is,
  and warns where it put it elsewhere (`"…" is on the board already, so it stays where it is, not in "Later"`, or the placement that doesn't hold);
  by `#id` it is placed as any shape is. One on another board is no obstacle: a statement's `in` or placements say the board.
  Its name matches without case in statements, `in`, edges, anchors, deletes, groups and paths (`Drawing.respelled` writes the script's names
  as the file spells them, before anything looks one up; a name another shape has exactly is left, and so is one of a kind that says `keepsCase`),
  there is no near-title warning,
  a statement that writes something else than its kind calls the shape (a stack's name without ` stack`, a day's date) is written as it's called,
  and what it wrote is kept to make a new one with (`ShapeStatement.given`), as a day's name, `Sun 13 Jun`, hasn't all that its date said,
  a `title:` is claimed by what the shape is then called (a day given another's date is `duplicate`),
  a statement with no name is refused (saying what the property's description says), and two of one name (a person's ⌘D) are
  `ambiguous_title` unless `in` names a frame holding just one.
  **A value may say where a new shape goes** (`registrar.drawPlaces(by:places:)`, `DrawPlaces`, `DrawPlaces.swift`: `SchedulingDrawPlugin`'s
  `time-slot`): one that gives it, with no placement and in no frame, is put exactly there (`ShapeItem.exact`), so a script may draw a
  day's ten things and place none of them.
  What the layout places is kept clear of it, as of a shape of the board (`ShapeItem.isPutByValue`, filed in `ObstacleIndex`), and says what it was
  pushed past.
  Without one, a script may leave a single new shape unplaced, and the rest are refused.
  What it doesn't own comes from Draw's points (eight here; three more, for a property's values, a run's reports and the lines a measure says,
  are under Types in draw, below), at most one contribution each (`DrawTextFormats`, one for each media type),
  filled by the plugins that own each meaning (AutomationTests fill them with fixtures of their own): `DrawNames` (`registrar.drawNames`: `TitleNamesPlugin`),
  `DrawLabels` (`registrar.drawLabels`: `MentionTextsPlugin`, what a shape with no title is called for the pill an edge to it on another board puts beside the
  other end: what Mentions calls it, its first line or its values), `DrawEdges` (`registrar.drawEdges`: `PortEdgesPlugin`,
  whose `sides` lists none for a kind draw can't name, neither a naming property nor a derived title, `registry.drawCanName`,
  since an edge names its ends (a reference drawn by its query, named by its id, is an end all the same, on its own ports: every channel on its left and right,
  so an edge into one is on the other end's first); the connector's connections made by name, on a channel picked from the port table as a drag would,
  `registry.connectionChannel(from:fromSide:to:toSide:)`, or `channel: none`, and never between a container and a shape it holds (`cannot_connect`,
  `"Sprint 3" can't be connected to "Fix the login", which it holds`, on any channel or none: Connections' `mayConnect`);
  an edge's other attributes are the edge kind's, an arrow's `text:` and `labelPosition:` among them,
  read by its schema as a shape's are and set on what `make` returns, which is made again over it to refuse one that says otherwise than the edge as written,
  an arrow's heads), `DrawEdgeIdentities` (`registrar.drawEdgeIdentity(_:)`, one plugin a property key: Types' `TypeNamesPlugin` names `is`,
  the edge kind's property that tells two arrows of a pair apart, below), `DrawChecks` (`registrar.drawChecks(touched:rest:)`: `ValidationChecksPlugin`;
  its two questions are what is wrong with a shape and, of what a run wrote, which other shapes to look at,
  [below](#what-a-run-brings-to-shapes-it-did-not-write)) `DrawGroups` (`registrar.drawGroups(group:ungroup:)`: Grouping's `GroupDrawPlugin`: Groups,
  below) and `DrawTextFormats` (`registrar.drawTextFormat(mediaType:describes:write:)`: `MentionTextsPlugin`, for mention text;
  a string whose schema says `contentMediaType` of the format's media type, wherever it is in a value (`DrawTexts.swift`: an attribute's, a style's,
  an edge's own, a string inside an object or a list, found by walking the value beside the property's schema, `$ref`s followed,
  and only for the properties that can hold one, `KindVocabulary.textTypes`, worked out by the core's `TextPlaces`),
  is handed to `write` as the script wrote it,
  with a `DrawTextContext` (the registry; the string's schema as declared, `$ref` unfollowed, so an annotation beside it reads; and `shape(called:admitting:)`,
  which finds the shape a title names, among those `admitting` takes, a nil admitting and a string saying why not, as a clause after its kind:
  the script's own shapes first, one drawn further down too, and one renamed to the title (`title: "New"`, the old title too); else the board the run draws on;
  else the board the window shows; else any other board the app can show (those last two are `FileNames.beyond`,
  which finds an edge's end on another board too); `ambiguous_title` for two or more in one place, `unknown_title` for none, with `Suggestions.closest`,
  or for one only the script's deletes have (`names "X", which this script deletes`), `invalid_value` for one called that and none taken,
  said as the format's clause) and keeps what it gives back; a refusal is the statement's, on its line, `"Plan": text: …` (`(from style x)`; an edge's,
  `edge "A" -> "B": text: …`); the file's names, `FileNames`, are read when a lookup first asks and shared with `Drawing.board(for:in:)`,
  so a script whose texts name nothing reads none, `DrawPlugin.fileNamesRead` in debug builds, and a title in a text never decides which board the run draws on;
  `canvas kinds` says what a format takes after the type of a property it writes, `text (@[Title] mentions)`, `KindVocabulary.compactType`); without one,
  titles are `no_names`, edges `no_edges`, groups `no_groups`, text kept as written, and checks only the schemas' bounds.
  `kinds` is the language's vocabulary (each kind's drawability, names, size, its `smallest` where its placement says one,
  what its shapes hold for `in` to name, `holds`: `board` or `shapes`, attributes with compact types, edge channels by side, and `via`,
  the pills that can stand for one of it, each with what it `needs` of the shape first: the makers of Topology's stand-ins (`registry.standIns`) that `fulfil` a
  blank shape of the kind, `needs` their own words, `public` for a reference, so a tool asks the app which kinds a pill stands for rather than keeping a list;
  left out for a kind none can; on the kind arrows are, `identity`, the attributes that make a link a statement about its two ends
  (`registry.drawEdgeIdentityKeys`, `is`), and `apart`, those that tell the arrows of a pair apart (`drawEdgeApart`, `channel`), so a tool that draws
  one arrow for many links keeps what they share; `--schema`).
  `query` and `query-vocabulary` are QueryCommands' (platform, an agent command, on Automation, Queries, QueryTranslation and the wire, which declares no point:
  `QueryCommandsPlugin()`, and `--ask` is a call to `editor.queryTranslator` whose `QueryTranslationError` it says as an `AutomationError`, reasons,
  messages and hints unchanged): `canvas query <query>|- [--ask <question>|-] [--limit <number>] [--count] [--brief] [--fields <attribute>]…` is a board command
  (`runAsync:`) answered about the whole file, taking exactly one of a query and `--ask` (up to 2,000 characters, `x-timeout` 60),
  and not both `--brief` and `--fields` (`invalid_params`); its answer is `{board, query (canonical), count, rows, warnings?}` (`board` where it ran:
  `shows` and `showsPath`, the board shown as it took up the file, which the server completes with the file's `id` and `name`), `asked` with `--ask`,
  no rows for `--count`, built member by member as JSON off the main actor (`QueryOutput.json`, the result consumed and freed there,
  never through `JSONEncoder`); a refusal carries its reason, message, hint, `line`, `column`, `length` and `statement`, the line as sent, whole,
  so the caret lands on what's wrong (at most 200 characters around it, `QueryOutput.quoted`, `QueryError.located(in:quoting:)`), and `errors`.
  `canvas query-vocabulary` (app scope) answers `VocabularyAnswer` (a kind's `naming`, not `titles`, which is Titles' plugin id);
  without `QueriesPlugin` both answer `no_queries` (`registry.answersQueries`).
  The languages are taught by the canvas skill (`.claude/skills/canvas`), whose every `draw` and `draw-error` block,
  and every `query` and `query-error` block (a CSS comment first: `/* matches: "Title", (kind) */`, `/* count: N */` or `/* reason: … */`;
  each must leave the file equal, not edited, no undo step; `reference/query.md` and `docs/query-language.md`,
  the whole query language, which is no page of the skill, marked `<!-- board: query-story -->` on their first line, run on the story file,
  `QueryStory.document(windowed: false)`, and `reference/references.md` and `docs/query-references.md`, marked `<!-- board: reference-story -->`,
  on `QueryReferenceStory` ("Services": a note (public by default), a reference to it, two channel-less arrows into the reference; CompositionTests,
  whose test holds the page's `via` snippet to what `canvas query` answers); a file's first line `<!-- board: <name> -->` names its board among `skillStories`,
  and a file with none runs on a new board), CompositionTests' SkillTests runs through `canvas` as built,
  query-language.md's words and edge types to `canvas query-vocabulary` and its blocks to the design's table of every construct (`StoryQuery.table`),
  and SKILL.md's description to 1,024 characters.
  SKILL.md is read whole for any drawing, so it holds only what every drawing needs, under 24,000 bytes, and says when to read each page in `reference/`,
  where the rest goes (SkillTests hold both).
  It opens with what makes a board good: six principles, then a piece each of two boards the owner judged good, a wedding's seating and an app's commits.
  The two come out opposite ways on purpose, one picture and several, so neither reads as a rule about every board.
  The page's later examples go on with the wedding.
  The skill teaches few queries, by example: an agent asks in English (`canvas query --ask`), and one that writes a query by hand
  has `canvas query-guide` (QueryCommands': the prompt `--ask` sends, `Shipped/ask-prompt.txt`, said as it is) and `canvas query-vocabulary`.
  A change to draw's language, its messages or the shipped kinds changes the skill too, and one to the query language, its words or edge types
  changes `docs/query-language.md` and the prompt.
  After a timeout `canvas` hangs up, which cancels what looks for it (a query, `--ask`); the app may still have run what it was sent (`timed_out`'s hint says
  check first).
- **`canvas decide`** (DecisionCommands, platform, an agent command, on Automation, Queries, DecisionModels and LanguageRules; `DecisionCommandsPlugin`,
  shipped after `QueryCommandsPlugin`; `canvas decide <query>|- "<question>" [--limit <number>]`, a board command, `runAsync:`, `x-timeout` 120):
  one yes-or-no question of every shape a query finds (`queries.run`, settling as `canvas query` does, at most `--limit`, 50, at most 500,
  the first in file order; a `limited` warning when it found more), each asked on its own by `editor.decisions` (so what it asked today is answered from memory)
  with its state as a rule sees it (`RuleChecks.states(of:)`, LanguageRules': its free context, no chip's finds),
  the question framed as the prototype framed it (`DecideStyle.request`: "Judging from the state, " and the question,
  its first letter lower-case as `RuleBook.noun(of:)` writes one), eight at once; its answer
  `{board, query (canonical), question, count, model, rows: [{id, title, yes}], warnings?}`, the rows highest yes first (to two places),
  equal ones in file order.
  Nothing is written and no step opens: a question an agent asks, where a rule on a type is what a person keeps.
  Refusals: the query's own (`AutomationError(_:in:)`, with its place), a blank question `invalid_params`, `no_queries`, `no_model` (no decision model,
  or no LanguageRules to build a state with), and the model's first failure (`no_key` and `key_rejected` with where to save a key,
  `model_failed` with `details.transient`, `cancelled`), every other call cancelled.
  The canvas skill teaches it (`reference/query.md`, "A judgment a query can't make").
- **`canvas calculate`** (FormulaCommands, platform, an agent command, on Automation, Queries, Formulas and Topology; `FormulaCommandsPlugin`,
  shipped after `DecisionCommandsPlugin`; `canvas calculate [<query>|-] <formula>|- [--limit <number>] [--why]`, a board command, `runAsync:`):
  a formula worked out for every shape a query finds, or for none, and what it came to; nothing is drawn, kept or asked of a model, and no step opens.
  One word is the formula (an optional positional before a required one takes a word only when there is one to spare: CanvasRPC's `CommandSpec.params(from:)`);
  either may be `-`, read from standard input, which one argument reads: a second `-` is refused (`StandardInputError.readTwice`).
  The command waits for the file's answers as a query does (`topology.settled(timeout: QueryBudget.settleWait)`, once), then asks the query (`queries.run`,
  `settle` left to that wait, at most `--limit`, 100, at most 1,000, the first in file order;
  a `limited` warning when it found more) and the engine for each shape (`index.workings(_:)`: every shape asks at once, so one run of the graph,
  off the main actor, answers them all, and what reads nothing of the shape is worked out once; with `--why`, 32 at a time and each with all it read,
  `Calculation`); a shape deleted before its answer came has no row and isn't counted; its answer
  `{query (canonical), formula, count, rows: [{id, title, answer | problem, …}], warnings?, pending?}`, or, with no query, `{formula, answer | problem, …}`.
  `answer` is `CalculateWire`: a number, text, a yes or no, a day as `2026-12-31`, a shape as `{id, title}`, several as a list,
  a blank (and a list with nothing in it) as `null`.
  `problem` is what one shape's values did to the formula (`FormulaProblem.line`); the formula's own slip,
  the same message for every shape (or the one answer of none), is refused before any row is said: `bad_formula` with `message`, `hint` (`FormulaProblem.offer`:
  `did you mean orders?`, or what to do: `put a query before the formula, to say which shapes`), `column`, `length` and `statement`;
  a formula that doesn't read at all is refused before anything is waited for.
  `--why` adds `read` and `leftOut` (`WhatWasRead`, made off the main actor from the working the engine tells of what each part read:
  each shape with the values read off it by their keys, `FormulaNames.slot(of:)` saying which value a name is,
  and those read off the arrow that led to it under `arrow`; the values a test read go with the shapes it kept and the ones it turned away;
  a shape read is never left out; what a `sort` goes by is read by none; a key every shape has, `CalculateWire.Member`, is under `values`;
  the first 100 of each, and of an answer that is a list, with `readCount`, `leftOutCount` and `answerCount` where there were more);
  and where the formula is one value's name on the shape, the `formula` that fills it (as a person reads it) and `from`,
  the shape that has it (its title) or the type that gives it, and the working is of that formula, its loop the row's `problem`;
  `typed: true` instead where it was typed, with `typedOver` (`formula`, `from`, `answer` or `problem`) where a formula stands under it
  (`FormulaIndex.source(of:_:)`).
  `canvas` waits 60 seconds (`x-timeout` on `formula`).
  `pending: true` says the wait for answers (two seconds) ran out.
  `canvas help calculate` lists the functions as the app has them (`describedBy:`, which Automation asks once the registry is whole:
  `FormulaFunctionTable(registry:)`).
  Refusals: the query's own (`AutomationError(_:in:)`), a blank formula `invalid_params`, `no_queries`, `no_formulas`.
  The canvas skill teaches it (`reference/formulas.md`, "Asking without drawing").
- **`canvas checkpoint`, `checkpoints` and `rewind`** (Checkpoints, platform, an agent command, on Automation, the core's file states and Draw's names;
  `CheckpointsPlugin`, shipped after `FormulaCommandsPlugin`): the file kept as an agent's turn begins, and put back as one undo step:
  [checkpoints](checkpoints.md).
- **`canvas highlight [<what>]...`** (Highlights, platform, an agent command, on Automation, Find's words, the queries and Neighbors' edge pill;
  `HighlightsPlugin`, shipped last): something pointed out to the person for a moment, on any board of the file: [highlights](highlights.md).
  The canvas skill teaches it (SKILL.md, "Pointing something out", and `reference/showing.md`), and every skill has an agent point at where it is about to work.
- **`canvas changes apply|discard`** (Engineering's `EngineeringCommandsPlugin`, the one product module with a command;
  `[--shape <name>]... [--dry-run]`, a board command, `run:`): what's marked on the kit's cards and on arrows made so, or taken back, on every
  board of the file or of the shapes named ([engineering](engineering.md), "Changes marked").
  Named `changes` since `apply` is a document's.
  It finds shapes by `AutomationContext.shapes(named:)` (Capture.swift), public for any plugin's command: `canvas capture --shape`'s lookup, a title,
  a path or `#<id>` on whichever board, refused in the same words.
  `AutomationContext.row(named:of:said:)` beside it finds a row as a script does (`"orders".total`: exactly, else folded), refused with the rows it's like.
  A name that isn't spelled as one is refused in the parser's words by every command that takes one (`AutomationError(name:)`).
  The canvas skill teaches it (`reference/engineering.md`, "Proposing a change").
- **`canvas install`** (`Sources/CanvasCLI/Install.swift`) is the one command `canvas` runs without the app:
  `Invocation.run` takes it before it opens the socket, so it works before the app has ever run, with no socket,
  and a test gives it a `CANVAS_SOCKET` nothing listens at.
  It puts what an agent needs where agents look, from the agents folder the app carries (`Contents/Resources/agents`, found from this `canvas`'s own place,
  `Contents/Helpers/canvas`, links resolved; `--from DIR` takes it from a folder laid out the same, which is how tests run it: [build](build.md)).
  One line a step, `{build, steps: [{step, did, message}]}` as JSON, exit 0 done, 1 if any step failed or was refused, 2 usage; safe to run again.
  (1) **The skills**: each skill of `canvas/skills` is copied into `~/.agents/skills/<name>` (`--to DIR` for another folder; `HOME` is the environment's),
  built beside it (in `.<name>.canvas-install-new`, made user-writable after the copy, since a source in a read-only place has modes that can't take the marker;
  an earlier run's leftover staging folders are cleared first) and swapped in with `replaceItemAt`, so a failed copy leaves the old skill,
  with a `.canvas-install` marker (the build id and where from).
  A folder there is replaced only if it has the marker; one without (a file, a link, a folder `canvas install` didn't make) is refused, named and left as it is,
  and the others go in.
  A source skill that is a symbolic link is refused too (the copy would be a link, and the marker would be written through it into what it points to):
  the choice was to refuse, not to dereference.
  (2) **Claude Code**: when `claude` is on the PATH (the environment's), in this order: `claude plugin marketplace list --json` (is the name `infinite-canvas`
  registered at a place other than this app's folder? the worktree's app and the main one share the name, and `canvas install` means this app's skills,
  so then `claude plugin marketplace remove infinite-canvas` first, and the step's line says the marketplace was another place's;
  an `add` that fails with no such registration in the list gets one remove and one more try), `claude plugin marketplace add <the agents folder>`,
  `claude plugin marketplace update infinite-canvas`, `claude plugin install canvas@infinite-canvas -y` and, if that worked,
  `claude plugin update canvas@infinite-canvas -y` (`-y` because a non-interactive install asks for it; nothing the marketplace declares needs the answer;
  flags as `claude plugin ... --help` gives them).
  What is known of caching is that Claude Code's binary mentions a versioned plugin cache ("Failed to copy plugin … to versioned cache.
  Using marketplace path") and that installing an installed plugin succeeds without refreshing it;
  whether a plugin of a local relative-path marketplace is read in place or copied was not established, so nothing relies on in place:
  build.sh writes the build id as `version` in `plugin.json` and the marketplace entry (each build is another version) and every install refreshes and updates
  (Claude Code is to be restarted to load the update, and the line says so).
  Output is kept; a failure is said with its last line.
  Every `claude` command has 60 seconds (`CANVAS_INSTALL_CLAUDE_TIMEOUT`, seconds, is a test's), then it is stopped and its step failed with "timed out".
  A `failed` add whose install works is a `warning` (the step's `did`, which is no failure: exit 0) with claude's words, never `unchanged`;
  a failed marketplace update or plugin update is a `warning` in the step `claude update`.
  Without `claude`, the two commands are printed; `--no-claude` skips the step.
  The plugin's skills are named `canvas:canvas`, `canvas:canvas-digest`, … in Claude Code, so none hides a project's own skill of a name this repository has.
  When the agents folder is under `/Volumes` (links resolved, so the system volume's own name doesn't count; `CANVAS_INSTALL_VOLUMES` is a test's),
  a first step `disk image` warns that the link and the plugin point into a volume that goes away and to move the app to Applications first.
  (3) **The link**: `canvas` (the real path of this executable, so a link from `build/canvas` is followed to the app's) is linked into `--bin DIR`,
  else the first of `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin` that is a folder, on the PATH and writable;
  with none it says how (`ln -s … DIR/canvas`) and is not a failure.
  An existing `canvas` there is replaced only if it is a link to a `…/Contents/Helpers/canvas` in a bundle whose `CFBundleIdentifier` is the app's,
  `com.example.InfiniteCanvas`, or a worktree copy's, `com.example.InfiniteCanvas.worktree.*` (another app's helper of the name is not ours),
  or in an app that is gone and was called `Infinite Canvas…` or `InfiniteCanvas…`; a link to this same file is `unchanged`,
  and anything else is refused and left.
  A new link is made beside the old (`.canvas.canvas-install-new`) and renamed over it, so there is always one.
  An option's value (`--to`, `--bin`, `--from`) that is empty or starts with `-` is a usage error (`--to --no-claude` would otherwise be a folder of that name;
  `./-x` spells one).
  CanvasCLITests' `installTests` run it twice against a fixture agents folder, a temporary HOME and a PATH with a stand-in `claude` that records its arguments.
- **The build id** (`AppInfo.build`, `InfiniteCanvasBuild` in the app's Info.plist, written by build.sh: [build](build.md)): which build the app is,
  the commit and whether the tree had changes.
  `describe` carries it as `app.build`, `status` as `build` (the member of an older app is absent: an older reader passes over it,
  and a newer one over its absence, so the protocol stays 2; `CommandServer.init(build:)` lets a test give one, and a process that isn't a built app has none).
  The skills carry the same id in a `build-id` file, so a copy left behind by an app update can say so:
  the canvas-digest driver (`digest`) compares the `build-id` beside it with `canvas status --format text`'s `build:` once per run (when it finds `canvas`,
  so with a command that uses it), and says on standard error that the skills are from another build than the app answering and to run `canvas install` again;
  this repository's checkout has no `build-id` (its skills are not a copy), so it says nothing there, and neither does an app that says no build.
  The driver finds `canvas` as `$CANVAS_CLI`, else beside itself (`beside_canvas`: `Contents/Helpers/canvas` of the app when it is in
  `…/Contents/Resources/agents/canvas/skills/`, or `build/canvas` at the root of a checkout of this repository,
  told by `build.sh` and `Sources/CanvasCLI/main.swift` there and the driver being in that root's `.claude/skills/canvas-digest`), else the PATH,
  and never the current folder's `build/canvas`, which a copy of the driver would run whatever folder it was run from.
  AgentsTests hold the lookup (with stand-in `canvas` programs that log their name) and the warning.
- What a run's growth pushed (`moved`, U3; `DrawMoved` in `Draw.swift`):
  a run that writes a shape of a kind that makes room as it grows taller (a table's `columns:`, a class's `methods:`, an API's `endpoints:`, a note's `text:`,
  `MakesRoomWhenWritten`: an agent's step, `transaction.byAgent`) pushes what's below it down in its step (the core's `makeRoom`, [containers](containers.md));
  `Drawing.apply` runs `transaction.makeRoom()` itself once settling and groups are done, before reading anything back,
  so every row's `at` is where the shape ends, and lists what it moved beside `changes`: `moved`, each `kind`, `title` (none for a shape without one), `id`,
  `at` (its frame now), `down` and `right` (each said only where it went: a statement that gives a shape the file has longer lines widens it,
  `ShapeItem.widenedByWords`, which the commit tells the transaction, and the shapes beside it move right, the push read along the other axis), top to bottom,
  said only when there is one; a dry run says it and moves nothing.
  A shape the script restated as it was that only the push moved is `unchanged` in `changes` (a row's `did` is what the script did,
  the first that holds of `renamed`, `updated` (a property other than the box), `moved` (the corner), `resized`, the rest in `also`:
  its box is read less what making room moved it, `roomShift(of:)`) and is listed in `moved`.
  `--brief` (`draw`, `rehearse`; `DrawParams.brief`, set on the result once `laterIssues` has added its warnings) encodes `DrawResult` as `counts` (each `did`
  but `unchanged`), the rows `isToLookAt` (`unchanged`, with `problems` or `dropped`) and the warnings, each left out when empty.
  A restated shape's row has `dropped` when a words key (`KindVocabulary.wordsKeys`) it wrote now lacks clauses it had (`TextDropped`, in `DrawDropped.swift`:
  a clause is gone when at most half of its words are in the new text, each weighing the square of its length and standing for one that starts as it does,
  so a reworded sentence says nothing; the texts read through the text format's `plain`, a mention as its label, so no markup or id is compared,
  and a property whose format has none, a color, holds no words; a program's run says none).
  `outOfView` (beside `changes`, only when some) counts the shapes the run placed outside the view,
  each row's `inView` judged after a `--reveal`'s camera (`DrawResult.judge`).
  A restated table that grew where it is (a `columns:` more) is left out of draw's settling, so the push, which grows the container holding it, handles it,
  never a nudge up over the table above; it is put down after the push (`grownInPlace`), so one grown wider over a container's side goes wholly in or out.
  So is one given another size in the line it stands in (an inbox), whose middle says its place there: put down once the line stands right, it keeps it.
  What a shape resized where it stays may overlap is collected as the run is laid out (`ShapeItem.resizedOver`) and said once room is made,
  of one it still overlaps: a neighbour at its side, a locked shape below, never what the push moved clear.
  A document (`canvas apply`, the digest through it) makes no room: `DrawOptions.makesRoom` is off for it, and the transaction's `makesRoom` with it;
  a paste (`put`, `program` but not a document) does.
  The step's own run after the body finds nothing more.
  CompositionTests' `makingRoomShippedTests`.
- <a id="what-a-run-brings-to-shapes-it-did-not-write"></a>**A run says every issue it brings to a shape it did not write** (`DrawBrought.swift`,
  `Drawing.brought(by:before:after:written:)`; the owner's decision of 2026-10-13, and Validation's to answer: [validation](validation.md)).
  A run's warnings say every issue of the shapes its statements changed (`changed`: each row whose `did` is not `unchanged`).
  Once every write is done (a dry run's too: the same transaction, thrown away), it asks `DrawCheck.touched` with what the transaction did so far
  (`transaction.pending`) and its shapes, adds the shapes the run changed with no statement of their own (what a delete let go of; never one it only moved),
  leaves out the rows it changed, and for each shape left takes its issues as the run found the board (`target.shapes`,
  the committed file) and as it leaves it (`transaction.shapes`), by the same `check` it asks of its own shapes;
  a shape on another board is checked over its own board's shapes (`context.over(_:)` of `editor.contents(of:)` and of `transaction.contents(of:)`).
  Each issue that is new (compared by message, field and level, as a multiset) is a `DrawWarning` like the others:
  `"Ann": jobs has 2 notes, and should have at most 1`, the shape named as a message names a board shape that the run did not write (its title in quotes,
  else its id as a script writes it, `#7C1E…`, which a later script can name it by, else, for an arrow or a pill that no script can name, `<kind> at x,y`,
  the middle read over the shape's own board as the run leaves it, and, when that is not the run's board, `on "Area"'s board`,
  the board as `FileNames.named` calls it), `severity`, `attribute` the issue's field, and `line` the statement's whose writes alone reach the shape (asked
  again of each statement's own writes, `pending.restricted(to:)`, only once there is something to say and only for the shapes said;
  a `delete` of a subboard counts the shapes on the boards it takes among its writes), none where several statements' do or none does alone.
  What a run mends, and an issue the shape had already, it does not say.
  A `DrawIssue` has a level of Draw's own words (`DrawIssue.Level`: `warning`, `error`, and `incomplete`, that the shape still needs something:
  Validation's third level, [validation](validation.md)); the `severity` of its warning is the level's word.
  An `incomplete` issue of a shape the run wrote is no warning (the row's `problems` say it, as they did, and nothing is said twice:
  `Drawing.issues(of:)`'s loop leaves it out), and of one it did not write it is a warning as any issue it brings is, with `severity` `incomplete`.
  A row restated as it is (`unchanged`) was not written: an issue the run brings it is said once, on the line of the statement that brought it;
  but what the row's own `problems` say it still needs (an `incomplete` issue with the same words) is not said again
  (`brought(by:before:after:written:restated:)` takes those words by shape), errors and warnings keep being said.
  At most `Drawing.broughtLimit` (20) shapes are said, in the order of their names, then one warning with no line that counts the rest and says how to list them
  (`and 31 more shapes now have issues: ask canvas query ":invalid, :warned, :incomplete"`: the command is the check's `rest`, Validation's words, never Draw's,
  and lists an error, a warning or what a shape still needs).
  Draw knows no rule and no trait: with no `DrawChecks`, or one given no `touched`, a run says what it said; a run that writes nothing asks nothing,
  one that reaches nothing asks once.
  Types' report (`drawReports`) stays as it was and warns of nothing this does: a row's `problems` are the row's own (a restated note's included),
  its warnings are about what the statement wrote (a member no field names), and an issue of a shape is a warning by exactly one of the two paths above,
  the shape's own statement if it changed the shape, else this. <a id="a-real-run-waits-for-the-answers"></a>**A real run waits for the file's answers,
  then says what they bring** (`DrawAnswers.swift`: `laterIssues(of: DrawResult, in:)` and `laterIssues(of: DocumentResult, in:)`, `DrawAftermath`,
  `DocumentAftermath`; the owner's decision of 2026-11-15: "paste and canvas draw are never fitted ... and draw reports what doesn't fit").
  A check's verdict can be a standing query's answer, which comes after a commit and off the main actor (Constraints': [constraints](constraints.md)),
  so the check a run asks before it commits cannot judge what the run wrote (it answers only for a shape the run left as it was) and the run said nothing of it.
  `draw` and `apply` are `runAsync:` commands (write the label out): `draw(script:...)` draws in one turn as it always did (the transaction, the step,
  the result), and the command then calls `laterIssues`, which, for a real run that wrote or looked at something (a dry run keeps nothing: nothing commits,
  so no answer comes after it, and `brought` asks the check of a shape's earlier version for it only when the shape has an issue now;
  `rehearse` draws on a copy whose scheduler is stopped and clears it too, and is never answered, and a run with no `DrawChecks`, or none to look at,
  comes back at once), waits for the answers a check reads (`editor.topology?.settled(timeout: QueryBudget.settleWait, checksOnly: true)`,
  the 2 seconds a query waits, on the editor's scheduler, so a test needn't wait in real time; Draw uses Queries, so it reads its constant).
  Only a source that says its answers feed checks (`keepsSettling(feedsChecks: true)`: Constraints') holds it: Draw's check is asked with no editor,
  so a rule's English verdicts (LanguageRules' `RuleChecks`, a network call in the app) and a reference's search are answers it never reads,
  and a run waits for neither, nor reports them (the app's own rings and `canvas query ':warned'` do) and asks the check again, over the committed file,
  of what the run kept for it, unencoded, on `DrawResult.aftermath` (`DrawAftermath`: the shapes its statements wrote, with their lines,
  the names they were said by and every issue the run said of each (the check's, all three levels, an incomplete one among them whose row says it);
  and the shapes `brought` looked at and did not write, each with the issues it had as the run found the board or left it (their multiset union:
  an issue the shape had before the run is no news) and the line the run found for it, if it found one; nothing else is walked).
  Each issue the check gives now that the run did not say (message, field and level, as a multiset, as `brought` compares) is a warning added to the result's:
  of a shape the run wrote, on its statement's line, worded as the run words one (`"N": Pen accepts only tiles.`, `error`, `attribute` its field);
  of a shape it only looked at, as `brought` says one (named by `Drawing.brokenName`, in the order of the names, at most `broughtLimit` shapes in all,
  those the run said already counted, then one count with the check's `rest` that replaces the run's own and adds the shapes it left out),
  on the line the run found for it if it found one, else none.
  What a shape still needs that its row's `problems` say is not said again.
  The warnings come in line order as before, those with no line last.
  When the bound passes first, the issues that have come are said and one warning with no line follows:
  `Answers are still arriving, so the issues said may not be all there are: ask canvas query ":invalid, :warned, :incomplete"` (the check's `rest`,
  Validation's words, never Draw's); a request cancelled while it waits answers nothing more (the run is committed already; `Task.isCancelled` after the wait,
  the result unchanged).
  The same function serves `canvas draw --drawing NAME` (the same command).
  `canvas apply` says the issues of the drawing's own shapes (`sayIssues`), as its run leaves them on the copy, whose scheduler is stopped,
  so its answers never come there; once the drawing is in the file (`editor.adopt`) it does the same:
  `DocumentResult.aftermath` keeps each shape of the drawing with its key or its edge's place and the issues the run said,
  and `laterIssues(of: DocumentResult, in:)` says each new one, by key, as the run says one (what a run brought to shapes that are not the drawing's is not
  looked at again).
  Draw knows no constraint: it asks the same `DrawCheck`.
  AutomationTests' `drawAnswersTests` hold it over a fixture check whose answers come a moment after a commit and keep Topology settling (a service of the
  test's own: the later issue said on the statement's line, a dry run saying none, none said twice,
  a touched shape's issue said with the line the run found or none, the bound passing on a manual scheduler with the one warning, a cancelled request,
  the result as encoded, `apply`, a source that feeds no check holding nothing, the one count over the run's and the look's);
  ConstraintsTests' `drawReportTests` and CompositionTests' `constraintsShippedTests` hold it over Constraints.
- Edges through stand-ins (`DrawStandIns.swift`, `DrawStandInsKept.swift`, for those the board has when a later run places shapes:
  one whose arrows all go to a shape the script moves goes with it, and another gives way where the script would be refused for it, `DrawBoard.swift`; guide,
  "draw"): an arrow can't leave its board, so an edge between shapes on two boards goes into a stand-in (Topology's, [topology](topology.md):
  a reference) for the end on the other, a new shape of the run put beside the end on the board the run draws on.
  Draw knows no kind of stand-in and nothing of publicness: it asks `registry.standIns` (`makers`,
  the kinds whose `standsIn(makes:)` says how and that a tool places, in plugin order; `admits`; `needs`; `make`),
  so a plugin list without a maker leaves `several_boards` as it was, its hint unchanged.
  Whether: `via: <kind>` (`EdgeKey.via`, the language's own key, which a `DrawEdges` attribute can't be named; it must be a maker and admit the arrow's end,
  else `invalid_value`, naming the makers or what the kind `needs`, or, for an end that is a stand-in itself, a query pill,
  saying it stands for others itself) puts one beside the start, standing for the end, on one board too;
  `via: none` (`EdgeStatement.isStraight`) draws the edge straight, and is `several_boards` across two; otherwise `Drawing.goesThroughStandIn(from:to:)`,
  **the one function that decides** (the place to add the next reason, and nowhere else): the ends are on different boards,
  or stand more than `PlacingStyle.connectable` apart on one, box to box, or more than `connectableOverShapes` where the line between them runs over a shape
  (`LinesOverShapes.over`, of the arrow as it would be drawn; `landPills(clearing:)` puts such an edge back to its line where the stand-in is on something or
  under a line, or its own line over something), or `PlacingStyle.crowded` (3) arrows or more run from rows of the one to the other as a whole (`rowArrows`,
  `DrawCrowded.swift`: the run's and the board's, but for those bent or aimed by somebody, `DrawLinePoints.isUnaimed`, or that the run says are lines;
  none where as many ran straight before the run or the other is level beside the rows, `isLevel`, and no line that ran beside a card already;
  the board's lines among them go through it too, `gather`, rows `reconnected`; a card or nothing,
  `straightenCrowded`) (asked again by `routeUnconnectable` once the run's shapes are placed,
  so none moves for a stand-in and draw's own later landing is the only one; never for a program's run (`put`, `apply`), a measure,
  an edge drawn already or one that says how its line runs (`bend:`, `DrawLinePoints.shapedBy`), or an end nothing admits, which is drawn straight unsaid;
  `Joined.isAsked` is false for these, so nothing is said of one outside a frame, and it is kept off the run's straight lines, in a column or alone,
  where there is such a place; one whose edge names a side is in the column there), and the first maker that admits the end stood for is the kind
  (`standInKind(for:)`), said by the edge's row alone (`via`), as for `via:`: a warning for each edge between boards would bury the others in a run of many.
  Which end: the one off the run's board, either end.
  Which board (`Drawing.board(for:in:)`, read by `BoardClaims`): such an edge claims a board softly with an end some maker admits and hard with one none does;
  the run draws on the first hard claim, else the board of the first such edge's start (`via:`'s start claims hard, `delete edge`'s ends as an edge's),
  and each needs one end on it, else `several_boards` (the hint, `Drawing.standInHint`: only a shape a kind admits can be stood for, ask the user:
  making a shape public is theirs; never of an end that is a stand-in itself, a query pill named by its id, which nothing stands for whatever the user makes it:
  `BoardClaims.askable`); `Drawing` reads stand-ins only for a script with an edge or a delete, and the board's claims only for one with an edge,
  so none costs a script with neither anything.
  Two edges claim otherwise.
  One **drawn through a stand-in already** (an arrow on one of its two boards between the end there and a direct stand-in for exactly the other:
  `Drawing.edgeMatches`, the one matcher, static, given the board's document, its arrows and `registry.standIns`) claims that board hard, the start's first,
  and its other end claims nothing, whether it can be stood for still or not, so a run again, a `via:` over it and `delete edge` find it where the stand-in is,
  rather than draw a second stand-in on the other board; each board's arrows are read once a run,
  and only for an edge between boards (`DrawPlugin.boardConnectionsRead`, debug builds).
  One that joins **a shape the script draws** (a title no board has: it's on the board the run draws on,
  so it claims none) to a shape the file has claims for that end as an end of an edge between boards does:
  softly if a maker admits it (with nothing else to say the run goes to its board and the edge is straight there, as it always did), else hard,
  its title asked about in the hint.
  An edge may say where its stand-in goes, in a shape's placements and `in` (`EdgeStatement.clauses` and `container`,
  which DrawScript reads on any edge as a shape's, `placementWritten` quoting the first; `share: "A"` with one is `invalid_value` there, since it makes none):
  the stand-in an edge makes is then placed by them as a shape statement is (`addStandIn`: `contain` and `resolveTargets`, `complete`'s own;
  what they name claims its board in `board(for:in:)` as a shape's does), a written box, not an implied one (`ShapeItem.implied` false:
  it neither yields nor lists with the stand-ins beside a shape, and a push's advice is a shape's),
  and `in "F"` is the container `share: true` finds it by (`MadeStandIn.container`); an edge drawn through one already puts it where it now says (`placeAgain`,
  both where `routeEdge` finds it drawn, `via:` written or not: an item with `existing` and `standsFor`, its row only when it changed,
  a shared one said to have moved for every arrow into it), one that shares one places nothing,
  and one drawn straight with a placement is `invalid_value` (`places the relay an edge goes through, and this one is drawn straight`), as `share:` is;
  `measure` leaves an edge's placements out as it leaves a shape's.
  That is how canvas-digest puts a pill several cards share between them ([digest](digest.md)).
  Where a stand-in goes that its edge doesn't say (no side, no placement) is worked out once the run's shapes are placed, shape by shape (`Drawing.landPills`,
  `DrawPills.swift`; `ShapeItem.joined`: the shape it is beside, the row, whether the line is between rows, and what it stands for),
  so one run and a run for each edge come to the same: those beside a shape one of them leaves by a row, one alone too,
  as a column (`Surroundings.landing(ofColumn:beside:…)`, [placing](placing.md)), on the side the shapes stood for are (a column on each where they are on both;
  one whose shape is on neither side goes where its arrows cross the fewest others), the ones standing fixed members of it;
  each of a line between rows (a key) as a pick puts one (`landing(of:joinedFrom:of:)`); in the frame the shape is in where they fit (one alone below the shape
  too), never in a read-only one, else wholly outside it, said once for the shape with the `size:` that holds them.
  They are no boxes of the solver's (`leftToLand`), so nothing is `unordered` with one, and the passes that push what a shape lands on leave them
  (`ShapeItem.landsWhereFree`).
  Beside a shape the run's edges reach only as a whole, the stand-ins are the solver's, as follows,
  and are landed again as a column only where a label there would wrap, or an arrow or a label lie on another's (`stands`).
  A stand-in has no title, so every message and row names it by what it stands for and the arrow at it (`Drawing.standInSaid`,
  one of the run's or of the board's: `the reference to "tasks" from "Submit"."POST /a"`), by the shape alone where its arrows leave several rows of one,
  and by what it stands for alone where several shapes' arrows share it; `unordered` of two says to move those shapes apart (`ScriptError.boxes`),
  since an edge takes no `overlap:`.
  An edge a shape's values imply is on the shape's own line, so `DrawOptions.places` of that line is the shape's,
  never its stand-in's (a pasted table's key's pill was put on the table), and a stand-in's placement may name a shape a run puts exactly
  (`LayoutProblem.Fixed`).
  A stand-in is a `ShapeItem` (`standsFor`, `implied`) that the solver places as a new shape right of the start where that stays,
  left of the end where that does, or on the side `from:` or `to:` names for the end that stays,
  and where it clashes with a free box nothing orders it against it yields (`LayoutProblem.Free.implied`, `Solver.yielding`: DrawScript, never `unordered`),
  its push saying to name a side (and a push it takes others along on names the side for it); those beside one shape on one side are a list of their own,
  `LayoutProblem.impliedListStep` (16) clear of each other (the pill's height and the gap between tops), and settled as one (`Drawing.settle(_:along:in:…)`:
  a column over a container's edge goes in or out by one translation, never a pill alone, which would leave it apart from the rest;
  a column is the pills placed beside one shape, `ColumnKey`, their clauses and the boxes those name, found,
  so the pills beside two shapes of one title in two frames are two columns, each settled in its own) (`Solver.findLists` keys implied boxes apart,
  and lists by what placements say, not their text: never with a box the script wrote, which stays where its placement puts it while they give way past it,
  where once it was taken into their list and off its centering), and a list moves as one (`Solver.listHolds`:
  each member held across from the one before where the first solve has it; and as free as all its members are, `Solver.freedom`,
  so a later member can't drag its head off a centering); beside a shape the run doesn't move,
  a stand-in joins the column a run before left on that side (`StandInRoute.spot(beside:edgeIs:side:in:excluding:staying:)`,
  which `Drawing.addStandIn` asks and which answers a `StandInSpot`: the side, the column's last member `after`, the `step` and what it lines up with, `level`;
  of the direct stand-ins an arrow on the board joins to it, the board's arrows indexed by end once a run (`StandInRoute.Index`), those wholly that side of it,
  in line as a list lines them, on the nearest line whose stand-ins reach across from its middle, so one dragged off elsewhere isn't beside it),
  `impliedListStep` past its lowest (its topmost, above it), in line with it, its placements the spot's `clauses(near:after:)`,
  said in words (`Clause.written(_:naming:gap:)`: `below the reference to "Auth" (gap: 16)`),
  unless the run moves that end too (`staying:` says which shapes the run leaves where they are; `excluding:` the ones it deletes);
  a side named for the end stood for is the stand-in's own (PortEdges' `checkStandInSides`: `top` for a reference is `invalid_value`).
  Its channel is picked as a drag from the shape stood for would (`EdgeRequest.fromStandsFor`, `toStandsFor`; Connections' `standingFor:` lookups).
  What it says: every stand-in is told where it sits (`StandIns.seat`, `.file`: what holds it, an edge's `in "F"`, else the frame of the end beside it,
  `containerOfEnd`, else the board), whether another shape has its shape's title or not, so a reference says where its shape is over the name and is as wide as
  that (a place's steps folded at the pill's width: [references](references.md)), its item's `size` and `room` the seated record's;
  one whose shape is right where it sits (the same frame, or the same board in no frame) says nothing and is as wide as its name.
  An edge's `in` a subboard seats it at the top of that board; where placements without an `in` put it is a guess until it lands (the frame of the end beside
  it), as `share:`'s container is.
  A writer that is not a script seats its pill the same way through the route, `StandInRoute.seat(_:beside:in:)` (in the frame of the shape it goes beside,
  else on its board, whatever the title), before it asks the spot and the landing: Types' row pick (`editor.relate`) and a far relationship type do,
  so a pick and a script leave the same pill.
  Matching (`edgeMatches`): an arrow between one end and a stand-in whose record stands for exactly the other, by `.shapes` (a `.provided` one never),
  is the edge, on one board too, so a run again is `unchanged` and makes no second stand-in,
  and `routeEdge` looks for one through a stand-in before it decides the kind or whether the end admits it,
  so what's drawn is the edge whatever can be stood for now; `via:` over an arrow drawn straight, or through one for the start,
  is `invalid_value` (`the edge "A" -> "B" is drawn straight to "B"`, hint: `delete edge` it above the line), and so is `via: none` over one drawn through one.
  Deletes: `delete edge` takes the matching arrows, and `delete "X"` every connection bound to X, or to a stand-in for X on the board (as a line to X goes;
  draw puts one there by itself where the two are far apart), and `delete "X".row` those at the row (`rowArrows`, which `removeParts` deletes at the commit,
  on other boards too, whose emptied stand-ins go there and then; rows the kind takes out with them, a table's rules that name the column,
  are handed to it too and said in a warning each, `"jobs": its rule "unique (room, number)" went with "number"`;
  with a later line that writes the rows they were among, they go as that line is written: `withoutRowsGoneAlong`);
  then each direct stand-in at an end of one (`standIn(at:in:)`, as `edgeMatches` reads them, so never a query's) that the run leaves with no arrow,
  a loose one counted, goes too, since it has no title for a script to delete it by (`standInsEmptied`, `retireEmptiedStandIns`,
  asking `StandInRoute.emptied(by:in:)`, one pass over the board's arrows; those for X on other boards, or with no arrow here, stay, counted in one warning,
  `standingForNothing`; `StandInRoute.swift` is the reading and the making of stand-ins, public so a writer in another module asks what draw asks and puts the
  same pill in the same place; `DrawFar.swift` is how a writer that is not a script reaches a shape on another board with it: `FarVerdict`,
  `FarVerdicts` (what a pick of a shape takes: an arrow straight to it, a pill that reads it, a pill after it is made what the kind needs, or no pick;
  the route, the file and each board read once) and `StandInRoute.placePill(standingFor:label:beside:edgeIs:sharing:avoiding:verdicts:in:)`,
  which finds the pill to reuse (`Sharing`) or makes one, seats it and lands it as a run lands it,
  as a `PlacedPill` (`claim` makes the far shape what the kind needs and asks admission again, `put` inserts, settles and orders the pill,
  both inside the caller's transaction) for Types' relation rows and new relationship types and Connections' ⌘L picks,
  so one place decides how a far end is reached; `DrawMoves.swift` is the same for a move (`CrossingArrows`, Moving's:
  the connector's arrows bound to a shape that moves and one that stays, planned from the editor, then written in the move's transaction through pills made,
  landed against the start's planned box and reused as above; [moving](moving.md)) (each member said on it; a script never fulfils;
  the StandInRouteTests hold the landing equal to the rect a run gives the same pill, [placing](placing.md)); a read-only one is `read_only`,
  `the reference that delete "X" leaves with no arrow is read-only (locked, say), so it can't be deleted`, and nothing is deleted);
  a stand-in for X with arrows from elsewhere stays.
  The edges of one shape to one end (one way) go into one stand-in, of this run or an earlier one (`hostStandIn`, in `routeEdge`,
  the one rule whatever sent them through it), while it is still beside the shape (`stands(_:beside:on:)`) and on the side the edge names, if it names one;
  not an edge that places its own, and not a program's run, where only one that writes an identity does.
  `share:` (`EdgeKey.share`, `EdgeShare`: `share: true`, `share: "A"` or `share: none`, one of its own) is for an edge that goes through a stand-in,
  and says which it reuses (`sharedStandIn`, `DrawStandIns.swift`): `share: true` takes the shape's own,
  else the board's nearest direct stand-in of the kind for the end (`existing(… sharing: .any …)`, over the board's pills indexed once a run,
  the run's deletes left out) or one an earlier edge of the run made (`madeStandIns`), whose container (`containerOfEnd`: the frame the end that stays is in,
  its `in "F"` for a shape the script draws, else the board; where a shape the script places lands by its placements isn't known) is the end that stays's own,
  and makes one, as without, if there's none; `share: "A"` takes the one A's own arrow goes into (A's edges above it in the script,
  then `existing(… sharing: .host(A) …)`), A being a shape of the script or the board in that container, and never makes one:
  A with none is `invalid_value` naming A and the end (`edge "Docs" -> "Auth": share: "Ledger" has no reference to "Auth" beside it`,
  the hint saying to draw the host's edge above the line, or write `share: true`, or leave it out), A in another container, or A the edge's own end,
  `invalid_value` too, an unknown A `unknown_title`; `share:` on an edge that goes through none (both ends on the board, no `via:`) is `invalid_value`,
  unless an arrow through a stand-in is drawn already.
  The row says `shared: true` when a stand-in was reused and `sharedWith` the host's title when one was named (`NewStandIn.shared`, `DrawChange.shared`),
  and a run again says the same on its `unchanged` row when another shape's arrow runs to that stand-in (`Connected.shared`, `sharing(of:match:among:)`);
  deletes are as for any, so a stand-in several arrows share goes with the last.
  An edge's row has `via` (the kind; `unchanged` and `deleted` rows too, a `delete "X"`'s among them, which name the shape a stand-in stands for, `end(_:in:)`),
  the stand-in a row of its own on its statement's line, before the edge's when `created` (`kind`, `at`), after its arrows' when `deleted` (`kind`);
  one transaction, one undo step, `byAgent`.
  A row delete's report (`delete "customers".id`) says the arrows it took on other boards through pills too,
  their ends named from their own board as it was before the run.
- Groups (`group "A" and "B" { and "C" }`, two shapes or more, and `ungroup "A" { and "B" }`, one or more; `DrawGroups.swift`; guide, "draw"):
  DrawScript reads them (`Statement.Body.group` and `.ungroup`, a `GroupStatement` of `ShapeName`s joined by `and` or commas,
  the language's own words `Keyword.group` and `.ungroup`; a group of one, a missing `and`, a bare word, anything after the names, `syntax`;
  a bad id `not_an_id`; `ScriptError.Reason.noGroups`, 34 reasons now, pinned), and Draw finds each shape as a placement's target is (`find(_:_:for:)`,
  `find(id:written:_:for:)`: one the script draws, restates or renames counts, by the title its statement calls it;
  `unknown_title`/`unknown_id` for one the board lacks or the script deletes, `invalid_value` for an id of an arrow or a pill) on the board the run draws on
  (they claim it in `Drawing.board(for:in:)` as a target does, so shapes on two boards are `several_boards`), and refuses a shape named twice in a run,
  by one statement or two, by title or id (`duplicate`, `Drawing.groupNamed`).
  Draw knows no meaning of a group: the `DrawGroups` point's contribution (`DrawGrouping`,
  a `group` and an `ungroup` of `([ShapeID], inout Transaction) -> Bool`) is handed the shapes, once each in the order written, and the run's transaction,
  writes through it and says whether it changed anything; without one both statements are `no_groups` (`Drawing.noGroups`, found as the statement is read,
  before its shapes are looked for).
  The statements apply last (`applyGroups(in:)`, after the shapes, the edges and the settling, in script order), so a shape the script draws can be named,
  and a write a read-only shape refused (`transaction.refusedShapes`: a locked shape, one in a locked frame,
  one on a locked subboard's board) is `read_only` naming the first such shape in the statement (`"A" is read-only (locked, say), so it can't be grouped`,
  or `ungrouped`), while a statement that wrote nothing goes through.
  A row (`DrawChange`) has `line`, `did` (`grouped`, `ungrouped` or `unchanged`) and `shapes`, the shapes named in the order written,
  each as its statement called it (`EndName.plain`: its title, else the id as written), and no `kind` (`kind` is optional for this);
  `shapes` is a row's own key, so no edge attribute or report member can be named so.
  A property a plugin keeps for itself (`unlisted()`: Grouping's `groups`) is no attribute of a shape statement (`KindVocabulary.isUnlisted`,
  in `complete`'s guard beside `isReadOnly`), as it is none of an edge's, a style's or `canvas kinds`', so only these statements write it.
  `measure` leaves both statements out, as it leaves out deletes.
  Grouping's `GroupDrawPlugin` (`Sources/Grouping/GroupDraw.swift`, id `group-draw`) reads the groups from the transaction's shapes (`BoardGroups`:
  a group counts while it holds two parts or more on the board, so a stale id a shape still holds is no group):
  `group` writes exactly the shapes named one new group (`[<fresh UUID>]`), flat, each leaving the groups it was in,
  unless they already are one group that counts and nothing else (`isExactlyOneGroup`: each one's counting path is that group and its shapes are exactly them:
  nothing is written); `ungroup` clears the `groups` of each shape named that is in a group that counts (at every level), and writes nothing for the rest.
- A connection by id (`DrawPoints.swift`): `registry.drawsConnections` and `registry.drawConnection(from:to:in:standingFor:beside:) -> AnyShapeRecord?` are the
  public reader of the `DrawEdges` maker, so the app and `canvas draw` make an arrow by one maker on one channel policy (`EdgeChannels`):
  an `EdgeRequest` of nothing but its ends (no sides, no attributes, no names) and `goesRound`, on, which a run's leaves off ([arrows](arrows.md)),
  `try?` of `make` with no `existing`, not inserted,
  nil where nothing makes edges, the maker refuses the pair or it makes a record that is not the edge kind.
  `standingFor: (from:, to:)` carries the kinds an end stands for into `EdgeRequest.fromStandsFor`/`toStandsFor` (a far end is not on the board,
  so the maker cannot read its kind from the context); `beside` (the ids of the connections already joining the pair; nil by default:
  the maker reads them) is carried on the request (`EdgeRequest.beside`) to the maker, which bends a new arrow of a pair apart from the others
  ([arrows](arrows.md)); a run sets it for every edge it draws to the connections that already join the pair, either way,
  among the board's (those it does not delete) and the run's own made so far, in statement order (`Drawing.pairArrows(of:)`,
  kept by `apply` and by `provisionalConnections()` alike, so the arrow laid out and the arrow drawn are made beside the same ones),
  so a script's second edge between two notes is bent and the same script again is `unchanged`.
  AutomationTests' `drawConnectionTests` hold it over the fixture maker (what the request holds, nothing inserted, nil for a pair refused,
  none without a maker).
  Ids in, a record out; the names a message would use are empty.
- Edge identity (`DrawEdgeIdentities`, `EdgeIdentity` in `DrawStandIns.swift`; guide, "draw"): an edge is its pair of ends and,
  for an edge kind that has identity keys (property keys of the kind, each named by the plugin that owns the property, `registrar.drawEdgeIdentity(_:)`,
  never by what makes edges: Types names `is`, `TypeNamesPlugin`, so Connections, which makes them, imports no Types;
  the point's `check` refuses a key that isn't a word a script writes before a colon, one the language keeps and one of the maker's attributes,
  and the registry two plugins naming one key), what a statement writes of them.
  A statement that writes none addresses the pair, as before (one arrow: updated; two or more: `ambiguous_edge`,
  whose hint says to write the key when the kind has one).
  One that writes some (`Drawing.addressed`, with `connect`, `routeEdge` and `changes` all asking it) addresses the arrows of the pair that hold what it writes
  (a list of ids as a set; absent, `null` and `[]` are one "none"), `ambiguous_edge` if two; failing that,
  when what it writes is not none and the pair has exactly one plain arrow (none of the keys), that arrow, which takes it (`reconnected`); failing that,
  a new arrow (`connected`).
  `is: null` addresses the plain arrows alone.
  An arrow found by what the statement writes of its identity is not written those again (so `["b", "a"]` over `["a", "b"]` is `unchanged`).
  Two statements of one pair in a script are `duplicate` unless both write an identity key and differently.
  `delete edge "A" -> "B" is: "T"` takes the arrows of the pair that hold it (DrawScript parses any `key: value` after the ends,
  `DeleteStatement.edges(…attributes:)`; Draw refuses every attribute but an identity key with `unknown_attribute`,
  `delete edge takes is: and no other attribute, not text:`), without one every arrow of the pair, as before.
  A delete that writes an attribute is resolved after the shapes the script draws are known (a type it names by title may be one of them);
  a key the edge kind has no property for (no plugin gave it) tells nothing apart, and a list without Types' `TypeNamesPlugin` names none.
  `BoardClaims` asks `edgeMatches` with no identity: which board a pair is on does not depend on its type.
  **What else tells a pair's arrows apart** is the maker's own (`drawEdges(tellsApart:)`, a map from an attribute to the word that says it tells none:
  Connections names `channel: none`, so Draw learns neither): a statement that writes one (`EdgeApart`, on the `EdgeItem`, `delete edge` too,
  where `channel: none` is the arrows on none) addresses the pair's arrows that hold it, else the pair's one arrow that holds none (which is then refused:
  a channel over a plain arrow), else is a new arrow, bent beside the others like any second one; the same channel twice in one script is `duplicate`,
  and a bare edge over two arrows is `ambiguous_edge` whose hint says `channel:`.
  `none` tells nothing apart, so a plain arrow and a channel arrow stay one edge.
  Not an identity (`isPlain`, the host rule and `DocumentApply`'s `identified` don't see it):
  an edge that is its pair's arrow but for the channel goes into the reference that arrow goes through, `via:` written or not (`pairStandIn`,
  the run's earlier edges then the board's, `shared: true`), and a document's second edge of a pair on another channel is keyed by its channel
  (`edgeRecordKeys`: only when the key is taken, so no key a record holds changes, and the record's arrows say which edge is which,
  whatever order the document lists them in); an edge whose arrow is on another channel than it writes now is deleted and drawn anew (`prepare`).
  PortEdgesTests (`edge`s of two channels, in a run and two, again, bare, `delete edge`, none over a channel),
  AutomationTests' `drawTests` (the key a maker may tell apart by), CompositionTests' `APIConnectShippedTests` and `applyShippedTests`.
  A pill stands for a shape for the near shape, not for a type: an edge that writes an identity key and isn't drawn yet (a second typed edge from Ann to the
  same far Acme) goes into the pill Ann already has an arrow into for Acme (`hostStandIn`: the run's own edges first,
  then `StandInRoute.existing(… sharing: .host(Ann) …)`; its row says `shared: true`), so two relationships between Ann and Acme are two arrows into Ann's one
  pill; with none it makes one, and a statement that writes no identity key reaches none of this and makes a pill of its own as before (`share:` says to reuse
  one).
  The app's writer asks the same route, so a script and a pick leave the same pill (seated alike for a shared title, below).
  AutomationTests' `drawIdentityTests` (a fixture edge kind whose identity is `bond` and `tags`); CompositionTests' `DrawTypesTests` the shipped arrows.
- Lines over shapes (`DrawLines.swift`, `DrawEdges`' `line:`, `DrawLinePoints`: Arrows gives the points along an arrow's visible body through Connections'
  `connects(line:)`; guide, "draw"): a run says in one warning with no line the arrows that run over a shape with an inside that isn't an end,
  a container of one or a shape overlapping one (`LinesOverShapes.over`, which says of an edge not drawn yet whether it goes through a stand-in too),
  at most `DrawStyle.linesSaid` of them and as many shapes for each, then a count.
  Which arrows (`DrawLineCheck`): all the run drew or changed, and all with an end one of its statements placed; of the rest, over a shape a statement placed,
  so a run that tries to clear a line hears whether it did, or over one the line was not over before the run (`target`, read only once such an arrow is found),
  so a table given a column, or pushed down, under a line that crossed it already says nothing.
  A stand-in is named by what it stands for: as the edge is written where it's an end, `the reference to "tasks"` where a line runs over it.
  Asked of the transaction on a dry run and of the committed board after a real one (`draw(parsed:)`),
  as what gives arrows places of their own answers only once committed (the fans of keys at one row, `RowBundles`,
  and the places several take down one side of a shape or a card, `RowLandings`), so a dry run's is a guess there, either way; `canvas apply` asks nothing.
  Nothing is bent or routed, and no query word finds them (a query never reads where shapes are).
  AutomationTests' `drawLinesTests` and CompositionTests' `drawLinesShippedTests` hold it;
  the skill's "Arrows" and reference/language.md's warnings say it.
- **Rows as names** (DrawScript's `EdgeStatement.fromRow`/`toRow`, `DeleteStatement.row`, `ShapeName.rowMark`, `writtenRow`, `parsingRow`;
  Draw's `Drawing.part(named:of:said:)` over `Drawing.row(named:among:said:fold:)`): a row is named with a dot outside the quotes, since titles hold dots:
  `"orders".customer_id`, `."POST /orders"` quoted, `#<id>.id` in one word, `"shop" > "orders".id`; in an edge's ends, in `delete`, and in a mention in a text,
  `@["orders".customer_id]` (a title and a row: `DrawTextContext.row(written:admitting:)`, [mentions](mentions.md)), each found by the one lookup.
  It resolves through the core's part names (`registry.parts(of:)`: the name exactly, else folded as a title is),
  of the shape as the script draws it (the item's record) or as the board has it; two rows of one name are `ambiguous_title` (never the first),
  a kind that can't take a row out by id is `unsupported` at the statement, a row and its shape deleted in one script (either order) or a row twice is
  `duplicate`; a row the shape doesn't have, or a shape with no rows, is `unknown_row` (DrawScript's reason, with `Suggestions.closest`'s rows);
  a row of a shape on another board (an edge's end, or `delete edge`'s, K10) is read from the shape there (`FarShape.record`) and reached through a pill:
  for its shape, the row on the arrow's binding (a column, through its table's pill), or, for a row that stands alone where the pill's kind makes one
  (`standsIn(makesRow:)`), a pill for the row (`routeEdge(…parts:)`: `addressedMatches` with the rows, so a run again is `unchanged`, `hostStandIn`,
  `sharedStandIn` and `addStandIn` by row, `MadeStandIn.row`); an implied edge's re-aim reads an arrow into a pill as reaching what the pill stands for
  (`retireOtherEdges`), and a script whose values imply edges (`impliesEdges`: a `columns:` line's `→`) reads the stand-ins as one with edge statements does,
  so its keys to tables on other boards go through pills too; an implied edge shares a pill for the same far shape as `share: true` would (the board's,
  or one the run made: `routeEdge(…implied:)`), so a paste's or a `columns:` run's keys to one far table are one pill, as typed keys are (U7, review R43).
  A shape the run's solver placed against the rooms its records are laid out at (new or restated,
  `free` and not an exact place) is in `transaction.placedAgainstGrowth`, so the push below a table the run grew keeps the gap the script asked for,
  and a run again is `unchanged` (review R11).
  An edge's rows go to the connector as `EdgeRequest.fromPart/toPart`, are part of which arrows are the edge (`addressedMatches(…parts:)`,
  read from the record's own edge through `registry.edges(of:)`) and of the "written twice" check,
  and a by-name request's row ends are stored at their rows' right side so the arrow laid out is the arrow drawn.
  `delete "t".row` is taken out after the shape statements are written (a statement about the same table first; a row a later line writes again is a new row,
  as a value's writer is handed the shape without the rows earlier lines delete, `withoutRowsDeleted(_:before:)`, and an id of one it writes is made a new one,
  `givingNewIDs`, so only its old row and key go and the new one's key binds to the new row, through a stand-in where the old one's did, `rowStandIns`;
  a delete after the line that writes it takes it out, and is refused where that line gives it a key), an emptied stand-in after the rows,
  whose arrows are found through it (`emptiedStandIns`), and an arrow on the board shown that a run on another can't take is said (`arrowsLeft`),
  through `registry.removing` then `transaction.removeParts`; a shape placed against, or past,
  a table the script only deletes rows of is placed by its height without them (`framesLosingRows`, as `withoutRowsDeleted` lays out the rest),
  one entry for each statement, reported on its own line as the shape `updated` and each arrow its kind took along `deleted`;
  `delete edge` takes rows at either end (`DeleteStatement.edges(…fromRow:toRow:)`): a row narrows the pair's connections to those bound to it at that end,
  as `is:` narrows them by type, a whole end takes them at any row, a row of a shape on another board is read from the shape there and found through the pill
  that stands for it as an edge's end is (both ends away is `several_boards`), and none left is `nothing_to_delete`;
  two keys between one pair are told apart (`delete edge "orders".shipping_customer_id -> "customers".id`), and two such deletes of other rows are no duplicate.
  DrawScriptTests' `rowNameTests`, CompositionTests' `keyShippedTests` and `typedKeyShippedTests`.
- **What a writer reads its JSON as** (`DrawValueWriting.reading`, `drawValueWriter(…reading:…)`):
  a writer that takes a shorthand in its JSON the stored form doesn't (the kit's column `"type": "uuid"` for `{"words": "uuid"}`) says what a script's JSON is
  read as before the property's schema checks it (`Drawing.read`, then `fits`), so the schema still refuses a misspelt member;
  text reaches the writer as written.
  CompositionTests' `engineeringShippedTests`.
- **What a writer's text leaves unread** (`DrawValueWriting.notes`, `drawValueWriter(…notes:…)`): what a value as written leaves unplaced,
  a sentence each with what to write instead (an endpoint's words after its response, `APIWords.unread`;
  a column's words nothing reads and a foreign key among its lines, `RowsDraw.unread`), said as warnings on the statement's line,
  by the shape's subject and the key, only when the statement changed that value (`ShapeItem.notes`; a dry run too),
  and never words the row holds already (`notes` is given what's held), so a script run again, or restated with a line more,
  says nothing twice (a line that is no row is kept nowhere, so it's said whenever the columns change); the words are kept as before.
  CompositionTests' `apiShippedTests` and `engineeringShippedTests`.
- **Words of one property's text that are another's** (`DrawValueWriting.elsewhere`, a `DrawTextApart`; `drawValueWriter(…implies:…elsewhere:…)`):
  a writer whose text people write another property's words in says which are whose (the kit's `columns:`, whose lines may say a table's rules,
  as SQL writes them: `rules:`'), and the run reads the statement as if it had written each itself, before anything is resolved (`Drawing.sortingWords`):
  joined to what the statement writes of that property as text, left where they were where it writes it as JSON (the writer's notes say so),
  a style's still the style's.
  Such values depend on each other, so what a restated shape already has is asked of them together too (`Drawing.joining`):
  a table's `unique (email)` changes nothing alone, being that column's mark, and is kept beside the column's line, which doesn't say it;
  where together they come to what the shape holds, the statement is `unchanged`.
  AutomationTests' `drawValueWriterTests`.
- **Edges a value implies** (`DrawValueWriting.edges`, `impliesEdges`; the sugar `drawValueWriter(for:describes:reading:write:implies:merge:)`;
  `DrawImpliedEdge`: from a row of the shape the statement draws, to a title and maybe its row, with the edge maker's attributes):
  a value writer may say which edges its value as written implies (the kit's `columns:` line `customer_id uuid → customers.id` implies
  `edge "orders".customer_id -> "customers".id channel: foreign-key`).
  After the script's own edges, each shape statement's quoted values are asked (`Drawing.impliedEdges(of:_:)`),
  and each implied edge is resolved as an edge statement on the statement's line (`resolve(_:_:implied: true)`):
  one the script writes too between the same ends and rows is that edge, dropped without a word; one the board has is `unchanged`;
  a value that implies none leaves the shape's edges alone; one with `replacesType` is the one edge of that type its row has (a key per column):
  the board's other edges of that type from the row, not those the script writes itself, are deleted in the run (`Drawing.retireOtherEdges`,
  the statement's line), and a table drawn by the same run, or named by a program's run's key,
  is found as the text finds it (`DrawTextLookup`) and named to the edge by its id; a name it can't find is refused on the line as an edge's is;
  a shape with no name can't start one (`unsupported`).
  Called through a non-optional closure, since an optional typed-throws function can't be compared at run time on the deployment target.
  AutomationTests' `drawImpliedEdgeTests` (a fixture writer, `points`), CompositionTests' `typedKeyShippedTests`.
- A connection's ends in `canvas query`'s rows (`QueryOutput.end`): each `id` and `title`, and `row`, the row of it the arrow is bound to by its name,
  where its kind names its rows through Queries' part names point (the engineering kit's: a key's `"row": "customer_id"`,
  a write's `"row": "POST /orders/{id}/refunds"`; [queries](queries.md), [engineering](engineering.md)); draw's rows say the same as `fromRow` and `toRow`,
  by `registry.parts(of:)` through `DrawEdging.parts`, on connected and deleted rows, a deleted one with its `channel`; `via`'s ends name none.
  `docs/query-language.md` says it, and `docs/query-engineering.md`'s blocks, run by SkillTests on the board the skill's engineering.md draws
  (`<!-- after: <page> -->`: that page's setup and drawings first), ask `:route` and tests inside a table's columns.
- Ids as names (the owner's answer, 2026-10-13: "yes allow but primary way is through name.
  But some shapes are unnamed.
  So it's allowed."): a script names a shape by its title, and an id is for a shape that has none,
  in the query's spelling (`#7C1E2A04-4B9E-4E0C-9D8C-5B0E7F3A2C11`), wherever a statement names a shape the file already has, never creating one.
  DrawScript's `ShapeName` (`.title(String)` or `.id(String)`, an `ExpressibleByStringLiteral` for a title) stands where a bare title was:
  an edge's ends (`EdgeStatement.from`, `to`), `delete` and `delete edge` (`DeleteStatement`), a placement's target (`Target.Box.id`,
  with a part as a title has), `in` (`ShapeStatement.container`), a shape statement's own name (`ShapeStatement.name`;
  `title` is its title if it is named by one), and `share:`'s host (`EdgeShare.beside`); a word that starts with `#` at one of those six places is an id,
  and `# Services` as a statement's first token stays the comment's refusal.
  DrawScript keeps the id as text and checks only its shape (`ShapeName.isID`: 36 characters, hex digits in groups of 8, 4, 4, 4 and 12, in either case;
  it does not import QueryLanguage), `not_an_id` otherwise, and `written` round-trips; `unknown_id` is Draw's (both join `ScriptError.Reason`, 33 of them,
  pinned).
  Draw (`DrawIDs.swift`): one resolver beside the title's.
  `FileNames.place(ofID:)` is the index by id, the file's own (`CanvasFile.board(containing:)` and `canShow`, a lookup and not a pass);
  `Drawing.fileShape(withID:written:_:)` finds the shape on the run's board first and else on any board the app can show, `unknown_id` for one that is nowhere,
  on a board the app can't show, kept aside, or that this script deletes (`isDeleted`), and `invalid_value` for a shape a script can't name
  (`registry.drawCanName(_:)` of its record: a kind a title names, or a stand-in that stands for what's provided, a reference drawn by its query,
  which has no title and names no shape it could be named by; so an arrow, and a reference that stands for a shape its record names, are refused),
  which also keeps a direct pill's id out of `edgeMatches` (a query pill's is an end like a note's: `effective` reads it as itself,
  so an edge into it is drawn straight, matched on a run again, `unchanged`, and never retired by a delete at its other end);
  `itemByID` is every shape a statement restates (named by title or by id), so a shape named both ways in one script is one item and two statements of it are
  `duplicate` (keyed by id: two shapes called the same, each restated by its id, are two items,
  and a shape named by id answers to its title in the run only where the title is its alone, so `ambiguous_title` stays),
  `in` an id of an arrow or a direct pill is `invalid_value` as at every site (a query pill's `cannot_contain`) (`FileNames.container(withID:)` calls it
  `holdsNone`; `Drawing.unnameable` is the one refusal), `TakenBoards` keeps the boards the deleted shapes own once for the shapes deleted so far,
  and a shape statement that names an id restates that shape (its kind must be the statement's, `wrong_kind`; `title: "New"` gives an untitled one a title;
  its `ShapeItem.title` is the title the shape has, else `idWritten` names it in a message).
  Where a statement names a shape on another board, an id behaves as a title: the run draws on that board (`BoardClaims.claim(_:_:)`, `settled(_:)`:
  an id claims the board it is on), `in #id` is `FileNames.container(withID:)`, an edge's end there goes through a stand-in (`endFound(id:written:_:)` gives
  `.away`), and the pill is called what the shape is called (`Drawing.farLabel(of:)`: its title, else `registry.drawLabel(of:)`,
  which is what Mentions calls it, its first line or its values, else `Untitled` and its kind's name).
  A message names a shape with no title as the engine already names one, by where it is (`sticky-note at 400,300`), or, where the statement wrote an id,
  by the id as written (`EndName.said`), and a warning of an issue a run brought to a shape it did not write names a shape with no title by its id;
  a row calls such an end by the id as written (`from`, `to`) and says which shape in `fromId` or `toId`, for each end the statement named by id,
  a `deleted` row of a `delete edge` included (`DrawCommit.end(_:in:written:)`; an end of a `delete "X"`'s connection that the statement did not name by id is
  called by its title, else `<kind> at x,y`).
  Rows (`DrawChange.id`): every row of a shape the file has after the run carries its `id`,
  a `created` row of a real run too and a dry run's none (the shape isn't made, and an id it would say is a lie, stripped in `apply`),
  and a `deleted` row says it only when the statement named the shape by its id (a pill the delete left with no arrow has its kind alone); `id`,
  `fromId` and `toId` are the row's own keys, so no edge attribute or report member can be named so.
  `measure` finds an id as it finds a title (`namesBeyond.shape(inFile:)`): an edge's end by id on the open file is laid with the script,
  with no board or for an id nothing has it is a warning (`there's no shape with the id #…; measured without it`) and the edge is left out,
  and a shape statement that names an id is measured as a new shape of its kind with no title, as every restated shape is.
  The skill teaches titles first and says an id is for a shape a query's row shows with none (SKILL.md's "Titles are names",
  `reference/language.md`'s "Titles are the names", `reference/relationships.md`'s "A note with no title");
  SkillTests run a page whose first line is `<!-- ids: <sample>, <sample> -->` with each sample id replaced, in every block,
  by the id of the same row of the last query that answered as many rows and names none of them (`SampleIDs`).
  AutomationTests' `drawIDTests` (a quay of untitled tiles, a link, a pocket and a far tile,
  over fixtures) and `drawAskingStandInTests` (DrawAskingStandInTests.swift: a `Beacon` that stands for what's provided for what it `asks`, named by its id:
  an edge into and out of it judged by its own kind, a run again `unchanged`, restated, placed against, `cannot_contain`,
  deleted with its arrows and left by a delete at the other end; a relay and a beacon that asks nothing still `invalid_value`;
  `via:` into one refused as a stand-in itself; one on another board reached through a relay for an open end beside it,
  and `several_boards` whose hint asks nothing of it for a closed one), DrawScriptTests' `idTests`,
  MeasureTests and CompositionTests' `agentFirstMinuteTests` (untitled Feature and Layer notes of board 1, related by two ids a query gave;
  an untitled note on another board through its pill) hold it.
- A reference's look (`look:` `pill` or `mirror`, `scale:` 0.1 to 4; [references](references.md)) is written as any property that isn't `readOnly()` is,
  and needs no code in Draw: `reference right of "A" query: "…" look: mirror scale: 0.5` draws a dynamic mirror,
  `look: banana` is `invalid_value` ("isn't one of pill, mirror", hint "look: takes pill|mirror"),
  and a `scale` past the schema's bounds is drawn with the bound's warning (Draw refuses a value of the wrong type or outside a set, never a bound).
  An edge's stand-in is named by what it stands for and its id is `invalid_value`, so its look is the edge's to write (`DrawCards.swift`):
  Draw asks the kind which properties say it (`StandIns.cardKeys`), reads them by that kind's schema, has the kind make it so (`StandIns.showCard`,
  told how large the run leaves what it stands for: the board can't lay a mirror out before its original is in the file),
  and places it at that size (`ShapeItem.room`, `roomOffset`).
  An edge that writes one goes through a stand-in as with `via:`; one drawn through it already changes it (`showStandingCards`),
  where it stands if there's room, else landed again in its column (`ShapeItem.stood` is where it goes back to if it is as it was after all:
  an unasked card with no room, or whose pill a shape of the run was pushed past).
  A card what it stands for grows over something is landed again too (`outgrownCards`).
  Unsaid, one that two or more arrows of the run go into, or that the run's takes from one to two, is a card (`isShownWhole`; never in a program's run),
  and one nobody asked for never costs a script anything: it is a pill again (`foldCard`) where its column or its frame has no room for it,
  and where an edge's own placement would be refused or pushed for it (`place()`), the card the fewest arrows go into first.
  A row of one that is a card says `look`.
  The skill says so in `language.md` (the reference attributes bullet and References) and `references.md`;
  `kinds.md` and the digest's `kinds.answer.json` list `look` and `scale` (written by `mise run skill:kinds`).
  `ReferenceLookShippedTests` and `ReferenceCardShippedTests` (CompositionTests) hold it.
- Paths as names (`DrawPaths.swift`, DrawScript's `ShapePath`; approved with the change that made a shape's identity its path: the containers it is in,
  outermost first, then its title, so two shapes may share a title in different frames or subboards and the app warns only when two share the whole path).
  A script names a shape that is not the only one called its title by its path, titles joined by `>`: `"Payments" > "Checkout"`,
  `"Billing" > "Payments" > "Checkout"`, with the first part instead `#<id>` (an untitled container) or the word `board` (the top of the board the run draws
  on); each part is the shape the next is directly inside (a frame's shapes; a subboard's board's shapes in no frame:
  Topology's `parent(of:)` and `children(of:)`, read from the file's own containers, `CanvasDocument.contents(of:containingKinds:)`,
  so a plugin list without Topology reads them alike).
  DrawScript: `ShapeName.path(ShapePath)` and `Target.Box.path` stand where a title or an id did (a shape statement's name, an edge's ends, `delete`,
  `delete edge`, a placement's target and its part after it, `in`, `group`, `ungroup`, `share:`'s host), `ShapePath` is a head (`.title`, `.id`,
  `.board`) and the titles after it, `written` round-trips (`"A" > "B"`, one space each side), and the lexer cuts the `>` out of a word (`Token.Kind.chevron`:
  `>` alone, `board>`, `#7C1E…>` and `>word`; `->` and `<->` are arrows still and a `>` inside any other word stays in it), so spaces around it are optional;
  a malformed path is `syntax` with a hint (a `>` at the end or the start, `board` or an id after the first part, `view` or `origin` first, a path as a value,
  `title:`'s among them), and so is a path with `in` beside it (the path says where the shape is);
  `board` and `origin` stay the targets they are where no `>` follows; `ShapeName(parsing:)` and `isScriptSpelling` read a name outside a script (`show`,
  `capture`).
  Draw: a path matches every shape whose chain of containers ends with its parts in order (`FileNames.match(_:board:)`:
  the first part looked up as the title of a frame or a subboard wherever the file has one, or the id, or `board`,
  then each part among what the one before holds; a `PathMatch` has the `shapes`, the `holders` the path less its last part leads to, and where it stopped),
  set matching as a selector does; `Drawing.resolve(_:_:)` splits the matches by the board the run draws on (`here`) and the rest (`elsewhere`),
  leaves out what the script deletes, and `found`, `find(path:)` and `endFound(path:)` take exactly one (the shape a statement restates is its item,
  and a new one the script makes in the same container is too), several `ambiguous_title`, none `unknown_title` (`pathNotFound`,
  the hint saying how far it got), or `several_boards` for a match elsewhere where a lone title's would be.
  `place(path:)` is a shape statement's: it restates the shape there or makes it in the one container the path leads to,
  which must be on the board or a frame the script draws (`unsupported` for a subboard the script draws, whose board isn't there yet; `unknown_title` for none,
  `ambiguous_title` for several), and `find(_:_:)` then works on the statement as `<kind> "T" in "container"` (`shape.container = path.container`,
  so `contain` and the placements are `in`'s).
  `in "X"` for a lone title is the one change of behavior: `restated(_:in:frame:_:)` finds the title inside X first (at any depth:
  `boardShapes(called:inside:)`, anywhere on X's board for a subboard), failing that a shape lying on X's board in no container (restated and moved into X,
  as before), failing that a new one is made in X, so a second Router is made when the first is in another frame;
  the statement's other titles are found inside X first (`found(_:inside:_:)`, through `find(_:_:for:mine:inside:)`), then as anywhere else.
  A script's shapes are keyed by the shape they restate (`itemByID`) or by their new place (`ShapeItem.holderID`, the frame, with the title; `pathKey`,
  the folded path, in a measure, which has no board to read a container from), so two statements are one shape only when they name the same shape or the same
  new place (`duplicate`) and two new shapes of one title in different containers are two (`itemsByTitle`:
  more than one item of a title makes a lone title ambiguous to the other statements).
  A rename (`title:`) is refused only for a title a shape directly beside it has already (the same frame, or the board in no frame),
  or that another statement gives a shape there (`claim`).
  Every message that names a shape names it by its path wherever its title isn't its alone where it is looked for (`Drawing.said(_:)`, `sharedName(of:)`,
  `isShared`: the board's names and the script's new shapes; `Drawing.path(of:in:naming:)` is the chain of containers, `FileNames.path(of:)` for the lists):
  `ambiguous_title`'s candidates (`FileNames.listing`: each with its kind and its path, a shape in no container by where it is,
  and two with the same path by where each is too), a restated shape's refusals, the warnings a run brings to shapes it did not write (`brokenName`:
  on another board, by its path from the root wherever the file has its title on another shape too, `FileNames.places`), near-miss warnings, pushes,
  and `delete`'s.
  A path from `board` that stops at its first part says which board `board` was where the run draws on another than the one the window shows
  (`board (the top of "Plans"'s board, where this run draws) holds no shape called "Missing"`, `pathNotFound`).
  To move a shape from one frame into another, a script names it by its `#id` with `in` (a lone title with `in` makes one there,
  and a path beside `in` is `syntax`), as the skill says.
  A shape whose container has no title is named by its `#id` as the path's first part.
  The hints no longer say to rename (`FileNames.pathHint`: write the path or the `#id` a query's row gives; `FileNames.textHint` for a mention,
  which names a shape by its title alone).
  BoardClaims reads a path's shapes' boards as a title's (`board` as head claims none; a new shape's claim is the board its container holds shapes on).
  Measure leaves the container out and measures the shape titled by the last part, keyed by its path, so `"A" > "T"` and `"B" > "T"` are two shapes.
  Rows are unchanged (`title` is the shape's own, `id` says which).
  A frame the script draws is known by its statement before any title is found (`Drawing.containersDrawn`, `draws(_:)`, which the board's claims ask too),
  and what goes in it is put in it once every title is and before any placement is read (`hold(_:)`,
  the statements with longer paths after the ones they go through), so `"A" > "T"`, a frame in a frame,
  and a title looked for inside one are found on whichever lines; a shape another frame of the board holds is never taken into it, a loose one is (`restated`),
  and one drawn locked takes what its own script puts in it.
  The skill's `reference/language.md` has a section on it (SkillTests run its blocks); DrawScriptTests' `pathTests`, AutomationTests' `drawPathTests`,
  `drawPathElsewhereTests` and `drawPathMoreTests` (an `Org` of pens and pockets: resolution by path, set matching, `board >`, `#id >`,
  ambiguity and its message, making by path, `in` finding inside X first, moving a loose shape in, a new one beside one in another frame,
  targets inside X first, duplicates by identity, renames beside, group, share, measure, show,
  capture) and CompositionTests' `drawPathsShippedTests` (`canvas` as built over the shipped frames and subboards: a shape moved between frames by its id,
  `board`'s hint off the window's board) and `drawBroughtFarShippedTests` (two instances of one title on two boards, each warned of by its path) hold it.
- **A kind drawn as wide as what it holds reads** (the core's `ReadsWhole`, Capabilities.swift; guide, "draw"):
  a box kind that conforms to `ReadsWhole` (in an extension:
  `wholeWidth(of:in:)`, the width its values read whole at, over the board as the run leaves it) is made that wide where it's narrower,
  as a line typed makes it, what it derives from its width (a table's height) worked out again there:
  what it is in grows to hold it and what is beside it there is pushed right ([containers](containers.md)), short only of what nothing pushes,
  a read-only shape beside it or beside a container it is in, which grows no farther than that leaves room for (`Drawing.roomAcross`);
  where the run makes no room (`canvas apply`), as far as it has room where it stays,
  short of its frame's edge and of every shape beside it the run doesn't move.
  Never narrower, when a statement makes it or sets a value of it and gives no `size:` (`registry.widened(toReadWhole:in:most:)`,
  after the registry builds the record),
  as a commit of its rows widens it (`Transaction.widenToReadWhole`); a restated shape a script leaves as it is keeps its width, so a run again is `unchanged`.
  The engineering kit's table (its columns' lines), class (its methods) and API (its endpoints) conform ([engineering](engineering.md)).
- Room below what grows (U11, [placing](placing.md)): with no `gap:` said, the solver keeps a box placed below a shape of a kind that keeps room below it as it
  grows (`MakesRoomAsItGrows.roomKeptBelow`: the kit's table, enum and API, 86) at least that far under it,
  and a list's step past it (`LayoutProblem.Free.roomBelow`, `Fixed.roomBelow`, which DrawLayout sets from `registry.roomKeptBelow(kind)`);
  a put's rows the same (`Put.layOut`).
  The skill says so under Gaps.
- **Put** (Draw's `Put.swift`; guide, "The clipboard"): the draw engine run by a person for a program's shapes, not by an agent for a script.
  `DrawPut` is a `Script` as values (never text: shapes by kind and title, a row's values in their writers' words;
  `DrawPut(rows:)` builds one from `DrawPut.Shape`s) and `block`, the statements that are new shapes by `line`, in layout rows;
  `PutSite` is `.beside([ShapeID])` or `.centered(CGPoint)`; `put(_:at:in:step:)` throws `DrawError` and returns the shapes made or restated on the board shown.
  It names every titled shape statement before the run: a shape of the statement's kind with its title (folded as draw folds), file-wide through `FileNames`,
  the **nearest** winning (on the board shown in the container the block lands in, then on the board shown, then the file's order, the board shown's first);
  another kind is no match, as is a shape that cannot be changed when the statement gives it values (a new shape is made),
  and a title written twice in the put is one shape (the later statement's values join the first's, a key both write keeping the first's;
  a reader that means two shapes titles them apart, as Paste OpenAPI titles a second file of one title by its version), never `ambiguous_title`,
  `wrong_kind` or `several_boards`; a match is restated by its id, a new shape made under an id picked here (`DrawOptions.reserved`,
  its title given by `title:` as a program's run gives one, `program` true), edge ends and values naming a title of the put resolved to those ids
  (`options.keys`); untitled shapes are new, and where nothing names shapes (no `DrawNames`) a statement is left as written and what it made is found by what
  the board gained.
  The new shapes are measured by the engine's own `Drawing` (`items[].room`), laid in the block's rows at draw's `normal` gap (80),
  the box around them landed by `Surroundings.insertionSpot` (as Insert lands a shape: beside the shape, the box around several,
  within the container the shapes share, which each new statement then goes `in`; the middle of the view with none) or centered on the point,
  and each shape given its room's place (`DrawOptions.places`).
  A statement restating a shape on another board goes in a run on that board; one run that widens nothing (no shape it restates narrower than its size says) is
  one `draw` on the board shown, and any other is drawn on a rehearsal and taken in with `editor.adopt(_:named:byAgent: false)`:
  the widening of a found table (U4) is written on the rehearsal first, so a put refused after it (a new table it would put in a locked database,
  the board changed under it) leaves nothing, no widening and no step (U7, review R4).
  The runs on other boards are drawn first, then the shown board's, so a key of a new table to a column the same put adds on another board is drawn the first
  time (review R44); then, again, each other board's run whose values imply edges, which may reach a shape the shown board's run has just made (restated again
  unchanged).
  The step is `DrawOptions.step` (the caller's, "Put" by default; a script's is "Draw"), `DrawOptions.byAgent` false (a script's stays true),
  and `DrawOptions.naming` is `.nearest` (a script's `.refusing`; in `.nearest`, `boardShape(called:)` finds the first of several rather than refuse,
  the fallback for a name the put left as a title); a script behaves exactly as before.
  Refused as draw refuses (a board or container that takes nothing, `read_only`; a kind nothing draws; a value its writer can't take): nothing committed,
  no step.
  A `DrawPut.Shape` may also say `within` (the titles of the containers it is in: the shape at that path, `FileNames.match`,
  is found before one of its title alone, failing that its title's, and nothing is made of the path: a new shape lands with the block,
  in no container the path names), `json` values (JSON text, a script's `[…]`, for a writer's JSON: the SQL paste's columns,
  whose types hold spaces) and `edges` (`DrawPut.Edge`, `DrawPut.edges` by line: an edge its values imply,
  from a row of it to a row of a shape of a kind and title, within a path, with the maker's attributes and the type it re-aims,
  as a writer's `DrawImpliedEdge`).
  `PutFinding` finds the shapes (`Putting` for statements and far ends); a shape the file has that one statement found is taken,
  and no other statement finds it (`place(excluding:)`), so two names that both fall back to one title (`auth.users` with no database auth,
  and `users`) are two shapes, the second the next nearest or a new one.
  The names a value may call a shape of the put by (`options.keys`) are its title (a title shared by several is the one in no container's, else none) and,
  for a shape within containers, its dotted path (`billing.status`).
  A far end is the put's own shape of that kind and name first, else the file's nearest, keyed by its id,
  and a row only it can say (`DrawPut.Edge.toRowOfShape`: a table's primary key, for a key that names no column) is asked of it as the file has it,
  the edge left out where it gives none; the edges are handed to the run as `DrawOptions.implied` by the statement's line,
  which `Drawing` draws with the writers' implied edges (`Drawing.impliedEdges`).
  In `.nearest` an implied edge that can't be drawn (no such row, a far end on another board, a writer that can't say its edges) is left out, never refused,
  and a value's text that names several shapes (`DrawTextLookup`, an endpoint's body) takes the first.
  What `put` returns leaves out the arrows its edges drew, so a paste selects the shapes, not their keys.
  A statement may also say what only the put's shapes can (`DrawPut.LateValue`, `DrawPut.late` by line, `DrawPut.Shape.late`):
  a value written once every name is found or made, its `text` handed a `PutNames` (the editor, the statement's shape, whether the file had it,
  and `shape(_:called:)`, the shape of a kind and title among the put's own statements, found or made: an id a reader can't know when it reads),
  nil writing none, and a statement with one counts as giving values (a locked match is no match); and which of the file's shapes it may find (`DrawPut.admits`,
  `DrawPut.Shape.admits`, handed to `PutFinding.place(admitting:)`: one it doesn't admit is no match, a new shape made).
  A found shape's title is a name values call it by too (`options.keys`), as a made one's is, and every shape of the put is also keyed by its id,
  which a value may name it by where its title is another shape's too (an API titled as one of its types).
  The late values of a name written twice join as plain ones do: a key the earlier statement writes (plainly or late) is kept.
  A statement may say the size the shape it makes is drawn at (Paste OpenAPI's API as wide as its paths, Paste SQL's tables as wide as their longest lines;
  the order its rows put the shapes in is the reader's, Paste SQL's by its keys) (`DrawPut.Shape.size`, `DrawPut.sizes`, a `Dimensions`: a width,
  and a height or the kind's own at it), which a shape the file has ignores, keeping its own, unless the size `widens` (Paste SQL's,
  U4) and the put changed the shape: then it is made that wide where narrower, never narrower,
  before the block and the shapes beside it are laid out (so they are placed against the width it keeps, and what is beside it makes room first;
  the run on the rehearsal says which it changes: where one was left as it was but for its box,
  the rehearsal is dropped and the put drawn over again with that one never widened, so a paste that leaves a table as it is moves nothing beside it and lays
  nothing out against a width it won't keep.
  A table narrowed by hand and not changed costs a second run; a put whose widened tables all changed, the usual one, costs one.
  Taking the width and the pushes back out of the one run left shapes out of line and out of their frames; a draw of the whole script planned first,
  to ask `Drawing.changes`, cost the second run every time, 222 ms more on a 200-table dump until U10: [benchmarks](benchmarks.md)),
  and in the put's step (`put` groups the widening, the layout and the draw as one step, `step`);
  and what a kind it makes is called where the put is announced (`DrawPut.labels`, by the kind's id: Paste OpenAPI's type notes are "Type",
  so VoiceOver hears "Pasted API and 2 Types").
  Clipboard's paste readers are its caller ([clipboard](clipboard.md)); the engineering kit's SQL reader is the one with rows and edges,
  its OpenAPI reader the one with late values (a schema's `$ref`s to the put's type notes,
  a type pasted again joined with what it holds) and admits (a type finds only a note that is one) ([engineering](engineering.md)).
- An attribute that writes part of a property, or of several as one thing (`DrawAttributes.swift`, `registrar.drawAttribute(_:writing:of:schema:describes:)`,
  `of` the one kind that has it, for properties of a kind's own;
  the guide's table): every kind that holds one of them has it beside its own, in the place of a property it writes that has its name (`DrawVocabulary`,
  `Kinds.swift`), and a script, a style, a measure and a document write it, on a shape's statement and an edge's.
  `Drawing.write` writes it after the statement's own values as the statement is read (a refusal is said before anything is drawn,
  each of its `errors` with the script's other mistakes; an edge's is written over an arrow that is thrown away then,
  and over the one the connection's maker left, `DrawCommit`), and `settle(_:in:makesRoom:also:)` again over the same value once the run is committed,
  in the run's undo step (on a board not shown too): the second writing is what is kept, and its warnings what is said.
  One refused only then leaves what the statement wrote, and is said as a warning on its line.
  A shape that could change as the run began is written though the run has made it read-only since (`AttributeWriting.isOpen`, the transaction's `continuing`):
  a type drawn `locked: true`.
  The plugin gets the value as the script has it too (`DrawAttributeContext.text`), for the order JSON says its members in,
  and the shape's kind (`kind`), which a new shape has before it is in the file.
  What a value holds between the two is never shown: no frame is drawn.
  A `DrawError` with a `column` quotes in `statement` the text the column counts in (`length` characters), not the script's line.
  Two that write parts of one property (a type's `schema`: `formulas:` and `rules:`) compose, each over what the one before it made, in both writings.
  Types' `formulas:` ([types](types.md#agents)), LanguageRules' `rules:` ([language rules](language-rules.md)) and References' `words:` and `query:`
  ([references](references.md)) are the ones shipped.
  One that stands in the place of a property it writes counts as that property's own name to the others (`DrawAttributeContext.written(_:)`).
  The order a script says the members of several attributes in is kept by the plugin whose values they are (`registrar.drawOrder(of:keep:)`, `DrawOrders`,
  one plugin an attribute: Types' `fieldValues` and `formulas`), given the attributes' values as written once the rest of a shape or an arrow is;
  a document's JSON has no order, so its members come by name.
- What a run says once the file has answered (`DrawLateReports.swift`, `registrar.drawLateReports(members:applies:_:)`, several plugins,
  each with members of its own: Types' `computed`, LanguageRules' `rules`): `DrawResult.reportLate(in:)`, once for a run:
  members and problems on the shapes' rows, and warnings on their lines, worded as the run's own (`DrawChange.called`), in line order.
  A real run calls it within the wait for the app's answers (`DrawAnswers.swift`), a run on a copy as soon as it is drawn;
  a dry run for which `applies` (or that writes an attribute) is drawn on a `Rehearsal`, since a transaction thrown away answers nothing.
  `canvas apply` says its warnings alone, by key (`DocumentAftermath.late`: in the second look, a dry run on its copy), since its verdicts have no such rows.
- <a id="rehearse"></a>**`rehearse`** (Automation's `Rehearse.swift`, over Draw's `Rehearsal`; a board command, `runAsync:`; `canvas rehearse <scripts>|-`,
  a JSON list of scripts as `draw` takes each, `x-timeout` 120): several scripts drawn in turn on a copy of the board's file,
  so a tool that draws a plan in several runs (canvas-digest's, a run a board: [digest](digest.md)) knows the whole of it lands before it draws the first.
  The copy is the core's `editor.rehearsal()` (`CanvasEditor+Rehearsal.swift`, [editor](editor.md):
  an editor over the same file showing the same board through the same view, the root named alike, where its camera is headed, on a `StoppedScheduler`,
  so what it commits reaches nothing of the editor, opens no step, and nothing it schedules ever runs: no rule check, field fill or sync asks a model).
  Each script is `draw` (`dryRun: false`, `reveal: false`) on the copy, after the ones before it, so a later one finds what an earlier one made,
  and is said as a dry run of it says it (`dryRun` true, and no id the file won't have: none on the row of a shape a script made,
  in its own script or a later one that restates it, and a warning that would name such a shape by its id calls it `a shape an earlier script made`;
  a shape the file has keeps its id); the answer is `{runs: [DrawResult]}` in order, and the server adds `board`.
  Each script runs in a turn of the main actor of its own (`Task.yield()` between them), so the window answers through a long rehearsal,
  and what the person does meanwhile reaches the file, never the copy; a request cancelled stops it between two.
  The first script refused stops it: the error is draw's (its reason, message, hint, line, statement and `errors`),
  with `script` (from 0) in its data (`AutomationError(_:script:)`); the scripts before it were drawn on the copy only.
  Scripts that aren't a JSON list of strings are `invalid_params`; an empty list answers no runs.
  Nothing changes and no step opens.
- `measure` (`Measure.swift`; a board command whose board is optional, `CommandSpec.boardOptional` (written only when true, so an older `canvas` passes over it;
  the protocol stays 2): `CommandServer` runs it on the board named, in front or the only one open, and on none when there is none or several and none in front,
  never `no_board` or `ambiguous_board`; a `--board` that names nothing is refused as for any board command;
  its help reads `--board`'s default as `the board in front, if any`; `automationCommand(…, scope: .board, boardOptional: true, …)`;
  `canvas measure <script>|-`) is for a tool that lays shapes out before it draws them (the canvas-digest skill's: [digest](digest.md)):
  the sizes `draw` would make, read from the same code, without changing a board.
  The script is read as `draw` reads it (its messages), then every placement, `in` and delete is left out,
  and so is the arrow of an edge that says `via:` (kept aside for its reference's size alone: a pill is sized, never drawn here,
  so an edge `via: reference` to a note that is private still measures, as a digest's does),
  and the shape statements and every other edge (when something makes edges) run through `Drawing` itself over a scratch `CanvasEditor(registry:)` with an empty
  board of its own (nothing changed, no undo step, and a title the file has is a new shape's);
  with a board (`context.editor`) it is also given `namesBeyond:` that editor, which `DrawTextLookup` reads names and records from (so an `is:`,
  or an edge's end, finds a shape of the open file as draw finds one, any board; a measure draws no pill,
  so an edge's ends are laid straight whatever boards they are on) and which `layOut()` lays the script over (`namesBeyond.shapeContext`:
  the file's own services, its types and its ends, give the notes their room, and nothing is written;
  the arrows of the board shown that join the same pair are matched as draw matches them); and `measuring: true`,
  under which a refusal of the name lookup (`DrawError.fromNameLookup`, set where `DrawTextLookup.shape(called:)` throws `unknown_title`,
  `ambiguous_title` or its `invalid_value` for a shape that isn't admitted, and kept by `error.with(hint:)` and `said(_:on:)` where a format rewrites it)
  becomes a warning, `Drawing.measureWarnings` (`MeasureResult.warnings`: `"Order 13": is: there's no shape called …; measured without it`,
  or `; measured as written` when the kind takes the value as written; an edge whose end it cannot find, or whose `is:` names nothing,
  is left out with the same warning), while a format's own refusals (a blank `@[]`) still refuse; the server adds `board` to the answer when a board ran it,
  so `size` is the item's room (`ShapeItem.room`, below): its size after `complete` (the kind's, `size:`,
  a width alone with the height the kind works out at it) laid out as the shape will be (a note with rows, a stretch) and `title` the one a draw reports.
  `above` is `editor.adornmentExtent(of:)` ([adornments](adornments.md); Draw uses Adornments), at 100% zoom, 27 for a titled shape with a pill,
  9 for one whose title is a tab on its edge (a frame), 31 for a tabbed shape with something in the row above too (a typed frame's chips), and 0 for none;
  a reference row is, for each edge that says `via:`, `registry.standIns.make(kind, standingFor:, label:)` for the end's title
  (`Drawing.standInKind(named:among:…)`, the kind `via:` names, refused as `draw` refuses it), seated as written for every end,
  as draw seats every pill (`Drawing.writtenContainers(ofEnd:among:)` and `writtenSeat(of:among:)`: `.written(shape:seat:opening:root:shared:)`,
  the containers the end names and those of the start's: a path's own; a title's, from the script's own shape of it (its path,
  the top of the board for a title written alone) else from the one shape the open file has of it; an id's,
  from the open file (`writtenContainers(ofFileShape:among:)`, none for a shape at the top of the root board); none where the end can't be read,
  which measures as wide as its name; `opening` the names among them that own a board: the script's own container of the name where it draws one (a subboard
  does, a frame doesn't, whatever the file holds: `writtenContainerNames()`, read once a measure), else a subboard of the open file's (`writtenOpening`),
  which a pill's place sets in its board weight; `root` the open file's name for its top board (`editor.rootName`),
  which leads a place there as the drawn pill's does, so the pill is as wide as the one drawn once the boards exist),
  so the pill measures as draw makes one when both paths start at the top of the board, as canvas-digest writes them (a path that starts lower names only part
  of where the shape is, and measures that much), because Draw knows no kind of stand-in and a bare edge goes through one or not by the boards;
  the constants are the source's (`GapName`, `LayoutProblem.impliedListStep`, `.insideGap`, `.defaultGap`, `.listStep`, the clearances,
  `Placement.minimumSize` for each kind that has one), never copied.
  The skill documents it in reference/language.md, "Measuring a script".
  **`--tightness`** (`MeasureParams.tightness`, a document's alone: a script with it is `invalid_params`, as `--on` is;
  its `x-timeout` is `MeasureParams.tightnessWait`, 120 s, which `canvas` waits when the flag is given unless `--timeout` says;
  `measure` is made with `runAsync:` for it, `MeasureAnswer` is `Sendable`, and `DocumentMeasure` and `MeasureResult` are too):
  the answer gains a top-level `tightness` beside `nodes`, `pills`, `edges`, `lines`, `constants` and `warnings`, how alike the two notes of each link are.
  Draw reads the links and the words and knows no model: `DocumentLinks` (`DocumentLinks.swift`, `init(document:registry:)`, main actor) has `pairs`,
  one for each two distinct nodes a document edge joins, either way and however many, on one board (`DrawDocument.board(_:in:)`,
  the nearest container that owns a board: a subboard's card is on its container's board, a note in a frame in a subboard on the subboard's),
  neither of a kind that holds shapes (`registry.containingKinds`: frames are never in a pair),
  `a` before `b` and the pairs by `(a, b)` in UTF-16 code-unit order (`DocumentLinks.precedes`; Swift's `<` is scalar order and canonical,
  which a JavaScript tool does not share), and `nodes`, every non-container node of a board that has a pair, by key in that order,
  each its `title` as the document wrote it (no fold, no stand-in property) and its `words`:
  the first non-empty string among the properties its kind's schema says hold text a draw text format writes (`KindVocabulary.wordsKeys`: `text` first,
  the engine's one preferred key (a name, not a kind: it must still be in the kind's schema), then the others in code-unit order; a note's `text`,
  a subboard's `description`; no kind is named).
  Automation's `Tightness.swift` (`documentTightness`, main actor, suspends) asks the registry's `Embeddings` ([embedding models](embedding-models.md)) for the
  vector of `EmbeddingText.of(title:words:)` of every node, in one call (so nothing that was asked before is asked again,
  and a failed request keeps the chunks that landed), then, per board, in key order, in `Double` with plain sequential loops (the order is the contract:
  no Accelerate, no `simd`, no fused multiply-add, no `Dictionary` or `Set` iterated to order anything): the mean of every note of the board,
  each vector less it over its own length (1 for none), and a pair's tightness the dot product of its two.
  `DocumentTightness` (`DocumentTightness.swift`, Draw's wire type) is `{model, texts, asked, pairs: [{a, b, board?, tightness}]}` (`texts` the distinct texts
  embedded, `asked` how many the model was asked for, 0 from memory; `board` the key of the node that owns the board, left out for the drawing's own;
  `tightness` a `Double`, written as the shortest text that reads back equal), or, when it can't be said (the sizes are still answered, exit 0),
  `{unavailable, reason}`: `no_model` (the registry has no embedding model), `no_key` (the error's `needsKey`: none, or rejected) or `failed`,
  one failed request making the whole member unavailable, nothing partial.
  A document with no pair answers `texts: 0, asked: 0, pairs: []` and asks nothing.
  **An untitled container in a pill's path** is measured as the app draws it, the one change to a measure's answer that the flag doesn't make:
  a container with no title is named by what its kind is called (a frame, "Frame"; one that owns a board by Boards' placeholder, "Untitled Subboard",
  which Draw reads through Queries' `registry.queryBoardPlaceholder(of:)`, the point Boards already fills for queries' board names,
  so Draw does not import Boards), where it was named by its key, and `StandInSeat.written` carries `shared`,
  how many of the first containers of a pill's shape and its seat are the same ones by key,
  so two untitled frames called alike are still two (a note in another frame of the same name says "Frame" over its name, as the drawn pill does):
  a lens can draw two containers of one name, two frames of one title, or two untitled ones, and the pill's path must tell them apart as the drawn pill's does.
- A shape has two sizes in a run (`ShapeItem`): `size`, which `complete` works out and the run writes and compares (`moved`, `unchanged`,
  "settle again" go by it), and `room`, the frame its kind lays it out in once drawn, which is `size` for a kind laid out as it stores (`LaidOutBox`,
  [editor](editor.md)).
  `Drawing.layOut()`, at the end of `Drawing.init` (after the errors are found, so every record is complete, and so `measure` gets it too),
  asks the editor's context for each shape, `base.layingOut(with: items.map(\.record) + provisionalConnections(), removing: deleted)` (`base` is
  `target.shapes`, a measure's `namesBeyond.shapeContext`), so the script's own shapes are read as the file's (a type and its instance,
  a stretch and the gauge it names drawn together), the connections the run draws are laid in beside them,
  and a board shape the script doesn't restate is read as it is, but for what it deletes, shapes and their connections (`deleted`) and rows (`rowDeletes`,
  `withoutRowsDeleted`: a table's laid-out room and its keys' anchors are those of the table without them, as `apply` leaves it),
  which are not there (a stretch restated after its gauge is deleted is the size it will be).
  `provisionalConnections()` makes each edge's arrow as `connect` will, by the one function (`connection(for:matches:beside:edging:kind:in:shapes:)`,
  over a document of the edge's two ends alone, matches found as `connect` finds them): a make that fails contributes nothing and says nothing (`connect` throws
  what it throws, where it does today), an arrow the run leaves as it is is not laid in, and each is kept on its `EdgeItem` for a debug check in `connect` that
  the arrow drawn is the one laid in but for its id.
  The arrow of a pair's next edge is bent beside the arrows already joining the pair (`EdgeRequest.beside`,
  which the maker reads from the document it is given), so the laid-out arrows are made over the ends plus the arrows beside:
  the board's of the pair the run does not delete, then the run's own earlier ones as they were laid out (their own ids,
  which `freeSlot` reads the stored bend of), and `connect` holds the same list as the committed arrows' ids; an edge that reconnects a drawn arrow adds none.
  So a note whose room depends on an end the same script draws, a type's instance beside the relationship type and its ends ([relationships](relationships.md)),
  is laid out with the row the end gives it, and `at` is the frame the board has a moment later.
  `apply` makes the edges before it settles (`transaction.settle` judges by a transaction that holds them), and the reports,
  the checks and the warnings read one context taken after the last write.
  A board shape the script does not restate keeps the size it had before the run (a run that draws an end and places a shape below an untouched note of that
  type places it against the note's size before the row), as it does for a type restated with a new field.
  `DrawLayout` places `room` (a shape that stays is `placed` at its origin with `room`; the free boxes, the corners on an outline,
  "where it already is" and "resized where it is" go by it and by `context.frame(of:)` of the board shape) and writes `size` (`record.box` is the placed origin
  at the stored size); `DrawCommit`'s rows report `at` as the origin the transaction leaves at `room` (not `transaction.shapes.frame(of:)`:
  a note the script restates as it is, whose type the same script changes, is untouched by the transaction, which would give the size before,
  and the row would disagree with `measure`), and "was over the edge" is judged at `room` from the origin before and after settling.
  A shape that the step moved or sized as it closed (`undoHistory.finishing`: one with a `time-slot:`, put on its day's hours,
  [scheduling](scheduling.md)) says where it is then (`DrawResult.readPlaces`); a dry run, which closes no step, says where the script placed it.
  A value a statement wrote by its attribute's name that is gone once the step has closed (the shape has the default, or none: a `time-slot:` on a board
  with no hours) is a warning on the statement's line, naming the attribute and the value as written (`DrawResult.warnDropped`).
  A value made into another is not said, and neither is one written through an attribute that writes part of a property.
  A shape grown by a type is not settled again (`DrawCommit:95` asks whether the statement resized it).
  `transaction.settle` asks the transaction, which lays out afresh what the run added or wrote, over the run's records as inserted: the same answer.
  AutomationTests' `DrawRoomTests` (a stretch and its gauge, a text format for the gauge's title) hold the rows, the obstacles, the pen's edge, `size:`,
  `measure` equal to `at`, a gauge restated bigger beside a stretch restated as it is, and that no run writes a laid-out size.

- <a id="capture"></a>**`capture`** (`Capture.swift`, a board command, `run:`):
  `canvas capture <file> [--shape <name>]… [--zoom <percent>] [--in <name> | --root] [--size <width,height>] [--scale <n>] [--dark]` writes a PNG of a board as
  the canvas draws it, with nothing selected, drawn apart from the window by the core's `BoardPicture` ([Quick Look](quick-look.md)) from the board's own file
  (`editor.file`, as Edit › Copy as Image draws, so a file's colors, its types and what mentions name are there to read):
  nothing on any board changes and no step opens, and the window doesn't move and needn't be in view.
  What it pictures (`CaptureSubject`): the board `--in` names (a subboard's, by its title through Draw's `FileNames.container(called:boards: true)`,
  as `show` finds one, by `#<id>`, or by a path, `FileNames.container(named:boards:board:)`) or `--root` (not both: `invalid_params`),
  else the board of the first `--shape`, else the board the window shows; a `--shape` is a title,
  found as a script's is (Draw's public `FileNames.shape(called:on:)`: the board shown's first, then the only other board that has one,
  `ambiguous_title` for two, whose hint says to write the path or the id, `unknown_title` with the titles like it; on the board already decided alone,
  `several_boards` for a shape elsewhere), `#<id>` for any shape on a board the app can show, an arrow's too (`unknown_id` otherwise; `#` and no id is a title,
  whose refusal says an id's form), or a path (`"Payments" > "Checkout"`, `#<id> > "Checkout"`, `board > "Checkout"`, found by `FileNames.shape(path:on:)`;
  a value that starts with `"`, with `#` and an id or a `>`, or with `board` and a `>` is read as a script's name,
  `ShapeName.isScriptSpelling` and `ShapeName(parsing:)`, a name that doesn't parse `invalid_params`, anything else a bare title as before;
  `board` there is the board the window shows); with nothing that names shapes a title is `no_names`.
  With shapes the picture is about them (`picture.focus`, with `CaptureStyle.shapesInset`, 100 in all, what `draw --reveal` leaves), fitted no closer than 100%,
  everything around them drawn; `--zoom` (1 to 800, percent) centers it on them, or on the whole board, at that zoom (`picture.zoom`).
  Its size is `--size` (16 points a side or more), else, for the whole board fitted, `picture.size(within: CaptureStyle.limit)` (as big as the board at 100%,
  at most 1600 × 1200 points), else `CaptureStyle.view` (1200 × 800); `--scale` (1 to 4) is pixels to a point, at most 8,192 pixels a side;
  light unless `--dark`.
  The file (`x-path`, so `canvas` sends it whole; `x-timeout` 30 s, since the picture's editor reads the whole file, as opening it does,
  and builds its cards' previews) gets `.png` unless it ends in it, is refused for another type's extension, a folder,
  and a folder that isn't there (`no_folder`), and is written atomically over one there (`cannot_save` when it can't be).
  An empty board is `empty_board`.
  Its answer: `board` (`shows` and `showsPath` of the board pictured, which the server completes), `file`, `width` and `height` in pixels,
  `zoom` in percent (to a tenth), `region` (the part of the board in it, `[[x, y], [width, height]]` in world units, as a draw's `at`:
  `BoardPicture.framing(in:)`), and `warnings` where the zoom draws skeletons (`Framing.drawsSkeletons`:
  no words) or what it's about isn't all in the picture (`Framing.about` outside `region`).
  The canvas skill teaches it (SKILL.md's loop, and `reference/showing.md`).

## Testing

- AutomationTests' `drawPartTests` (`DrawPartTests.swift`) hold an attribute that writes part of a property, one that writes several, and the late reports,
  over fixtures: written twice in one step, unchanged again, refusals with their columns, a dry run, a rehearsal, a document, `canvas kinds`,
  the registry's refusals.
- The skill's kinds are generated, never hand-written: `reference/kinds.md` (each drawable kind's size, smallest, holds, naming,
  attributes as `canvas kinds` words them, channels by side, the channels its rows take (`rows`, from `DrawEdging.rows`: a table's `foreign-key`), `via`;
  then the arrow) the digest tool's `tool/test/fixtures/kinds.json` (the tool's reading of the answer, `extract kinds`, the tool's own text,
  a kind a line) and its `kinds.answer.json` (the answer whole, a kind a line, its keys sorted: every kind, attribute,
  pill and channel name the render layer's names guard looks for, which build.sh's check reads and so passes over in the run that writes it) are held byte for
  byte by CompositionTests' `kindPagesTests` (`KindPagesTests.swift`), which fails naming `mise run skill:kinds`,
  the task that writes the three (`CANVAS_WRITE_KIND_PAGES=1`).
  SKILL.md and language.md link to the page and carry no kind's size, smallest, attributes or channels (SkillTests holds that).
  A kind's change in `canvas kinds` is a change to the page, in the same commit.
- For the command line, never use the app's socket: tests listen on their own (`temporarySocketPath()`, TestKit).
  The app answers on the main actor, so a test that's the client too asks off the main thread (`offMain`) or runs `canvas` as built
  (`run(builtExecutable("CanvasCLI"), arguments)`), both of which turn the main run loop until the answer comes.
  CanvasCLITests hold `canvas` to an app of their own (`FakeApp`: its errors' carets, `x-timeout`'s waits, `x-path`'s files sent whole);
  CompositionTests' CommandLineTests run it against `CommandServer` on real boards (`canvas new` on a server whose `show` keeps what it shows, `Opened`:
  the file the codec writes, its board as `boards` lists it and drawn on by its id, a dotted name, two at once for one file, `no_board`'s hint,
  and each refusal, a save into a folder that can't be written among them, which opens nothing and leaves no board open) (and a `Lingering` board command on a
  server of its own: a board closed under it answered `board_closed`, and a timed-out `canvas` cancelling it,
  each time the request's activity ending with its answer while the command runs on).
  In-process, a test awaits `runAutomationCommand` or `registry.hostCommands`' `run` with TestKit's `awaitResult`;
  CanvasRPCTests' "Answering later" hold order on a connection, connections apart, a hang-up's cancelling, `x-timeout`,
  and each request's activity to its end (three held at once, then a hang-up, a notification, a line that isn't a request:
  `RPCListener.activitiesHeld`) with a `Holds` listener and a `RawConnection`; AutomationTests' "Commands that answer later" hold `run:` in one turn,
  `runAsync:`'s output written and freed off the main actor (`ThreadLog`), a `JSON` output passed through,
  and an error's data (its details never over its own members).
- CompositionTests' `decideShippedTests` (`DecideShippedTests.swift`, the shipped list with a scripted decision model answering by the title in each state):
  the rows highest first with their ids, each shape asked on its own with its state and the prototype's framing, nothing written and no step,
  asked again the same day from memory; `--limit` and its warning; a query refused with its place, a blank question, a key wanted, `:scope` refused.
- Groups' tests: DrawScriptTests' `groupTests` (both statements, `and` and commas, ids, and each refusal with its message and hint),
  AutomationTests' `drawGroupTests` (DrawGroupTests.swift: a fixture plugin that groups as cliques, a name each shape holds, so what is held is the engine:
  the shapes handed over in order, `grouped`, `ungrouped` and `unchanged` rows and no step for a run that changes nothing, shapes the script draws,
  restates or renames named, the refusals (a name nothing has, a shape the script deletes, an arrow's id, `duplicate`, `several_boards`,
  `read_only` for a locked shape, a locked frame's and a locked subboard's board with what writes nothing going through, `no_groups`), a dry run, one undo step,
  `measure` leaving both out, the point's one contribution, `shapes` reserved), GroupingTests' `groupDrawTests` (`GroupDrawPlugin` through Draw's entry points
  over a fixture naming plugin: flat grouping, a shape leaving a group of three, a nest made flat, `unchanged`, `ungroup` at every level,
  a stale id as no group, a shape the script draws, a dry run, a locked shape) and CompositionTests' `drawGroupsShippedTests` (`canvas` as built:
  three notes drawn and two grouped, `selectionUnit(of:)` the two, `ungroup` taking it back; a note, a frame and a subboard in one group;
  `several_boards` and `read_only`).
- AutomationTests' `drawReadOnlyBoardTests` (DrawReadOnlyBoardTests.swift) hold `canvas draw` on boards that can't change,
  with CanvasTesting's frozen pocket and a pocket on its board that isn't frozen itself: `in` a locked subboard, and one under it,
  `read_only` with the frame's message and hint; a shape placed against one there, or drawn with the window on the board, and an unnamed one,
  `read_only` naming the board; a new edge `read_only`; changes, renames and deletes with a locked shape's messages;
  restatements that change nothing going through, dry run too; a mixed script refused whole; nothing committed, no step and nothing shaken in every refusal;
  and every board taking it all once the subboard is unlocked.
- DrawScriptTests hold the language and the solver over a stand-in for Draw (`Support.swift`: a board of titled rects and fixture words; `via:`'s parse,
  and an implied box yielding where a written one would be `unordered`; what restated boxes carry, met where they take it,
  the inner of two carrying it taking it; in Lists, implied boxes a list of their own 16 apart, never with a written box, a list pushed across as one,
  and a later member that can't drag its head), and `ObstacleGrid` to what going through every obstacle says (a fixed run of boxes and areas, cell edges,
  boxes too big or too far out to file, each answer kept).
- CompositionTests' `drawBroughtFarShippedTests` hold it through `canvas` as built: the line of the statement that brought an issue when others write beside it
  (an end given a rule beside an unrelated note), a subboard's delete reaching the relationship that ran to a note on its board,
  a title shared with a holder the same run deletes with its board (none), an untitled arrow named by its kind and middle,
  the count line listing warnings (notes on two subboards' boards given one another's paths once the subboards share a title),
  a far note renamed to the path of a near one (a subboard's board and a frame of one title),
  a type restated reaching an instance of a type built on it and one on another board, and a dry run changing nothing.
  TypesTests' `runLineCostTests` hold what finding the line costs (a rule at 1,000 notes beside 1,000 unrelated statements) and a run of 2,500 untyped edges
  naming nothing.
  AutomationTests' `drawBroughtTests` (DrawBroughtTests.swift: a fixture check whose issue is another shape's, a tile more than one link ends at,
  with `touched` naming the tiles a run's links end at or ended at) hold what a run brings to shapes it did not write:
  one warning with the line of the edge that brought it and no row for the shape; a run that mends, or leaves an issue as it was, saying nothing;
  only the new issue of a shape that had another; a dry run saying the same with nothing changed and no step;
  a shape the run changed said by its own statement and not again; one restated as it is said once on the edge's line;
  no line where two statements bring it together; the twenty first by name and the count of the rest with the check's `rest` (one more, five more);
  nothing with no check or one given no `touched`; `touched` asked once for a run that reaches nothing and once more for each statement that wrote when
  something is said, none for a run that writes nothing; one undo step.
  ValidationChecksTests hold `ValidationChecksPlugin`'s part over a fixture rule with `touches` (a tile in shadow while a card says "cloud":
  the untitled tile named `tile at x,y`, the board's own verdict the same after the commit, an issue it had already not said).
- AutomationTests' `drawPutTests` (DrawPutTests.swift, over tiles and the Nest) hold `put`:
  a title finding the shape of its kind the board shown has and not the other board's, the file's order, another kind no match, the nearest across boards,
  the block beside one shape or several (draw's gap, rows, centered on it), none (in view) and a point, one step named as the caller says and not an agent's,
  a run reaching two boards drawn on a rehearsal and adopted whole, a read-only board refusing with no step, a title written twice being one shape,
  a locked match not restated with values, the container the block lands in winning over the board shown, and a script still refused for what a put restates;
  a shape named within a container found at its path before its title, else by its title, nothing made of the path (two names that fall back to one title being
  two shapes, found again in place; a row asked of the far shape); and the edges a statement implies drawn to the put's own shape and the file's,
  those found nowhere (or of another kind) left out, put again unchanged, one step; a late value told the statement's shape, whether it was found,
  and another statement's shape found or made, nil writing none; a statement finding only what it admits, and a late value making a locked match none.
- AutomationTests' `tightnessTests` (TightnessTests.swift, over kinds of the test's own: a memo whose words are `text`, a dossier with `text`,
  `blurb` and `description`, a pen, a binder that owns a board, an embedding plugin with a `ScriptedEmbeddingModel` whose vectors the test sets by
  `EmbeddingText.of`) hold `measure --tightness`: a pair once whichever way it is written, a frame in none, a subboard's card in one;
  the values the centred cosine over every note of the board, by hand and to the last bit against plain `Double` loops read back from the wire;
  the words `text`, else the others in code-unit order; a note in a frame in a subboard on the subboard's board, which the pair names, left out at the top;
  a second measure asking nothing; no pair, no model, no key, a rejected key and a failed request (nothing partial, the sizes the same as without the flag,
  the next call asking again); a failure at the second request keeping the first's vectors; a script refused;
  pairs in UTF-16 order (a key past U+FFFF before one in U+E000 to U+FFFF) and two keys canonically equal a refused duplicate;
  the spec's flag and its 120 s. CompositionTests' `measureTests` hold it through `canvas` as built against the shipped list (the hashing embedding model):
  the pairs, asked once and then from memory, the sizes the same, a script refused, the help's wait;
  and a pill whose path runs through an untitled frame as wide as the pill drawn there, and wider than one in the same frame;
  `shippedTests` the words a note and a subboard say, read from their schemas.
  The corpus's check, once and not kept: the layout spike's float16 vectors through a scripted model, `canvas measure --tightness` of its graph (947 notes,
  2,202 pairs) equals the spike's own arithmetic with `===` on every pair, and every node's text equals `texts.json`'s.
- AutomationTests' `rehearseTests` (RehearseTests.swift, over tiles and the Harbor) hold `rehearse`: three scripts drawn in turn,
  each said as a dry run with no id for what the copy made (a later script that restates a shape the copy made says none either,
  and a shape the file has keeps its own), the file, its revision and the undo history as they were,
  and the same scripts drawn for real landing where the rehearsal said; a script that names what an earlier one makes, refused alone and drawn after it;
  a refusal with draw's reason, its `script` and `line`, nothing drawn; a script on another board finding what an earlier one made there and saying which board;
  scripts that aren't a JSON list, and an empty list.
  CanvasTests' `rehearsalTests` hold `editor.rehearsal()`: the same board, file, view and camera target, the root named alike;
  a commit reaching nothing of the editor, no step, and a clock that never runs what is scheduled.
  AutomationTests' `kindsTests` hold `via` over the fixtures (a relay that stands for an `Open` tile, what it needs, none for a relay itself or a box,
  none without a maker that fulfils), and CompositionTests' DrawStandInsTests the shipped answer: a reference stands for a note,
  a subboard or a frame once it is public (as every shape is until it is made private), and for no pill or arrow.
- AutomationTests' `captureTests` (CaptureTests.swift, over Nest's fixtures: Hub, the pockets P and Q and their boards) hold `capture`:
  the whole board at 100% with a first visit's margin, its PNG's pixels (a tile where `region` puts it, the canvas around), nothing changed and no step;
  `--shape` fitted in 1200 × 800 with a neighbor drawn, and two shapes' bounds; `--zoom` centered on shapes or on the board,
  and the skeleton and part-of warnings; `--size`, `--scale` (the PNG's resolution) and `--dark`; another board by a shape on it, `--in` and `--root`,
  with the window on another board and staying put; a title on two boards, shapes on two boards; ids (a shape on another board, an arrow, `--in` by id,
  an id nothing has, `#` with no id); `no_names` with ids still found; `.png` added and a file replaced; and each refusal, writing nothing.
  CompositionTests' `captureShippedTests` (CaptureShippedTests.swift) run `canvas` as built against `CommandServer` on shipped notes and a subboard:
  the server's `board`, a note's paper where its draw row's `at` and the `region` put it, `--shape` centered, a typo's hint,
  a subboard's board by `--in` and by a shape on it with the window on the root, and `canvas help capture`.
  CanvasTests' Board picture holds the framing ([Quick Look](quick-look.md)).
- AutomationTests' `drawMembersTests` (a fixture report that adds members to a row: on a restated and a dry-run row, undeclared ones left out,
  the connections a run deletes asked with the record gone and `written` nil for a `delete edge` that names no identity,
  the registry refusing a member that is a row's own key or an edge's attribute) and `drawIdentityTests`' `drawEdgesIdentity` (400 plain edges,
  drawn and drawn again, cost the same with identity keys as without, in the test thread's CPU).
  TypesTests' `relationshipReportTests` (what a run says of an end, a relationship type, a plain arrow, a deleted arrow, with the fixture bonds),
  `relationshipCostTests` (`askFieldsRelationships`, `misfitQuery10k`, `drawRelationshipRun`:
  2,500 typed edges in one run within a constant factor of the same run untyped, in thread CPU) and CompositionTests' `DrawRelationshipTests` and
  `agentFirstMinuteTests` (the same through `canvas` as built, over shipped kinds) hold what Types reports.
  SkillTests run `reference/relationships.md`, which the rows quoted there come from.
- MeasureTests (CompositionTests, `canvas` as built) hold `measure` to a draw of the same script: with a board in front holding a type,
  an `is:` measures the note with its rows (the size a draw reports), with none open or on a board that has none a warning and a plain note,
  `--board` naming the board it reads whatever is in front, two shapes or a note that is no type warned of, a blank `@[]` still refused,
  nothing changed and no step opened, the whole answer with `board`, and every end seated (a shape of the open file named by its title or its id,
  on another board, measures as wide as the pill drawn, with its place over its name, 40 tall;
  AutomationTests' DrawStandInSeatTests hold the relay fixture to it: a path, a title, an id, a start by title or id);
  DrawStandInsTests hold a pill drawn for a title that is its shape's alone as wide as its place says,
  and a column of pills beside a card at the top of a frame a pill's height and 16 apart, in the frame, whole (settled as one);
  CanvasRPCTests and CanvasCLITests hold `boardOptional` (written only when true, absent decodes as nil, help's `if any`).
- For `canvas draw`, AutomationTests use fixtures only (tiles, cards, discs, links, and a pin that binds and names; pens, a frame's stand-in,
  in DrawContainerTests, two of which a run moves into each other's places, and one a shape goes `in` as it moves,
  and one whose place refuses what's moved in (a fixture `registrar.admission`, [containers](containers.md)):
  a run that settles a shape into a place that refuses it, not locked, is `cannot_contain`, "isn't taken where it would go",
  naming the place unless the verdict named none, then the place's words (the transaction's `refusalNotes`), where a locked one is `read_only`;
  the shipped plugin that refuses so is Constraints ([constraints](constraints.md)), and the canvas skill says it (`reference/types.md`'s `draw-error` block and
  `reference/language.md`'s `cannot_contain` row); `"tile"` or `"link"` may be written there, never a shipped id),
  with test plugins in the owners' place (`DrawSupport.swift`: `namesPlugin`, `edgesPlugin`, `checksPlugin`, `drawEditor`, `drawn`, `refused`),
  undo and a file of boards among them (`DrawFileTests.swift`); TitleNamesTests, PortEdgesTests (channels of their own),
  ValidationChecksTests and MentionTextsTests (a folder, with rows, and a dispatch holding every kind of mention text, a crate that can't be mentioned,
  a scope a plugin declares; a row's mention by name, a slip, a scoped text refusing a row) hold each of those plugins over fixtures,
  through Draw's entry points (`draw`, `measure`, `kinds`) rather than the commands (Automation is out of their closure),
  every test registry that uses draw's points installing `DrawPlugin()`, and AutomationTests' DrawTextTests (a format over a media type of its own,
  `<Title>` kept as `<Title|ID>`) hold the point: each place a title is looked for in its order, ambiguity, the script's deletes, admission,
  a format's own refusal, nested JSON, an edge's and a style's attributes, a run twice and a dry run, `kinds`' words, the board a text never decides,
  and the file's names read only when asked; AutomationTests' DrawSizeTests hold a width alone (`size: 300x`) over a `Scroll`,
  whose height follows what it says at its width (new, beside tiles that keep their tool's height; restated with nothing else set, and again unchanged;
  a style's, whole; a title worked out from a size, refused as written); AutomationTests' DrawContainerTests hold a `size:` under a pen's placement's smallest
  refused, a style's too, one restated at its own size going through, and `kinds`' `smallest`;
  CompositionTests run `draw` through `canvas` as built (CommandLineTests, DrawContentsTests, DrawBoardsTests: subboards, undo and type notes,
  whose model a draw never asks; DrawMentionsTests: `@[Title]` of a note two boards down, of one drawn further on, one undo step,
  and a note mentioning a shape of every shipped kind as tall as its editor fits it, drawn and restated with a width alone),
  and SkillTests runs every example in the skill, each file's blocks in order on a fresh 1440 × 900 board (a `draw` block must succeed and push nothing aside;
  a `draw-error` block, as a dry run, fail with the reason on its first line, `// reason: <reason>`;
  a `query` or `query-error` block must answer or be refused as its first line's comment says, and change nothing, `reference/query.md`'s on the story file;
  `SKILL_DUMP=1` prints what each said), and holds the skill's tables of kinds (size, attributes, channels by side) to `canvas kinds`,
  and each kind's `smallest` to both pages' words, the language page's table of an edge's keys to `EdgeKey` and its "Measuring a script" to every member
  `canvas measure` answers.
  CompositionTests' MeasureTests hold `canvas measure` to a draw of the same script on a board of its own (every size: a note 300 wide with text, a type note,
  a subboard, a frame, a pill for three labels with the 280 clamp; each title; `above` to the drawn title row,
  which must be 27 for a titled note and 0 for an untitled one), to the source (every gap, the reference step, the frame inset and the defaults,
  each also seen in a draw: references 16 apart and 80 right of their start, content 40 in from a frame's corner; the least sizes),
  to reading no board (a title the file has is new, the file, revision and undo step as they were, placements against shapes that aren't there ignored,
  a style's size applied), to `draw`'s messages for what it can't read, and the whole answer as `canvas` prints it;
  AdornmentsTests' layout tests hold `AdornmentLayout.extent(of:in:)`.
  AutomationTests' DrawStandInTests hold edges through stand-ins over a `Relay` (a fixture stand-in that stands for what it cites,
  is made for an `Open` shape only and is placed by a tool; `relaysPlugin(tool:makes:needs:)` takes each away) and a `Harbor` of shapes on the root and on
  subboards two deep, with `TopologyPlugin()` in the list, since it owns the stand-in point: the decision and the board's claims, the stand-in's place and push,
  `via:` and every refusal, matching a run again and on one board, `delete edge` and `delete "X"` (the stand-ins they leave with no arrow, either way round,
  one another arrow or a loose one holds, one for several shapes kept, a locked one `read_only`, a shape deleted and drawn again with one stand-in),
  the result (no warning for an edge through one) and one undo; and, in suites of their own (`drawStandInPlaceTests`, `drawStandInClosedTests`,
  `drawStandInDrawnEndTests`, `drawStandInLockedTests`, and `drawStandInColumnTests` over a `Shoal`: relays beside a shape 16 apart,
  a tile placed beside it as they are left where it says while they yield as one, a column meeting a wall moving as one,
  a later run's joining the column on each side, a joined one pushed naming the relay it no longer sits against, one dragged off elsewhere passed over,
  a shape the run moves, or a frame carrying the column off, leaving it), an edge drawn through a stand-in found on the board the stand-in is on (a run again
  from either end's board, `<->`, `via:` over it refused, `delete edge`, a statement claiming another board `several_boards`,
  each board's arrows read once a run and none for a script without an edge between boards, and the same once the shape it stands for can't be stood for),
  an edge to a shape the script draws (`in`, a placement, `via:`, nothing else to say, one that can't be stood for asking the user),
  and a stand-in a read-only container refuses, whose hint names the sides; PortEdgesTests' `standInChannelTests` the channel and sides of an end that stands
  for a shape; AutomationTests' DrawShareTests (`share:` over the Harbor and a pen: one relay and several arrows, in one run and a later one,
  a relay a person put there, `share: "A"` in a run and on the board, a chain of hosts, the refusals (no relay for the end beside A, the host's edge below,
  an unknown host, an edge drawn straight, A in another container, which leave nothing and no step),
  containers (a frame's tiles share its relay and one outside doesn't), two hosts in one frame, a run again `unchanged` with the same flags,
  `delete edge` and `delete "X"` keeping a shared relay till the last, a relay the run deletes not shared, one undo and a dry run,
  and either end the far one) and DrawScriptTests' `share:` (true, a title, once, never false or blank);
  AutomationTests' `drawStandInSeatTests` (DrawStandInSeatTests.swift, over relays told where they sit, `relaysPlugin(seats: true)`:
  beside a start in a pen and one on the board, a dry run and a run again; a title its alone told nothing; one the run draws counting,
  one only a shape the run deletes has not; an edge's `in` seating it where it lands, at that size; `measure` seated from a start's path, a lone title's top,
  and neither for a lone-title end or an id's start) hold what a stand-in says; AutomationTests' `drawStandInPlacedTests` (DrawShareTests.swift:
  a relay at an exact offset in a pen and in it, shared by `share: "A"`, a dry run and a run again with the placement changed `unchanged`;
  `in` alone at the pen's top-left; pushed past a tile and said with a shape's advice; `share: true` with placements making one or sharing;
  a placement on an edge drawn straight refused and on one drawn through a relay already `unchanged`; `in` or a target on another board `several_boards`,
  `in` a pen the script draws `unsupported`) and DrawScriptTests' edge placements (any order among the attributes, a shape's refusals, `share: "A"` with one,
  `delete edge` with one, a syntax error); CompositionTests' DrawStandInsTests the shipped pieces through `canvas` as built (a reference for a note whose title
  another note has, as wide as its place from the root and saying it, and `measure` of the edge its size; a reference beside a note for a note two boards down,
  either way round, no warning, two in a column 16 apart and a later run's joining it, `via: reference`, a run again, `delete edge` and `delete` of the note,
  each taking the pill, a private shape refused, one undo; `share:` between three notes' edges to one public note,
  one reference and a query reading each as into it, the host not yet drawn refused, a run again unchanged with the same flags and the pill kept till the last
  arrow goes; a run again and `delete edge` finding the edge where its reference is, though they'd draw on the start's board,
  and a shape the script draws joined to a public note elsewhere).
- Types in draw: `is:` names the types a shape is by their titles (`is: "Person"`, several as JSON, `is: ["Person", "Employee card"]`), on a note, a subboard,
  a frame and an edge (only a note can be a type, with `schema:`), through Types' `TypeNamesPlugin` ([types](types.md));
  a quoted value for any list of text is a list of that one item (Draw's `KindVocabulary.value(of:)`);
  a type is not made private by `schema:` (`private: true` beside it says so).
  The skill says so (reference/types.md and reference/language.md); `canvas kinds` says `JSON [text] (<Title> of a type or shape)` after `is`.
  `relationship: true` marks a type as a relationship type and `endRule: {needed: true}` is an edge's rule for the end it is (both are added properties,
  so attributes with no engine code; `endRule` is joined with what the arrow holds member by member, `null` taking a member away,
  by `FieldValuesPlugin`'s writer); `fieldValues: {…}` is written as an object and joined with what the note, subboard, frame or arrow holds,
  member by member at every depth (a list replaced whole, `null` clearing the member it is written at, an object left empty pruned,
  and an object that sets nothing over a text or a list held leaving it, as the one writer's `FieldValues.setting` does:
  `{"address": {"unit": null}}` keeps an address held as text), by Types' `FieldValuesPlugin` through Draw's `drawValueWriter(for:describes:write:merge:)`
  (`DrawValueWriters`, one writer a property key, shapes and edges; a writer that says what text it takes, `describes`,
  is handed a quoted value as a string where it would otherwise be refused as JSON written as text (`KindVocabulary.textWriters`, read in `value(of:)`),
  and `canvas kinds` says `<describes> or <the property's type>`: the engineering kit's `columns:` and `values:` read lines, [engineering](engineering.md);
  a blank `describes` is refused; `merge` may take the registry too, for a join that goes by what other plugins say:
  Types' `schema:` writer keeps every directive held in a schema the script doesn't say, `registry.heldDirectives`, `$color`,
  `$autofill` and LanguageRules' `$rules`: the statement's value is written, as a text format is, then `merge`d with what the shape holds in `Drawing.complete`,
  or, for an edge, with the connection as the maker left it in `DrawCommit`, before `alreadyHas`, so a run again is `unchanged`;
  a join that comes to `null` over a shape that holds nothing is no change); without a writer a value replaces.
  `FieldValuesMerge.merged` is the pure merge.
  Text in `fieldValues`, at any depth, is mention text (the property's schema says so, `types.field-value`): the format has written each `@[Title]` as the
  mention of that shape before the writer joins the value, so it is found, refused and run again as one in `text:` is, and `canvas kinds` says
  `JSON {…} (@[Title] mentions)`; in an app with no plugin that writes mention text it is its characters.
  ValueMentionsShippedTests (CompositionTests) hold it on a note, a frame, a subboard and an arrow, and ApplyTests a node's key in a value.
  A wrong value of a note is in `warnings` too, against a type the board holds or the script draws ([types](types.md#checks)).
  Draw's `drawReports` (`DrawReports`, one plugin; `DrawShapeReport`: warnings, Queries' `ShapeProblem`s and `members`,
  the keys declared by `drawReports(members:)`, which go flat on the row beside its own, after an edge's attributes,
  and which the registry holds apart from the row's own keys and an edge's attributes) is asked of each shape and edge row once every statement of the run is in
  the transaction (and of each connection the run deletes, with the record as it was and gone from the transaction's shapes:
  `written` nil for a `delete edge` that names no identity key, `[:]` for the rest, and only its members and warnings used),
  with what its statement wrote for each property that has a value writer (`ShapeItem.written`: as written, before the join; nil for an `unchanged` row),
  and its problems go on the row (`DrawChange.problems`, encoded after `sharedWith`; `problems` is a reserved edge attribute name) and its warnings,
  prefixed with the statement's name, among the run's.
  FieldValuesPlugin reports through Types (`FieldChecks.drawn`): the row's `problems` from the check of the run,
  and a warning for each member of the written object no field names (every one of an object, in key order, none written `null`, none while a type is gone;
  \"emial\" isn't a field of Order, `of Order or Gift`, or of the row it sits under; a shape of no type has values of its own, and no warning).
  A row's `problems` say where by `FieldProblem.placeName` and `pointer` (a field's name and JSON Pointer,
  or `from` and `to` for an end of an arrow of a relationship type, or a relationship row's name;
  [relationships](relationships.md#the-check-on-an-arrow-checksrelationchecksswift-checksrelationwordsswift-fieldchecks)),
  the one mapping Validation's rule and the queries use too.
  A run says what an arrow's ends say, over the run's own graph (`RelationshipIndex.graph(in:)`, [relationships](relationships.md)): the types,
  the relationship type, the ends and the notes the script draws together are judged by each other, so a misfit a script draws is on its row (`problems`,
  `field` `from` or `to`) and an error among the warnings, and the row of an arrow or a relationship type has the members `is`, `endOf`,
  `fits` and `relates` (Types' one report, `RelationshipDrawReport`: [relationships](relationships.md#what-agents-are-told));
  `canvas draw` never picks a type for a plain arrow, and a `delete edge` that names no `is:` says when it took a typed arrow.
  A run lays a note out with the rows its own ends give it (above), so the types, the ends and the notes may be one script,
  and `canvas measure` of it says the sizes the run's rows do (CompositionTests' `drawOwnEndsTests`: every row's frame is the board's a moment later,
  a dry run says the same, `measure` alone and over a board that holds the types and their ends agrees, and a `via:` edge stays a sizing).
  `canvas measure` of a document asks Draw's `DrawLines` (`registrar.drawLines`, one plugin: Types' `FieldValuesPlugin`,
  `RelationshipLines`) which of the edges it laid out the app draws as the halves of one line through a node,
  a relationship type with one end on each side whose far ends are two shapes (read from the end records alone, `ArrowRole`),
  and answers them as `lines` ([drawings](drawings.md)); without one it says none.
  The skill's page for it is `reference/relationships.md`, one story that SkillTests run, with the language reference's table of an edge's
  keys held to `canvas kinds`.
  TypeNamesTests (`fieldValuesDrawTests`: the merge alone, through draw, a dry run, a row's problems, the unnamed members, a type restated in the same run,
  `@[Title]` stored as the text it is), AutomationTests' `drawValueWriterTests` (a fixture property and writer), `drawReportTests` (a fixture report),
  `drawListTests` and CompositionTests' `drawTypesTests` hold it, and CompositionTests' `TypedContainersShippedTests` draw `is:` and `fieldValues:` on a frame
  and a subboard.
- A note a run draws, changes or restates reports its relationship rows too: a Needed row left empty is a `needed` problem and a row that breaks Only one a
  `wrong` one (and the run's error warning), the row's name as `field` (`staff is needed`, `jobs has 2 notes, and should have at most 1`),
  judged against the ends and the arrows the run itself writes (`FieldChecks.noteProblems`, over the run's graph:
  [relationships](relationships.md#the-check-on-a-notes-rows-checksrelationchecksswift-fieldchecks)).
  `canvas draw` never takes an arrow away for Only one.
  The skill's relationships page has a section on it, SkillTests running its blocks.
- Constraints in draw ([constraints](constraints.md)): a type's `$constraints` is written by `schema:` as `$rules` is (kept by a schema that says none:
  Types' directive), and reaches the frames and subboards of the type; a frame's own list and the root's are unlisted, not drawn.
  A run that moves a shape the file already has into a place that refuses it fails `cannot_contain` in the place's words (`Backlog accepts only tasks.`,
  the core's admission through `move`: nothing is drawn, no step); a shape the run makes there, or restates into a place that no longer takes it,
  goes in as written (draw is never fitted) and is flagged by the rule once the standing queries answer, which the run's own check cannot know:
  a real run waits for the answers (above) and its warnings then say it, an `error` on the statement's line (`"Crash": Backlog accepts only tasks.`),
  and `canvas query ':invalid'` lists it; a dry run and `rehearse` say nothing of it, since nothing is committed for the answers to come after.
  A type's `$constraints` written by a run reaches what is already in its frames and subboards:
  `touched` names the members within reach of every place that reads through a holder the run wrote (`ConstraintIndex.membersReading(through:deeper:topology:)`:
  the places that keep the holder among their sources, and the containers `InheritedConstraints`' `readers` names, Types' being the instances of the type,
  since a place with no list yet is kept in no table), so the report says, once the answers land,
  what the new list brings to a breaker already in a frame of the type (no line: the run found nothing of it); a run that writes no holder asks nothing of this.
  The skill says so (reference/types.md, "What a frame accepts", with a block of each: a type with `$constraints` and a frame of it, a bug drawn there,
  a note moved in refused; reference/language.md's `cannot_contain` row, reference/query.md's `:invalid`);
  CompositionTests' `constraintsShippedTests` hold the draw (a type's list drawn, reaching its frame, a shape drawn there said,
  a type's list written reaching a breaker already there, a move refused) and SkillTests run its blocks.
