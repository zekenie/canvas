# Formulas: the build contract

What every builder works from. `S` below is `/private/tmp/claude-501/s/943314954905/scratchpad/formulas`.

| File | What it is |
|---|---|
| `S/doc/design.md` | The approved design. It wins on what people see; this file wins on how it is built. |
| `S/doc/formulas.md` | The drafted skill page: the language in full, with its messages |
| `S/doc/skill-lines.md`, `S/doc/touch.md` | What the skill's pages gain; the files by landing |
| `S/mock/src/ui.js`, `reach.js`, `style.css` | The approved mockup: how a row is written, what lights and how strongly. Read it as the specification of looks and behavior. |
| `S/mock/out4/*.png` | The approved pictures, 2x |
| `S/maps/*.md` | Maps of the code from before the build (line numbers are old) |

A name below may be bettered if every use in your piece follows; a meaning may not: say so in your report instead.

## Rules for every builder

- Work only in the clone you are given, on its branch `formulas`, and commit there in small steps whose messages lead with why. Never touch the main checkout, other worktrees, other clones, or other folders. Never push.
- The repository's CLAUDE.md and the topic files it maps are the law. Read the topic file of every subsystem you touch, and the sections of `docs/plugin-system.md` it names, before you write. `.claude/rules/formulas.md` is this feature's.
- Warnings are errors. Conformances to the core's protocols go in extensions. Documents change only through `editor.transact` with the name a person would call the step. Nothing per frame walks the board. Nothing in the app prints a key or secret.
- Comments say what a reader needs and no more, in the plain style of the files around: present tense, no "we", no history of how the code came to be, no mention of landings, of this contract or of a mockup. The same for tests' names. App copy is terse, with no instructions in it.
- Write the code a careful reader would want: no layer, option or parameter nothing uses, no special case for an example. Reuse what is there. If two places would say the same thing, say it once.
- Tests: never the network, the pasteboard, the app's socket, the person's Claude Code; close the `BoardDocument`s a test edits; every `Suite` is passed to `runTests` in its `main.swift`. A time budget is thread CPU time (`threadCPUTime`). There is no `expectNil` in TestKit.
- `./test.sh <Targets>` builds and runs the targets named (`TEST_FILTER=substring` runs some; a wrong target name runs nothing). `./build.sh audit` checks the module graph. One build or test run of yours at a time; never `./build.sh bench`. The machine is shared and busy: a build can take minutes, so give the command a 600000 ms timeout or run it in the background, and read code while it goes. Never copy a build folder with `cp`: the compiler's records hold the paths of the folder they were made in, and stale objects get linked. `S/build/clone.py FROM TO` (names of one letter) copies a clone rightly, if you need a second one (to see how something was before your change, say); take a letter nobody has, and remove it after.
- A test that measures time may fail because the machine is busy: `relationshipLanding` and `farPick` in TypesTests fail on main's base too. Say it, don't chase it.
- Leave alone what other builders own (each section says whose files are whose). `Package.swift`, `docs/plugin-system.md`, `.claude/rules/formulas.md` and `CLAUDE.md` are shared: change only your own lines or section, so they merge.
- Look at what you made: draw it into a picture (the gallery, or `renderBitmap` written out as a PNG under `S/build/shots/<your piece>/`) and compare it with the approved picture. A face is done when it looks right in both appearances, at 1x and zoomed out, not when its tests pass.
- Before you report: the audit passes, your targets' tests pass with their output read, and what you did not do, changed from this contract, or could not verify is listed plainly.

## Words used here

- **Slot**: what a formula fills on a shape, by name: a value's key (`averageOrder`), or `$` and a property's name (`$color`).
- **Cell**: one slot of one shape.
- **Giver**: the shape whose formula others show: a type.
- **Key** (`FormulaNamesKey`): a list of givers. Shapes with the same key answer to the same names.
- **Slip**: a mistake in the formula itself, the same for every shape it is for.
- **Answer**: what a formula came to on one shape. **Working**: what it read for that.

## What is built already

Read `.claude/rules/formulas.md` first; this is the index.

**The engine** (`Sources/Formulas/`, module `Formulas`), on `editor.formulas` (`FormulaIndex`; nil without `FormulasPlugin`):

