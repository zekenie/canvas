# Boards on disk

`BoardDocument` and `BoardCodec`: the file formats, changing what boards store, what's kept aside, the view memory, saving and autosave.

Related: [boards in a file](boards-in-a-file.md), [properties and schemas](properties-and-schemas.md), [undo](undo.md),
[subboards](subboards.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Boards on disk](../plugin-system.md#boards-on-disk),
[Changing what a board stores](../plugin-system.md#changing-what-a-board-stores).

## Architecture

- Boards are files, one per board, with the boards inside it (`docs/plugin-system.md`, "Boards on disk"): `BoardDocument` (CanvasUI, an `NSDocument`,
  autosaved in place) saves `editor.file`, every board of it, with `BoardCodec` (Canvas), and opens one with `replaceFile`;
  only a board's document writes its file, a new one too (`BoardDocument.newFile(at:)`, `canvas new`'s: a new, empty board saved there as Save As saves one,
  unedited, its type the app's, closed if the save fails); `openWindow()` opens a board in a window of its own, one of the app's documents,
  as File › Open does (File › New's, an earlier version's copy, `canvas new`'s).
  The app is AppKit-run: `InfiniteCanvasApp` sets `BoardDocument.configuration` (the shipped registry, the window's SwiftUI content) and installs `BoardMenus`;
  the Info.plist that `build.sh` writes exports the `.canvasboard` type (not `.board`: Freeform owns it), or in a worktree's build, a copy of the app,
  imports it ([build](build.md)).
  Order in the stack is each record's `stackingKey`.
  What a kind, an added property and a file property store is versioned by each one's append-only `static let migrations`
  ([Changing what is stored](#changing-what-is-stored), below).
  Shapes the app can't use (a kind not installed, newer, holding a member this build doesn't know, unreadable) are kept aside
  (`AnyShapeRecord.isOpaque`) and saved back as they were, each with its own version (`v`),
  since the envelope lists only the kinds the app writes; a horizontal that goes through every shape skips them.
  A kind the app no longer has (the schema card, retired for type notes) is such a shape: `Fixtures/files/frames.v5.json` holds one,
  read kept aside and written back as read but for that version moving onto the card (FramesShippedTests).
  A record's metadata is saved beside its props (`meta`), members no plugin knows included, and its added values in `added`, by key;
  those the app can't use (not declared, not opted into, newer, holding a member this build doesn't know, unreadable) in `kept`, with their versions,
  saved back as they were and listed in `LoadReport.keptValues` (the alert never offers to delete them).
  A board is written in the oldest format that holds it: 6 when the file holds a value of its own (File values, below),
  else 5 when a shape on any board is in a container (its `container`, beside its props, read only from 5;
  reading drops one not on the shape's own board or in a loop, `LoadReport.Repair.droppedContainer`, and keeps one that can't hold,
  kept aside or of a kind that holds nothing here, as written), else 4 with any board besides the root (`BoardCodec.encode(CanvasFile)`: `boards`,
  one flat map by owner id, never nested (Foundation's JSON reader stops at 512 levels), each `{ "shapes" : [...] }`, under the root's `versions`;
  read only from format 4), else 3 with added values (the envelope's `versions` has `kinds` and, when any, `added`), else 2 with metadata,
  else 1 (both with `schema`), so an older app refuses what it would save without.
  `LoadedBoard.file` is every board (`document` its root); reading walks the boards in tree order with one set of ids, so a repeated id is the first holder's,
  with the board it owns, and keeps the boards it can't show (`LoadReport.keptBoards`, `KeptBoard`: an owner kept aside, of a kind that owns none,
  inside such a board, unreachable, or an entry that isn't a board, kept verbatim in `CanvasFile.unreadableBoards`), writing them back;
  `KeptShape` and `KeptValue` name their `board`.
  A board started with something in it (File ▸ New from …: `BoardDocument.start(_ file: NewFile)`, [host slots](host-slots.md)) is written as
  from outside the file, so it isn't edited and has nothing to undo; until it has a file it is called `file.name`, the name its save offers.
  What `editor.fromOutside { }` writes into an open board marks no edit either: it is saved with the next edit, and worked out again otherwise.
  With `worthSaving: true` (`UndoEvent.cameFromOutside`: a calendar's reading, which may not be had again) a file that is on disk is saved for it,
  as an autosave, asking nobody (`.changeDiscardable`), and one with no file yet isn't edited by it.
  The camera on each board, the board left open, whether the sidebar, the details and the minimap show,
  and how wide the sidebar and the inspector were left are remembered per file (`BoardViewMemory`: `View`'s `board`, `boards`, `showsSidebar`,
  `sidebarWidth` and `inspectorWidth`, read with `decodeIfPresent`, so an older entry is the root's, shows the sidebar and has each pane as wide as it starts;
  saved for the boards the file can still show, `editor.boardCameras`: the one shown and those above it, then those shown most lately,
  up to `BoardViewMemory.boardLimit`, 50, by `editor.boardsLeft` and the last session's `recent`), never in the file;
  a file opens on the board left open if it can still show it, through `replaceFile(with:showing:)`, so it's no step back nor an edit,
  each board with its camera (`rememberedCameras`); the board shown's camera comes back before the window makes its canvas,
  so the zoom it opens at isn't shown as a change ([drawing](drawing.md)).
  A file with none remembered (one from somebody else, one a plugin started) opens with its root fitted into the window, as its other boards are the
  first time they are shown: `editor.fitOnArrival()`, which waits for the view's size, and fits again as the chrome comes to its place,
  at once and with no zoom shown (`editor.isArriving`), unless somebody has moved the view.
  It fits again as the view grows, too, where any other view kept only gives way: a window begins small, and a fit to that is far too far out.
  The view values plugins keep (`editor.viewValues`, the core's slot, [editor](editor.md): LineRows' folds) are saved in the same entry (`View.values`,
  `[String: Data]`, read with `decodeIfPresent`, so an older entry has none; nil when there are none) as the window closes,
  and handed back with `editor.restoreViewValues` before the window controller makes its canvas, as the camera is (CanvasUITests' `viewMemoryTests`,
  CompositionTests' BoardDocumentTests).
  A board document has no undo manager (`hasUndoManager = false`): it counts its changes by its history's events (`undoHistory.didChange`, host API:
  a step began, came to nothing, was undone or redone), at once, so undoing to what was saved reads unedited.
  Every save closes the open step (`breakStep`), so undo returns to exactly what was saved; a periodic autosave during a press,
  or while a key is held whose repeats are one step (`undoHistory.isKeyHolding`: an arrow key's nudges), gives way (`userCancelled`) and runs once it's let go.
  **A save is written off the main thread** (`canAsynchronouslyWrite`, true for every operation): `changeCountToken(for:)`,
  which NSDocument calls on the main thread some turns of the run loop after the save was asked for and which takes the count the save will mark saved,
  also closes the step and takes the file (`editor.file`, a value: O(1)) or, for an autosave that can wait, that it gives way (`begin(implicitlyCancellable:)`:
  `Saving.file` or `.gaveWay`, in a lock, `saving`; taking them in the one call is what keeps the count and the file the same moment,
  which taking the file when the save was asked for would not); NSDocument then calls `data(ofType:)` on another thread (`nonisolated`) with the main thread
  held until the writing thread has what it needs, and it takes the file out, lets the main thread go at once (`unblockUserInteraction()`) and only then encodes
  it (`BoardCodec.encode`, which reads nothing of the main actor) and hands the bytes back to be written, throwing `userCancelled` for the one that gave way.
  So a board of 100,000 shapes holds the main thread for a snapshot and NSDocument's turns (some ms) and not for the encoding (1.3 s for the generated board of
  100,000 shapes, 2.6 for fuller records); what is changed meanwhile is not in the file and leaves the board edited,
  and the first commit after the snapshot copies the tables it changes (the snapshot holds the old ones, as a query holds the file it took up).
  `data(ofType:)` asked on the main thread (a test, a caller that wants the board as it is, `snapshot(implicitlyCancellable:)`) encodes there,
  from the board as it is; on another thread with no save under way it takes the board from the main thread once that has been let go (a save always took its
  count first, so this is for a caller of its own).
  Debug builds say where the last file was encoded (`BoardDocument.lastEncodedOnMainThread`) and can hold the writing thread before it encodes
  (`beforeEncoding`, for a test that edits the board meanwhile).
  Its window is a `BoardWindow`, which answers Edit › Undo and Redo: the text's own while text has the keyboard (its `textUndo`,
  the only undo manager text views see, or a field's; forgotten when the text loses the keyboard; after each, the text says it changed,
  so a note or a field's binding writes it), else the board's `.undo`/`.redo`, named ("Undo Move"); it seals a run of panel writes on a click,
  a key on a control, or the keyboard moving, and every board's window seals on a click in a window that isn't a board's (the color panel),
  but not in a board's child window (the `@` picker beside a panel's text, whose pick is part of the typing).
- File values ([properties and schemas](properties-and-schemas.md), File values) are saved in the envelope's `values`, by key,
  each `{ "v" : its version, "value" : … }`, which makes the file format 6, the newest (`BoardCodec.format`):
  a board is written in the oldest format that holds it, so 6 only when the file holds a value (one that differs from its default), else 5, 4, 3,
  2 or 1 as before, byte for byte; read only from 6 (an older format's `values` isn't read).
  A value of an older version goes through its property's migrations (`FileProperty.migrations`, as an added property's)
  and is saved at today's; one that reads as its default, or is written null, is none.
  What the app can't use (no installed plugin declares the key, a newer version, a member this build doesn't know, a value that doesn't read or migrate,
  an entry that isn't a value with its version) is kept as its whole entry was (`CanvasFile.keptFileValues`), reads as the default, takes no write,
  is written back as read, and is listed in `LoadReport.keptFileValues` (`KeptFileValue`: `notDeclared`, `newerVersion`, `unknownMembers`, `unreadable`),
  which the window's alert says in a line of its own and never offers to delete; `values` that isn't an object, or an entry to keep that JSON can't hold,
  refuses the file, as `boards` does.
  An entry is read straight into its type, and as JSON only where its value is migrated or kept (`BoardCodec.readFileValue`):
  what a drawing made can be half a file, and read both ways it was half the time to open one (`Budget.recordOpen` holds it).
  `BoardDocument` carries them with no code of its own: it saves `editor.file` and opens and reverts with `replaceFile`.
  CanvasTests' `fileValueCodecTests` hold the written form, the round trip, a file with none, what's kept and the migrations;
  CompositionTests' BoardDocumentTests a real document's save, open and revert, with CanvasTesting's `LetterheadPlugin` after the shipped list,
  and SavingTests (`savingTests`) the save off the main thread: the file written is what the codec writes, encoded off the main thread;
  the main run loop turning, and the board edited, while the writing thread is held before it encodes (the file is the board as the save took it,
  the board still edited, and saved again it is whole); an autosave that can wait giving way to a press through NSDocument's own flow
  (`autosave(withImplicitCancellability:)`: nothing written, scheduled again once the press ends) and writing in place when nothing waits;
  and the bytes asked for on another thread with no save under way.
  BenchmarkTests' `Budget.saveMain` holds the main thread's time of a save (a snapshot, not an encoding:
  1.4 ms against 1.3 s at 100,000 shapes of the generated board) beside what encoding it on the main thread costs.
- A shape's stored box is the shape with no layout input: a kind laid out larger or smaller than it stores (`LaidOutBox`, [editor](editor.md);
  a note with rows) never writes the laid-out size, so the codec, the migrations and the fixtures see the box as it was, a preview draws it as stored,
  and a shape whose rows go is the size it was.
  Nothing is stored for rows.
  A note's `givenHeight` is the height it was given (a resize, draw's `size:`), the least it is: one saved before notes resized reads none,
  so it's never shorter than a new one, as it was ([editing](editing.md)).
- A field once named a note (a pointer: a mention token in a string of `fieldValues`, its type's schema a string of media type `text/x-canvas-link`):
  no field does now, and nothing was migrated.
  A schema that held the media type reads as a text field, and the token is a mention in its text, as any text of a value may hold one
  ([types](types.md#mentions-in-a-value)): a pill in the row, an edge, and no check that calls it wrong (TypesShippedTests opens such a board).
- A mention in a value is stored in the value's own string, in mention text's form (`@[label](shape:UUID)`), so values grew mentions with no migration and
  no fixture edited; a string typed before that has `@name` in it is those characters still.

## Changing what is stored

- **The rule.** Add freely: a kind, a property, a member with a default at any depth, an enum case take no step and no fixture.
  Rename, remove, or change the type, default or meaning of a member boards already hold, and one step goes last in the type's `static let migrations`
  (`Migration`, one type for kinds, added properties and file properties; the count is the version a board records).
  The guide has the steps and how to name a member:
  [Changing what a board stores](../plugin-system.md#changing-what-a-board-stores).
- **Called something else**: a kind, an added property or a file property says what boards may still call it, beside its name (`formerly`, none by default),
  for good and with no step.
  The registry keeps each former name (`formerKinds`, `formerProperties`, `formerFileProperties`) and refuses one that something is called now.
  The codec reads each under what it's called now (`BoardCodec.current(_:)`), its version the one the board gives the old name,
  and saves it so; a shape kept aside is written back under the name it had.
  Where a board holds a value under both names, today's is it, and the other is kept.
  A drawing's record and a query kept as text (a constraint's, a formula's) may say either (`QueryVocabulary.called(_:)`);
  `canvas draw` takes today's alone.
- **The test says which.** CompositionTests' `persistenceTests` run `expectStoredSchemas` (CanvasTesting) over everything the shipped plugins store:
  an addition passes, the rest fails and prints the line to add (`StoredCheck.message`).
- **The records.** `Tests/CompositionTests/Fixtures/schemas/{kinds,added,file}/<name>.v<N>.json` are a type at a version: `schema` (`StoredSchema.plain`:
  less descriptions and bounds, so a better description changes none), `examples` (what that version's code writes: shapes `StoredSchema.examples` makes
  of the schema, so that every member, choice and form is in one, read and written back), `steps` (the names)
  and, for one called something else, `formerly`: of several names, main's record is the one under the last.
  The test writes them (`RecordFolder.keep`), an addition too, and they go in with the change;
  nobody edits one, and a conflict is settled by taking either side and running it again.
  A type no example can be made for (a hand-written schema that can't say what its text takes) fails until its schema has `examples`.
  Every type is held to its own record too, a new one as it's made, so a hand-written schema that isn't true of its type fails at once.
- **Held to main** (`LandedRecords`): the baseline is the record at the merge base with `main`, or `origin/main` where that is ahead or the only one,
  as git has it, never the checkout's, so a member or a step that never landed changes freely, and editing a record hides nothing.
  Where main has changed a type since the branch left, and the branch has too, it asks for a rebase; with no main it fails, saying how to fetch one.
- **What it asks** (`StoredCheck.verdict(against:)`): main's examples go through the new steps and today's code, and all they hold comes back;
  a member left out, as a board leaves every one at its default, still means what it meant: a default that changed, or that is inside one that did,
  or that a step hands over to a property with another, and an optional made plain or required, each ask for a `.fill` (`staysOut`);
  only `.remove`, `.rename` and `.handOver` take anything away (a closure's result may not lack what it was given);
  text keeps its meaning (a changed `contentMediaType`, as plain text that may now hold mentions: a `.change` that escapes);
  main's steps come first by name (one that hands a member over is named for the property too, by what it was called, `isStep`),
  and a new one names something stored and writes over nothing that's saved.
  A new step that changes none of the examples is refused where it's a whole-value one (an addition takes no step),
  and said, as the record is written, where it's a `.change` (a saved value may need it: one outside a bound that narrowed).
  Every older record comes through too (`verdict(onOlder:)`).
- **What it can't see**: a new meaning under the same name and type, a bound (`plain` leaves them out),
  and an added or a file property's `defaultValue`, which no step reaches either, since a shape or a file that holds none has nothing to step.
  The guide says what to do for each.
- **A whole kind or property gone**: the test fails, since what boards hold of it would be hidden, and says both ways out:
  the `formerly` to write where it's called something else now (then main's record under the old name is what it's held to, and stays),
  or its records to delete where it's meant to go, with no step.
  One that never landed needs nothing: its records go by themselves (`RecordFolder.remove`).
- **Why an addition is safe**: reading notes what it doesn't know and never reads past it (`UnreadNotes`, carried by a board's decoder alone,
  so JSON a person types or a script draws is read as it is).
  A property list notes a member it hasn't, at any depth; a type coded by hand says so (`decoder.noteUnknownMembers(besides:)`, `noteUnread`, `noteUnreadItem`),
  and `StoredCheck.readsPast` fails for one that doesn't, by putting a member nobody knows in every object and a word nobody knows in every choice.
  It's noted and not thrown, since a list that skips what it can't read would swallow an error.
  The shape, or the one added or file value, is then kept aside whole (`unknownMembers`, in each `Reason` of `LoadReport`),
  and the window's alert counts it as from a newer version and names the member.
  A property list leaves a member at its default out of a board (`leavesOutDefaults`; not a `required()` one, nor one whose type isn't `Equatable`),
  so a build without a new one hides only the shapes that use it; a type coded by hand does so in its `encode(to:)`, or every shape is hidden there.
  (A step, or a new name, hides every shape of the kind. One that was `required()` and isn't now hides those at its default, which the test says.)
  What's left out is whatever equals the default, so a type's `==` must miss nothing it saves:
  PersistenceTests saves and reads every member, choice and form that ships, and compares them as JSON.
- **The fixtures** in `Fixtures/kinds`, `added` and `file` are shapes and values older builds saved, with forms the records don't have
  (a real mention, an escaped one): `expectFixtures` reads each with nothing left over, and today's version's comes back with all it holds.
  A new one is never needed: a test that goes over every shipped kind takes its shapes from `exampleShapes(of:in:)` (CanvasTesting).
- **`test.sh`** counts the records for CompositionTests alone, and a run that wrote one hasn't passed as it was: the next runs it again.
- **A copy of a shape's properties kept beside it** (a drawing's record: [drawings](drawings.md)) says the versions it's at, and is read
  as a board of that build is (`BoardCodec.decodeRecord(properties:kind:version:added:)`) before it's compared with the shape.
