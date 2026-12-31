# Benchmarks

What `./build.sh bench` measures, and every budget it holds.

Related: [drawing](drawing.md), [queries](queries.md), [find](find.md), [full page](full-page.md), [jump to](jump-to.md), [neighbors](neighbors.md),
[build](build.md),
[testing](testing.md) ([every topic](../../CLAUDE.md#map)).

## Benchmarks

- `./build.sh bench` builds BenchmarkTests in release and runs it: saving, opening, validation's first read (every shape,
  checked against its kind's schema too) and its read after a drag event, after one of a subboard 100 notes mention (their mention rule looked it up,
  and ignores moves) and after moving every shape, a hover and a drag frame (titles' pills and locks in view), an empty board's frame on Retina at 100%, 70%,
  35% and 10% (the background and the dot grid, the camera still, panning and pinching), the first frame and each after zoomed out to fit the board (at 10,000
  shapes, as far as the 10% zoom goes; the first has a budget of its own, `Budget.firstZoomedOut`, 20 ms since plain notes are paper),
  where shapes are skeletons, which show no adornments (a title is said on a shape big enough on screen: Titles' cover),
  a pan's frame with every shape selected (⌘A) at 100% (the camera a point from the last frame's, so the selection's box is worked out again, as in a pan),
  a board all out of view (what it adds to an empty board's frame, at 100% and 10%, with nothing selected and with every shape),
  a drag that snaps with every shape of the board in view (at 10%: its first event, which reads them, in a frame;
  each after within a drag event's input budget), a hover on a note's port dot and a drag from it, a hover onto a title's pill and onto a mention's,
  reading the table of contents' rows after a commit, a keystroke in the `@` picker (the `@` that opens it too,
  on a file of two boards typed inside the subboard, and on a board of empty notes where only 3 notes can be mentioned;
  and on the line of a command that takes few shapes, five subboards among 10,000 named notes, by the kinds it names as `/move-to`'s are: the first `@`,
  which makes the kinds' members in one pass over the catalog (some 0.5 ms, reported), then the `@` (listing all five) and the slowest keystroke,
  each within the picker's 2 ms of the thread's CPU (some 0.01 ms); the same command with its rule alone, which asks every shape the nearby search gathers,
  took some 4.6 ms for the `@` at 10,000 and 0.4 at 1,000, reported), a rename of a subboard mentioned 100 times (the rows and validation's read after it too),
  the panel of that subboard, its Connections tab showing, read after a drag event of another note and after a mentioner's rename,
  what's connected to a shape with 100 edges (`topology.neighbors(of:)`), a completion near the end of a type's JSON as long as the model writes (34,000 bytes;
  some 0.3 to 0.4 ms), a `canvas draw` of 20 notes each pushed along its row of the grid and one of ten edges over notes,
  each tried through a reference (the thread's CPU, both), the minimap's first picture (a frame at a time) and a drag frame with it,
  ten subboards' previews filling in (the longest frame, and how many: in color some 1.8 times as many as when they were gray,
  121 and 142 frames at 10,000 shapes against 66 and 78 for the base commit run alternately at a load of 16 (2026-11-05),
  the shapes' tints some 0.65 µs each and the runs of one color the rest, where the registry's memo, boxing each key as `AnyHashable`, made it 3.5 times),
  previews drawn larger than their pictures, as paths (ten cards of 100 shapes at 100% on a 2× screen, the frame within 16 ms, some 5.3 against 8 with pictures;
  a subboard of the board's worth at 800%, its preview drawn alone within `Budget.previewPaths`, 3 ms, some 0.8 to 1 against the picture's 16 to 18,
  and the frame reported beside the card alone's), a shape holding all the view at 800% on a 2× screen, on its middle (a subboard 2400 × 1600, a note,
  a type note of six lines: within `Budget.coveredShape`, 3 ms, some 0.4 to 0.9, its shadow left out since its fill hides it, where blurring it took 24 to 26),
  and with its left edge down the view's middle or its corner in the middle, reported (its shadow blurred on the CPU, some 8 to 15 ms; on screen the GPU's,
  at 60 fps), and undoing and redoing a drag (with its frame), a tenth of the board's move and deletion (the deletion's own budget, `Budget.undoTenthDeletion`,
  20 ms: at 10,000 shapes on main 14.6 to 14.9 ms undone and 9.1 to 9.2 redone, and 16.9 to 17.8 and 10.7 to 11.0 with the engineering kit's services hearing
  the thousand shapes too, run back to back on 2026-11-09, a few milliseconds no one feels, so moved from a frame's), and every shape's deletion,
  on generated boards of 1,000 and 10,000 shapes (three notes in ten mention a subboard and a shape that isn't there, so frames draw pills),
  against their budgets (the persistence plan's; each said on its constant in `Benchmarks.swift`'s `Budget`).
  Frames (`FrameBenchmarks.swift`, its head comment and budgets say what each holds): the frame dragged holding every box shape on it is reported,
  some 22 ms at 7,826 (moving thousands of shapes an event costs what it does with them selected); sixty titled frames, three deep in twenty bands,
  zoomed out (fitted and at 6%, the camera a hair off each frame so the tabs are placed again) are held to `Budget.tabsZoomedOut`,
  a frame zoomed out's (release, 10,000 shapes: 5.5 ms fitted, 12.6 at 6%).
  Across boards, on generated files (`generatedFile(root:children:depth:)`, the shipped subboards): opening 10,000 shapes spread over nested boards (under 1 s);
  entering a subboard of 10,000 cold with ⌘↓ (`Budget.enterCold`), and going back up with ⌘↑ (the root listed whole) and down again warm (the same, in a frame);
  a hover, a drag and the rows after it beside a subboard of 10,000 and inside one while the root holds as many (a frame; 1 ms),
  and the drag event's input alone (1 ms, and at most 3× what it costs on a file of that board alone, so a commit's upkeep of the whole file shows);
  the minimap's picture of the board entered (a frame at a time); a crumb's menu inside a subboard, the root's rows after a move on the board shown (1 ms:
  a move makes none again) and after a rename there (a frame: every note's row up there is made again);
  and deleting a subboard whose boards hold 10,000 (`Budget.subboardDeletion`, whose comment says why it is a frame and 6 ms, the owner's word included;
  Boards' path index takes out what those boards held as Titles' title index did, some 0.2 to 1.5 ms of it, and adds some 14 ms to the undo,
  which reads every path back, within its 120), and undoing or redoing that (120 ms: `Budget.undoEveryShape` moved from 100 when Constraints landed,
  98 to 108 ms over a subboard holding 10,001 shapes, and 106 to 115 for the deletion of 10,000 shapes);
  and renaming a subboard whose board holds 10,000 (`Budget.containerRename`, 8 ms over renaming an empty one: the path index's upkeep,
  every titled shape inside filed under its new path; some 5 to 6.5 ms measured, release, at a load of 4 to 7).
  Queries (`QueryBenchmarks.swift`, 1,000 / 10,000 shapes; what each holds said on its `Budget` constant, with most figures,
  the `:incomplete` decision and `FrameDriver`'s reason).
  Beyond those: a note by its name reads no type's schema cold, since the types' sync reads every type as a file opens and as it changes;
  `queryProblemsMain` measured 8.0 and 70.7 ms alone; `:incomplete`'s count, measured alone in release,
  went from 0.13 ms to 7.2 at 1,000 shapes and from 0.14 to 70 at 10,000 when it became Validation's word,
  and `incompleteRelations10k` went from 28 to 85 of its 150; the batch of 20 queries by title and kind (`referenceBatchMain`,
  `referenceBatchOffMain`) was some 0.10 ms and 2.6 ms at 1,000 shapes, 0.12 and 25 at 10,000, release,
  measured 2026-10-09 with the generated board's types as titled notes (0.22, 2.3, 1.6 and 26 while it held schema cards):
  a derived name costs some 4 µs and the batch reads each once, never once a query, which a debug build counts by `derivedTitlesAsked`.
  Three standing queries held (`:is-a`, a text searched, `:top-level`: [queries](queries.md),
  Standing queries) cost a commit of three notes' words some 0.10 ms more of the main actor and 0.19 off it, the same at 1,000 and 10,000 shapes (release,
  2026-11-15, alone), held to 0.3 and 1 (`standingCommitMain`, `standingCommitOffMain`); a debug run holds that no whole file was asked and no shape walked.
  Find (`FindBenchmarks.swift`, on generated boards of 1,000 and 10,000; what each holds said on its `Budget` constant): the index's whole build is reported,
  some 25 ms at 10,000; the keystrokes are "n" (some 22,000 hits), "note 5", "somthing" (a typo that hits every note with "something") and "zzzzq" (nothing:
  a typo tried at every word); `findFrameAdded`'s frame itself, which the generated board alone takes more than 16 ms to draw at 36%, is reported,
  with the frames it takes to lay every hit in view out and each after.
  Stand-ins (`StandInBenchmarks.swift`; what each holds said on its `Budget` constant; the bench's own `Mirror` and `Lens`, so a budget holds the mechanism,
  not a kind (the Reference kind has its own, below), against `StandInBenchPlugin(plain: true)`, the same kinds standing for nothing):
  `provideFanOut` is some 0.65 ms in release forwarded on read (2026-10-22: no copy made or kept),
  some 6 while every pair was a copy kept and a `ShapeID` two words, 13 to 17 while ids were `UUID`s copied through witnesses; `preparedProvide`,
  an answer for a lens of every note adding or dropping one, prepared off the main actor, some 0.07 ms on it at 6,956 notes, against 3.2 worked out on it,
  which it reports.
  It only reports ⌘A's pan frame zoomed out, the first frame zoomed in to 35% from skeletons (every text in view laid out),
  a frame just under 35% with covers on the titled shapes in view, a pinch from 100% to 10% and back, a frame at each zoom (in full just above 35%,
  a frame of the generated board takes more than 16 ms), the sidebar's list (the table of contents' outline) first shown and replaced on a switch between boards
  of 10,000 (a 50 ms target: the outline makes views only for the rows in view, some 40 ms shown, 200 going into the subboard,
  most of it the subboard's rows made, and 35 back up), a tenth of the board's worth of notes added in one commit and deleted in another with the list showing
  (some 150 and 200 ms at 10,000, 1.2 s and 0.6 s at 100,000: the outline follows the rows a commit changed, one by one),
  a board's own window made as the app makes it, its sidebar showing, and the table of contents' rows shown in it (`WindowBenchmarks.swift`:
  some 85 and 95 ms at 10,000, 170 and 700 at 100,000, most of that the canvas's first frame),
  a crumb's menu's first read of the root's rows (some 23 ms at 10,000) and the menu shown in the window (some 35 ms the first time, 10 after),
  a chain of 1,000 boards written, read and walked (one record can't be split).
  `./test.sh` runs it small, in debug, without the budgets.
- Sizes and growth (`Scaling.swift`): `./build.sh bench` runs the size-driven benchmarks at 1,000 and 10,000 shapes;
  `BENCH_SIZES=10000,100000 ./build.sh bench` runs them at those sizes instead and holds no budget (`holdsToBudgets` false:
  a budget is for the sizes it was set at), and `BENCH_SUITE=n` runs the one suite at place n of `main.swift`'s `suites` (the build, then the executable,
  which reads both; `TEST_FILTER` narrows to tests, as ever, and `TEST_FILTER=zzz ./build.sh bench` builds in release and runs nothing).
  `./test.sh` runs them in a debug build at one size (300), holding no budget and with nothing for Scaling to pair,
  and takes at most three timings of a figure (`measuredRuns`: `median(runs:)` and the loops that repeat a measurement, a middle of what they took;
  `debugRuns:` says how many a benchmark whose runs build on each other needs, as a drag that must pass `Style.dragThreshold` before it moves anything):
  a check that counts the runs (a rename's name, a commit each, the entries read) counts `measuredRuns(n)`, and `./build.sh bench` takes the runs written.
  At any two sizes the last suite, Scaling, pairs each report line at the smallest size with the same line at the largest (a line is the size `sizes` was walked
  to when it was reported: `BenchSizes` says so as it's walked, and each test starts at none) and fails any timing of 1 ms or more at the larger size that grew
  more than twice as much as the board did (20 times from 10,000 to 100,000: linear work grows some 10 to 15 times there,
  the larger board falling out of the caches, a square 100), or than its line's own slack (`Scaling.slacks`, each with why:
  a hover on one of a type's instances, four), printing the five that grew most.
  A run with `TEST_FILTER` leaves it out unless the filter names it.
  At 100,000 shapes the figures that grow with the file are the point: what `canvas query --limit` lists and the hover lights and Connections tab list (every
  match: [neighbors](neighbors.md)), a query's time without a sign of life against a drag (the drag-frames benchmark's `:invalid` takes minutes,
  one slice a frame: [queries](queries.md)), the schema readings of the 11,392 types (Types' service opens in 41 ms where the readings thrashed in 75 to 120),
  and a save.
- A board document's save (`SaveBenchmarks.swift`, `Budget.saveMain`, 10 ms of the main thread's CPU,
  `./build.sh bench` holding it at 10,000 shapes and up and `./test.sh` only reporting; suite 26; [boards on disk](boards-on-disk.md)):
  what the main thread spends from `BoardDocument.save` to the file's being written (a snapshot of the file and NSDocument's own turns:
  1.4 ms at 10,000 and at 100,000 shapes, release), beside what the other threads spend (117 and 1,245 ms) and what encoding the file on the main thread takes,
  which a save used to cost it (136 and 1,334 ms; `data(ofType:)` asked there).
  In a file of its own: with SwiftUI imported, Benchmarks.swift's long literals no longer type-check in a release build.
  Beside it, what a record of every shape of the file (`DrawingsProperty`) adds to opening it (`Budget.recordOpen`, 450 ms):
  229 ms for a record of 10,000 shapes, 6 MB, over the 224 the file takes without it (release, on a busy machine),
  where reading it as JSON too took some 660 more.
- Jump To's (JumpToBenchmarks.swift; [jump to](jump-to.md)), the thread's CPU, `./build.sh bench` holding them and `./test.sh` only reporting,
  what each holds said on its `Budget` constant: the keystrokes typed are the test's lists, on a board,
  ten boards deep (`generatedFile(root: 0, children: [10,000], depth: 10)`) and on `titledTree` (10,000 notes called "Checkout n" spread under three levels of
  named containers, 1,110 of them), where "alpha gamma checkout" matches every note's title by its last piece and costs the most, some 3.3 ms;
  the catalog's whole build, some 17 to 58 ms at 10,000 shapes, is reported (the slice is 2 ms and a shape's read overshoots by one title);
  a rename's upkeep reads the shape, counted in debug builds by `entriesRead`.
- The `@` picker's keystroke of several words (`MentionPathBenchmarks.swift`, `Budget.pickerPathKeystroke`, 5 ms of the thread's CPU,
  `./build.sh bench` holding it and `./test.sh` only reporting; [mentions](mentions.md)): the keystrokes typed are the test's lists over `titledTree` (10,000
  notes called "Checkout n" under three levels of named containers, `JumpToBenchmarks.swift`'s),
  where "alpha gamma checkout" matches every note by its last word and costs the most, some 3.4 to 3.8 ms at 10,000 (1.8 to 2 at 1,000; run alone on 2026-10-22,
  three runs), over a word alone's 2 ms for what Jump To's several pieces cost over its one and the picker's adjustments after;
  the first query of several words reads what each shape its last word matches is inside (Topology's `parent(of:)`,
  some 1.3 µs a shape) and keeps it in the catalog's entries (`MentionCatalog.parent(at:using:)`, read again with the entry), some 17 ms at 10,000,
  reported and not held; the one-word keystroke's 2 ms (`pickerKeystroke`) is as it was, and the flat board's `plan 11` among its keystrokes runs the path pass
  over shapes in no container (some 0.9 ms at 10,000).
- Connections (`ConnectPickerBenchmarks.swift`): `connectPickerKeystroke`, a keystroke in ⌘L's picker (`ConnectPicker.setQuery`), the opening included,
  over a board of 10,000 generated shapes and 500 notes on another board, 8 ms; never measured before the picker,
  set to what a release build did on 2026-11-07 (5.0 ms for the slowest, the one letter that matches most of the board; 0.5 ms to open it after the first,
  which makes the kinds' members and is 107 ms once, as the `@` picker's first ask is).
  It ranks the same catalog as the `@` picker, over the kinds the port table joins, so a keystroke costs what matches.
  The keystroke after a commit (the set judged anew, a verdict asked of everything the letter matches) is reported beside, not held:
  some 10 ms at 10,000 shapes and 2.3 at 1,000 (release, 2026-11-07; the first open measured 60 ms in that run).
- The engineering kit's tables zoomed out (`TableBenchmarks.swift`, `Budget.tablesZoomedOut`, a frame's 16 ms of the thread's CPU,
  `./build.sh bench` holding it and `./test.sh` only reporting, suite 34; [engineering](engineering.md)):
  a frame of a board of 10,000 titled tables of four columns and 20 of 300, zoomed out to fit it (10%) and at 6%, where some 4,000 are in view,
  and at 34% and 26%, where each title is a name plate (from 20%: `TitleBar.wordsZoom`, a kept `CTLine` and a kept room each; held to the same 16 ms,
  `Budget.tablesZoomedOut`): 4.6 to 5.4 ms at 34% and 6.9 to 8 at 26% with the plates against 7.8 to 8 and 9.7 to 10.6 with bars alone (release,
  load average 20 to 28, two runs each, 2026-12-12), which a quiet machine is to check.
  Never measured before the tables: a release build did on 2026-11-07 8 ms fitted and 10 at 6%,
  where a row is under 2 view points and its bars aren't drawn (`TableStyle.skeletonLeastRow`); with them 20 ms at 6%, some 5 µs a table in view,
  which is why they aren't.
  K17 raised the floor to 3 view points (about 12%) for every kind written as lines, so at 10% no row bars are drawn;
  the title bars stay (every table has its bar down to 8 view points wide, `TitleBar.narrowest`),
  filled as plain rects where under 4 view points thick (`TitleBars.fill(in:zoom:)`, `TitleBar.squareBelow`):
  a rounded path each took 28 ms fitted and 160 at 6% (10,020 and some 4,000 bars), a rect fill a color in one call 6.1 and 14.3 (release, load average 5 to 7,
  the median of 11 frames, three runs alike), under the 16 ms, where the base (12d6a767) measured 21.8 to 24.6 fitted and 28.6 to 31.1 at 6% under a load of 16
  to 22 and the first K17 build 8.8 to 13 and 16.7 to 31.9.
  The paint order's skipping of hidden shapes (K17) first asked each shape's geometry, which cost the 6% frame a third more (26 ms against 17 in back-to-back
  runs); the shape index keeps them as a set, empty where nothing is bundled.
- A 200-table dump pasted again with one table changed (`TableBenchmarks.swift`, suite 34, `Budget.widenedPaste`, U10, review U7-E3;
  [command line](command-line.md), [clipboard](clipboard.md)): each table keyed to the one before, pasted once, then pasted again five times, undone between,
  with one table given a short column (drawn on the board itself) and with one given a column that widens it (drawn on a rehearsal of the file and taken in as
  one step, U7's R4); held to how much more the widening one costs, of the thread's CPU.
  Since U7 the widening put first planned a draw of the whole script to ask which shapes it changes, which cost as much as the put itself:
  250 ms against 472 (222 more) in a release build on 2026-11-09, the rehearsal itself 3 ms.
  With that asked of the run on the rehearsal instead, 170 against 180 (10 more): the budget is three times that, 30 ms more,
  well under the 100 ms more a person would feel as a pause. 202 against 211 on 2026-12-14, what is beside a widened table pushed as well.
  Not measured: a paste that finds a table narrower than its lines and leaves it as it was (one a person narrowed) is drawn a second time without its widening,
  so it costs the put again.
- Rows in Mentions' catalog (`RowCatalogBenchmarks.swift`, suite 36, K5; [mentions](mentions.md), [connections](connections.md), [engineering](engineering.md)),
  over 500 tables of 10 columns (5,000 rows) on a board of 1,000 and of 10,000 generated shapes, the thread's CPU,
  `./build.sh bench` holding the budgets and `./test.sh` only reporting: the `@` picker's slowest keystroke over the rows in its catalog
  (`Budget.pickerKeystroke`, 2 ms; 0.91 on a quiet machine, 1.25 and 1.8 with a load average of 22),
  ⌘L's picker opened on a row and its slowest keystroke (`orders cust`, `table_41.cust`: `Budget.connectPickerKeystroke`, 8 ms;
  0.99 opening and 2.5 the slowest, 2.0 and 5.1 loaded), and the `u` of `customer_id uuid → cu` in a table's line,
  the tables found and each one's key columns offered (`Budget.lineKeystroke`, 1 ms; 0.31 quiet, 0.5 to 0.7 loaded).
  No new budget: each is an existing one at a new load.
  The first keystroke after a commit that renamed a column (the one table's rows read again, the verdicts judged anew) is reported and held to none,
  as the picker's own is (7.3 quiet, 14 to 18 loaded).
- Types (`TypeCardBenchmarks.swift`, the thread's CPU, `./build.sh bench` holding them and `./test.sh` only reporting; [engineering](engineering.md)):
  a frame of a screenful of type cards of 12 fields each (`Budget.frame`, 16 ms), and a field's line committed in a type that 250 of the board's
  500 types name (`Budget.fieldCommit`, 4 ms, two keystrokes: its schema is written from its fields and the file's types hear it), over 1,000 and 10,000 shapes.
  Measured on 2026-12-23 (release, a busy machine): 6.3 and 6.0 ms the frame, 0.84 and 0.76 the commit, so neither grows with the board.
- Rows (`RowBenchmarks.swift`, suite 37, the thread's CPU, `./build.sh bench` holding them and `./test.sh` only reporting; [line rows](line-rows.md),
  [engineering](engineering.md)): `rowsFrame` (a frame, 16 ms) of a board of 4,000 shapes where one in ten is a 12-row table and one in a hundred a 60-row one
  (and, since K17, one in a hundred a 60-endpoint API in six groups), the rest notes, at 100% and 70%; `rowsSkeleton` (`zoomedOut`,
  16 ms) the same board at 30% and 10%; `foldMany` (two frames, 32 ms) ⌃⌘↑ with nothing selected on a board of 1,000 such tables and the frame after,
  reported as the fold, the frame, and, beside them, the 1,000 laid out again with no fold and a frame.
  Never measured before folds: on 2026-11-07, on a busy machine, a release build did 4 to 7 ms at 100%, 5 to 8 at 70%, 1 to 1.4 at 30% and 3.5 to 6 at 10%;
  ⌃⌘↑ 21 to 29 ms, the fold itself 3 and the frame the rest, which the core's relayout of 1,000 tables costs with no fold at all (16 to 18 ms):
  hence two frames.
  Measured again on 2026-11-07 (release, load average 24): the fold 12 to 16 ms, the frame 12 to 14, 24.5 and 29.9 ms in all,
  the 1,000 laid out again unfolded and a frame 12.6 to 14.6; so the scope's "within a frame" does not hold as built (the core's relayout of a thousand tables
  is the frame's cost) and the budget stays two.
  `rowMoveCommit` (K8, `Budget.rowMoveCommit`, 2 ms, two keystrokes) is ⌥↑ on a row selected as an item of a 500-row table over a board of 4,000 shapes,
  pressed through a window (the key's path: Selection's `moveItems`, `moveRows`, one step, the row still selected), the thread's CPU, the best of nine presses,
  and `rowMoveFrame` (a frame, 16 ms) the frame after it, the table in view with its row selected (3.1 ms): first measured 86 ms,
  because every commit listed the shape's items and worked out all 500 rows' words (titles are lazy now, and the items shown are kept between changes),
  then 0.5 ms for `moveRows` alone and 1.25 ms through the key until `moveItems` stopped listing the items it does not read,
  0.89 ms on 2026-11-08 (load average 3.7); the plan's "within a keystroke" (1 ms) is met on a quiet machine and the budget is two keystrokes for a loaded one.
  Only this test was rerun after K8's final fixes (`TEST_FILTER=rowMoveCommit ./build.sh bench`); the rest of the bench was last run before them.
  `rowDragEvent` (K9, `Budget.rowDragEvent`, 1 ms, the plan's) is one event of a drag of a table's row over a board of 10,000 shapes,
  from one gap of another 12-row table to the next, each event a gap of its own so none is the one worked out last:
  the shape under the pointer (the spatial grid), the gap, and where the row would land worked out through the kind's move; the median of 21 events,
  the thread's CPU.
  Never measured before the drag: 0.037 ms on 2026-11-08 (load average 6).
  `rowDragFrame` (`Budget.rowDragFrame`, a frame, 16 ms) is a frame while 400 rows of a 500-row table are dragged over another table on a board of 4,000 shapes:
  the ghost (a card of the 400, laid out and drawn each paint), the rows faded where they are, the hint and the drop line; the best of nine, the thread's CPU.
  Never measured before: 3.4 ms on 2026-11-08.
- Bundles (`BundleBenchmarks.swift`, K17, suite 38; [line rows](line-rows.md), [arrows](arrows.md)): `bundleFold` (7 ms;
  the plan's 5 until a line's pill was asked for its values too) closes a group of 60 endpoints that each write one table,
  on a board of 4,000 shapes (the rows board), and lays the 60 arrows out again (the bundles worked out for the API and the table and every arrow's geometry
  read), then opens it again the same way; the best of nine, the thread's CPU.
  Never measured before bundles: 1.07 ms closed and 3.58 opened on 2026-11-09 (release, load average 11 to 22).
  `apiFrame` (a frame, 16 ms) is a frame of 200 APIs of 30 endpoints, five groups of six, at 100% and 30%: 7.3 and 3.1 ms (7.6 and 3.5 on a second run);
  the rows board's frame with its APIs 6.0 to 6.9 ms at 100%, 7.3 to 8.2 at 70%, 1.9 to 2.3 at 30% and 4.4 to 5.6 at 10%, against the base's 7.1, 8.3,
  2.0 and 6.3 without them in the same hour.
  Never measured before.
- Arrows from afar and in a crowd (`LevelBenchmarks.swift`; [arrows](arrows.md#arrows-seen-from-afar-and-in-a-crowd)):
  1,500 keys behind 300 tables in 30 frames, in a view of 1,200 by 800, each figure a median of the thread's CPU, in release on 2026-12-24
  (load average 16 to 21).
  At 20% every key is in one of 108 lines, and a frame (`levelFrame`, a frame, 16 ms) is measured panned, with the pointer on a line,
  and with one table dragged, whose own keys are drawn as they are: 9.3 to 11.8 ms, 0.02 of it the drag's event; it was 268 with every key drawn.
  At 100% some 360 of the keys are in view, counted each frame and fading (`crowdFrame`, two frames, 32 ms): 19 to 26 ms, and 143 before,
  when each key searched the index for the cards its faint stretches cross, where a frame lists the cards in view once now.
  `crowdChips` (16 ms) is what a chip on each of them adds: under 1 ms, and 619 with a layer the size of the view for each that fades
  ([adornments](adornments.md#architecture)).
  `levelRegroup` (6 ms) is what a zoom that closes or opens frames adds to its frame, the lines worked out again: 2.1 to 3.4 ms, and 4.9 at a load
  average of 40.
  `levelCommit` (1 ms) is what a commit leaves to be worked out of the lines, all of them in view at 5% and the pointer off the canvas:
  0.02 ms after an empty frame is added beside them, and 0.4 after a table with ten keys is made wider, at the same load average;
  3.6 and 3.9 when every commit that added or resized a shape worked them all out again.
  Reported, held to none: the first frame at 20% (55 ms), and one at 36%, where every key in view is drawn as itself (51 to 69 ms, and 269 before).
- Room below (`RowBenchmarks.swift`'s `roomPush`, U3, `Budget.roomPush`, two keystrokes of a field, 2 ms, the thread's CPU,
  `./build.sh bench` holding it and `./test.sh` only reporting; [containers](containers.md)):
  a column added to the top of 50 five-row tables in a column in a database, beside the rows board's 4,000 shapes (a frame drawn first,
  so every size is kept as the app keeps them), every table under it pushed down a line in the commit, and the database,
  tight to its last table (the gap inside), grown by it every run, so the board's level is pushed in turn; the best of nine.
  The scope's "within the field keystroke budget's order"; never measured before the push:
  1.45 to 1.71 ms in release on 2026-11-08 at a load average of 49 to 57 (the machine shared with other builds,
  and with the database leaving 40 under its last table, so it grew in one run of nine), so two keystrokes;
  0.56 ms with the database growing every run on 2026-11-09 (load average 5 to 9).
  Held beside it, `Budget.roomBoard` (the same two keystrokes): a column added to a table on the board itself with nothing under it, 0.17 to 0.18 ms;
  the board's level used to be read whole for it (3.8 ms at 4,000 shapes, 18.7 before the level's members were sorted without their ids' strings),
  and is found now in the band a pusher reaches by the editor's index, so it costs what it reaches.
  Reported, held to none: a rename that grows nothing, 0.04 ms.
  Room beside (`roomPushRight`, `Budget.roomPushRight` and `Budget.roomBoardRight`, two keystrokes each): the same two commits along the other axis,
  a table widened by a line (`widenedByWords`) first in a row of 50 in a database, 40 apart so each pushes the next,
  every table beside it pushed right and the database grown wider every run, and a table on the board widened with nothing beside it:
  0.63 and 0.21 ms in release on 2026-12-14, beside 0.65 and 0.22 for the push down that day (load average 17).
- A table's line (`LineBenchmarks.swift`, `Budget.lineKeystroke`, 1 ms of the thread's CPU, `./build.sh bench` holding it and `./test.sh` only reporting;
  [line rows](line-rows.md)): the `n` of `total_cents in` typed in a table's line over a board of 10,000 generated shapes,
  500 of them tables (the line read again, SQL's types offered and ranked); never measured before the line, set from a release build of 2026-11-07,
  0.25 and 0.31 ms.
- References (`ReferenceBenchmarks.swift`; what each holds said on its `Budget` constant): `referenceEveryMatchMain`,
  a reference for every public note with 100 arrows into it answered after a commit, the main actor's time,
  one budget at both sizes since it never reads every note (some 0.07 and 0.12 ms at 6,086 notes, as it was and with one match more;
  in a debug run it also holds that each answer was taken as prepared); `referencePills`, release,
  some 12 ms at 40% (17 to 19 once the place is folded into each pill and the color kept, over a budget of 16:
  the wave before this one measured 21 on the same machine; reported to the final pass) and 2.8 zoomed out,
  where a pill asks only whether it stands for nothing, never for a name; at 40% a direct pill's condition and its channel mismatch are kept by `ReferenceState`
  from frame to frame, a dictionary hit each (looking them up was some 4 ms, 15 to 16 in all), its capsule is one `fillStroke` and its symbol a kept bitmap.
  `referencePickerKeystroke`, release, 0.02 ms to open and 0.05 the slowest keystroke, where scanning the catalog for what's public took 5 ms:
  the scope's members, `MentionState`, are kept and ranked alone; the first ask makes them, one pass over the catalog, 1.9 ms at 10,000.
  `referenceAnswersMain` is on the batch benchmark's board (its types titled notes) with every note public.
- Neighbors' (`NeighborBenchmarks.swift`; [neighbors](neighbors.md)), the thread's CPU time, `./build.sh bench` holding them and `./test.sh` only reporting,
  what each holds said on its `Budget` constant, with its figures (the shipped lights, so the purple one lights them all, with ⌃⌥ held).
  Under the whole reach, the only hover, these are the lights' own costs, the one-hop hover's benchmarks that the reach's do not already measure:
  a hover on a type with 9,999 instances (`typeHubBoard`: Types' two lights, `:is-a`, however far) is held to `neighborHover` (2 ms at 10,000) from the hover to
  the reach landed, the release passed between hovers so that each starts from nothing shown: some 0.5 ms on the main actor in release (the first hover 0.7 ms),
  the engine's answer off the main actor some 200 ms, where the one-hop hover's was some 32; a hover on one of its instances, `neighborHoverFew` (0.5 ms;
  some 0.35 ms, the engine some 11 ms, where the one-hop hover's was 1: the reach walks every light from it at a cost in proportion to the board,
  though it reaches nothing, some 1.2 µs a shape from 3,000 shapes to 100,000 and 0.4 µs at 1,000, in the caches,
  so Scaling holds its line to a slack of its own).
  The 10,000 lit notes out of view at 100% and at 10% (`neighborFrameOffscreen`, 1 ms: some 0.0 ms over the unlit frame),
  all selected (⌘A) in view at 10% (`neighborFrameSelected`, 12 ms: some 7 ms over 36 ms selected and unlit; with the engineering kit,
  measured on 2026-11-09 before the reach, the selected unlit frame was 32 ms against 29 on main (the kit's title bars ask `editor.isSelected` of a shape with a
  bar alone, Selection's set, where a pass over the selection a shape had made it 66), and 10,000 lit by a hover and all selected added 7.7 to 8.1 ms against 6
  to 7 on main (43 while Selection handed its outlines over as a copy each frame, `outlined + lit`,
  so every lit shape's `isOutlinedInFull` compared the whole list: Selection hands them over as they are,
  and `OutlineMembers` keeps the storage last asked with)), and the minimap's drawing (`neighborMinimap`, 6 ms: some 5 ms over 1.6 ms unlit).
  Deleted, because a reach benchmark measures the same cost: the one-hop hover on a shape with 10,000 neighbors and on one with ten (the hub's lights landing,
  which `ReachBenchmarks`' hub and few-dozen hovers measure: `reachHopOneHub`, `reachHover`, `reachHopOne`),
  and the lit notes in view at 10% (`neighborFrameInView`, 12 ms: `reachFrameMoving10`, the lights with the dim left out).
  The release run was `TEST_FILTER="Neighbor benchmarks" ./build.sh bench`, 4 of 4 held, at load 7 to 21 during it.
- The lists in a shape's panel (`NeighborListBenchmarks.swift`; [neighbors](neighbors.md), the Connections tab), the thread's CPU time,
  `./build.sh bench` holding them and `./test.sh` only reporting, what each holds said on its `Budget` constant.
  Measured in release, three runs alone (later than the constants' figures): `neighborList` some 0.4 and 1.3 ms,
  its rows made off the main actor some 3 and 47 ms, a row's name read as it's drawn; `neighborListFew` some 0.2; `neighborListFolded` some 0.2 and 0.7;
  `neighborListSearch` some 0.6 and 6.6.
  The first keystroke, which reads every untitled row's name from the table of contents, is reported (some 4 ms at 1,000, 45 at 10,000, once for an answer).
- Types' (`TypeBenchmarks.swift`; [types](types.md)), `./build.sh bench` holding them and `./test.sh` only reporting,
  what each holds said on its `Budget` constant, with its figures: `typeIndex10k` is the thread's CPU between two stopwatch services around Types' plugin,
  so the sync beside the index too; `renameType` measured some 1 ms, 0.3 of it before formulas;
  the drag of the 1,000 instances must read no record (`TypeIndex.recordsRead`, debug builds);
  the field book's (`editor.fieldBook`) are `fieldListsResolved` and `fieldListsKept`.
- Relationships' (`RelationshipBenchmarks.swift`; [relationships](relationships.md)), `./build.sh bench` holding them and `./test.sh` only reporting,
  what each holds said on its `Budget` constant; the figures are the design's proposals, but those an entry says it measured,
  and the whole bench ran alone at `9b7aea8f` and held them all (123 of 126 budgets passed; `eb3e24f1` moved the three it missed):
  `relationshipIdle` (a keystroke in a note of a 10,000-shape file, in two tests: one whose types include relationship types but that holds no arrow of a
  relationship, and one with no relationship type at all, where the index's first line returns and the revision does not move;
  each within `Budget.fieldKeystroke`, 1 ms), `relationshipDragIdle` (measured 0.03 ms more over the same event in the same file with those types plain,
  the two alternating, since the whole event, every arrow following, is 40 ms at 10,000 shapes with or without relationships),
  `relationshipIndex10k` (`typeIndex10k` must still hold), and the check of an arrow's ends' four, `fieldChecksKept` (re-set from 5 to 6 ms for it),
  `relationPartMade` (measured 18, alone, in release), `relationPartWords` and `quotedNames`.
  The three are run alone with `TEST_FILTER="Relationship benchmarks" ./build.sh bench` (the bench runs the executable, which reads `TEST_FILTER`).
- The release's (`RelationshipBenchmarks.swift`; [types](types.md#the-release-of-a-ports-drag)), the thread's CPU,
  `./build.sh bench` holding them and `./test.sh` only reporting, what each holds said on its `Budget` constant (`endLabelKeystroke`, `endReach`,
  `relationshipPassIdle`, `relationshipTitleKeystroke`); every figure is the design's proposal, and the whole bench run alone at `9b7aea8f` held them.
  `endReach`'s arrow is held by a session of the benchmark's own (`BenchDrag`), with the camera fitted to the board.
  Run alone with `TEST_FILTER="Relationship benchmarks" ./build.sh bench`.
  Not bench lines but unit tests with a thread-CPU bound (TypesTests' `releaseCostTests`, which run in a debug build and hold the design's figure times 8,
  or times 12.5 for a step over 10,000 shapes, printing the measured time):
  `releaseFit` (the fit of a port's release between two typed notes, 100 relationship types among 1,000 types, 1 ms;
  the whole release, the type given and the commit heard, is held to the same) and `relationshipLanding` (the drag between two types on 10,005 shapes,
  5,000 notes of each, the board's frames kept, 16 ms for the step).
- A relationship type's delete, idle (`RelationshipBenchmarks.swift`, `Budget.endDeleteIdle`, what it holds said on it; the thread's CPU, release,
  `./build.sh bench` holding it and `./test.sh` only reporting; run in the whole bench alone at `9b7aea8f`, which held it):
  measured between two stopwatch handlers placed on either side of Types' (the median of five editors).
  The delete of a relationship type itself is a unit test (`relationshipDeleteTests`), and reading its end arrows costs O(its ends).
  Run alone with `TEST_FILTER="Relationship benchmarks" ./build.sh bench`.
- A relationship type drawn as a pill (`RelationshipBenchmarks.swift`, `Budget.pillLayout`, 100 ms, a proposal;
  82 ms over the same notes as plain types at 10,000 distinct names and 5.5 at 1,000; it was `compactLayout`, 15 ms, when the small paper measured nothing,
  10.6 / 11.6 / 12.4 ms over): what it holds is said on the constant; the median of five.
  The difference is the text measured once for each distinct (name, count) (Core Text, about 8 us) and kept by what it says;
  the draw after it is the same for both.
  Run alone with `TEST_FILTER="as pills" ./build.sh bench`.
- Relation rows' (`RelationRowBenchmarks.swift`; [types](types.md#relation-rows)), the thread's CPU,
  `./build.sh bench` holding them and `./test.sh` only reporting, what each holds said on its `Budget` constant,
  `relationRowsFrame`'s three runs and what a pill costs among them (the arrows were plain before,
  and their chips and render were 4 and 3 of the 11 ms the pills were said to cost).
  The frame is 45 ms before any pill, 28 of it the 450 bound arrows, whose geometry each render works out again (63 us an arrow, none in the base's benchmark,
  which had no arrows), and 12 the notes; `relationEmptyRowsFrame` measured 2.2 ms, `relationSkeletonFrame` 0.1 ms.
  A debug run checks only the premises (the first note holds its three pills, the others read `add layer`).
  Run alone with `TEST_FILTER="Relation rows" ./build.sh bench`.
- Picking in a relation row's (`RelationPickBenchmarks.swift`; [types](types.md#typing-in-a-relation-row-and-the-list-it-opens)), the thread's CPU,
  `./build.sh bench` holding them and `./test.sh` only reporting, what each holds said on its `Budget` constant (whose head sends the figures here);
  the design's proposals, run alone on 2026-10-13 (three runs each): `relationPickerKeystroke` 0.29 / 0.30 / 0.29 and 2.65 / 2.74 / 2.81;
  `relationPickerWorstCase` 1.12 / 1.12 / 1.11, 3.77 before; the open side at 10,000, against `relationPickerKeystroke`'s 4 ms, 1.89 / 1.94 / 1.90,
  26.2 / 27.4 before, when the rule for what a pick cannot reach was asked of every candidate at every keystroke, each time making the stand-in rules,
  the kinds' makers and the board's path again; it is asked once a commit now, and a keystroke is a dictionary hit for each candidate;
  in a debug build both are several times over; `relationLabelRename` 11.40 / 11.39 / 11.36, 23.8 before: a row costs 11 us, 27 before,
  since a pill's width is kept by what it is made of and the stand-in rules are made once; `relationValueKeystroke` 0.56 / 0.58 / 0.56, the commit 0.25 of it,
  the view on 35 of the 1,000 (a frame builds only the rows in view), and the benchmark made the rows of all 1,000 each keystroke, 27.3 / 27.4 / 27.5 ms,
  which no frame does, and reports that figure beside, 14.1 now.
  The far pick's costs are unit tests with a thread-CPU bound, times a debug factor of 8 (`FarCostTests`): `farPick` (a private note picked on another board,
  10,000 shapes on each of two boards: 16 ms, times 12.5), `farHubCommit` (a far note made private with 1,000 relationships through 1,000 pills,
  the commit and Validation's read: 75 ms) and `farDelete` (an arrow and its pill on a board of 10,000 shapes not shown: 16 ms, its undo and redo 100 ms).
- The offer to relate two types (`RelateOfferBenchmarks.swift`, `Budget.relateOfferMove`, what it holds said on it; the thread's CPU,
  `./build.sh bench` holding it and `./test.sh` only reporting; the design's proposal, held by the whole bench run alone at `9b7aea8f`;
  [relationships](relationships.md#relating-from-the-words-the-offer)): the difference is what the offer's face adds,
  which returns after one lookup of an added value on a note that is no type.
  Run alone with `TEST_FILTER="Relate offer benchmarks" ./build.sh bench`.
- A relationship's data (`RelationCardBenchmarks.swift`; [types](types.md#cards-and-the-form), [relationships](relationships.md)), the thread's CPU,
  `./build.sh bench` holding them and `./test.sh` only reporting, what each holds said on its `Budget` constant (`relationshipChipsFrame`, `arrowCardKeystroke`,
  `relationCardKeystroke`).
  The open card's own reload is not held: it makes every line of the sheet again (a unit test, `relationCardCostTests` in TypesTests, prints it,
  75 ms for 1,000 lines in a loaded debug build).
  `relationCardOpen` is that unit test's other case, a thread-CPU bound and not a line of the bench: the card of a hub's row, a thousand relationships,
  opens in 10 ms (`cardOpen`'s figure; times a debug factor of 20 here, 31 ms measured in debug on a loaded machine).
  Run alone with `TEST_FILTER="Relationship data benchmarks" ./build.sh bench`.
- A rule an end carries (`RelationshipRuleBenchmarks.swift`; [relationships](relationships.md#setting-the-rule)), the thread's CPU,
  `./build.sh bench` holding them and `./test.sh` only reporting, what each holds said on its `Budget` constant (`ruleFanOut10k`, `endLabelRuled`,
  `incompleteRelations10k`); every figure is the design's, and the whole bench run alone at `9b7aea8f` held them (the debug run, 300 notes: 2.1 ms,
  0.11 ms and 5.5 ms).
  `incompleteRelations10k` is the main actor's slices and what is off it together: the word's verdict is the main actor's, in slices,
  as it is for a needed field, so the design's "off the main actor" does not hold, since `:incomplete` reads the editor's kept check.
- The check of a note's values (`FieldCheckBenchmarks.swift`; [types](types.md#checks)), release, the thread's CPU,
  `./build.sh bench` holding them and `./test.sh` only reporting, what each holds said on its `Budget` constant, with its three runs alone.
  Besides: the rename (`renameType`, 1.5 ms) and the drag frame (`typesDragFrame`, 3 ms) are held with the rule in the list:
  0.31 / 0.35 / 0.33 ms over 0.004 for a rename of 994 instances, and 2.1 / 1.4 / 3.2 ms more than still for the drag frame (load average 7;
  the third was over its budget, the figure moves by that much between runs of one build: nothing in the frame or the drag commit asks the check,
  whose `documentDidChange` returns at once while no answer is kept); 10,000 notes of six formats each through the validator are reported (8.3 to 8.7 ms,
  0.14 µs a value).
  `fieldChecksKept` is a ceiling, 1.5 times its median rather than three: it has little margin, and a run alone over it before it is believed.
- Opening `/is-a`'s list (`TypeBenchmarks.swift`, `Budget.isAListOpen`, `OfferedSlashCommand.choices()` asked once when the list opens, never per keystroke),
  opening it for 1,000 notes selected in twenty distinct lists over fifty types (`Budget.isAListOpenSelection`:
  the rows are counted over the distinct role and `is` list the notes come in, the index asked once for each, never once for each note and type; 6 ms,
  about three times the 1.8 ms of the thread's CPU a release run takes) and picking New type (`Budget.newTypePick`,
  `editor.newType(named:besides:)` through the command's own run): what each holds and its runs said on it.
- A type note's paper (`TypeBenchmarks.swift`, `Budget.typePaper`, what it holds and its runs said on it): a frame of that board is 9 to 12 ms,
  held to the 16 ms of `Budget.zoomedOut`; a type with words and none says `No fields` under them, which is rows' cost, held by the layout benchmarks.
  The first frame of such a board is reported, not held: 105 to 140 ms against 45 to 60 for plain notes, the same with the skeleton reading no schema,
  so it is the board's, not the paper's.
- A type's rows in a frame (`TypeBenchmarks.swift`, `Budget.typeRowsFrame` and `typeRowBars`, what each holds and its runs said on it;
  the median of 11 frames with the camera nudged between them): a bar is as wide as its name's columns (`SkeletonText.columns`, never laid out),
  so no skeleton shows a letter, and `typePaper` above still holds: below 14% (`TypesStyle.skeletonRowsZoom`) no bar is drawn and no lookup is added.
  Rows with real types are held by the layout benchmarks (below).
- A note that is one in a frame and under the keyboard (`TypeBenchmarks.swift`, `Budget.rowKeystroke`, `titleRowKeystroke` and `valueRowsFrame`,
  what each holds and its runs said on it): the frame after the row's keystroke, centered on that note at 100%, is held to `Budget.frame` (16 ms).
- What a drag and a write cost, after review (`TypeBenchmarks.swift` and `BoardWriteBenchmarks.swift`; [adornments](adornments.md),
  [boards in a file](boards-in-a-file.md), [types](types.md)), the thread's CPU, `./build.sh bench` holding them and `./test.sh` only reporting,
  what each holds said on its `Budget` constant (`typesDragFrame`: `AdornmentState` keeps a moved shape's labels and makes a group's "+N" faces once;
  `writeOnAnotherBoard`: the transaction lets go of its own staged copy of the board while the nested one writes);
  and a keystroke in the `/is-a` picker over 10,000 notes of which 140 are types, the `@` that opens it included (`Budget.pickerKeystroke`, 2 ms;
  0.6 ms for the `@`, the slowest keystroke some 1.6; the first `@`, which makes the members, some 12 ms at 10,000, is reported;
  `TypeIndex.admits` passes a plain note over by one lookup before any record is fetched).
  The commit hearing a drag of thousands makes no set of their ids (`TypeIndex` goes over the added and the changed shapes in two passes),
  which the renaming test above holds (a drag reads no record).
- A card's (`CardBenchmarks.swift`, `Budget.cardFrame`, `cardOpen` and `cardKeystroke`, what each holds and its runs said on it; [editor](editor.md)),
  the thread's CPU, `./build.sh bench` holding them and `./test.sh` only reporting.
- The command bar's (`SlashBarBenchmarks.swift`, `Budget.slashBarOpen`, `slashBarKeystroke` and `slashBarPickerOpen`, what each holds said on it;
  [slash commands](slash-commands.md)), the thread's CPU, `./build.sh bench` holding them and `./test.sh` only reporting:
  `/` with every note of a board of plain notes selected, the file changed between opens so what the selection offers is made again from its records,
  and a keystroke in the bar's field, which ranks the list kept for the selection and reads no record (debug builds' `SlashCommandState.recordsRead`);
  and the `@` typed on `/move-to`'s line in the bar (Mentions' field) with 1,000 notes selected on a board of 10,000 and five frames that take them,
  and a keystroke after it, the picker listing the five, each asked of `Drop` for the block of 1,000 (release:
  the `@` some 28 to 30 ms at a load of 6 and 42 to 48 at 14, within 50; a keystroke after it some 0.8 ms, within the picker's 2,
  since a command's rule is asked once a shape while the file stands); `/` itself some 25 to 35 ms with 10,000 notes selected (50) and a keystroke 0.2 to 0.3
  (2).
- Laid-out boxes' (`LayoutBenchmarks.swift`; [editor](editor.md)), the thread's CPU, `./build.sh bench` holding them and `./test.sh` only reporting,
  what each holds said on its `Budget` constant, with its runs: stretches naming gauges, and notes with rows through Types (the generated board of 10,000
  shapes, some 7,000 of them notes, plus a type of four text fields; every sixth note, every note or none an instance of it;
  each run on words nobody has measured, zoomed to fit); `typeEditReach`'s budget is three times the median where +4 was measured and 15 guessed.
  In `./test.sh` (debug, small) it also holds that each note with words, and rows or a mention, had its words measured exactly once,
  that the second frame measures nothing and that a field added to the type does not measure again.
  The words' height is not stored: it is paid once for each distinct text and width in a run of the app and never per frame,
  the realistic board (a sixth of its notes typed) pays some 50 ms on a first frame that already takes 100, and the worst board (every note typed,
  one a script drew) a quarter of a second once; storing it would put a number in every note's props that follows from Types' constant and from whether the note
  has rows, kept by every write of its words (typing, the model, draw and paste) with a migration and a fixture.
  If the worst board ever matters, the cheaper lever is the measure itself and it changes nothing on disk.
- What a commit costs a big board (`StorageBenchmarks.swift`, `Budget.storageCommit`, `storageCommitOverSmaller` and `storageCommitSlack`,
  what each holds and its runs said on it; [editor](editor.md), the document's storage), the thread's CPU,
  `./build.sh bench` holding them and `./test.sh` only reporting: on the generated board with the shipped list's services, a keystroke in a note,
  a note put on top, a drag event of five notes, a keystroke undone and redone and a note near the top brought to the front, each the median of 100 commits,
  and held to costing no more than 3 times (and 0.1 ms) what it did on the board a tenth the size;
  and the chunks a commit leaves shared with the board before it (all but one, for a note put on top).
  Release, 2026-10-29, 1,000 / 10,000 / 100,000 shapes, at a load of 3: a keystroke 0.024 / 0.024 / 0.029 ms, a note put on top 0.029 / 0.030 / 0.036,
  a drag event of five notes 0.033 / 0.033 / 0.040, a keystroke undone and redone (three commits) 0.066 / 0.065 / 0.082,
  a note near the top brought to the front 0.028 / 0.029 / 0.036 (the services' part of each most of it); the board copied whole by every commit, before,
  cost 0.23 for a keystroke at 10,000 and 2.2 at 100,000, 0.30 and 2.7 for a note put on top, 0.22 and 2.3 for a drag event,
  0.86 and 7.9 for a keystroke undone and redone.
  Run with `BENCH_SIZES=10000,100000` it reports the same on 100,000 shapes and holds no budget.
- Arrange's commands over many shapes at once (`RestackingBenchmarks.swift`, `Budget.restackMany`, 300 ms of the thread's CPU, what it holds said on it;
  [containers](containers.md), the replayed restacks), `./build.sh bench` holding it at 10,000 shapes and `./test.sh` only reporting:
  on the generated board with the shipped list's services, every shape brought to the front, sent to the back, brought forward and sent backward,
  every other shape brought to the front and sent to the back, and every tenth brought forward and sent backward, each one commit.
  Release, 2026-10-29, quiet, 1,000 / 10,000 / 100,000 shapes: every shape to the front 14 / 136 / 1,711 ms, to the back 13 / 133 / 1,738, forward 7 / 46 / 484,
  backward 3 / 28 / 300, every other to the front 7 / 68 / 854, every tenth backward 3 / 28 / 313; moving each in the stack in turn, before,
  took 2,583 ms at 10,000 to bring every shape to the front and 22,853 to send every tenth back a step (40 and 236 at 1,000: the square of the board).
- Formulas' (`FormulaBenchmarks.swift`; [formulas](formulas.md)), the thread's CPU, the main actor's part and the part off it apart (`cpu`),
  `./build.sh bench` holding them and `./test.sh` only reporting, what each holds and its figures said on its `Budget` constant:
  each is what the same commit costs more than on the same board with no formula on its types (`Shop`: customers, orders,
  an arrow from each order to its customer, the two types joined by a relationship), so what a commit costs without formulas is never in it.
  One order's total typed and one order's arrow drawn, among 1,000 customers (`formulaOneOrder`) and at one customer with 1,000 orders (`formulaAtHub`,
  `formulaArrowAtHub`, `formulaArrowAtHubOffMain`); a key in a value every formula reads (`formulaReadByAll`);
  a thousand orders that are each a share of one customer's total, summed once for them all (`formulaSharedOffMain`);
  a file of 11,000 formulas opened (`formulaOpening`, `formulaOpeningOffMain`); a shape dragged past a formula that goes by every order (`formulaDrag`).
  `TEST_FILTER="Formula benchmarks" ./build.sh bench` runs them alone.
- A keystroke in a field (`FieldBenchmarks.swift`, `Budget.fieldKeystroke`, what it holds and its runs said on it; [types](types.md)), the thread's CPU,
  `./build.sh bench` holding it and `./test.sh` only reporting.
  If a call's median passes 1 ms, find which service reads more than the one shape before changing the budget.
- What VoiceOver costs the canvas (`AccessibilityBenchmarks.swift`, `Budget.accessibleChildren`, 12 ms cold, and `accessibleChildrenAfterCommit`, 32 ms;
  [accessibility](accessibility.md)), the thread's CPU, `./build.sh bench` holding it and `./test.sh` only reporting:
  the canvas's children (`accessibilityChildren`) on the generated board zoomed to some 1,000 shapes in view, 500 kept, cold (a fresh canvas, no element made,
  the Tab stops' order kept) and after a commit that added a note, its frame drawn first (the commit puts the note on the end of the paint list,
  and the frame works out its extent: [drawing](drawing.md)).
  Release, at 10,000 shapes (1,226 in view), 2026-10-22: cold 7.3 ms quiet (7 to 12 busy),
  the core ranking every stop of the board by distance from the selection; after a commit 21.8 quiet (19 to 36 busy), since Selection, which claims the order,
  then puts the scope's Tab stops in reading order again (every stop of the board, kept between commits and shared with Tab).
  The first proposal, 4 ms, was set before Selection claimed the order and never run in release;
  the budgets are what release measures quiet with half again for headroom; rerun a failure on a quiet machine.
  What would bound it: keeping the order across commits that add, remove and move no stop (a text edit),
  or the core ranking the 500 it keeps first and the claim ordering only those, a change of the core's claim.
  Nothing of it runs unless an assistive app asks, so no frame pays for it.
- Lit open shapes (`OutlineBenchmarks.swift`, `Budget.litArrow`, 15 µs of the thread's CPU a tinted arrow in a frame at 10%, and `litArrowGrowth`, 2:
  a lit shape costs no more than twice as much at 8,000 lit as at 2,500; suite 31; [drawing](drawing.md)),
  `./build.sh bench` holding them and `./test.sh` only reporting (at 100 and 300): cables crossing over each other at every angle, all tinted.
  Each open shape is stroked in a path of its own; all in one path, 2,500 cost 408 ms (164 µs each) and 8,000 cost 23.7 s (2,963 µs each); one path each,
  24 and 70 ms (9.7 and 8.7 µs each).
- The whole reach's (`ReachBenchmarks.swift`; [neighbors](neighbors.md#the-hover)), the thread's CPU,
  `./build.sh bench` holding them and `./test.sh` only reporting, what each holds said on its `Budget` constant (`reachHopOne`, `reachHopOneHub`, `reachHover`,
  `reachWalk10k`, `reachWalk20k`, `reachWalkRows`, `reachLand20k`, `reachLand200k`, `reachLandFan20k`, `reachLandFan200k`, `reachPulseStep`, `reachFrame100`,
  `reachFrame10`, `reachFrameMoving100`, `reachFrameMoving10`); the shipped lights with the reach's settings of the benchmark's own
  (`ReachSettings(reducesMotion:)`: Reduce Motion's settling where a test wants it), a board of notes joined by arrows (a chain, a fan-out from one hub,
  a tree of ten to each).
  On a 10,000-shape board a hover costs the main actor some 0.35 ms for a few dozen reached and some 0.5 ms for a hub with all of them lit (the hop-1 lights;
  the reach landed adds 0.05); the engine's walk with its arrows between is some 50 ms at 10,000 reached and 100 at 20,000 off the main actor (the design
  proposed 60 ms at 20,000, the walk is about 5 µs a shape here), the main actor's part 0.13 ms; from row to row,
  over 400 APIs of 30 endpoints each calling two of the next API's (some 11,600 rows come in at, along 23,000 arrows),
  it is some 95 to 180 ms by the machine's load (2026-12-14), twice a chain of as many notes, each row having two arrows out,
  held to 300 (that day the walk of 10,000 notes was 51 to 56 ms against 46 to 49 for the one that went shape to shape);
  the landing with 20,000 lit is some 0.5 ms for a chain and 1.5 for a fan-out, with 200,000 lit (`BENCH_SIZES=20000,200000`, held to nothing) 1.2 and 20 to 27,
  the fan-out's being its hop 1, all of it lit at once; a pulse step is some 0.002 ms; the frame with the reach settled adds 6 to 39 ms at 100% and 12 to 43 at
  10% over the same frame unhovered, the machine's load deciding (the dim's own is `dimFrame100` and `dimFrame10` below).
  A frame drawn while the camera moves (a small pan before each frame, no rest: the core leaves the dim out until 150 ms after the camera last changed,
  `Style.dimCameraRest`, [drawing](drawing.md)) adds the lights alone, none of the dim's layers:
  1.35 ms at 100% and 1.38 at 10% in release (1,900 and 10,000 notes; run alone at load 4 to 9, 8.2 at 100% at load 11 to 18),
  held to 8 ms each (`reachFrameMoving100`, `reachFrameMoving10`); the settled frame's pan waits 150 ms on the harness's clock after each step,
  and so do the frames of `dimFrame100`, `dimFrame10` and `dimFrames`, so the dim they hold is drawn.
  The one-hop hover's hub and frame benchmarks are deleted (the Neighbors line above says which), so this suite's hub hover is the only hover measured.
  The run that counted (`TEST_FILTER="Reach benchmarks" ./build.sh bench`, alone, 2026-11-16, all five held): the hover,
  the walk and the landing as above (the 200,000 landing was not run again), the pulse step 0.001 to 0.002 ms,
  the settled frame 10.0 ms at 100% and 13.6 at 10% over the unhovered frame.
- Highlights' (`HighlightBenchmarks.swift`; [highlights](highlights.md)), the thread's CPU, `./build.sh bench` holding them and `./test.sh` only reporting,
  what each holds said on its `Budget` constant, in every style (it goes through `HighlightStyle.allCases`), at 1,000 and 10,000 shapes:
  what one adds to a frame while it is drawn, once it is still and as the view pans, one card at 100% (`highlightFrame`, 3 ms: the marker adds under 0.5,
  a card held up some 1 to 2) and twenty of them at 10%, with words to find a place for (`highlightFrameFar`, 6 ms: some 2 to 3, and 5 held up);
  what the view left, sliding away over the board, adds to a frame on the way somewhere far (`highlightTravel`, 6 ms at two pixels a point: some 3 to 4,
  over the same views with nothing sliding);
  and the command on the main actor, from what is named to the view on its way (`highlightCommand`, 12 ms: some 0.7 at 1,000 shapes and 6 at 10,000,
  going through every title of the file once a command).
  With all that a shape leads to asked for, half the file and an arrow to each, the main actor's part is some 0.9 ms at 10,000 shapes
  (`highlightReach`, 2.5) and the walk some 26 beside it; lighting it all on the board shown is some 0.1 (`highlightLights`, 0.5), worked out off it too.
  They draw into a bitmap with a window's pixels (BGRA), as large pictures are most of it: a picture goes onto one four times as fast as onto the other
  benchmarks' (RGBA), and there only as it is, at whole pixels.
  Laid between pixels, or at a strength set on the context, it takes four to six times as long: a card's shadows were 6 ms a frame and the slide 18 before
  they went by that (2026-12-27).
- A dim's frame (`OutlineBenchmarks.swift`, `Budget.dimFrame100` and `dimFrame10`; the thread's CPU,
  `./build.sh bench` holding them and `./test.sh` only reporting; [drawing](drawing.md)): what `Outlines.dim` adds to a frame over the same frame without,
  with 1,900 boxes in view at 100% (14 ms) and 10,000 notes in view at 10% (18 ms), held for the worst of none kept (3.9 and 7.2 ms),
  one in ten kept (4.1 and 7.3) and all kept in three bands (10.5 and 14.2); ten bands, reported, 31.5 and 35.2:
  a layer costs some 3.5 ms over the view whatever it holds.
  The design proposed 5 and 8 ms for a faded frame, which holds only for one layer.
- Many kept frames and many large tinted groups (`OutlineBenchmarks.swift`; [drawing](drawing.md)): `Budget.dimFrames` (25 ms):
  a dim over 48 frames in view at 100%, every one kept under full strength, adds 8 ms with one strength and 12 with alternating strengths (a layer each,
  clipped to the frame; a layer of the whole view each would be some 170 ms, 3.5 ms apiece); `Budget.tintedGroupsFrame` (1.5 ms):
  twenty tinted groups of 2,000 shapes, or of as many rows (a request followed lights rows),
  on 20,000 boxes with some 20 in view add 0.5 ms to a frame (the sets of the groups' ids made once and kept; with the cache held to four lists,
  each frame made all twenty again, 2 ms).
- Finding shapes by where they are (`SpatialBenchmarks.swift`, `Budget.searchGrowth`, `searchSlack` and `searchAfterAdd`; [drawing](drawing.md)),
  the thread's CPU, `./build.sh bench` holding them and `./test.sh` only reporting: a view's worth of rect and a point searched on the generated board
  (`editor.paintOrder(in:)` and `editor.shape(at:where:)`: 21 to 28 shapes found, some 3 to 4 µs each at 1,000, 10,000 and 100,000 shapes),
  held to 3 times the smallest board's and 10 µs over, so a pass over every extent, ten times the cost at ten times the shapes, fails;
  the first search after a commit that added a note (`searchAfterAdd`, 0.25 ms: its extent worked out and filed,
  some 7 µs at 1,000 and 10,000 shapes and 30 at 100,000), against the first search after a deletion, which builds the paint list and the grid again (reported:
  0.4, 4.2 and 48 ms), and the first search after the list is built, which makes the grid (reported: 0.1, 0.8 and 9 to 12 ms).
  Run at other sizes, reporting only: `BENCH_SIZES=1000,10000,100000 BENCH_SUITE=27 build/release/BenchmarkTests/BenchmarkTests` (`BENCH_SIZES` sets the sizes
  of the size-driven benchmarks, which then hold to no budget, and `BENCH_SUITE` is a suite's place in `main.swift`'s list; `TEST_FILTER` picks tests by name).
- The issue walk's (`IssueWalkBenchmarks.swift`, `Budget.issueWalkGather10k`, `issueWalkStep`, `issueWalkCommit`, `issueWalkReorder`, `issueListStep`,
  `issueListCrossing` and `issueListCommit`; [validation](validation.md)), `./build.sh bench` holding them and `./test.sh` only reporting,
  on the generated board with one titled note in ten given a title past the schema's 80 characters (a warning each: 34 stops at 1,000 shapes, 347 at 10,000):
  All Issues gathered, validation having read the board (`walk.begin(.all)` to its first stop: the query for every shape with an issue,
  then each one's issues read from the engine's cache and the rows sorted in board order), the main actor's time in all,
  budgeted 6 ms at 1,000 and 50 at 10,000 (measured 2026-10-30, release, on a busy machine: 1.8 and 17.8 ms,
  the query's answer a further 1.8 and 15 off the main actor); a step from stop to stop on the board shown (the row found, the shape selected,
  its Issues tab chosen, VoiceOver told), budgeted 0.2 ms (measured 0.015 to 0.02 at either size).
  What the walk adds to a commit of one note's title while it runs (`Budget.issueWalkCommit`, 0.3 ms over the same commit with no walk:
  it hears the changed shapes, what the rules affect and the rows among them).
  And what it adds to a commit that adds a note (`Budget.issueWalkReorder`, 0.5 ms at 1,000 shapes and 1 at 10,000 over the same commit with no walk:
  every row's board order key is taken again from one snapshot; measured +0.02 and +0.08 ms, release, 2026-10-31, 34 and 347 stops).
  A step to a stop on another board shows that board first and costs what entering it does.
  And a step with the issue list open (`Budget.issueListStep`, 16 ms at 1,000 shapes and 20 at 10,000,
  the panel in an unshown window and the run loop's turns that draw it counted; measured 7.7 to 8.3 ms open and as much closed, release,
  over the generated file in three boards with a warning on one note in ten: 293 stops with 141 lines in the table, 2,953 with 176),
  which holds that the list costs the rows of the board shown and a head for each other, never the file's stops.
  A step across a board with the list open (`Budget.issueListCrossing`, 50 ms at 1,000 shapes and 170 at 10,000, each direction held apart:
  over a seam between two neighbouring boards of the walk, one the board of the most stops, as `issueListCommit` picks,
  forward onto the board after the seam and back onto the one before it, each folding the board it leaves and building the rows of the one it reaches,
  whose table is laid out; measured (release, 2026-10-31, three runs at a load of 2.5 to 3) onto the board of 138 stops 27.3 to 27.8 ms at 1,000 (the slowest of
  21, 31 to 33) and onto the board of 1,390 47.3 to 48.4 at 10,000 (74 to 76), and off it onto the small board of 17 and of 173 stops 24.2 to 24.5 (25 to 26)
  and 108.4 to 109.9 (111), against 10 within a board: leaving the big board costs more than entering it,
  so the budget is the dearer direction's with half again) holds that the table has the heads and the board reached's rows after each crossing, no more,
  and reports both crossings apart from the within-board median.
  And a commit of one title with the list open on the board of the most stops (`Budget.issueListCommit`,
  10 ms over the same commit with the list closed at 1,000 and 16 at 10,000, the run loop's turns that draw the list counted; measured +4.8 and +8.3 ms,
  release, 2026-10-31, over 2 ms closed): `textRevision` is bumped by any commit that writes more than moves,
  so the unfolded board's items are made again and the rows in view drawn again.
  Run alone: `BENCH_SUITE=30 ./build.sh bench` (its place in `main.swift`'s list).
- A move that keeps arrows through pills (`MoveBenchmarks.swift`, `Budget.moveCrossingArrows`, 80 ms of the thread's CPU,
  `./build.sh bench` holding it and `./test.sh` only reporting; [moving](moving.md)): `/move-to` for 100 notes onto a subboard's board with 100 arrows crossing
  the edge (50 start at a note that moves, 50 at one that stays, each to a note of its own, so a hundred pills are made, landed and put down),
  over a board of 10,000 generated shapes, the commit and going there, against the same move with no arrow among the notes.
  Never measured before the pills: set to what a release build did, 2026-11-07, 37 ms at 10,000 shapes (23 at 1,000) against 9 (5) for the move alone,
  some 0.3 ms a pill: the landing among the board's solids (a grid of the origin board, which the movers are left out of, is made once,
  as is the destination's) and the pill's making and writing; the budget is some twice what a quiet run took,
  since the same move took 46 to 56 ms with the machine's cores busy.
  The same move onto a board of as many shapes as the one it leaves is held to `Budget.moveCrossingArrowsCrowded`, 160 ms (78 at 10,000 shapes, 28 at 1,000;
  the destination's containers are read once, not once an arrow, which a destination of 10,000 would otherwise scan 50 times).
- Keys (`KeyBenchmarks.swift`, K3; [engineering](engineering.md), [arrows](arrows.md)): a pan's frame at 100% over 100 keys between four 40-row tables,
  the generated board's shapes away (`Budget.keyPan`, a frame, 16 ms; release 2026-11-07, 8.7 ms at 1,000 shapes and 9.1 at 10,000);
  a pointer moving over a 200-row table, the row under it found by halving and its two dots drawn, with the frame (`Budget.rowHover`, 4 ms; 1.2);
  and a table with 100 keys deleted on a board of 10,000 shapes, the commit, its keys counted (`Budget.keyedTableDelete`, 20 ms; 1.3 and 6.7,
  the one pass over the board's arrows).
  Each never measured before keys, set from those runs.
  And K4's level keys: a pan's frame at 100% over 450 arrows between four 40-row tables, each three ways (plain arrows between the rows' points,
  free at both ends, worked out again by each render; the same bound to the rows on no channel, level curves drawn from what they keep; keys,
  with their marks and the columns' link marks): the level arrows at most `Budget.levelArrowsSlack` (2) times the plain ones (31 ms against 26 to 27 under a
  load of 19 when set at 1.3: Core Graphics rasterizes a short cubic about half again as slowly as a line, a probe of 450 strokes 14 to 16 ms against 9 to 10;
  nothing is worked out per frame; 19.4 to 21.2 against 10.8 to 11.6 on 2026-11-09, all of it Core Graphics stroking the kept paths the bundles give level
  arrows sharing rows, K17's fans and U12's partings, which the plain arrows' 66 ms hid from K17 on: bound to the tables as wholes,
  the 150 between two tables were one path to the bundles, bowed apart into arcs thousands of units across, so the plain arrows are free at the same points now,
  straight lines, and the budget moved from 1.3), and the keys `Budget.levelArrowsFrame` (50 ms; 19 quiet and 41 to 43 under that load, release, 2026-11-07,
  the marks and link marks some 12 of it).
  Both never measured before, set from those runs.
  And a table with 150 of those 450 arrows moved a unit and drawn, the three ways again, nearly every column nullable (a bar and a circle,
  the line cut inside it): the keys within `Budget.keyedTableMove` (60 ms; 36 to 40 quiet and 46 to 50 under load,
  against 20 to 22 for plain arrows and 27 for level ones), and the move with the 450 arrows' geometries worked out again, no frame,
  within `Budget.keyedTableRelay` (17 ms, moved from 15 on 2026-12-20 for asking whether each arrow's ends are marked to go,
  14.4 to 15.0 against 12.6 to 13.0 without; 2.5 for keys, 1.9 level, 1.3 plain when set; the fix landings' level stubs, partings,
  run columns and marks said once a run, U9, U12 and U13, made keys 8.5 to 11.7 on 2026-11-09, some 70 µs a key,
  inside a move and its frame of 33 to 37.8 against 28.2 level (the plain arrows, free, stay as the table moves), so the budget moved from 10):
  the cost of laying keys out again is a few milliseconds, the rest of a drag's frame the rasterizing of the marks and link marks, as a pan's is.
  Both never measured before, set from those runs.
- Constraints' (`ConstraintBenchmarks.swift`, `Budget.constraintCommit`, `constraintCommitOverSmaller`, `constraintCommitSlack`, `constraintHint`,
  `moveToMenu` and `moveToPicker`, what each holds and its runs said on it; [constraints](constraints.md)), the thread's CPU, release,
  `./build.sh bench` holding them and `./test.sh` only reporting: the generated board with three frames beside it,
  each holding three notes and a constraint of its own (`sticky-note`, `:not(subboard)`, `[title]`: three standing queries over the whole file,
  answered before the timing and again, for what each commit asked, before each run), and a commit of a few shapes on it, the median of 100:
  a keystroke in a note of the board, a drag event of five notes, a note put on top, a note put in a constrained frame, a keystroke in a note inside one,
  each held to 0.3 ms (measured 2026-11-15, release, quiet: some 0.05 to 0.16 ms in two runs alone on both sizes,
  0.05 to 0.08 in a reviewer's) and to three times what it costs on 1,000 shapes plus 0.1 ms, so a walk of the board (the index asking the places' members,
  a standing query asked again of every shape) fails it; and the hint of a drag over the frame that refuses the dragged note (a note with no title over
  `[title]`'s frame), the median of 21 events, held to 0.2 ms (some 0.03 to 0.05 ms), with the same ratio over the smaller board;
  and Move To ▸ (the selection's menu) and the `@` on `/move-to`'s line in the command bar, a commit between runs,
  with 300 notes selected beside twelve frames and two subboards, each place asked of `Drop` for the block (`MoveBoard`:
  four frames accept only notes and one no subboards anywhere inside, which the notes pass, so each of those places' judge is asked of all 300;
  one accepts only titled shapes, refusing them, so it is neither listed nor offered; one subboard accepts only notes), the median of 11, held to 50 ms each,
  and the same board with no place constrained (measured 2026-11-16, release, quiet: some 29 to 31 ms constrained and 22 to 24 with none, both held,
  on 1,000 shapes and on 10,000 alike, where the same board took 21 to 22 before Constraints, e7c62ce0; the judge works out each arrival's places on its own,
  some 8 ms here, left so since nobody feels it).
  Run alone: `BENCH_SUITE=33 ./build.sh bench` (its place in `main.swift`'s list).
- A full page (`PageBenchmarks.swift`, suite 46; `Budget.pageOpen`, 200 ms, `pageScroll`, 16, its slowest frame twice that, `pageStep`, 24,
  `pageFilter`, 50, and `pageWrite`, 90; [full page](full-page.md)):
  an API of 200 endpoints and of 2,000 opened in a window of 1,200 by 800, the thread's CPU, the whole window drawn into a bitmap each time
  (some 7 ms of every figure, where the screen draws only what changed), release, 2026-12-27.
  Of 2,000: opened in some 80 ms, a frame of a scroll (120 points on, a fast flick's) 13, the slowest 15, ↓ down its list 16, a letter in its filter 24,
  a word written 54 (its rows, their places and its list read again); of 200, 53, 12, 15, 15, 23 and 35.
  It fails if more than 40 forms are made: only those in view and just past it are.
  Before an API's paths were read once (`APIPaths`) and a part's words only when asked, 2,000 opened in 340 ms and a letter in the filter cost 165.
- The GitHub kit (`GitHubBenchmarks.swift`, suite 45; `Budget.gitHubFrame`, a frame's 16 ms, `gitHubCommit`, 2, and `gitHubChange`, 10;
  [github](github.md)):
  1,000 pull requests' cards among 10,000 shapes, every one's facts known, the thread's CPU, release, 2026-12-25.
  A frame at 100% (some 24 cards whole) 7.9 ms, and at 12%, all of them as bars, 6.2.
  At 40% over a hundred are in view, whole: 29.6 ms, told and not held, nearly all of it each one's shadow and pill, as any titled kind's.
  It was four times that while a card's three marks were drawn as symbols, which AppKit works out again at every draw (`CardSymbols.draw` keeps them as pixels).
  A commit that moves a card costs what a note's does; one pull request changing on GitHub costs 5.2 ms, once, out of any frame.
- The Prompt kit (`PromptBenchmarks.swift`, suite 48; `Budget.skillsOpen`, 150 ms, `skillsKey` and `skillsElsewhere`, a frame's 16; [prompts](prompts.md)):
  30 skills of 10 files each and 50 prompts in a window of 1,440 by 900, the thread's CPU, release, 2026-12-28.
  Its 303 KB file is decoded, put in place and drawn at 50% in 50 ms; a frame at 100% takes 9.9 ms, a key typed in a page with the frame after 10.6,
  and a move of a shape away from every skill 10.1.
  A prompt of 60 turns, each opened (20,160 points tall; `Budget.threadWord` and `threadKey`, a frame's 16), 2026-12-29: a word come to its last answer
  7.2 ms and a letter of the reply 9.8, each with the frame after.
  It's on a skill, with a note filled into every turn and each answer's message and reads kept, as a run leaves them.
  A turn that was sent is worked out once, what has changed is kept while only the box is typed in, and a button that's off is drawn faint in a layer of
  its own size: without a size the layer is the frame's, 10 ms of every word that came.
  The same talk's full page in a window of 1,200 by 800 (`Budget.threadPageWord` and `threadPageKey`, three frames' 48): a word come to its last answer
  and a letter of the reply each cost the page read again, one block laid out and the whole window drawn.
  21 and 15 ms (2026-12-29, the card's two 7 and 8 in the same run).
  On a busy machine, where the card's read 17 to 20 ms, they read 33 to 51, and laying the whole page for each, as before, 77 and 84.