| Call | Gives |
|---|---|
| `answer(of: shape, slot)`, `answers(of: shape)` | `FormulaAnswer?`: `outcome` (`.value(FormulaValue)` or `.problem(FormulaProblem)`), `source` (`.own`, `.giver(id)`), `nothing` (what a blank one says: `no orders`, else `–`). Nil where nothing formula-made shows there (a typed value does), or before the first answer has come. |
| `covered(of:_:)` | what stands under what shows |
| `sources(of: shape)` | which slots a formula gives, and whose it is, before any answer has come |
| `formula(of: shape, slot, from:)` | the formula that shows there, worded as a person reads it |
| `shapes(filledBy: giver, slot)` | the shapes a type's formula shows on |
| `problem(ofGiver: giver, slot)` | a type's formula's own slip, once |
| `problem(with: text, for: key)` | what is wrong with a text as it is written, with a hint; asks no shape |
| `bound(_:for:)`, `worded(_:for:)` | typed to kept (ids for names); kept to read |
| `likelyKind(of:for:)` | what a formula most likely comes to (`FormulaKind?`), for whoever makes a value for it |
| `working(_:filling:on:) async` | `FormulaEvaluation?`, whose `working` has, for each part that reads (by range): `reads` (`items`: value, shape, the arrow it came `via`; `turnedAway` by which test; `without` and what they had instead; `arrows`) |
| `names(for: key)` | `FormulaNames`: values (key, label, kind, formula) and rows |
| `key(of: record)`, `typed(_:on:)`, `typedKeys(of:)` | what Types told it |
| `onChange { change in }` | `FormulaAnswersChange`: `slots: [ShapeID: Set<String>]`, `isSettled` |

`FormulaValue.shown(today:grouped:title:)` and `FormulaValue.shown(number:grouped:)` write values. `FormulaText(text, names:, order:)`: `.labelsFirst` is what a person typed, `.keysFirst` (the default) what is kept, or written beside keys (JSON, a script). `FormulaTree(reading:)` throws a `FormulaProblem` for a text that can't be read. `FormulaProblem`: `kind` (`.slip .unfinished .value .unfit .loop .waits`), `short` (`loops`, `waits for Test`), `message`, `hint` (as it would stand in the formula), `advice`, `line` (message and hint joined, for a face), `range`, `shapes`.

Answers land later on the main actor, in the turn of the commit where they can be had in 1 ms. `editor.answersAtOnce` editors (a picture, a rehearsal) work them out as they are asked for.

**What the plugins that draw values share with whoever lights them** (`Sources/Formulas/Showing/`), neither knowing the other:

- `FormulaCell(shape, slot, .value | .formula)`; `FormulaPlace(slot, rect, content)`; `registrar.forShapes(holding: P.self) { $0.formulaPlaces { editor, record in [...] } }`; `editor.formulaPlaces(of: record)`, `editor.formulaPlace(of: cell)`.
- `editor.formulaLight` (`FormulaLight`, observable): `marks: [FormulaCell: FormulaMark]`, `focused: FormulaCell?`, `steps`/`step(by:)`. `editor.formulaMark(of: cell)`.
- `FormulaMark(part, strength:)`: `.answer .read .left .trouble`. `FormulaMarkLook(mark, isBlank:, onDark:)`: `ink`, `quietInk`, `draw(around:corner:in:)`.
- `FormulaPiece.of(text, problem:)`: a formula in pieces to write out: `.reference(range)`, `.words`, `.quiet`, `isWrong`.

