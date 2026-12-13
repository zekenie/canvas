# Formulas: one shape alone, and writing in place

What several people build at once, each in a clone of their own, so that the pieces join. It binds everyone. What is said here wins over the first contract (`contract.md`, for a formula on a type), over the touch list and over the mockup's source; the approved design (`doc/design.md`) wins over this where the two differ, and you say so in your report.

## What this is, in plain words

A note with no type gets named values: point at it, `add value` shows faintly under its words, type `cost 1480` and Return. A value can be a formula: `cost = sum(incoming.cost)`. One shape of a type can say something else than its type's formula: click the answer, type 50, and what the formula said stays beside it struck out; the type then says `1 typed over`. A formula is clicked and changed where it stands. All of it works the same on a note's rows, on a frame's tab, at the foot of a subboard's card, on an arrow's pill, and in the panel. Nothing typed is ever lost.

## Rules for every builder

- Work only in the clone you are given, on its branch `formulas`, and commit there in small steps whose messages lead with why. Never touch the main checkout, other worktrees, other clones, or other folders. Never push. Never stop a program you didn't start: other people build on this machine.
- The repository's CLAUDE.md and the topic files it maps are the law. Read the topic file of every subsystem you touch, and the sections of `docs/plugin-system.md` it names, before you write. `.claude/rules/formulas.md` is this feature's, `.claude/rules/types.md` is the values'.
- Read `keyboard-navigation.md` before you add a face, a button, a place or a key: whatever a click does here is done by keys too, named for VoiceOver, and tested by a key walk.
- Warnings are errors. Conformances to the core's protocols go in extensions. Documents change only through `editor.transact` (here: through `FieldWriter` and `FieldDefiner`) with the name a person would call the step. Nothing per frame, and nothing per pointer move, walks the board. Nothing in the app prints a key or secret.
- Comments say what a reader needs and no more, in the plain style of the files around: present tense, no "we", no history of how the code came to be, no mention of landings, of a contract, of a mockup. The same for tests' names. App copy is terse, with no instructions in it.
- Write the code a careful reader would want: no layer, option or parameter nothing uses, no special case for an example, no second way of doing what is there. If two places would say the same thing, say it once.
- Your piece's files are yours alone. If you need something in another's, do the smallest thing that works there, and say so in your report under `joining`. `Sources/Types/Fields` and `Sources/Formulas` are shared: add what you need, change no meaning, and say it.
- Tests: never the network, the pasteboard, the app's socket, the person's Claude Code; close the `BoardDocument`s a test edits; every `Suite` is passed to `runTests` in its `main.swift`. A time budget is thread CPU time (`threadCPUTime`). There is no `expectNil` in TestKit.
- Build and test with `./test.sh <Targets>` in your clone, in the background, reading the output file when it is done: the machine is shared and busy, so a build takes minutes. `TEST_FILTER=words` runs some tests. `./build.sh audit` before every commit that touches `Package.swift` or an import. No `./build.sh bench`. If the build says the SDK isn't supported, prefix `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`.
- Two timing tests fail on the base under load and are not yours: `relationshipLanding` and `farPick` (TypesTests); also "listing the unnamed costs…" (MentionsTests).
- Pictures: `GALLERY_DIR=/some/dir TEST_FILTER=Gallery ./test.sh CompositionTests` draws the gallery's states; add states of your own there (`Tests/CompositionTests/GalleryFormulas.swift` has the boards). Look at every picture yourself beside the approved one, at the size it is.

## Words used here

- **slot**: the name a value is kept under: a key (`averageOrder`, `cost`). `""` for a value that has no name yet.
- **own**: what a shape says itself: a value typed on it, or a formula of its own (the property `formulas`). **Its type's**: what the type's formula comes to on it.
- **covered**: what the type's formula comes to, where the shape says something of its own over it. It is shown struck out.
- **cell** (`FormulaCell`): a shape, a slot, and which part of it stands somewhere: `.value`, `.name` (of an own value), `.covered`, `.formula` (on a type), `.overs` (on a type: `2 typed over`), `.new` (where the next value goes, slot `""`).
- **place** (`FormulaPlace`): where a cell's words are drawn, world units, and how large they are (`wordsSize`).
- **giver**: the type whose formula it is.
- **the field**: the one white box a value, a formula or a name is written in. There is one kind of it in the app.

## What is there already

