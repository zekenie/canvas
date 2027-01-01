# Testing

Writing tests: the headless harness, views in unshown windows, key walks, and the board documents a test must close.
Each subsystem's own test guidance is in the Testing section of its topic file (listed at the end).

Related: [build](build.md), [drawing](drawing.md), [editing](editing.md), [undo](undo.md),
[keyboard navigation](keyboard-navigation.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Testing plugins](../plugin-system.md#testing-plugins).

## Running the tests

- `./test.sh` builds every module but the app (debug, `-D DEBUG`) and runs the test executables, as many at once as there are cores (`TEST_JOBS=N`),
  the longest first, and prints each one's output whole, in order.
  One that took long runs as several processes, each a share of its suites (TestKit's `TEST_SHARD`).
- One that passed isn't run again while it and what it reads are as they were then; they're named at the end, and `TEST_ALL=1` runs them.
  The script's header lists what it reads.
- `TEST_UI_MENUS=1` adds the tests that open real (on-screen) menus, and runs the executables one at a time.
- Run by hand, a test executable takes `TEST_TIMES=1`: each test's seconds, on standard error.
- A time budget in a test measures the test thread's CPU time (TestKit's `threadCPUTime`), never the wall clock, which counts whatever else the machine runs.
  That time is about half again as long with every core busy, so test.sh runs the tests that measure it after the rest,
  as many at once as half the machine's performance cores.

## Verifying UI changes

- Screen capture isn't permitted here.
  Benchmarks and most tests draw into bitmaps, while the app's `CanvasView.draw` records a display list (AppKit's context isn't a bitmap:
  its `bitsPerComponent` is 0) that Core Animation renders on the GPU while the window is on screen and the display awake (headless, or with the display asleep,
  it replays it on the CPU), so what a drawing change costs on screen is seen only in the app on screen,
  and a clip of many rects is the known trap (the dot grid's, some 400 ms a frame, is why it clips only into a bitmap).
- A view as large as a window (500 points square) paints at a tenth of a pixel a point in a test
  (`paintWindowsCoarsely`, TestKit, at `CALayer.contentsScale`'s setter).
  Each turn of the run loop replays what changed on the CPU, a whole window at two pixels a point, and that was most of what a test with a window took.
  So the canvas's own layer shows nothing in a test: look at what it draws with `renderBitmap`, whose bitmap has a scale of its own;
  `cacheDisplay` takes SwiftUI's drawing from its layers, and the small ones are as they were.
  The views draw as often as they would, and `backingScaleFactor` is the screen's.
  The benchmarks paint in full, as they measure it (`paintsCoarsely: false`, `runTests`).
- Drive a headless editor with `EditorHarness` (CanvasTesting), with `KeyboardPlugin()` and `SelectionPlugin()` first in its plugins when the test presses,
  drags or selects as a user does (without Selection the default tool is Hand, and without Keyboard no key does anything).
  `EditorHarness(plugins:file:)` starts on a file of boards (with `PocketsPlugin()` for a kind that owns them),
  and `h.enter(owner)` shows the board a shape owns; `openingPockets()` (in SelectionTests,
  TableOfContentsTests and CompositionTests) makes pockets open onto their boards (`registrar.opens(Pocket.self, …)`).
  `h.key("v")` presses a key on the canvas (with what `h.hold` holds); CanvasTesting's fixture tools have no keys, so pick them with `h.editor.setTool`.
  One clock drives event timestamps and the `ManualScheduler`, so pointer speed, the arrow timers and the hand tool's slide (inertia) behave.
  Check drawing with `renderBitmap`, `pixel` and `changedPixels`; two bitmaps are compared with `largestDifference`, `differingPixelPositions`,
  `lineTops` and `changedPixels` (Rendering.swift), which read the bytes and pass a row the two share byte for byte with one `memcmp` (a picture is mostly
  paper, and a debug build has no optimizer for a call a pixel), held to `getPixel` by CanvasTests' "Bitmap comparisons";
  a test that walks the bytes of a picture itself does the same (plain `while` loops, rows alike skipped).
- A shape laid out larger or smaller than it stores (`LaidOutBox`) is tested without Types or StickyNotes:
  CanvasTesting's `StretchesPlugin(log:shrinking:)` registers `Stretch`, a box laid out by the `Gauge` it names (no smaller than it stores,
  unless the plugin is made `shrinking`, which lays it out at exactly the gauge's size) (a layout input it provides, `Stretches.room`),
  a service that announces a gauge's change, and a `StretchLog` of every size and provider call asked (apart from `FixturesPlugin`,
  so the registry reports tests pin don't change).
  KindSchemaTests and ValidationTests have a `Gauge` kind of their own: CanvasTests refer to the fixture's as `StretchGauge`.
- A kit ([kits](kits.md)) is tested with CanvasTesting's `Workshop` and `Studio` kits and `WorkshopPlugin` (planks with a tool, Edit ▸ Carve, in a kit or none):
  each module's tests join a kit with fixture plugins of their own, never a shipped kit, which its own tests (EngineeringTests) and CompositionTests hold.
- A card (`editor.showCard`, [editor](editor.md)) is tested with CanvasTesting's `CardProbe` (an `NSView` that is flipped, takes the keyboard,
  logs the keys it takes, wants a settable size cut to the room it is asked about, and logs those rooms) and
  `probeCard(_:about:anchor:stepName:probe:closings:)`, whose `ClosingLog` holds the reasons it closed with.
  CanvasTests' `CardTests` run it headless over a counting `CanvasEditorDelegate`; CanvasUITests' `CardViewTests` put a `CanvasView` in an unshown window and
  call `pressBeganInWindow` (the press monitor's body; `NSApp.sendEvent` runs the monitor itself), `canvas.cardFrame` and `canvas.hitTest`.
- The gallery (CompositionTests' `GalleryKit.swift`, the harness, and `GalleryTypesLook.swift`, the states of the types cut:
  `galleryTests`) renders states of the app's look offscreen, light and dark, as PNGs named for the plan's board panel each answers
  (`Flow2-p1-list-types-dark.png`) with an `index.txt`, and a menu as its `outline` in a `.txt`: `GALLERY_DIR=/some/dir TEST_FILTER=Gallery ./test.sh`.
  A tool for design review, not the tests: with `GALLERY_DIR` unset it is one quick test (a state in both appearances, not blank, the two differing,
  no file named twice).
  It draws the canvas with `cacheDisplay` (editing view and all) at 2x and lays an open caret list's visible rows over it under the caret (its blur isn't drawn
  offscreen); the model is scripted and answers a type's highlights only, the pasteboard is private, a type's id (so its color) is fixed.
  A new state is a `GalleryState` in the list; other tracks add their own beside it.
  A type's rows are `GalleryRows.swift` (`rowStates`; `rows-read-failed`, `-no-key`, `-too-long` and `-failed-zoomed-out` are a failed read said at the foot of
  a type's rows), a note that is one's `GalleryValues.swift` (`valueStates`: its values, the row typed in, a choice focused and its menu,
  the marks' look alone through `rowBook.checks`, a value found, zoomed out and many), the types sitting far off the stage so a note is alone in view.
  The panel's (`GalleryPanel.swift`, `panelStates`) hang the Types tab over the same fixtures.
  `GalleryCards.swift` (`cardStates`) holds the card's: board 5's Order from `FieldFixtures`, each card opened by a click on its real row (`click`:
  the stage's press and release on the row's value or the fold's words, which begins the note's editing there and asks for the card on the next turn;
  on a type's note and a locked note it opens at once), so it hangs from the row and the row is outlined, and a wrong cell is red from the real check;
  each kind's card, the fold (`+12 more`, `from Person`), a type's note, a locked note, a type deleted under an open card,
  the note low in the window and at the right edge, two zooms, a wide table, forty lines and a fold scrolled.
  `GalleryChecks.swift` (`checkStates`) draws needed and wrong from the real check, ring and all, never `rowBook.checks`: `Flow5-p6-needed-and-wrong`,
  `Flow5-p2-gift-note-needed`, `Flow3-p3-wrong-value`, and the states no board draws (an empty Order, the caret in a wrong value, a fold marked red,
  a note of a gone type and the type that refers to it, a rule across fields).
  A state that shows a wrong value stages a type the value is wrong for (`FieldFixtures.person`, whose email has the format; `personThree`'s is plain text),
  and the caret's state begins the note's editing in the row itself, since the render draws no value under the row's field.
  `GalleryConnections.swift` (`connectionStates`) is the Connections tab of a shape's panel ([neighbors](neighbors.md)):
  `GalleryStage.connectionsPicture(of:size:prepare:)` hangs the tab and draws it once its lists have landed (a note that points, is pointed at,
  mentions and is mentioned, inside a frame on a subboard's board; the subboard; an arrow; a type with its instances; two lists folded; notes with no titles;
  none; a list of thirty, and it searched).
  `GalleryColors.swift` (`colorStates`) is Colors' ([colors](colors.md)): the ten built-in colors on notes, frames, subboards and arrows in both appearances,
  a value and a file's own color, the Style tab's Color row and its grid (`panelPicture(of:tab:size:)`), `/color`'s list with its dots,
  and a type's note in its color.
  `GalleryClasses.swift` (`classStates`, the `Class1-` to `Class5-` files) is the engineering kit's class ([engineering](engineering.md)):
  ⌘L's list naming one that isn't there, with nothing typed and with words, what it makes and where that lands,
  a drag let go on empty board with its list under the arrow, a whole request, and one request followed from its endpoint among the others its classes serve.
  `GalleryMachines.swift` (`machineStates`, the `Machine1-` to `Machine6-` files) is its states: a life with its start, moves and ends,
  one made from a table's column, ⌘L naming the next, one typed in, changes marked, and zoomed out.
  `GalleryReferencePills.swift` (`referencePillStates`, the `Pill-` files) is References' ([references](references.md)):
  the codebase board's pills drawn by edges (`Pill-1-codebase`), Shop's Checkout board with a pill picked as the list picks and a dynamic one
  (`Pill-2-checkout`), every state of a pill (`Pill-3-states`: place, color, not public, deleted, empty, dynamic), the codebase at 30% (`Pill-4-zoomed-out`),
  the inspector's Reference tab (`Pill-5-panel`), the picker (`Pill-6-picker`), twelve pills beside one card (`Pill-7-dense`),
  one note moved one to seven levels deep across Shop, Policies and Disputes (`Pill-8-long-places`: the fold) and a pill for each built-in color on a note,
  a subboard and a frame (`Pill-9-colors`).
  `GalleryReferenceMirrors.swift` (`referenceMirrorStates`, the `Mirror-` files) is the mirror's: a pill expanded under Checkout's Confirm (`Mirror-1-note`),
  a mirror of every kind (`Mirror-2-kinds`), typing through one (`Mirror-3-typing`), one selected (`Mirror-4-selected`),
  its original deleted (`Mirror-5-deleted`), every kind at 30% (`Mirror-6-zoomed-out`), the menus' outline (`Mirror-7-menu`) and the inspector of a typed note's
  mirror (`Mirror-8-panel`).
  `GallerySlashBar.swift` (`slashBarStates`) is the command bar's, one state for each wireframe of its plan (`Bar1-press-slash` to `Bar7-zoomed-out`:
  the list under the bar, `/color`'s chips and the note after, a mixed selection counted, a frame's list and a locked note's, `/move-to @roa`'s list of places,
  a note's own `/`, the bar over a selection at the window's bottom and among skeletons; and `Name1-in-a-note`, `Name2-in-the-bar`,
  a thing's name typed after the `/`: `/idea` listing what the commands can do with a type and a frame of that name),
  the list drawn under the bar's `/` or `@` (`GalleryStage.openBar(on:typing:)`, `pictureWithBarList(_:under:)`).
  `GalleryArrowHeads.swift` (`arrowHeadStates`, the `Head-` files, one a zoom) is arrows that come down onto notes and onto expanded references,
  cards far apart and close together ([arrows](arrows.md)); `arrowHeadsShippedTests` hold the same board.
  The list's rows are drawn under the plain appearance, not the list window's vibrant one, which draws a translucent line (a separator) as a blend and so dark.
  `GalleryConstraints.swift` (`constraintStates`, files `Cons-*` and `Cons-minute-*`, the first minute of constraints:
  [constraints](constraints.md)) is Constraints' and `GalleryConstraintsBoard.swift` (`constraintBoardStates`,
  `Cons-board-*` and `Cons-minute-root-*`) its board funnel's, which draws the host's overlays over the canvas's picture (`GalleryStage.pictureWithOverlays`:
  the real views, hosted in an unshown window and drawn with `cacheDisplay`, laid over the canvas as a window lays them).
  `GalleryLanguageRules.swift` (`languageRuleStates`) is Language rules' ([language rules](language-rules.md)):
  the plan's listings board drawn with `canvas draw` and checked with the stage's scripted decision model answering by listing,
  then a type's Rules tab with its counts (`Rules1-type-tab`), a flagged listing's Issues tab with its line,
  its rules read together and Shown (`Rules2-flagged-issues`), an ignored rule (`Rules3-ignored`), an unsure one (`Rules4-unsure`),
  no key (`Rules5-no-key`) and the board's rings (`Rules6-board`); then the first minute of a rule's chips,
  the model answering a chip's words by the bound line its request carries (`translating`): a type with no rules (`Rules7-empty-tab`),
  `@` typed in a new rule with its list under the caret (`rulesPanel(of:size:typing:)`, `Rules8-at-list`), a chip's line with its query,
  sample and finds (`Rules9-chip-line`), interpreting (`Rules10-interpreting`), no Anthropic key (`Rules11-no-key`),
  a chip never asked (`Rules12-never-asked`) and the type's Rules chip on the board (`Rules13-type-chip`).
  Then a rule's walk (the first rule's, begun at its first stop, a second listing flagged):
  the band over the Corolla's Issues tab with "Rule 1" beside Listing's chip and ‹ 1 of 2 › Done (`Walk1-band`),
  and after an Ignore on the stop the number kept and dimmed (`Walk2-ignored`); then the list over a walk across two boards (`Walk3-list`:
  the root's head and its rows, the first stop's dimmed and reading ignored, the others ending in the listing's make, Texas's head folded,
  the current stop's warning line and Rules under them).
- The tests of what ships (CompositionTests, BenchmarkTests) get the product's plugins from ShippedTesting's `ShippedPlugins` (`plugins`, `registry`,
  `makeEditor`, each taking `pasteboard:`, `model:`, `decisionModel:` and `embeddingModel:` (`plugins` and `registry` also `reach:`),
  a `ScriptedDecisionModel` and a hashing `ScriptedEmbeddingModel` unless the test passes one; the pasteboard is the test's own unless it passes one,
  `ShippedPlugins.pasteboard`, released as the test ends through TestKit's `afterThisTest`; the hover's reach settings, `ShippedPlugins.reach`,
  are a new one on every access: the pulse on whatever the system's Reduce Motion says, so no test of the shipped list reads the system's setting;
  a test that builds `NeighborsPlugin` by hand, or the list through `ShippedList.plugins(supplying:)`,
  passes `NeighborsPlugin(reach: ReachSettings(reducesMotion: { false }))` too, which is why `NeighborsPlugin()` alone reads the app's;
  FormulaFaces is given the same, `FormulaFacesPlugin(reducesMotion: { false })`; and it is 12 December 2026 for every formula that reads `today`,
  `ShippedPlugins.today`, so a test comes out the same on any day): the list the app is made of, each plugin made by its name,
  with a clipboard and the models of the test's own ([build](build.md), What ships).
  `makeEditor` starts on ShippedTesting's `SampleBoard` unless it's handed a document: six notes in two rows,
  three of them linked by arrows (`SampleBoard.texts`, `document(texts:)`), where the proof of concept's welcome board had its notes,
  so the parity tests draw that board with the POC's texts.
  The app has no board of its own to start on: launched with nothing to open, it opens an empty one.
  Their lines in `Package.swift` end `+ shipped`, so they import whichever shipped modules they call.
- The tests of the skills' tools (canvas-digest, canvas-ingest) are in two executables, by whether they start the app.
  CompositionTests' DigestTests, IngestTests and IngestExampleTests draw into it (a `CommandServer` of the test's own, `canvas` as built).
  SkillToolsTests never starts it, so it links no plugin and an edit to one doesn't rerun it:
  the canvas-digest tool's unit tests under jsc (`DigestToolTests.swift`) and the canvas-ingest tests of the driver's arguments and refusals, the lens runner,
  the scanners and lenskit's readers (`IngestTests.swift`, `IngestHelpers.swift` and the Python scripts in `Scripts/`; [digest](digest.md),
  [ingest](ingest.md)).
  SkillToolsTests holds the history skill's condenser too (`HistoryTests.swift`: a session's transcript the test writes into a home folder of its own,
  so it reads none of this machine's sessions; [history](../../.claude/skills/history/SKILL.md)), and what says the modules' roles beside `Package.swift`
  (`RolesTests.swift`: the guide's table, the map in `CLAUDE.md` and the lens this repository is drawn by; [build](build.md)).
  What both use (the skills' folders, scratch git repositories, `ingest`, `lensRunner`, `namingReport`,
  the scans `tinyModel` and `awkwardModel`) is SkillTesting's (`Tests/SkillTesting`, test support that imports no plugin).
  The audit takes a quoted word that is a plugin's id for a use of that plugin, and these tests depend on none,
  so its id check doesn't read SkillToolsTests or SkillTesting (`FORMAT_TESTS`, [build](build.md)):
  a word of the digest or scan formats that is one (a node's kind `sticky-note` or `subboard`, a declaration's visibility `public`,
  a node's `title` and `fieldValues`) is written as the formats write it.
- For focus, key routing and the editing view, put a `CanvasView` in an unshown `NSWindow` and send it synthesized `NSEvent`s (see CompositionTests).
  What animates there runs on the display's clock, which stops while the screen is locked or asleep, so a test that waits on an animation hangs then:
  DetailPanelTests turn scroll animation off (`NSScrollAnimationEnabled` in the argument domain, in its `main.swift`),
  so a table's own Page Down scrolls at once.
  `window.mouse(…)` makes a mouse event, `event.asButton(3)` makes it another button's (2 is the middle one, 3 and 4 a mouse's Back and Forward),
  and `NSEvent.swipe(.left)` is a swipe between pages; Back, Forward and swipes are a `BoardWindow`'s own, so hand them to `window.sendEvent`.
- A control SwiftUI draws (a checkbox, a pop-up, a bordered button) has no `NSButton` behind it since macOS 27.3, only a view for its focus ring,
  so a test finds it by what VoiceOver hears: `view.controls(.checkBox)`, `.popUpButton` or `.button` (CanvasTesting's `DrawnControl`), top to bottom,
  each with its label, title, state, frame and whether it's enabled; `press()` presses it, and `menu()` is the real menu a press on a pop-up opens,
  caught before it shows, to read and to choose from (`NSMenu.choose`).
  The controls that are still AppKit's (a borderless button, a stepper, a text field) are found by class, `descendants(NSStepper.self)`.
- `NSApplication` exists before the first test of every executable (`runTests` makes TestKit's `TestApplication`), as it does in the app,
  so a test that fires an action or an event through `NSApp` (a menu item's, `NSApp.sendEvent`) works alone and in any shard,
  not only when an earlier test of the process happened to make it.
- Each test runs in an autorelease pool of its own (TestKit's `runAsTest`, which `runTests` runs each test with), as the app handles each event in one,
  so what a test lets go is gone as it ends: its windows, their views and what those scheduled (a panel's keyboard handed back a turn later,
  `reclaimSoon`) never act in a later test.
  A closure a test hands a view (a panel's `onExit`) captures the test's own objects weakly, since the view may call it a turn after the test let them go;
  and a window a test closes is `isReleasedWhenClosed = false`, which ARC needs, else it's released once too often when the pool drains.
  DetailPanelTests' "a panel let go by its test goes with it" holds the pool.
- A test closes the `BoardDocument`s it edits (`defer { board.close() }`).
  AppKit autosaves an edited document 15 s after its last change (or after the last event sent through `NSApp`, if later), in whatever test is running then,
  and a test's board has no file type, so one given a `fileURL` throws "inTypeName is nil" and ends the run,
  only when the run is slow enough to get there (under load).
  After each test (`runTests(_:afterEach:)`), CompositionTests' `closeBoardsLeftOpen` fails one that left a board open with changes,
  and closes every board it left open (`BoardDocument.unclosed`, debug builds).

## Key walks

The one harness every surface's keyboard test goes through (P11 of [keyboard navigation](keyboard-navigation.md)), in CanvasTesting (`Keys.swift`,
`Focus.swift`, `AccessibilityProbe.swift`, `KeyWalk.swift`), with the shipped readers in ShippedTesting (`ShippedFocus.swift`).
CanvasTesting imports no plugin and not CanvasUI: a rig hands the walk its canvas view, its editor and closures.

- **Keys.**
  `Key` is a US keyboard's key: its key code (never 0 but for A), what it types alone and with ⇧ and ⌥,
  and the flags its events always carry (an arrow `.numericPad` and `.function`, Forward Delete, Home, the Page keys, F6 and Menu `.function`,
  the keypad's Enter `.numericPad`).
  `Chord` is a key and what is held: `.tab`, `.backTab` (the back-tab character, ⇧, code 48), `.optionTab`, `.up`, `.return`, `.commandReturn`, `Chord("v")`,
  `Chord("V")` and `Chord("!")` (⇧ added), `Chord(Key.down, .option)`; its event's characters are the layout's (⌃Q types "\u{11}", ⌥Q "œ"),
  and `Chord.inert` is the keys a stop that takes no text has no use for.
  `KeyDriver(window, menu:)` sends one as NSApplication routes a key-down, which an unshown window (never key) doesn't get from `NSApp.sendEvent`:
  `window.performKeyEquivalent` (a button's Return, the canvas's ⌘ keys), then the menu bar when one is given, then `window.sendEvent` to the first responder;
  `send` says where it went (`Delivery`: `.keyEquivalent`, `.menu(item)`, the item from `NSMenu.didSendActionNotification`, `.responder(first responder)`,
  or `.unhandled`, when the key-down, the text it types or the command it binds to reached the end of the responder chain, where AppKit beeps:
  the driver puts a responder after the chain's last for each key and takes it off after).
  `send(_:repeating:)` sets `isARepeat`, `hold(_:repeats:)` presses, repeats and lets go.
  `NSWindow.press`, `pressReturn`, `pressEscape`, `pressDelete`, `pressCommandPeriod` and `type` go through it with their old signatures (`press(_ chord:menu:)`
  beside them), and `keyEvent`'s code 0 is the key the US layout types the characters with.
  `EditorHarness.key(_ chord:)` builds the stroke a real canvas makes of the chord (`Chord.stroke`, the number row's digit included);
  CanvasUITests' KeyDriverTests hold the two the same for every key and modifier the plan uses,
  and `h.key(characters)` with `hold` too where no digit is involved.
- **Focus.**
  `Focus` is where the keyboard is: `surface`, `element`, `id` ("surface/element", or the surface alone), the accessibility `role`, `label` and `value`,
  `isMarked`, `acceptsText`, and `frame` (the part of it in view, in window coordinates).
  A `FocusReader` says it for what it knows (`.custom("note") { window in … }`, `Focus.of(window, surface:element:)` for the first responder named as the reader
  names it); the walk asks its readers in order, then the AppKit reader, which reads the first responder (a field for its editor):
  its element is its accessibility identifier, else its label, else its class; it is marked by a caret (an editable text view with the keyboard) or by
  `focusRingType` not `.none`; role and label come from the element accessibility says is focused when that is the control's own (a field's cell),
  since an `NSTextField` view's own role is unknown.
  `.canvas(view, selection:part:frame:)` is the canvas, which keeps the first responder while the selection or a shape's part has the keyboard:
  the selection's names ("A+B"), "/part" after them, marked while either is there.
  ShippedTesting's `.canvas(view, editor:names:part:)` names the selection by `names`, else title,
  and frames it in the `unobscuredViewport` (`CanvasEditor.shownFrame(ofWorld:in:)`); `.panel(of: canvas)` is surface "panel",
  whatever has the keyboard outside the canvas and what sits over it.
- **AccessibilityProbe.**
  `focused(in:)` (the window's own answer when it names a role, else up from the first responder), `tree(of:)` (`AccessibilityNode`: role, label, value,
  selected, frame, children; `outline`), `first(_ role:under:)` (a caret list's `.list` rows), `role(of:)`, `label(of:)` (label, title, then placeholder),
  `value(of:)`, `expectNamed`; all static (a role of `.unknown` is no role).
  Announcements are read from `editor.announcements`.
- **The walk.**
  `KeyWalk(window, editor:, menu:, readers:, settle:, sealsOnOwnerChange:)`.
  After each key it settles (`.runLoop`: `window.settle()`; `.manual(scheduler)`: the actions due now; `.both`; `.none`) and, but in a `BoardWindow`,
  which does it itself, seals the editor's undo history when the first responder moved, as a board's window does.
  `focus`, `press(_:times:)` (repeats after the first), `go(id, by:)`, `presses` (P12 counts them) and `trace` ("Tab -> canvas/A"),
  printed whole with any failure.
  The checks: `expectCycle(ids, wraps:, forward:, back:)` (from the first id: each in order, then `.closed` round to the first, `.stays`, or `.leaves(to:)`;
  at every stop `back` returns and `forward` comes again, P3 and P4; a press that stays put is a trap;
  it stops at the first wrong step and returns the `Cycle` of stops), `expectCycle(inOrder:)` (round from where it is, no stop twice,
  the ids among the stops in order: a long panel), `expectAxis(down:up:over:)` (a list, staying at its ends), `expectEscapeLadder(ids, keepsTyped:)` (P5:
  each Escape lands on the next; the text is still on the board or in a view), `expectInert(keys, at:)` (P8: no key changes the editor's `revision`,
  tool or `editingShapeID`, and Tab and Escape still move; it goes back to the stop after each) and `expectShows(stops)` (P7: marked and in the window's view;
  P9: a role and a label); both get to each stop with Tab, or with the key `by:` names (`.optionTab` for a shape's parts, which Tab steps out of).
  `pending` holds the known P9 gaps, "surface: reason, violation id", each let through until every stop of its surface a check sees is named,
  when it fails so the entry goes.
  `standardControls` names the stops that are standard controls, which a cycle expects only with Keyboard navigation on (`keyboardNavigation`,
  read as the run starts); with it off they're left out and listed in `skipped`.
  A walk of the toy window in KeyDriverTests checks each check, and that each fails a planted fault (a trap, a wrong order, an Escape that lands wrong,
  an unnamed stop, a pending gap that passes); SteppingShippedTests is the canvas's walk.
- **The census** (P1, P2, P10: the check any new clickable thing must pass).
  CompositionTests' `reachCensusTests` (`ReachCensusTests.swift`) put a shape of every shipped kind in a window (`CensusBoard`, on `Minute`:
  two types and their typed notes, a relationship type with fields, a relating arrow, a locked note, a private note mentioning it with an arrow to it,
  a reference standing for the locked note, a frame, a subboard; a kind the registry lists that isn't on it fails) and, with each shape selected alone,
  sweep a grid over it and its parts through the select tool's own lookups, in the order a press takes them (`editor.button(atViewPoint:)`,
  `handle(atViewPoint:)`, `face(atViewPoint:)`), each thing found once (a face's point taken out of its identity),
  port dots excused (⌘L is their keyboard twin).
  Each must be one of: a handle part ⌥Tab reaches whose arrow keys move something; a part ⌥Tab reaches (the same identity,
  else the smallest whose rect holds the thing) whose Return does what a click there does, compared by effect (`CensusEffect`: the board, the selection,
  what is edited, the board shown, a card, a popped menu's outline, from the board as it started, reset between);
  a click that only selects the shape (Tab's) or edits it (Return's); or the same effect from inside the shape's editing (Return, Tab to a stop,
  → along its line, Return: a typed note's pill).
  The menu census holds every item of each shape's context menu, the canvas's and each chip's menu (Return on a `.menuButton` part,
  the menu caught by the canvas's `menuPresenter`) to the menu bar (an item of it, by title; an item of the selection's menu whose command a menu bar item runs,
  as the Shape menu leaves those out; a shortcut's title in `keyboardHelpRows`), else a Shape menu item with the same effect (a type chip's Remove “X” is Is a ▸
  X).
  A gap is an actionable line, "PlantedFace face on Ask (Note): no part or command (a click changed the board; …)",
  failed unless the census's pending list (`reachPending`) has an entry that starts with it ("<gap>, <slice id>"), and an entry no gap starts fails,
  so it goes once the gap closes (`KeyWalk.expectGaps`); a planted face with no part (`PlantedFacePlugin`) holds that the census catches one.
  A new kind, chip, pill, button or face joins the census board and passes it.
- **Same key, same meaning** (P6).
  CanvasTesting's `KeyMeanings.swift` holds the principle's table as data: `KeyMeanings.canonical` (each key as the principle writes it, its chords,
  its meaning, `KeyMeaningOfKey`; Page Up and Page Down mean `.page`, which allows a page of a column's highlight forward or back, or nothing,
  and the issue list's board pages are the exception `board-pages`), `KeyMeanings.exceptions` (the named exceptions of the principle's text, each its keys,
  place, meaning and reason, and no others) and what each meaning allows a key to do on a surface whose stops run as its `KeySurface.Axes` say (`allows`:
  `KeyEffect` forward, backward, deeper, shallower, acted, none).
  A `KeySurface` takes an exception by its id for a key (`Override`), and says it is one stop of the loop around it (`isOneStopOfLoop`: a list of the panel,
  its rows ↑ ↓'s) so Tab and ⇧Tab leaving it to the next and previous stop is Tab's own meaning (`allowed`: somewhere else, or a level in or out), no exception;
  one that names none, or a key it isn't for, fails (`expectNamedOverrides`).
  `KeyWalk.expectMeanings(of:stops:at:depth:acted:reset:)` presses every key of the table from a middle stop,
  classifies what it did (to the stop after or before, an act — the revision, the tool, what `acted` says — a level in or out by `depth`,
  asked before and after, nothing) and lists each key that does what its meaning doesn't allow, failed unless the surface's pending entries have it.
  CompositionTests' `keyMeaningsShippedTests` hold the table against the principle's text (every key of its table a row here,
  every row with exceptions some named) and walk the canvas, a shape's parts, a note's rows being edited and the table of contents;
  `meaningsPending` is what no named exception yet covers there (none: the outline's ← →, ⌥Tab typing a tab in text and Return committing a one-line value are
  named exceptions now); an entry that passes fails, so it goes.
  The table is test data only: the Keyboard Shortcuts window stays generated from what is registered.
- **The first minute** (P12).
  CompositionTests' `firstMinuteKeysTests`, on a new board's window with a scripted model (`EmptyBoardWindow(model:)`, `configureBoards(model:)`),
  count each task's presses from the walk's log against the clicks the pointer takes for it, typing aside: a note (⇧Return, Insert › Note: 1 to 2),
  its words (typing), a type (`/is-a type` typed, Return: 1 to 1), its fields (Escape, the model writing them: 1 to 1), two notes connected (⇧Return twice,
  Escape, ⌥⇧⌘←, ⌘L: 5 to the Note tool and the canvas twice and a port's drag), a frame around them (⇧⌘F: 1 to 2);
  a task over its clicks is a gap (`firstMinutePending`).
- **What the spike found (2026-10-21), in an unshown, deferred window.**
  Tab sent with `sendEvent` moves AppKit's key view loop: a field's editor sends it on (`insertTab:`),
  and so does a view that leaves Tab to `NSView.keyDown` (the window's `keyDown` takes it);
  a view that interprets its own keys selects the next key view itself.
  With the window as first responder, Tab goes nowhere unless the window has an `initialFirstResponder`.
  So walks follow the real loop, not `nextValidKeyView`.
  `window.accessibilityFocusedUIElement` answers (a focused field's cell, `AXTextField`); `NSApp`'s answers nil, there being no key window.
  Since macOS 27.3 SwiftUI asks for the application's key window as a key arrives and does nothing with it unless that is its own,
  so `KeyDriver` (and so `window.press`) says its window is the key one while it delivers a key (`TestApplication.withKeyWindow`), and only then:
  send a key through it, never with `window.sendEvent`.
  `isFullKeyboardAccessEnabled` reads (off on this machine), but a test can't turn it on: neither the argument domain nor the registration domain changes it,
  and with it off a button is no key view (`canBecomeKeyView` false), which is why walks record the setting rather than set it.

## Each subsystem's tests

These topic files have a Testing section of their own: [relationships](relationships.md), [accessibility](accessibility.md), [editing](editing.md),
[undo](undo.md), [drawing](drawing.md), [text editing](text-editing.md), [fuzzy matching](fuzzy-matching.md), [placing](placing.md),
[detail panel](detail-panel.md), [table of contents](table-of-contents.md), [adornments](adornments.md), [constraints](constraints.md),
[context menus](context-menus.md), [slash commands](slash-commands.md), [topology](topology.md), [find](find.md), [clipboard](clipboard.md),
[publishing](publishing.md), [connections](connections.md), [mentions](mentions.md), [boards](boards.md), [jump to](jump-to.md), [neighbors](neighbors.md),
[snapping](snapping.md), [transform](transform.md), [types](types.md), [palette](palette.md), [colors](colors.md), [command line](command-line.md),
[queries](queries.md), [digest](digest.md), [embedding models](embedding-models.md), [decision models](decision-models.md), [Quick Look](quick-look.md).