**The pointer on part of a shape** (Selection, `Parts` and `Spots`): `registrar.shapeSpots(at:) { editor, record, worldPoint in id? }`, `editor.hoveredSpot: ShapeSpot?` (settable by a hosted view the canvas can't see the pointer over), `editor.shapeSpotsDidChange()` when places moved with no commit. While a spot is hovered, Neighbors' own light stays dark.

**The core**: `TintedOutlines(color:shapes:ring:width:dashed:)`, `Outlines.dim` (`Dimming(focus: [ShapeID: CGFloat])`).

**Types** has: `TypeFormulaBook` (the keyword `x-canvas-formula`, the directive `$formulas`), `FormulaKinds` (which fields take one), `TypeFormulaNames` (what it tells the engine), `FieldBook.shown(of: record) -> ShownValues` (typed values with answers laid over), `FieldDefiner.formula(ofField:in:)` / `setFormula(_:ofField:in:)`, `Checks/FormulaIssues` (a field that takes none, a definition that drops its parent's), completions and checks in the Schema tab, the mapping of ids on a copy.

**What nobody has built**: what a row shows; what resting does; the issues of a slip, a trouble and a loop; `canvas draw` and `canvas query`; the form; what the model writes.

## Landing 1, and what is not in it

**A type's field.** A formula gets onto a type by its words (the model), its schema, or `canvas draw`. Every shape of the type shows its answer, which follows the board. Resting on one shows what it read. It is complete when the Customer board works in the app.

Not now, so leave no hook for them: a shape's own formula, values on a shape with no type, values on a frame's tab, a card's foot or a plain arrow's pill, typing over an answer, writing a formula in place, suggestions, `$color`, `$title`, rules, `canvas calculate`, `--fields computed`, `:typed-over`.

## The seams

1. **Who says where, who draws, who lights.** The plugin that draws a shape's values says where each stands (`formulaPlaces`) and draws a lit one by its mark. FormulaFaces works out which are lit and sets `editor.formulaLight?.marks`. A value's place is its words with 4 pt to each side and 19 high in a 22-high row, so the 1.5 outlines of two neighbors just meet. The answer looked at is a filled purple box with white words; what was read, an outline; what was left out, a thin gray line; trouble, red (`FormulaMarkLook` has all of it). A type's own formula row is a place too (`.formula`), never marked.
2. **The type's name opening out.** `TypeChips` tags each chip with the type's id (`AdornmentTag(ShapeID)`), so FormulaFaces finds the giver's chip with `editor.adornmentFrames(of: shape).first { $0.tag == AdornmentTag(giver) }` (its rect and tint) and the end of the line of chips from the other frames. It draws its own pill as an overlay (`CanvasOverlay`; overlays are never dimmed).
3. **Keys.** An answer has the keyboard in one of two ways. In a note being edited its row is a stop: RowsView sets `editor.formulaLight?.focused`. On a note that can't be edited, and on a type's own note, its row is a part (⌥Tab): a `ShapePart` whose id is the `FormulaCell`. FormulaFaces looks at the first of `editor.focusedPart?.id.base as? FormulaCell`, `editor.formulaLight?.focused`, `editor.hoveredSpot?.id.base as? FormulaCell`. ← and → on an answer that has the keyboard go to `editor.formulaLight?.step(by: -1 / 1)`, false handing the key on (a part by `ShapePart.adjust`, with `step.adjacentDirection`).
4. **The pointer.** FormulaFaces contributes the spots: the cell of a formula (`sources(of:)`, or a type's `.formula` place) under the pointer. The canvas can't see the pointer over a note's hosted editing view, so RowsView sets `editor.hoveredSpot` itself there. Whoever moves places with no commit calls `editor.shapeSpotsDidChange()`.
5. **An answer reads as a typed value of its field would**: a date as `Mar 3, 2026` (`FieldText.shown`), a choice by its option's label, yes or no as the box, a number by `FormulaValue.shown`.

## Rows

Owns `Sources/Types/Rows/*`, `Sources/Types/Fields/RowList.swift`, `Sources/Types/Fields/ShownValues.swift`, `Sources/StickyNotes/NoteLayout.swift`, `Sources/Types/IsA/RelationshipPill.swift`, their tests, and new `Tests/CompositionTests/GalleryFormulas.swift`. Pictures: `o-still.png`, `o-rest.png` (Acme and the Customer note), `s-type.png` (the type notes), `d-red.png`. Functions to read in `ui.js`: `fives`, `nothing`, `answer`, `inked`, `typeRows`, `shapeRows`, `valueRow`; in `style.css` the row's inks.

What to build:

- **On a type's note, a field with a formula says the formula where its kind would stand**: `= avg(orders.total)`, right-aligned beside the name when both fit with 26 pt between them, else on lines of its own under the name, left-aligned with the names and wrapping at words. It is worded for `FormulaNamesKey([type])`. What it reads is in full ink, the `=` and the rest quiet (.6), quoted words .8, a slip underlined wavy red (`problem(ofGiver:)` tells that there is one; `problem(with: worded, for:)` words it and says where). One left half written (`x-canvas-draft`) shows in the place of the formula, marked.
- **The note grows for it.** Today `RowsExtent` is only a height and `RowGeometry` takes every row as 22 high; a formula's lines make the height depend on the width. Let the extent carry what has to be measured (it stays `Hashable` and `Sendable`) and answer a height for a width, which `NoteLayout.size` and `blockTop` ask; give `RowGeometry` a height per row. The extent taken while a transaction runs (`RowBook.extent(of:reading:)`, `RowList.count(of:own:)`) counts formulas' lines too. Nothing lays text out twice for one width, and a board of notes with no formula costs what it did.
- **On a shape of the type, the answer**: a quiet `=`, 4 pt, then the value in ink. A blank one is `= ` and `answer.nothing`, quiet. Yes or no is the box after the `=`. Trouble has no `=`: `short` in the red of a wrong value, or faint where it only waits. Nothing at all until the first answer has come. A value typed where a formula gives one shows as typed, and is edited as any typed value is.
- **Answers that land** relay and redraw the notes whose slots moved, and only those (`onChange`); a row that changes size, height or place calls `editor.shapeSpotsDidChange()`. What `RowBook` keeps per shape is let go for the slots that moved. No walk of the file, in a frame or on a landing.
- **Lit values.** `formulaPlaces` for every value a note draws, typed ones too (what formulas read), a relation's pill left out, and a type's `.formula` rows. Where `editor.formulaMark(of:)` gives a mark the value is drawn in its look, box and ink, in the render and in the editing view alike.
- **Numbers of one field are written one way.** Once any shape of the type shows 10,000 or more (or -10,000 or less) in a field, typed or worked out, all its numbers have separators, `8,146` beside `28,649`; where none does there are none, so a year stays `2026`. Kept by field (the type that gives it, and the key) from each commit's changes and `onChange`, taken up in slices as a file opens (as `FieldChecks` does its whole-file run), never by walking the file in a frame. A field that turns one way or the other redraws its shapes. The field being typed in shows the digits. Say it in one place, so the panel's form (built after this, by somebody else) asks the same, and find (`Engines/FieldFind.swift`) finds a number with separators or without.
- **An answer is a still stop**: the row takes the focus in its turn (Tab, ↑ ↓), does nothing on Return or on typing, and lights (seam 3). The same on parts. VoiceOver: `average order, 48.5, worked out`; a problem's whole message in place of the value; on a type's row the formula, `average order, worked out: avg(orders.total)`, and its slip.
- **Zoomed out** a row is a bar, as today, one for each row however many lines its formula takes.
- **An arrow's pill and its card** (a relationship type's field with a formula) say the answer the same way: `=`, and what trouble says.

Tests: rows, extents (a property test: the extent's height at any width is what the rows drawn take), what a landing redraws and relays (counted), grouping turning both ways, places against what is drawn (the pixels inside a place hold the words; outside none), key walks (the note's, a locked note's parts, a type's parts), VoiceOver. The gallery: the Customer board still; lit (set `marks` by hand as the resting will: the answer, two read, one left out); blank; a loop; a type's formulas beside, under, wrapped, with a slip; a wide and a narrow note; light and dark; zoomed out.

## Faces

Owns the new module `Sources/FormulaFaces/` and `Tests/FormulaFacesTests/`, their lines in `Package.swift` (platform; `ships` lines after `Types.TypeFormulasPlugin`), and what the core gives an overlay (`Sources/Canvas/Rendering/Overlay.swift`, `CanvasEditor+Drawing.swift`, `Sources/Adornments/AdornmentOverlay.swift`). It imports no product module, nor Types: its tests use a kind of their own that says where its values stand and draws them by their marks. Pictures: `o-rest.png`, `d-rest.png`, `d-launch.png`, `d-total.png`, `s-type.png`, `d-red.png` (color is later; the dimming is the same), `where.png`. In `ui.js`: `light`, `spot`, `tell`, `edges`, the pointer handlers; all of `reach.js`.

What to build:

- **What is looked at** (seam 3). By the pointer it lights after 150 ms of rest and lets go 150 ms after the pointer leaves the shape it is about, its pill and its answer; going from one answer to another waits the 150 ms again, with the first still lit. By keys it lights at once and lets go as the focus moves off. A commit, a landing or a move of the view while it is lit works it out again in place, with no flash. Escape, a press on the canvas, a session starting (a drag) or editing starting by the pointer lets it go. Clocks are `editor.scheduler`'s. Check `ReachStyle.release` in Neighbors: going from a shape's own reach to its answer, or back, the board never flashes undimmed.
- **What lights, and how strongly**, is `reach.js`, worked out over `working(_:filling:on:)`: what each part read at full strength; under `max`, `min`, `first`, `last` only what gave the answer, the rest ×0.3; what was read was itself worked out from something, ×0.85 a level, at most six levels, never back on the same shape; under `count`, `any`, `all`, `unique` the shape's title is marked and not a value (a 1.5 ring around its title pill's frame, found through Adornments; nothing where it has none); what a test turned away or had nothing to give at ×0.62, marked `.left`, its arrow dashed or, where no arrow led there, its outline dashed `#b5b5b5` 1.5; read anywhere wins over left out; the strongest wins. A loop: its shapes and the arrows between them red. A shape that waits: the one with the trouble, and the arrow there. Keep the pure part (from workings to strengths) apart from the editor and test it as data. Bound the work: the first level whole, and of what lies deeper at most 400 workings, the strongest first; a newer look drops an older one's, and a look whose board changed is worked out again.
- **How it looks.** Everything else sinks (`Outlines.dim`): a strength `s` in the reach keeps `s`, as the mockup's .3 + .7 s does, since the core's floor is its own (.30 on the dark canvas, .45 on the light). An arrow that led to something is stroked `#b851fd` (dark; `FormulaMarkLook.color` has both) 2.6 + 2.1 s wide; one left out 1.5, gray, dashed. Changes fade over 160 ms, none with Reduce Motion (as Neighbors' do). The dim takes the chips and pills of dimmed shapes with it: `OverlayContext` says the opacity a shape is drawn at, and `AdornmentOverlay` draws a shape's chips at it, but only for a dim that asks (an option on `Dimming`, off by default, so Neighbors' approved look stays as it is).
- **The giver's name opens out to say the formula**: a pill after the chips. 22 high, radius 11, 9/10 padding, 13 pt, a 1 pt border and the soft shadow; in the giver's chip tint (`AdornmentTint.lightFill`, `lightLine`). `= ` and what is between in white .65, quoted words .85, names white with a 1.5 purple underline (the light appearance has its own inks: take them from the chips). Where an answer can't be worked out it says why instead, in red (`message`). Where it stands is `spot()`: 4 pt after the last chip if that is clear of other shapes and inside the window (8 pt margins); else on a line of its own 6 pt above the chips; else 6 pt under the shape; and it keeps the side it stood on. A value of the shape's own that the formula reads and that stands nowhere on the board is said after its name. It opens in 160 ms from 8 pt to its left. A formula longer than the window's width wraps inside it.
- **One name by itself.** With the pointer on a name in the pill (the light holds), or stepped to by ← → (seam 3: set `formulaLight.steps`; the whole, then each name in order, stopping at the ends), only what that name read is lit, the others ×0.3, the other names quiet. Only where the formula has more than one.
- **Resting on a type's own formula** lights the type's note and every shape it fills (`shapes(filledBy:)`) with what each read itself (one level), no pill and no filled box; at most 400 workings, those in view first.
- **A loop's pill** (`Design, Build and Test wait for each other.`) pressed selects the arrow that closes it, ready for Delete; by keys, Return on the answer does.
- **What was read past the window's edge** is counted there, `3 more ›`, `‹ 2 more`, and above and below likewise: shapes of strength .35 or more, not left out, whose middle is out of the part of the canvas the panels leave. A click brings what was read into view (zooming out no further than it needs, never in), with one Back step to return. By keys the same is a menu item beside Find's and the issue walk's in Go, enabled while an answer is looked at. A shape read on another board lights the card on this one that holds it, if there is one.
- **Issues**, through Validation (`ColorValidationPlugin` is the pattern): an error on a giver for a slip in its formula (`line`, where in the value it is, if Validation can say); an error on each shape of a loop, and on a shape whose own values are the trouble (`Total’s cost is “soon”, not a number.`, `Region is East or West.`); nothing on one that only waits, or waits for its first answer. What each commit rechecks is what the change names. `:invalid` waits for answers by itself: the engine is one of Topology's settling sources.
- **VoiceOver**: an answer lit by keys announces its formula and how many it read; a name stepped to, its name and what it read.

Tests: the reach as data (port the mockup's checks: `S/mock/check.js`, `S/mock/boards*.js`), timers on the manual scheduler, pointer and keys, the pill's place in each case, the dim's chips (and that Neighbors' dim leaves them), issues, the loop's press, the walk. A topic section in `.claude/rules/formulas.md` ("Resting on one", "Issues"), the module in CLAUDE.md's map line and in the guide's module table and Formulas section.

## Agents

Owns `Sources/Draw/*`, `Sources/Types/Engines/{FieldValuesDraw,RelationshipDraw,TypeNames,TypeQueries}.swift` and new files beside them, `Sources/Queries/QueryResult.swift` and what makes its rows, `Sources/Automation/*`, `Sources/QueryCommands/*`, the canvas skill (`.claude/skills/canvas/`), `scripts/query-prompts`, and their tests. `S/maps/agents.md` maps the skills and what holds them to the app. The words are `S/doc/formulas.md` (the page) and `S/doc/skill-lines.md`.

What to build:

- **`formulas:` on a type in `canvas draw`**: a JSON object, slot to formula. `sticky-note "Customer" formulas: {"averageOrder": "avg(orders.total)"}` sets those fields' formulas in the type's schema and keeps the rest of it; `null` takes one off. A name the type has no field for becomes a field of the kind the formula most likely comes to (`likelyKind(of:for:)`, else text), added through what adds a field in the app (`SchemaFields`, `FieldDefiner`). It is merged after `schema:` when a line has both. Names are bound as it is written (`bound(_:for:)`, keys first), with shapes the same script draws, and bound again once the run's edges are drawn, in the same step. A field's values typed before stay. The same again is `unchanged`. On a shape that is no type it is refused, naming what to do; a name that starts with `$` likewise.
  No kind holds an attribute called `formulas` yet, so this needs a seam in Draw: an attribute a plugin gives a kind that writes another property (the general thing, not one named for formulas), known to `canvas kinds`, the reading of a script, its refusals, `describe`, and `canvas apply`. Look at how `is:`, `relationship:` and `schema:` get in, and take the smallest honest way.
- **Refused before anything is drawn**: a formula that can't be read (`FormulaTree(reading:)` throws), reason `bad_formula`, with `message`, `hint`, and `column` and `length` in the formula. Every mistake of a script is told together, as draw does.
- **Drawn with a warning**: a name nothing has (`Nothing is called “ordrs”.`, hint `did you mean orders?`), which the next run may draw; a `fieldValues:` member a formula gives (kept, shows in the answer's place, and that shape stops following the board).
- **`computed`** in a row, apart from `fieldValues`: on a shape, its answers by key, a blank one left out; on a type drawn with formulas, for each, `{"shapes": 3, "blank": 1, "first": [{"title": "Acme", "answer": 48.5}, …]}`, the first five by title. Numbers as numbers, yes and no as true and false, a day `"2026-12-31"`, a shape its title. A shape with trouble has it in `problems`, as its other issues are. In `canvas draw` the rows come after the answers (`DrawAnswers.swift` waits for the file to settle; `computed` is asked after that, within the same limit); a dry run and `canvas rehearse` work them out on the copy. In `canvas query` a row has `computed` beside `properties`, `--brief` included.
- **A test reads what the shape shows**, typed or worked out: `[fieldValues.averageOrder>50]`. A query runs off the main actor over records, so hand it the shown answers as a value that costs nothing to take (the engine's answers kept in a persistent or copy-on-write table, O(1) to hand over), through a point Queries owns that knows no formulas. A standing query that tests a field (a constraint's) hears the slots that moved and asks about those shapes alone. `FieldFind`, the issue list and the panel are others' work.
- **The skill**: `reference/formulas.md` with the sections landing 1 makes true (On a type; What a formula can read; Words and functions; When something is blank; Reading answers back; When a formula is wrong; Drawing one again; What will bite you), each block run by SkillTests as the page says they are, `draw-error` blocks included; the five lines in SKILL.md cut to what is true now; `language.md`, `query.md`, `kinds.md`. Nothing promised that isn't there.

Tests: DrawScriptTests, TypesTests (the writer), AutomationTests, QueriesTests (the point, a seeded test that a query over shown values equals one over a file with the answers typed in), CompositionTests (the Customer board drawn by script from nothing in one run, its rows; `canvas apply` twice is unchanged).

## The engine, checked

Owns `Sources/Formulas/*` and `Tests/FormulasTests/*`, `Sources/Queries/` where a fault is found there (say which), and `Tests/BenchmarkTests/FormulaBenchmarks.swift`. Try to break it, fix what breaks, and leave tests that would have caught it.

- **Planted faults.** `S/build/mutate.py` plants 57 faults in the engine one at a time and runs the "Kept answers" tests. It plants them in the clone `m`: `python3 S/build/clone.py e m` makes `m` a fresh copy of yours (the one way to copy a build folder: it renames the paths the compiler keeps), and `long.sh` runs in `r`, made the same way. 20 are missed and 3 don't build. For each missed one: a deterministic test that catches it, or the line removed because it does nothing, or a sentence on why it can't be seen. Missed: an arrow whose edge changed is not looked at; one that went is not looked at; the order in a loop is not looked at; a refused query stays refused; a type of edge nobody has any more is let be; what a shape was inside is not looked at; what is in a place put elsewhere keeps its order; where shapes are is not looked at; a wide list ignores places; a title may stand for another kind; the arrows that led there are not held (its line was rewritten: update the pattern); one asked about itself is asked in passing; one put elsewhere stays where it was; a giver that went is one still; one whose values are of other kinds is not told; a part's trouble is the last read; typed over stays with another file; a deletion undone has no answers; lists nothing goes through stay. Don't build: a wide list ignores moves (`asked` never mutated), a shape that says otherwise is not told (unused `isOther`), typed since is not looked at as it lands (unused `record`). "Edges are not looked at at their ends" needs its pattern changed to `.edged.forEach`; drop "who is called so is not among what it went by".
- **Then think of 30 more** where the first 57 don't reach: `FormulaIndex+Writing`, `GraphWorking`, `GraphNames`, `ShapeAnswers`, landings in slices, what `onChange` says, the day changing, a file replaced, undo across boards.
- **The language**: read `design.md`'s "The language" and `S/doc/formulas.md` line by line and hold each sentence in a test, or find the one that does. Open questions to settle in the page's favor, with a test and a line for the page: what `contains` does on a list of one text, a day and part of a day, `sort` keeping an item's arrow, the message for days where a number goes, a group's missing member, a day no calendar has.
- **Writing**: `bound` and `worded` over random names, renames, two of one name, quotes, names like words of the language, names in other scripts; that what is kept means what was typed, on every shape.
- **What a person would feel**: one shared part read by a thousand shapes (`sum(X.orders.total)` on 1,000 shapes of one X is worked out 1,000 times, 1.3 s off the main actor): keep a part that is for one other shape once, if it can be done simply.
- Long runs: `FORMULA_CHANGES=4000 FORMULA_SEED=<n> TEST_FILTER=wandering`, four seeds of your own.

## The model writes one

Owns `Sources/Types/Sync/*`, `Shipped/` prompts of types, `scripts/schema-prompts/`, and their tests. `S/maps/given.md` maps it.

- A type's words that ask for something worked out ("and the average total of its orders") come back as a field with its formula: `"averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}`. The prompt says in a few lines what a formula is, its functions, and that it is written only where the words ask for a value that other shapes or other fields give; and lists what this type's formulas can read: its fields and the rows its relationships give it, each with the fields at its far end, worded as a person reads them.
- The other way, a formula in a schema is said in the words when the words are written from it.
- What the model wrote is bound before it is kept (`FormulaIndex.bound`), and one that doesn't check is kept as it is, marked by its issue, and never drops the field. A formula the words don't touch stays, letter for letter. A change to a formula alone (from the Schema tab or a draw) doesn't rewrite words that still say it.
- Autofill leaves a worked-out field out (done); highlights point the words at the field as they do today.
- A small live eval, as the folder's others: cases for a sum, an average, a count, a test on a date, one that asks for no formula though it mentions a total, one with a relationship named oddly, a rename, words that change the formula, words that drop it. Run it against the model the sync uses, print no key, and report the counts. Tests with the scripted model for everything the code decides.

## Reports

Say in this order: what works now, as somebody using the app would see it; where this contract turned out wrong and what you did instead; what others must know to join their piece to yours (names, calls, files); each test target with its counts as printed; what is not done or not verified; the commit. Plain sentences.