Read these files whole; they are short: `Sources/Types/Fields/{OwnValues,OwnValueWriting,OwnNames,SaidValues,FormulaBinder,TypeFormulaNames,ShownValues,FieldNumbers,FieldText}.swift`, `Sources/Formulas/Showing/*.swift`, `Sources/Formulas/Answers/FormulaIndex+{Givers,Writing}.swift`, `Sources/Canvas/Editor/Cards.swift`.

| What | Where |
|---|---|
| Every kind that holds `fieldValues` holds `formulas` and `fieldOrder`: notes, frames, subboards, arrows | `TypeFormulasPlugin`, `TypesPlugin` |
| A shape's values as fields: `fieldBook.own(of:)` (no type names them), `fieldBook.all(of:)` (its types', then its own). `field.isOwn` | `OwnValues.swift` |
| The order of own values: `fieldOrder`. `FieldWriter` keeps it by itself on every write; a name a type gives is passed over where it stands | `OwnValues.swift` |
| Writing: `writer.put([shape: HeldValue(typed:formula:)], as: key, step:)` makes what shapes hold under a name exactly that; `setFormula`, `useFormula(ofTypeFor:on:)`, `addValue(_:named:to:) -> key?`, `renameValue(_:to:of:)`, `renameValue(_:to:onAll:)`, `bound(_:on:)`, `held(_:of:)` | `OwnValueWriting.swift` |
| A type's: `FieldDefiner`: `addField(named:kind:to:)`, `setFormula(_:ofField:in:)`, `formula(ofField:in:)`, `renameField`, `changeKind`, `removeField`; each takes `joining card:` to write inside an open card's step | `FieldDefiner.swift` |
| Steps: `.ownRun` (a step by itself, joined while one field is typed in) or `.card(key)` (inside an open card's step) | `FieldWriter.swift` |
| Why a name can't be had: `fieldBook.problem(withName:on:besides:)` gives the app's sentence | `OwnValueWriting.swift` |
| What a person typed, read: `FieldText` (`$1,480`, `1,480`, `8%` are numbers; a day; yes and no) | `FieldText.swift` |
| What values say in a line: `fieldBook.said(of:) -> [SaidValue]`, `SaidValue.inALine(_:)`: worked out, half written and typed-over ones first, what has nothing left out; `covered` beside each | `SaidValues.swift` |
| Which shapes share an own name, and the likely name of the next value: `editor.ownNames` | `OwnNames.swift` |
| Who says something over a type's formula: `formulas.shapes(over: type, slot)` (asks every answer: never in a frame), `shapes(_:over:_:)` for some shapes as answers land | `FormulaIndex+Givers.swift` |
| How a text is read and kept: what a person types is `FormulaText(text, order: .labelsFirst)`; `problem(with:for:)` nil means it can be kept; `bound` before keeping, `worded` before showing; `likelyKind(of:for:)`; `working(_:filling:on:)` for the answer of a text not kept yet; `FormulaTree.lastNameRead` | `FormulaIndex+Writing.swift`, `Language/` |
| Formulas on types and on shapes are bound again by themselves at the end of the step that writes them, and when a shape they name comes | `FormulaBinder.swift` |
| A card laid over the words it changes, with no bubble: `CanvasCard(placement: .over(leading:line:))`. A card with a `stepName` holds one step of undo for as long as it is open | `Cards.swift` |
| Words: `FieldWords.addValue`, `addField`, `typedOver(_:)`, `useFormula(_:)` | `FieldWords.swift` |
| What looks at an answer: `FormulaFaces` (rest, light, the opened name, issues). `formulaLight.press(cell)` is Return on an answer that is lit: true where the light has something to do with it (a loop's pill selects the arrow that closes it); only where it is false does the press open the cell | `Sources/FormulaFaces` |
| A type's note rewords a formula when a shape it names is renamed; `valuesWereWorded(of:)` tells Find, the issue list and the pills that values read another way with no commit to the shapes | `RowBook.swift`, `TypeFormulaNames.swift` |

A draft (a formula left half written) is `KeptFormula(formula, draft:)` on a shape and `x-canvas-draft` on a type's field. A value with no name is a draft in slot `""`, text only: `1480` or `sum(inside.cost)`.

## The seams

1. **Who draws values says where each part stands** (`$0.formulaPlaces { editor, record in … }`): a place for every value, typed ones too; for the name of every own value (`.name`); for what is struck out (`.covered`); on a type for each formula (`.formula`) and each count (`.overs`); and one `.new` with slot `""` for where the next value goes (below). `wordsSize` says how large the words are. Places are asked as the pointer moves: read them off what is laid out already.
2. **Whoever draws a value draws it lit** by `editor.formulaMark(of: cell)` and `FormulaMarkLook`; a covered answer can be lit too.
3. **What stands in a cell is opened through `editor.formulaLight?.open(FormulaOpening(cell, part:, over:, typed:, closed:))`.** The field (piece Writing) sets `opens`. By content:
   - `.value`: the value typed over; `part: .formula` opens the formula that fills it, the shape's own or its type's;
   - `.name`: called something else; `.formula`: the type's formula; `.new`: the next value;
   - `.covered`: goes back to the type's formula (no field opens, and it answers true);
   - `.overs`: the list of those typed over.
   `typed` is what was typed on the cell to start it (`=`, `4`). `closed` says how it ended, so that whoever had the keyboard takes it on (`.kept`, `.escaped`, `.tabbed(back:)`, `.left`).
4. **Who takes the press.** A press on a value that turns into a drag moves the shape, as it does today: values are Selection's faces (`shapeFaces`), never canvas buttons, which would take the press whole.
   - *On the shape itself* (a note's rows, the foot of a card), with the shape not being edited: Writing, for every cell a place there says, with one exception: a *typed* value in a note's row (a kind with `registry.typeRows(of: kind) != nil`) is the rows' own, edited in the row's field as today, box, menu, card and all.
   - *Outside it* (a tab's, a pill's values: parts of an adornment's label): Elsewhere, which hands the press on with `formulaLight.open`. Selection's faces and spots are asked today only at a point on the shape itself (`SelectableHit.isOnShape`); Elsewhere gives both a form for what is drawn for a shape outside it, which Adornments fills from its labels' parts. A part of a label whose id is a `FormulaCell` is then a spot, so resting on it lights with nothing more done; in a pill that is a button (a relationship's) the part comes before the button.
   - While a note is being edited its `RowsView` has the mouse and the keys. It opens cells through `formulaLight.open`: a click or Return on an answer, a click on a formula, a count, a struck-out answer or a name; `=` typed first in a row's own field (`RowField` closes and hands over with `typed: "="`); a letter or digit typed on an answer (`typed:` that letter).
5. **What is being written** is `formulaLight.writing` (`FormulaWriting(cell, height)`), set by Writing as its field opens, grows and closes. Whoever draws the words under it draws none, and where what is below can move down (a formula on a type's row), it gives the row that height (`onWriting` tells the shape; lay it out again with `shapesDidChangeLayout`). A field on a note's row, a tab, a foot or a pill is laid over and moves nothing.
6. **The next value.** `add value` on a shape, `add field` on a type (`FieldWords`), faint, where the next value would stand. It changes no layout: it is an overlay, shown while the pointer is on the shape (a frame: on its tab) or it is the only one selected, and always while a note is being edited (there it is the rows' last stop). Writing draws it and opens it on a shape that isn't edited; `RowsView` draws it and has it as its last stop while a note is. Whether it shows by itself is `fieldBook.offersNewValue(on:)`: on a type and on a shape of no type, never on one of a type. Every shape that can hold a value has the place all the same, for `=`:
   - a note: a row under its last row, 22 high, centered at `min(rowsBottom + 11, paper.maxY − 8)`. On a note with words and no rows: under the words after the hairline (as a first row would stand) where that fits in the paper, else at `maxY − 8` with no hairline.
   - a frame: just after its tab's end, on the edge (outside the tab, so nothing in it moves), on a ground of the canvas's own so that the edge doesn't run through the words; being on nothing of the frame's, this one is a canvas button. A subboard: at its card's foot, after its values or where the first would be. An arrow: where its pill is or would be, and never shown by itself.
   - Nothing of it on a skeleton, on a read-only shape, in a picture, or while something is dragged.
7. **`=` pressed with one shape selected** that holds values, and not edited, opens its `.new` place with `typed: "="`.

## Rows

Files: `Sources/Types/Rows`, `Sources/Types/Fields/RowList.swift`, `Sources/Types/IsA/TypeLinks.swift` and what else there makes or unmakes a type, `Sources/StickyNotes`. Tests: TypesTests, StickyNotesTests, the shipped tests of notes. Pictures: `mock/out4/d-own.png` (Acme and Globex), `d-empty.png`, `o-still.png`, the trip's `c-n-*.png` and `where.png`; `build/tools/new-row.png`.

- **Rows on any note that has values.** `RowSubject` gains what the shape has of its own, so notes whose own values have the same names share a template (bounded: a board of ten thousand notes with names of their own must not keep ten thousand). A plain note with no values costs what it costs today: one look at a property, every frame. Own rows come after its types' rows and before the relation rows, in `own(of:)`'s order, and are never folded away while there are few enough; say what you do past eight. An own value reads as its value's kind (`OwnValues.schema`): its row is edited as any.
- **An own formula on a type's plain field** shows its answer: whether a row is worked out is the note's to say, not the template's alone.
- **What a row says**: typed, an answer after `=`, a draft (`=` and the text, with what is wrong marked, as on a type's row), a nameless draft with an amber `name` where the name goes (look at `c-n-*.png`), and after a value that stands over a type's formula the struck-out answer: ink at 50%, 8 points after it, cut or dropped last when there is no room (the value is never cut for it).
- **`2 typed over`** on a type's formula row: 12 points, after the name, the formula then under the name (as the mockup's `typeRows`). `RowBook` keeps the count: asked whole once, then for the shapes an answer moved on.
- **Places, opening, writing** as the seams say.
- **The last stop** while a note is edited is the adding line: Return or a click opens it; typing on it starts the name.
- **A note made a type** (Make Type, `/is-a type`, New Type from a note's words): its own values become fields, in order, of the kind their values are, formulas and their names moved into the schema; the note's own record keeps what it held, hidden, as it does today. **Remove Type** turns the fields back: formulas to `formulas`, the order to `fieldOrder`; a field with neither value nor formula goes. Both are one step, and undone whole.
- **`add field` on every type**: the adding line on any type's note; what it does with a name and a kind is Writing's, through `FieldDefiner`. The relationship types' own card stays as it is.
- **A note with no title and no words** is called by its values with their names, `cost 1480`, wherever it is called `1480` today (its title pill, the table of contents, mentions, queries).

## Elsewhere

Files: `Sources/Titles`, `Sources/Adornments`, `Sources/Frames`, `Sources/Subboards`, `Sources/Arrows`, `Sources/Types/IsA/RelationshipPill.swift`, and a new file or two in `Sources/Types` for the plugin that fills them. Tests: TitlesTests, AdornmentsTests, FramesTests, SubboardsTests, ArrowsTests, TypesTests. Picture: `mock/out4/where.png`, first of all.

- **A frame's tab**: after the title, its values in a line (`SaidValue.inALine`): name quiet (56% of the ink), 5 points, then a faint `=` where it is worked out, then the value in full ink; 10 points before each. 11-point type as the tab has. The title is never cut for a value: values that don't fit are a quiet `+1 ›` (26 points kept for it), which opens the panel's values. A covered answer is struck out beside its value. Titles gets a point for what follows a title in a tab; it knows no value.
- **A subboard's card**: a strip along the foot under its small picture, 30 tall, 12 in from the edge, 13-point type, 14 between values, in world units like the card. It is there when the card has something to say; the small picture keeps its shape above it. Zoomed out (a skeleton), nothing of it.
- **An arrow**: a relationship's pill shows the first value and the rest are in what it opens, as today, but a click on the value itself opens it (the seams). An arrow of no type with a value has a pill of its own: the name and the value, the first of the line's, `+2 ›` for the rest. The label's room and the arrow's line break as they do for a relationship's pill.
- **`AdornmentLabel`** carries values after its text as parts of their own, each with an id, its own rect, hover and spoken name, used by the tab and by the pill alike; Adornments knows no value, only a part's words and inks. They don't count in `AdornmentLayout.leastWidth(of:)`: a tab never grows its frame's least width. A tab that is turned down the left edge shows the title alone.
- **Pressing one** (seam 4): a click on a part opens its cell; on `+1 ›` the panel's values; on the tab's title, and on a pill beside its values, what it does today. A drag from a part is a drag of what it is drawn for.
- **A zoomed-out board** shows a tab's title alone, and no pill it doesn't show today.
- **Places** for all three, so that lighting, typing and the adding line work there as on a row: a value's place is around its words, in world units at the zoom shown (an adornment keeps its size on screen, so `wordsSize` is `11 / zoom`), drawn lit by its mark on a dark ground (`FormulaMarkLook(onDark: true)`). The foot of a card is on the shape itself: its presses are Writing's.
- **Every value is a part** (⌥Tab) of its shape, its id the `FormulaCell`, named as `SaidValue` reads: `points, 24, worked out`. Return on it opens it, ← and → are `formulaLight.step(by:)`, as the rows' parts have them (`RowFaces`).
- A change of a value redraws what shows it and nothing else; a board of a thousand frames with values costs a frame what is in view.

## Writing

Files: `Sources/FormulaFaces` (a folder `Writing/`), its line in `Package.swift` (the module may now depend on Types; Types never on it). Tests: FormulaFacesTests, CompositionTests for the shipped whole. The mockup's field is the specification of how it behaves: `mock/src/ui.js`, the state and steps (lines 1–120), the field (436–670), what is read of a typed value (671 on), the lists (681–760); run `mock/` in your head against it case by case. Landing 3's suggestions (761–900) are not part of this. Pictures: `mock/out4/{d-own,d-empty,where}.png`, `sheet-n.png`, every `c-n-*.png`, `build/tools/new-row.png`.

- **One field**, a card laid over the words (`placement: .over`): a white box, a 2-point blue ring, radius 5, padding 2 by 5, 14-point type on a 20-point line at 100%, its words as large on screen as the ones it is over and never under 11 points. In a tab: 11 points, 18 tall, ring 1.5, radius 4. Over the opened name of a type: dark (`#232323`), 26 tall, radius 8, padding 3 by 8. Widths: a value from 92, a formula from 176, up to 300; in a tab from 34 and 120; the opened name 190 to 420; the next value the note's width less 22, up to 380; on a type's row after its name while the text fits there, else under it. Longer text adds lines below. It stays 8 points inside the window.
- **What it reads, in order**: the name (on a new value), a leading `=`, the text, and at the right, quietly, what the formula comes to on this shape as you type.
- **A value**: its text as shown, all of it selected. What is typed is read by `FieldText` for the field's kind, and for an own value by what it looks like. `=` first turns it into a formula; Backspace in an empty fresh formula turns it back. A text in a field that isn't text and looks like a formula (`sum(`) is one.
- **A formula**: worded for the shape or the type, the caret at its end; a draft opens as it was left. What the board shows is the last text that reads (`problem(with:for:)` nil), written as you type inside the card's step: answers follow as you type. A slip is marked once the caret is past it or Return is pressed, never while you are still writing it. Return on one that doesn't read leaves the field open. Escape and a click away keep what was typed: as the formula if it reads, else as a draft. Emptied, Return takes the formula away; emptied and left, it stays as it was.
- **A value typed over an answer** keeps the shape's own formula under it, if it had one, and the type's. **A formula takes a typed value's place.** A typed value emptied gives way to what is under it.
- **The next value** is a line typed as it will read. The name first; it reads on to the value at `=`, `:`, or a space before a number, a currency sign or a day; Return or Tab in the name goes to the value; Backspace in an empty value, or ⇧Tab, goes back to the name, all of it selected. **Where there is a likely name (`ownNames.likely`) it is filled in and the keyboard is in the value at once, so a column of costs is numbers and Return.** A name only offered gives way to one that is typed: `nights 3` or `owner: Dana` typed in that value is read as a line of its own (a day typed there, `Nov 3`, is a day), and so is a name picked up from what a nameless formula reads (`= sum(inside.points)` is `points` unless another is typed). Started with `=`, the keyboard is in the formula, the likely name already beside it. Return adds it, and the field goes on to the next line: typing goes on there, and Return or Escape on a line with nothing typed closes it and changes nothing, an offered name or not. A name that can't be had says why under the field and keeps it open. A value left with no name is kept as a nameless draft. On a type: the name, then the kind (Text, Number, Date, Yes or no, Choice, or `=`), as the mockup has it, through `FieldDefiner`.
- **A name**: typed over, Return moves the value and respells what reads it; then, where other shapes have an own value of that name, a list: `Rename it on the other 4 too` (for one other, `Rename it on Hotel too`), `Only here`, the first lit, the lit one tried on the board. Escape in the name leaves it as it was. A type's name is changed at the type and has no such field.
- **Typed over**: `.overs` opens the list: `Use the formula for all 3` (not for one alone), then up to eight shapes, `Acme 50 → 48.5`, the first row lit as it opens; the lit one is tried on the board and ringed there, and put back as the light moves on or the list shuts; ↑↓ go round, Return or Space picks, Escape and Tab shut. A type's first formula over values already typed ends in the same list: `Use the formula for all 5`, `Keep the 5 as they are`.
- **Keys**: Return keeps, Escape comes out one level and loses nothing, Tab and ⇧Tab keep and go on; from an answer that has the keyboard Tab goes on as the surface has it, and the formula is one step further (the design's line: "From an answer, Tab goes on to its formula, and Return opens either"). ⌘Z in the field takes back typing; once closed, the whole of it is one step.
- **Yes or no** flips at a click; **a choice** lists its options; a value with more in it (a list, a group) opens its card, where there is one (`editor.fieldCards`).
- **Menus**: the Shape menu and the shape's own menu get `Add Value` (and `Add Field` on a type), through the registry, with the shortcut the design names (`=`).
- **Announcements**: what a typed formula comes to once you pause, and why a text can't be kept.

## Agents

Files: `Sources/Queries`, `Sources/QueryCommands`, `Sources/Constraints`, `Sources/Draw`, `Sources/Types/Engines`, `.claude/skills`, `.canvas/lens.py`, the digest fixtures. Tests: theirs, and CompositionTests' `formulasShippedTests`, `SkillTests`.

- `formulas:` on any shape is written (`FormulaDraw.writtenOnOne`): check it, break it, and say in the rows what it came to. `fieldValues:` needs no type; on a shape that has types, a name none of them has is still warned of.
- **On an edge too**: `edge "Berlin" -> "Prague" formulas: {"cost": "hours * 90"}`. An attribute that writes part of a property (`DrawAttributes`) is a shape's alone today, so an edge takes `formulas` as the raw property, unread and unrefused, and `canvas kinds` says it without its words. It is to be one attribute wherever the property is held. CompositionTests' SkillTests hold `language.md`'s table of an edge's keys (the one with `fieldValues:` in it) to what an arrow takes, and **fail until that table has a row for `formulas:`**: add it, with the row's words saying what the key does on an arrow.
- **Own values stand in the order the script says them**, as the fields a type's `formulas:` adds do. `fieldOrder` is unlisted: no script writes it.
- **`:typed-over`** in a query: the shapes with a value or a formula of their own where a type of theirs gives one. With a name, `:typed-over("averageOrder")`, for that value. Its owner gives it (a module on Queries and Formulas: Types' `Engines`), its help is in `canvas query-vocabulary` and the skill.
- A stored query that tests an answer (a constraint's, a reference's) is asked again of the shapes whose answers moved and of no others.
- The skill: `reference/formulas.md` gains the shape's own (the draft is `doc/formulas.md`: what it says of any shape, and nothing of `rules:`, `canvas calculate`, `--fields computed` or colors), `SKILL.md`'s sentences on `fieldValues:` (`doc/skill-lines.md`), `language.md`, `query.md`, `kinds.md`; every example runs in a test. SKILL.md stays under 500 lines and its description under 1,024 characters.
- The digest: a node may hold `formulas` as any prop; `kinds.json` and `kinds.answer.json` are written again by `mise run skill:kinds`.
- This repository's lens (`.canvas/lens.py`): the type Module says `files` and `lines` by formulas, File nodes hold `lines`, and the module's description stops saying them in words. Run the lens' tests; don't draw into the app.

## The panel

Files: `Sources/Types/Form`, and `Sources/DetailPanel` only if something generic is missing. Tests: TypesTests' form and panel suites, DetailPanelTests. Nothing in the mockup shows it: keep to how the Types tab looks today.

- **A shape of a type**: a field a formula fills shows the answer, after a quiet `=` as on the note, with the formula in small type under it or beside it, worded, its slip or trouble said; typing in it types over, for this shape; the struck-out answer beside what stands over it, a click goes back to it. A formula of its own is shown and edited as text in the same place.
- **Any shape's own values** are rows like its fields: name, value, a minus to take it away, not dimmed; today they are `UnnamedValueRow`, dimmed. On a shape with no type they are the Fields section. `add value` is the last row: a name, then a value.
- **On a type**: a field's formula is shown and edited in the definition of the field, with `Formula` among what a field can be.
- The card of an arrow's values and a row's card (`FieldFormView`, `ArrowCards`) say answers the same way, and the card of a shape's values (`FieldCardRequest(target: .shape)`) has all it has, own ones too, so that an arrow or a frame of no type has one.
- Edited text is written through the same writers with the same rules: a formula that doesn't read is kept as a draft, one that does is bound as it is kept, and each field typed in is one step.
- Keys: the tab loop, Return, Escape, as the form has them (`keyboard-navigation.md`).

## Reports

Say what works as somebody using it would see it; where you left this contract and why; what others must know to join; each test target with the line it printed; everything not done or doubtful, plainly; the pictures, best first; the last commit. A claim you did not check is said as one.
