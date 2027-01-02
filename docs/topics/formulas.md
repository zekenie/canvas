# Formulas

Formulas: what a shape's values come to when they are worked out from other shapes: the language, the answers kept as the board changes,
and what the plugins that own a meaning tell the engine.

Related: [queries](queries.md) (which finds every shape a formula reads), [topology](topology.md), [types](types.md), [editor](editor.md),
[validation](validation.md), [adornments](adornments.md), [drawing](drawing.md), [selection](selection.md),
[neighbors](neighbors.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Formulas](../plugin-system.md#formulas).

## Architecture

- Formulas (platform, an engine on Queries and Topology) works a value out from other shapes, as a spreadsheet's formula does,
  with names and queries where a spreadsheet has cells: `avg(orders.total)`.
  A formula always fills something with a name, a slot: a value's key (`averageOrder`), or `$` and a property's name (`$color`).
  A type's fills the slot on every shape of the type, a shape's own on that shape alone.
  Answers are kept by the service (`editor.formulas`, `FormulaIndex`) and never saved: nothing here writes to a document or makes a step.
  A property may have **many slots** on one shape, one for each thing the shape keeps a formula for: `$pick:` and what tells each apart
  ([what plugins give it](#what-plugins-give-it)).
- The engine knows no field, type, color or title.
  What names a shape answers to and what is typed under them come from one plugin (`registrar.formulaNames(givers:key:names:typed:typedKeys:)`,
  the `FormulaNamings` point): shapes with the same givers (a note's types) share one `FormulaNames`, made once for each list of givers (`FormulaNamesKey`).
  A property that takes a formula under a name every shape has is a `FormulaTarget`, scoped to the kinds that hold it (`$0.takesFormula(...)`).
  A formula a giver checks each of its shapes by fills nothing: it is a `FormulaNames.Check` (`registrar.formulaChecks { key, editor in … }`,
  the `FormulaChecks` point), kept under a name of its own that starts with `$`, yes or no, and what isn't is the giver's slip in the words the check gives.
  No surface shows one; two givers' of one name are told apart by the giver (`answer(of:_:from:)`).
- A formula is kept as `FormulaText`: its text, with every value by its key, and the shapes its other names mean (a title in braces,
  a relationship's row by an arrow that declares it), so a rename changes nothing and a copy names its own copies.
  A shape's own are the added property `formulas` (`FormulasProperty`, `ShapeFormulas`: by slot, each a formula, a draft left half written, or both).
- Values (`FormulaValue`): blank, a finite number, words, yes or no, a day (`FormulaDay`, a count of days in the Gregorian calendar, no time and no zone),
  a shape, a list, a group.
  Typed words that read as a day are that day, and a date with its time is the day it is written as (`FormulaDay(typed:)`;
  how a date-time field keeps even a day typed in it).
- A problem (`FormulaProblem`) is a slip (the formula's own, said once where it is), what one shape's values did, an answer that doesn't fit its slot, a loop,
  or a wait for something with a problem of its own.
  Its message and what was meant are apart, so a face joins them (`line`) and the command line doesn't; what was meant is a `hint`,
  written as it would stand in the formula where the problem is (after `me.`, or in quotes after a dot, where it can't be said bare),
  so a face or an agent puts it there and the formula reads, or `advice`, words on what to do, never both.
  A slip says what is wanted at its place (`wanted`: a name, or a value of a kind where shapes stand, with what the shapes there call theirs in `options`,
  the likeliest first), so whoever looks for a likelier word looks for one that goes there.
- Types gives the engine what a note answers to (`TypeFormulasPlugin`, [types](types.md#formulas-on-a-type)):
  the values its types' fields give it and the rows its relationships give it, with the formula each type holds on a field (`x-canvas-formula`,
  its names held aside in the type's `$formulas`), the searches that find a row's arrows (`:edge-to(#type, is-a):starts-at(:scope)`, or `:ends-at`),
  what is typed on a shape (`fieldValues`), and a word when a type's or a relationship's change has changed names with no commit to a note (`namesDidChange()`).
  What shows a value reads the answers laid over what is typed (`FieldBook.shown(of:)`); what writes, checks or sends one reads the record.
- A module whose own query words read something no commit holds tells the answers it has changed (`editor.formulas?.factsDidChange()`: every answer is
  let go at once and worked out again once things settle). The Prompt kit's runs do ([prompts](prompts.md#the-rest-of-the-app)).
  The model that writes a type's schema from its words writes a field's formula from words that ask for a value worked out,
  and what it writes is bound as a formula is kept ([types](types.md#formulas-on-a-type)).

## The language

- `FormulaTree(reading:)` reads a text once (`Language/FormulaReader.swift`): a tree of `FormulaNode`s, each with its range in characters of the text,
  `Hashable` and `Sendable`; a leading `=` is no part of it.
  Reading knows no name and no function (which functions there are is the table's), so it refuses only what can't be read:
  a text that stops before it is whole (an open bracket, quote or brace) is `.unfinished`, any other mistake a `.slip`.
  A text of more than `FormulaTree.maxLength` (10,000) characters, or nested past `maxDepth` (100) by brackets, signs or a chain of operators,
  is a slip with a message: reading never traps and never hangs, on any text.
  Four digits, two and two with dashes are a day, and one no calendar has is a slip, not a subtraction.
- A name is written as its row spells it, spaces and all (`placed by`), so a name goes on over the names that follow it, but not over `and`, `or`,
  `not` or a name that calls a function.
  The tree also says where it reads: `names` (each with where it stands: on the shape, on an item, after a dot), `queries`,
  `references` (the largest parts that read shapes: what a working is told by) and `closedParts`.
  `canonical` writes the tree one way, and reading what it wrote gives the same tree.
- A **closed part** reads something (a query) and nothing of the shape the formula is for (no bare name of it, no `me`, no `:scope`; what a test,
  a `.( )` or a sort goes by is the item's): the largest such parts only, one inside a test among them (`orders[total > avg({:is-a("Order")}.total)]`),
  each with a text that names it whatever formula it stands in (two are equal when their texts are).
  A world may keep what one came to for the file (`FormulaWorld.closedAnswer`), and works one out with `FormulaEvaluator.evaluate(_:names:order:in:)`.
  It is kept with the names its items lack (`FormulaPartAnswer.lacks`), since only a formula that has the part can say whether its own shape has one of them,
  and so wanted `me.` before it.
- A **shared part** reads one other shape and nothing else: a function that gives one value (`sum`, `avg`, `min`, `max`, `count`, `any`,
  `all`) of one path that begins with a name of the formula's shape and goes on off what that leads to (`sum(placed by.orders.total)` on each order),
  with no query and no `me` in it.
  Where the name leads a shape to one other alone, the world may keep what the rest comes to once for that other (`FormulaTree.shared`,
  `FormulaWorld.sharedAnswer`: the part is `sum(me.orders.total)` on the customer), so a thousand orders of one customer sum its orders once.
  Nil from the world (it keeps none; or something is wrong, which is said of where it stands in the formula) has it worked out in place, and so has a working,
  which says what it read.
- Reading, checking and working out go down a formula's parts, and a thread that isn't the main one (a task's) has 512 KB of stack,
  which a few dozen levels use up.
  `FormulaStack.run` does the work on a thread made for it, the caller's waiting, where what is left wouldn't hold it.
  So a world may be asked on another thread than the one that asked the evaluator, and holds nothing to its thread.
- `FormulaWorld` is what a formula is worked out over: names (`subjects`, `names(for:)`), values in a slot, lists (`items`), queries in braces, titles,
  and whether any shape of the file has a value or a row so called.
  Every read is for all the shapes of a step at once.
  A read may throw `FormulaHalt.notReady` (the world has noted what it needs): the evaluator keeps nothing between runs and has no effects,
  so it is run again from the start.
  `glance`, `shapes(called:)` and `numberNames` only word a problem (`Nothing is called “flights”; {"Flights"}.cost?`): they note no read,
  so nothing kept may depend on them.
- `FormulaEvaluator.evaluate` works a formula out for a shape or for none (`avg({:is-a("Order")}.total)`;
  a name read where there is no shape says `read from a shape`) and gives the answer or the formula's own problem; only `notReady` is thrown.
  Its steps are vectors: a test or a `.( )` is worked out for every item together, so a name read off a thousand orders is one ask.
  A part of a test that reads nothing of the item is worked out once, and so is an item that several lists of a step hold,
  so a formula costs the items it reads, however it nests.
  `today` is asked of the world only by a formula that says it or a message that shows a day: a world notes it as read.
  A shape answered is its title; several values are a problem unless the caller allows a list.
- A value the givers define comes before one a shape has of its own besides, however each is called,
  so a type's formula reads the same value on every shape of it.
  A name matches as written, then by letters and digits.
  What it is matched with first is the text's order (`FormulaText.NameOrder`): a person's is `.labelsFirst`, what a value is called and then its key,
  since a person goes by what the rows say; `.keysFirst`, what a text is unless it says otherwise,
  is how a formula is kept and how one written beside the keys is read (a type's JSON, a script), so no label given later is what an old formula meant.
  A value comes before a row, both before the words every shape has (`title`, `color`, `inside`, `parent`, `incoming`, `outgoing`, `from`, `to`, `arrow`),
  and `today` and `me` are the language's, so a value called so is `me.'today'`.
  A name in `FormulaText.names` that is an arrow declaring a row is that row whatever it is called now (of two rows one arrow declares, `after` and `before`,
  the one called so); of two rows with one name the first is read.
  A shape counts once in a row unless the value read is the arrow's.
  `inside` looks into a place that has no value of the name read and leaves what is not a place alone.
  Both sides of `and` and `or` are read, only the taken side of `if`.
  Numbers compare to 15 figures.
  A name that nothing on the formula's own shape is called is a slip, bare or after `me`; one that no item of a list has is a slip only where no shape of the
  file has it either (`isValueSomewhere`, `isRowSomewhere`), else those items add nothing:
  a list gains a shape that has it without the formula having been wrong.
  A bare name in a test, a `.( )` or a sort that no item has is a slip besides where the formula's own shape has it and every item is of some type,
  which says what it can have (`NamesAsked.ofNone`; a frame of no type is as what it holds): `me.` was left out (`orders[total > averageOrder]`:
  `An Order has no “averageOrder”; me.averageOrder?`).
  What a group (a field of fields) lacks is blank.
  A day and part of a day is the day it falls in, and a day before year 1 or after 9999 is nothing.
  A day where a number goes (`round(today)`, `sum(orders.placed)`) is said, never blank.
  `take(list, n)` is the first `n` of a list, blanks left out, none for an `n` under one or blank, rounded down.
  `sort` orders numbers, then days, then yes and no, then words, and a shape by its title; what `sort`, `first`,
  `last`, `unique` and `take` give keeps the arrow that led to each, so `last(sort(contains, quantity)).quantity` is read.
- The check (`FormulaChecker`) finds a formula's own slips from names alone: a name nothing is called (no shape of the file has it of its own either),
  a name the far end of a row lacks, a choice a field never is, shapes where a number goes, a test that is no yes or no. What only some shapes do is no slip,
  and what some shape could do is none: a shape at the far end of a row may be of more types than the row says,
  so a value read off one is of a kind only where every value so called in the file is (`FormulaWorld.kinds(called:)`;
  a world that doesn't say gives no such slip).
  The evaluator tells a choice from the shapes at hand, of every kind among them.
- Words that coincide with other modules' ids (`title`, `arrow`) are cases of `FormulaWord`, never string literals:
  the audit refuses an id written as a literal.

## The working

- Asked to (`isExplaining`), the evaluator keeps for each part that reads, by its range, what it read (`FormulaWorking.Read`):
  the shapes with the value each gave, the ones a test turned away (and the test), the ones with nothing to give (no value of that name, a blank,
  or words left out among numbers) and the arrows that led there.
  Only the formula's own reads are kept, not what a test works out for each item.
  `inPlace` writes the formula with those values where the parts were (`avg(32, 65)`), cut to a limit with a count.
- Values show as text by `FormulaValue.shown`: two decimals, three figures under 0.1, separators from five figures (or four where told),
  `Dec 12` or `Dec 12, 2025`, `yes`, `no`, `–` for blank.
  A typed 1480 and a worked-out 1480 read alike.

## The functions

- `FormulaFunctionTable` holds the functions, each with its least and most arguments, what it says when given another number, one line on what it gives,
  and the other names spreadsheets use for it (`average` is `avg`; one whose name in its place wouldn't do it, as `sumif`, has what to do in words:
  `put the test in brackets: sum(orders[paid].total)`).
  The standard table is the language's; `FormulaFunctions` is the point (keyed by name) the plugin fills with it and any plugin may add to with
  `registrar.formulaFunction(_:)`: a function of values (one list for each argument, never shapes) that gives a value.
  `FormulaFunctionTable(registry:)` is what the service evaluates with.

## The answers

- **The graph.**
  `FormulaGraph` (`Answers/`) is what every formula of the file came to and what each read, in tables of rows that name each other by number.
  A node is one thing kept up to date: what a shape shows in one slot (a *cell*), what one formula comes to on one shape (a *formula*; for no shape,
  a closed part, once for every formula that has it; a shared part, once for each shape it is of),
  what is wrong with a formula for the shapes of a key (a *check*); and, read off the file, what a shape answers to, a key's names, a list of shapes (a row,
  `inside`, a query), a title, whether a name is anybody's, the day.
  A formula reads in an order that depends only on what it has read so far, so one whose reads are all as they were is as it was.
  What nothing reads any more is let go of once a run has nothing left, and its rows are the next ones taken (`Table.giveBack`),
  so a formula written over and over leaves nothing behind.
- **A change** (`FormulaChange`: what commits wrote, placed elsewhere and moved, whose edges changed, new names and givers,
  a fact of a query's word that moved) is taken in first (`GraphIntake`): the shapes it wrote are read again and the lists it may have changed are asked again.
  What came out as it was ends there (typing in an order's words works no customer out), and from what came out different everything that reads it is marked,
  however far.
  Only then is anything worked out (`GraphRun`): what is marked, each after what it reads, on a stack of the run's own,
  so answers ten thousand deep take no more of the thread's.
  A run stops between any two things (a deadline, something newer, something only the main actor can say) and loses nothing finished.
  Only the formulas that fill a slot and the checks of givers' formulas are worked out for their own sake (`want`).
- **A loop** (Tarjan's algorithm, on the way) is told whole: every cell in it says `loops` and names the shapes, and what only reads one waits for it.
  An open node reads as blank to the others of its loop, so no answer depends on where a run began.
  A closed part is nobody's, so one that goes round waits for the first trouble it reads.
- **Trouble** goes by its root.
  A formula that read something with trouble of its own waits for that, the first it came by, and has no value (`waits for Bolt`);
  a slip in a giver's formula is said once, at the giver (`problem(ofGiver:_:)`), whether the names alone show it or only working it out on some shape did,
  and its shapes wait for the giver.
  An answer is checked against what its slot takes (a field's kind, a target's `problem(with:)`).
- **What a cell shows**: what is typed (JSON null and an empty text are nothing; a value of another kind than its field's is typed and reads as blank),
  else the shape's own formula's answer, else its giver's, else what it is given (a yes or no field with nothing is no; a property what its givers say,
  `FormulaNames.Target.given`, which Types leaves out for a color: the blue a type gives its shapes is held by none of them, for a formula as for a query).
  A property's formula (`$color`) that comes to blank gives way to the next; any other blank is blank.
  What stands under what shows is kept too (`covered(of:_:)`), and so who says something of their own over a giver's formula (`shapes(over:_:)`,
  a look at every answer; `shapes(_:over:_:)` of some, as answers land).
  An answer that is nothing for want of anything in a row it read says which, the first, as the row is called now (`FormulaAnswer.emptyRow`),
  and every face shows it by `FormulaAnswer.nothing`: `no orders`, or `–` where a row's name makes no such words (`placed by`).
  What reads such an answer reads a blank.
- **Lists** (`GraphLists`).
  Each keeps which shapes it went by, which of them by their edges, and what of them it read (records, edges of some types, what is inside, boxes, names),
  so a commit asks again only the lists of the shapes it wrote and of the ends of the arrows it changed (an arrow drawn asks for its two ends,
  however many others its type has); one that went by every shape (`isWide`) is asked of those it wrote alone (`recheck`,
  for which a shape that has gone matches nothing) and merged in, or whole where it goes by places or by whether the ends of edges are there and something was
  put elsewhere.
  What an arrow leads to that is not there is looked for, so a shape that comes to an arrow's end is found with nothing said of the arrow.
  A query is checked once, by its text and the shapes it names (`KnownQuery`); one that can't be asked is tried again when a shape comes or goes.
  Titles queries look shapes up by are followed (`titles`), and the facts plugins' words take (`QueryFactMarks`).
  Lists are in file order, an arrow that led to each kept.
  `inside` leaves out what has no box; `incoming`, `outgoing`, `from` and `to` are connections, never an edge with a slot.
- **The service** (`FormulaIndex`) gathers what each commit says and goes once every service has it:
  up to a millisecond of the main actor's CPU (`FormulaBudget.here`, spent by estimates, `Cost`), so most answers stand in the frame the change is drawn in,
  and the rest off it, the graph handed over whole with the file taken up (`QueryReader`).
  A newer change stops that run and calls the graph home; one that took over 50 ms waits for a rest of 150 ms in the changes.
  Answers land some 4 ms a turn, what is in view first, and whoever shows them hears which slots moved (`onChange`; `isSettled` once nothing is left).
  What is typed, deleted or renamed shows from the commit on, whatever is still being worked out.
  The service is a source Topology settles by (`keepsSettling`), and holds its editor weakly.
- **Where nothing lands later** (`editor.answersAtOnce`: a picture, a rehearsal) an answer is worked out as it is asked for,
  with what it needs and nothing else, and a change names those it may have moved of the ones asked for.
  A slip that only working a formula out finds is known there of the answers asked for since the last change.
- **A working** (`working(_:filling:on:)`, of the formula that fills a slot as `formula(of:_:from:)` words it,
  or of one being written) is the formula worked out once more over the graph for whoever rests on it, with what each part read.
  What is worked out is the formula as it is kept (`rewriting(_:for:)`), so it comes to what the answer does,
  and what it says is told by the text it was given (`FormulaRewriting.back`).
  It is kept nowhere.
- What only words a problem for somebody who looks (a shape's value at a glance, the numbers the file has,
  the shape called what was written) is asked of the formula somebody rests on, writes or asks about alone (`isExplaining`), and never for a kept answer,
  which would not move with it, nor for one worked out on the way to a working.
  A working's slip says what was meant by what the shapes hold where it can, the check's by what the names guess.
  A slip is of the formula as it is kept, its range and its words by key; a face says it in the words it shows the formula in, with the mark where they have it:
  `slip(ofGiver:_:for:)` a giver's, `shown(_:of:for:)` a shape's own.

## Writing one

- `problem(with:for:)` is what is wrong with a text for the shapes of a key, nil for one to keep: that it doesn't read, a name nothing is called,
  a query in braces that can't be asked (said at the title, the id or the word at fault), with what was meant (a name near it, a title near it,
  the shape called so).
  No shape is asked anything, so it answers on the main actor, as a key is typed.
  A query of a formula may say only what reads the file: `:selected` is refused, and one that tests a value every giver of which works it out is told to test it
  after the braces (`WritingWorld.untold`), since braces read what is typed.
- `likelyKind(of:for:)` is what a formula most likely comes to, for whoever makes a value for it: what its names say, and where they say nothing,
  what its operators and functions are for (`3 * 140` is a number, `today + days` a day).
  The check never goes by it.
- `bound(_:for:)` is the formula as it is kept: titles in braces by the shapes called so, a row by an arrow that declares it,
  a value by its key (written in the text in place of `mean order`, where that isn't the key's own words), a name it already keeps staying what it was.
  Every writer of a formula calls it before it keeps one, with the order its names are read in.
  `worded(_:for:)` is a kept formula as what it names is called now: what a person reads and types on.
  Of two names that would be written alike, the first keeps the words, and a formula whose values can't be told apart by what they are called stays as it is
  kept, its order saying so.
  Both check that every name is still what it was (`FormulaTyper.readings`, `FormulaSense`: a row, a value's key or a word,
  on each kind of shape it is read off, or on every giver's where those aren't known).
  A name that may be a value some shape has of its own is left as it is written.
  Rows are found one at a time, in the order they stand, since each says what the names after it may be.
  A name is kept with one shape, so of two rows one formula calls the same (`orders.product.orders`) the second is read by what it is called,
  and so is a row called as a title the formula names; a value whose key a row of the formula is called by is written in capitals, which is the value's alone.
- `formula(of:_:from:)` is the formula that shows in a slot of a shape, worded: the shape's own or its giver's.
- A value one shape has of its own renamed there is `.value(of:from:to:isIts:)` of `FormulaText.renamed(_:)`:
  the bare and `me.` names of its own formulas and what is read off it by its title (`{"Budget"}.cost`) anywhere; renamed on every shape that has it,
  `renamingOwn(_:from:to:for:)` writes each name that reads it off whatever shapes, one some giver gives a value left as it is.
- `FormulaText.renamed(_:)` writes a text anew (pure) when a value's key is renamed (bare where it can be said,
  in quotes after a dot where not) or the queries in braces are written again by the engine that reads them, with the names' keys changed along.

## Showing one

- `Showing/` is what the plugins that draw values share with whoever lights them, neither knowing the other.
  What stands somewhere is a `FormulaCell`: a shape, a slot, and what of it (`Content`: the value; the name of one the shape has of its own; a covered answer,
  struck out beside what stands over it; on a giver's own note the formula, and how many shapes say something of their own over it; where the next value goes,
  slot `""`).
  The point `FormulaPlaces` (`$0.formulaPlaces { editor, record in [FormulaPlace(slot, rect, content, wordsSize:, wordsInset:)] }`,
  scoped) says where each stands on the board shown, around its words as they are drawn now,
  how large those are and how far inside it they begin (4 where nothing says), typed values too, since formulas read those;
  `editor.formulaPlaces(of:)` is none for a skeleton, which shows no values.
- `FormulaLight` (`editor.formulaLight`) holds what is lit (`marks`: the answer looked at, what was read, what was left out, trouble,
  each with a strength) and the value the keyboard is on inside an editing view (`focused`,
  set by whoever has the rows). ← and → on an answer that has the keyboard are `step(by:)`,
  which goes over the names its formula reads as the pointer on one does: a row and a part (`ShapePart.adjust`) both hand them to it.
  Return on one, or a press on its part, is `press(_:)`, which `presses` answers where the light has something to do with it (the arrow that closes a loop);
  a row and a part hand it on.
  The pill that says an answer's formula is the stop after the answer (`pillWords(of:)`: the words it says, nil where there is none to open, as for a loop;
  `openPill(of:closed:)`: Return opens the formula over the pill as a click does, for every shape of the type where a type gives it, and a locked one shakes;
  `pillFocused`: the rows' keyboard is on the pill, which draws a ring; `pillPlace(_:)`: its part in a shape's parts, `FormulaPillStop(answer)`,
  `follows` the answer, Types' `TypeFormulasPlugin` registers it on every kind that keeps formulas; it stands as it was while its formula is written over it,
  and is no stop once the keys are on anything but its answer).
  Tab goes from the answer to it and on, ⇧Tab and Escape come back to the answer, which stays lit; ← and → there are not the light's.
  Setting the marks redraws the canvas; a view over it observes them.
  A value is drawn lit by the plugin that draws it, in one look (`FormulaMarkLook`: the box, and the ink of the words over it),
  so no overlay draws another's words again.
  The purple is the one that lights what points to a shape.
- **Writing where it stands** goes through the light too (`FormulaOpening.swift`): whoever draws a cell hands a press,
  Return or a key typed on it to `formulaLight.open(FormulaOpening(cell, part:, over:, typed:, closed:))`,
  whoever has the field (`opens`) opens it and says as it closes where the keyboard goes (`FormulaOpeningClose`), and `open` answers false where nobody does.
  `formulaLight.writing` is the cell a field is over now and its height, told by shape (`onWriting`): whoever draws the words draws none under it,
  and gives it its room where what is below can move.
- `FormulaPiece.of(_:problem:)` is a formula to be written out: what it reads stands out whole (each piece with the range a working tells of it by),
  words in quotes, the rest quiet, and what is wrong marked.
  A text that doesn't read is told as far as it does.
- Types draws values and formulas (`TypeFormulaRowsPlugin`: `formulaPlaces` for the notes that hold `is` and the types that hold `schema`;
  [types](types.md#rows-on-a-note-that-is-one)): a value's place is its words with 4 points to each side and 19 high in a 22-high row,
  so the lines of two neighbors just meet; a type's own formula row is a place too, never marked.
  A note holding values of its own (of no type, or beside its type's) stands there too: each value, its name, what is struck out beside it,
  and the place of the next value (`.new`, the line it would take and, under a shape's words with no row yet, the hairline over it: `FormulaPlace.rule`);
  a type's formula has the place of its count (`.overs`) beside the name.
- Types also says where a frame's, a subboard's and an arrow's values stand (`TypeFormulaElsewherePlugin`, [types](types.md#values-where-a-notes-rows-are-not)):
  a tab's and a pill's from the parts Adornments lays out, a card's foot's from its own line of them.
  Resting on one lights it as resting on a row's does (the spot is FormulaFaces', found by these places), a press on one opens it through `formulaLight.open`,
  each value is a part of its shape (⌥Tab), and the place for the next value (`.new`) is after a tab's end (where a tab would begin on a frame with no room for
  one), at an arrow's pill or the middle of its line, after a foot's last value.
  Each is lit by the mark it has (`FormulaMarkLook`, by the ground it is on) with no commit.
- `shapes(filledBy:_:)` is the shapes a giver's formula shows on, for whoever rests on the formula itself.
- The panel's Fields and the card of a shape's values are Types' too (`Form/`, [types](types.md#the-panels-fields)):
  a value says its answer in its box after a quiet `=`, its formula under it (a type's quiet, a shape's own typed where it stands),
  a typed value the type's answer struck out; the same writers write what is typed (`writeOwnFormula`, `FieldDefiner.writeFormula`),
  and a relationship type's card lists `Formula` among what a field can be.

## Agents

- `formulas:` in `canvas draw` (on a type, on any one shape, on an edge), `:typed-over`, `computed` in the rows of a draw and a query,
  and a query's test that reads an answer are Types' `AgentFormulasPlugin` ([types](types.md#agents)),
  over points Draw and Queries own that know no formula ([command line](command-line.md), [queries](queries.md)).
- `canvas calculate` (FormulaCommands, platform, an agent command: [command line](command-line.md)) works a formula out for every shape a query finds,
  or for none,
  over the same engine (`FormulaIndex.workings(_:)`: what is asked is a `FormulaAsk`, which says whether several things may be the answer and whether what was
  read is wanted; all asked at once are told in one run of the graph, which stops between any two of them for a change;
  what isn't explained takes a part that reads nothing of the shape from where it is kept, worked out once) and says what each came to,
  and with `--why` what it was read from (`WhatWasRead`, a working told by value: `FormulaNames.slot(of:in:typedKeys:order:)` is which value of a shape a name
  in the formula stands for, by the rules the evaluator reads names by and in the order the formula's are read in,
  the one the lit values of resting on an answer use too; `FormulaIndex.source(of:_:)` is whose formula fills a value or stands under what is typed,
  `held(in:on:)` what a shape says itself in a slot, a value typed or a color given by hand, and `value(in:on:)` what it shows there).
  `--fields computed` is a query's rows with `id`, `title` and `computed` alone, and `pending: true` on a query,
  a draw and `canvas calculate` says the file's answers hadn't all come within the two seconds they wait.
- `FormulaIndex.table` is every answer of the file, taken in O(1) and read anywhere (`values(of:)`, a shape's by slot,
  what is typed and what is trouble left out); where answers are worked out as they are asked for, it has none,
  so a query of a rehearsal's copy reads what is typed.
- The canvas skill's `reference/formulas.md` is what an agent reads.
  A change to the language, a function or a message changes it: SkillTests run its examples (a `calculate` block is a formula worked out as `canvas calculate`
  does it, its comment saying the answer: `/* answer: 48.5 */`, or, after `/* query: "Acme" */`, `/* answers: "Acme" 48.5 */`;
  a `calculate-error` block is refused with its `/* reason: … */`), and `formulasShippedTests` hold its tables;
  `calculateShippedTests` run each `canvas calculate` and `canvas query` command the page shows over the board its own blocks draw,
  and hold what they print to the JSON beneath, ids and places left out.
  A change to `canvas calculate`, `--fields computed` or `pending`, or to what `--ask` says of a sum, changes the page, SKILL.md and `query.md` too.

## What plugins give it

- A value a kind's shapes have and no board keeps (Queries' `registrar.liveValues`, [queries](queries.md)) is a value of the shape's own to a formula
  (`FormulaLiveValues`, `GraphLive.swift`): `sum(inside.additions)`, `count(inside[turn = 'yours'])`.
  What is typed on the shape or worked out for it under the same name comes first, and one the kind keeps too (`isKept`) is what the shape has until
  it is said.
  One nobody has said yet leaves the answer waiting, with why, as a total that passed it over would be short and not say so.
  `queries.onLiveValuesMoved` says which moved, with no commit, and only the formulas that read those are worked out again.
- A property that takes a formula is a `FormulaTarget`: `typed(on:)` is what the shape holds itself,
  `problem(with:)` and `problem(with:in:)` (the file as the run took it up, for what the file holds:
  Colors' names) what is wrong with an answer as a value of it, how a panel says one under its value is `FormulaCaption` (its pieces, what is wrong in its ink);
  `canonical(_:in:)` the one way a formula that reads the property is told it (a color named in any case, a short hex).
  What an answer is judged by that is no shape's moves with `FormulaIndex.targetsDidChange()` (the graph judges every property's answers again).
  `isTroubleSaid(of:on:in:)` is whether the shape, as it's drawn now, says itself what is wrong with a slot's formula, where it stands (false by
  default): then the issue (`FormulaIssuesPlugin`) puts no ring round the shape ([validation](validation.md)).
  `slot` is `$` and the name, public so the owner reads its answers back.
  `caption(of:)` is what a slot is called where a person is told of it (its pill, VoiceOver, an issue), the name by default.
  Colors' is the one shipped ([colors](colors.md#a-color-that-is-a-formula)); a title is no target: it is worked out when a field is written,
  over the record alone ([types](types.md#a-title-from-typed-fields)).
- **Many slots.** A target that `hasManySlots` takes `$name:` and anything after it, a slot for each thing a shape keeps a formula for,
  and never `$name` alone (`takes(_:)`; `editor.formulas?.target(_:of:)` finds the property a slot of a kind's fills).
  They are the shape's own: no giver fills one, no formula reads one by name, they are never values of the shape
  (`draw` takes one under `formulas:` of a shape, not of a type), and a shape that becomes a type keeps them.
  Check slots (`$rule:…`) are filed the same way, so a target is never called what a check begins with.
- **Several values.** Where a target `holdsSeveral`, an answer of two or more is a list and none an empty list, not a problem
  (`2 values where one fits`), and a shape in it stays a shape; one is itself, no list.
  A working of the slot says the same (`working(_:filling:on:)`), so a face that lights it and a formula being written there agree.
  An empty list is no blank.

## Resting on one

- **FormulaFaces** (platform, a trait, on Formulas, Selection, Adornments, Titles, Topology, Validation and Types, which never imports it;
  imports no product) lights what an answer was worked out from and says the formula: `FormulaFacesPlugin`, one service for an editor (`editor.formulaFaces`,
  `FormulaLooking`), its overlays, the core's outlines, canvas buttons and spots, and Go ▸ Bring What Was Read Into View (`.showWhatWasRead`,
  enabled while an answer is looked at and something it read is out of view).
  It writes no document.
  What it hands the plugins that draw values is `editor.formulaLight.marks`; they draw a lit value in its look ([showing one](#showing-one)).
- **What is looked at** (`FormulaLook`: a `FormulaCell` and what looks at it).
  By the keys: the value that has the keyboard, the first of a focused part whose id is a `FormulaCell` (⌥Tab),
  `formulaLight.focused` (a stop in a note being edited), lit at once, and still lit while the keyboard is on the pill that says its formula (a part whose id is
  a `FormulaPillStop`, or `formulaLight.pillFocused`) and let go as the focus moves off.
  By the pointer: the cell of a formula under it (`editor.hoveredSpot`; FormulaFaces gives the spots: a place of a shape whose slot a formula fills,
  or a giver's `.formula` place), lit after 150 ms of rest and let go 150 ms after the pointer leaves the shape it is about, its chips and its pill;
  going from one answer to another waits the 150 ms again with the first still lit.
  The reach is asked for as the pointer arrives and lit in the turn the rest ends, and what is lit comes from the dim there is (`editor.boardDim`),
  so from another light to this one the board is never whole.
  While the pointer's light shows, the hover of the shape is the answer's (`editor.heldSpot`, Selection's): no outline and no ports stand round the whole note.
  A drag or a press that isn't on its own buttons, editing begun, a board shown, the shape it is on deleted (at once) and Escape (`cancelWasPressed`) let it go,
  and a value let go of with the pointer still on it is not lit again until the pointer has been off it (`dismissed`).
  While the pointer's light holds, the rest of its shape is a spot of this module (`LitShape`), so no light of shapes comes over it.
  `FormulaLight.steps` (← →) and `.presses` (Return) are set here; whoever has the rows hands the keys to them (`step(by:)`, `press(_:)`).
- **What lights, and how strongly** (`FormulaReach`, pure; `ReachWalk` makes it from the engine's workings of one formula for one shape,
  `ReachNames` says which slot a name is on a shape, in the order that formula's names are read in): what each part read at full strength; under `max`, `min`,
  `first`, `last` only what gave the answer, and under `take` as many as a number written there says, the rest ×0.3
  (`ReachCalls`: where a plain number or another argument gave it, every part read is the rest);
  what was read that was itself worked out from something ×0.85 a level, six levels at most; under `count`, `any`, `all`,
  `unique` a shape read is its title (cell `$title`), not a value; a shape a test turned away or that had nothing to give ×0.62, its arrow dashed, or,
  where no arrow led there, its own outline; read anywhere wins over left out, the strongest wins; asked of one name (`only`),
  the other names ×0.3 and that name's own left-out ones show.
  The levels are asked of the engine a level at a time, all of a level at once (`working(_:filling:on:)`), the first whole,
  the rest at most `FacesStyle.deeperWorkings` (400) the strongest first, a newer look dropping the older,
  and a commit or a landing that names what is lit working it out again in place (the last standing until the new lands).
  A loop is its shapes and the arrows its formulas read along, red; an answer that waits is the shape with the trouble and the arrow there;
  a giver's own formula (`FormulaCell.Content.formula`) is the giver's note and the shapes it fills, as many as a look works out (400), those in view first,
  with what each read itself, no pill and no filled box.
- **How it looks** (`FacesStyle`).
  The core's dim keeps each shape in the reach at its strength and takes the chips along (`Dimming.dimsAdornments`);
  the arrows that led to something are `FormulaMarkLook.color` 2.6 + 2.1 s wide, those left out 1.5 gray and dashed, a loop's red, through `TintedOutlines`,
  along the line alone (`linesAlone`, so an arrow's words stand as they are; dashes stand in for the arrow's own line); a title read is a ring round its pill,
  drawn by the overlay for the shapes in view (a count reads the title of everything it counted); a shape on another board is the card that holds it.
  What comes and goes fades over 160 ms from what shows at that moment, a frame at a time over the shapes in view (none with Reduce Motion,
  `FormulaFacesPlugin(reducesMotion:)`); a commit or a board shown while it fades takes it from there or ends it.
- **The pill** says the formula after the giver's chip (`PillContent`, `PillLayout`, `PillPlacement`): 22 high, the chip's tint, `= ` and what is between quiet,
  quoted words .85, names with a purple underline, a slip wavy red, a value of the shape's own that stands nowhere said after its name;
  or why there is no answer, in red.
  It stands 4 points after the last chip where that is clear of other shapes and inside the window (8 point margins), else on a line of its own 6 above,
  else under, and keeps the side it stood on; it wraps inside the window; it opens in 160 ms from 8 points to its left.
  Where the formula reads more than one name the pointer on a name or ← → asks about it alone.
  A loop's pill pressed (a canvas button, where an arrow closes it) or Return on the answer selects the arrow drawn last of those that make the loop.
- **What was read out of view** is counted at the window's edge (`‹ 2 more`, `3 more ›`, `↑ 1 more`, `↓ 1 more`: shapes read at .35 or more and not left out,
  whose middle is outside the part of the canvas the panels leave): a click, or the Go item,
  brings those and the answer's shape into view with `revealIfOffscreen` (no closer than the view is) in one Back step.
- **VoiceOver**: an answer lit by keys announces its slot, its answer, its formula and how many values it read; a name stepped to, its name and how many.

## Writing in place

- `FormulaWritingPlugin` (FormulaFaces' `Writing/`, listed after `FormulaFacesPlugin`; one service for an editor, `editor.inPlaceWriting`:
  `InPlaceWriting`) is who has the field: it sets `formulaLight.opens`, and a call answers false where the shape can't change (the core shakes it),
  has no such value or draws none (a skeleton).
  It writes only through `FieldWriter` and `FieldDefiner`.
  A field opened while another is open keeps the first as it was typed.
- **A property's slot** (`$color`, or one of many, `$pick:a3f9`) is called by its target's caption (`FormulaIndex.caption(of:on:)`, in `PropertySlots.swift`):
  the step it opens, VoiceOver, the pill's stop and its issues.
  On a shape that holds no values it is written from nothing (`CanvasEditor.writesSlot`): a `.value` place of the slot opens an empty formula,
  which is the property's and makes no value, a number too; emptied at Return it is gone.
  The field says a list it comes to as how many (`3 values`), and a shape by its title.
  Such a kind opts into `FormulasProperty` (one that doesn't is written none: `CanvasEditor.keepsFormula(in:of:)`),
  says where its slots stand (`formulaPlaces`) and gives its own parts, whose press opens them;
  `=`, Shape ▸ Add Value and `/value` are for shapes with values.
- **One field**, a `CanvasCard` placed `.over` the words (`WritingView`): a white box with a 2-point blue ring, radius 5, 2 by 5 of padding,
  in the words' size on screen and never under 11 points (14 on a 24-point line at 100%: `WritingStyle.Look.ordinary`);
  11 points on 18 with a ring of 1.5 over a tab's words (`.small`, where the words are no larger than 11); dark, 26 tall,
  radius 8 where a rect was given (`FormulaOpening.over`: a type's formula opened out; `.typeName`).
  The words typed stand on the words there (a place says how far inside it its words begin, `wordsInset`, and the box's padding is taken from that;
  a rect given is the words' own), and the whole of it stays 8 points inside what the window's panes leave clear;
  a list goes over the field where it has no room under it.
  How large, how wide and where are asked again at each layout, so it follows its shape, the camera and the zoom.
  Widths in `WritingStyle` (a value from 92, a formula from 176, up to 300; 120 and 34 in a tab; the opened name 190 to 420;
  the next value the shape's width less 22, up to 380).
  From left to right: the name of a value being given one, a quiet `=`, the text (`WritingText`, Mentions' `MentionTextView`: one line however long,
  wrapped under, Return never a line break; `/` a letter), at the right what the formula comes to.
  Under it, a short list (`WritingListView`: dark rows, the lit one tried) or the line that says why a text or a name can't be kept.
  A field that is only a list reserves the line the box would take.
- **What opens, by content** (`InPlaceWriting.open`): `.value` types over what the slot shows,
  all of it selected (the value typed on it as a digit or letter starts it; `=` or `part: .formula` opens the shape's own formula or,
  where only its type has one, the type's; a draft opens as it was left; a yes or no flips; a choice lists its options; a list opens the card it has,
  `editor.fieldCards`, and a value with no card is shown in the panel); `.formula` a type's formula for a field; `.name` the name of an own value;
  `.new` the next value or, on a type, the next field; `.covered` goes back to the type's formula (one step, `Use Formula`, answering true with no field);
  `.overs` lists the shapes that say something over a type's formula.
  `closed` says how it ended: Return `.kept`, Escape `.escaped`, Tab `.tabbed`, a press elsewhere or another field `.left`.
- **A property's formula** (`color = if(…)`): where a formula is typed under the name of a property that takes one (`editor.formulaProperty(named:on:)`:
  the shape's kind takes it, or, on a type, some kind does, and no value or field goes by that name already),
  the line's formula is the property's and no value is made: on a shape its own (`FieldWriter.addValue(_:to:)`, `writeOwnFormula` for the slot `$color`,
  which takes away what was given by hand), on a type the one all its shapes have, said in its rows;
  a type that has one says `It has a color already.` On a type `title` is such a property too (`$title`):
  one that reads more than typed fields is said (`FieldBook.problem(withTitle:of:)`) and kept as a draft beside the last that didn't
  ([types](types.md#a-title-from-typed-fields)).
  Without the `=`, `color blue` is a value called color.
  What a property shows (the dot of a color, slot `$color`) is no value to type over: pressed, or Return on it, it opens the formula that gave it,
  the shape's own or its type's (`InPlaceWriting.openFormula`).
- **A formula** is worded for the shape or its type (`worded`), the caret at its end, marked as it reads (`FormulaPiece`:
  what it reads in the purple of what is lit, words a little quiet, a slip wavy red).
  What the board shows is the last text that reads (`problem(with:for:)` nil), written as it is typed inside the card's step (the shape's own through
  `FieldWriter.writeOwnFormula`, a type's through `FieldDefiner.writeFormula(joining:)`); one that doesn't is kept beside it as a draft.
  A slip is shown once the caret is past it with something after, or Return asked, never while the word is being written, and announced once.
  Return on one that doesn't read keeps the field open; emptied, Return takes the formula away, and emptied and left it stays as it was.
  What it comes to is said at the right once it has landed (the shape's own formula) and announced once typing pauses (700 ms).
- **A value** is written as it is typed, by what it looks like (`FieldText`) for an own value and by the field's kind for a type's;
  emptied it gives way to what is under it, and the formula under a value typed over it stays.
  Where it is text, or the shape's own, `@` lists what can be mentioned, and a pick is a pill, as in a note's row
  ([types](types.md#mentions-in-a-value)): `session.text` is then mention text in its stored form, and a formula's the characters typed (`session.typed`).
  The box grows to its pills as to its words (`MentionTextView.widestPill`, the most room the text can have), so a name breaks only where the box can't.
  In a number, a date, a choice, a formula, a name and the kind of a field `@` is a letter; `=` before a pill makes a formula in which it is its name.
  `=` first makes it a formula; Delete in an empty fresh formula makes it a value; a text that begins with a function of the language is a formula where the
  field is not text.
- **The next value** (`WritingNew.swift`): a name then a value or a formula; the line is read as typed (`nights 3`, `owner: Dana`, `cost = 3 * 140`,
  a day such as `Nov 3` a value).
  An `@` where a word starts begins the value too: `owner @` goes on to it with the list open (on a type it is a letter of the field's name).
  The likely name (`ownNames.likely`) is filled in and the keyboard goes to the value; a name offered gives way to one typed;
  a formula with no name offers the last name it reads; `taken` says why a name can't be had (`FieldBook.problem(withName:on:)`) under the field and keeps it
  open.
  Return adds it (`FieldWriter.addValue`, the step `Add Cost`) and the field goes on to the next line; Return,
  Escape or Tab on a line with nothing typed closes it.
  Closed with a value and no name it is kept as a nameless draft (slot `""`, `= ` before a formula).
  On a type (`WritingFields.swift`) the name goes to the kind (Text, Number, Date, Yes or no, Choice, listed as typed, or `=`; a list of words is a choice),
  and `FieldDefiner` adds the field in one step.
- **A name** typed over (`WritingLists.swift`): Return moves the value and respells what reads it, then, where other shapes have an own value of that name,
  the list `Rename it on the other 4 too`, `Only here`, the first lit and ringed on the shapes it reaches; Escape leaves it.
  **The shapes typed over** a type's formula (`.overs`): `Use the formula for all 3` (never for one alone) and up to eight shapes, `Acme 50 → 48.5`,
  the lit row tried on the board and put back as the light moves on or the list shuts; a type's first formula over values already typed ends in
  `Use the formula for all 5`, `Keep the 5 as they are`.
- **The line that adds a value** (`NewLine.swift`): faint `add value` (`add field` on a type) at the `.new` place, after the values a shape has,
  while the pointer is on them or on the line (`newLineCandidates`), while a note that has some is typed in (its rows view draws it),
  and while it has the keyboard.
  It is of a type, and of a shape of no type that has a value already (`fieldBook.offersNewValue`).
  **A shape with none says nothing of it**, pointed at, selected or typed in: nearly every shape could hold a value and most never do,
  so a line offered on each would be all over the board.
  Nor does a shape that is only selected, or hovered by what names it (a row of the table of contents, a mention), or a shape of a type;
  nor an arrow (the line would lie over what the arrow is drawn as and over its handles), a skeleton, a read-only shape or anything while something is dragged.
  Which part of its shape the pointer is on is no change of hover, so the line keeps what it was last drawn for (`drawnNewLines`),
  and a move that changes that asks for a frame.
  It is an overlay, so nothing moves.
  A press on a value or on it, on the shape itself, is Selection's face (a typed value in a note's row is the rows' own);
  where it stands off its shape it is a canvas button; it is also a part (⌥Tab, Return).
- **The first value** of a shape is given by its context menu's Add Value, `=`, and `/value`.
  **`/value`** (`FormulaWritingPlugin`, for one shape that can hold values, never a type; found as `add-value` and `formula` too) reads what follows it
  as the line reads it (`NewValueLine.read`).
  `/value cost 1480`, `/value owner: Dana` and `/value cost = sum(incoming.cost)` are added at once, the step "Add Value".
  A pill after the name (`/value owner @Ann`) is a mention in the value.
  Anything less opens the line with what was typed on it, so nothing typed is lost (`InPlaceWriting.addValue(to:saying:)`): nothing after it,
  a name alone (it is the name, whatever name other shapes make likely), a value or a formula with no name, a name the shape has already,
  a formula with a slip in it.
  A draft left on the shape with no name stays where it is, and is not run together with what was typed.
  As the line closes the keyboard goes back to the words the command was typed in.
  A shape that can't show the line (a skeleton) shakes.
  **`=`** with one shape selected that can take a value opens it with `=` typed, and Shape ▸ Add Value (Add Field on a type) is the same command (`.addValue`);
  the key is shared with Keyboard's zoom in (`registrar.shortcut(chord, title, joining:)`: the commands run before the key's own,
  and the key goes on when none can).
- **What ends it keeps what was typed** (`InPlaceWriting.end`, `cardClosed`): a value and a formula are in the file as they are typed,
  and the next value and a name go in as the field closes, whatever closes it: Return, Escape (but a name, which it leaves as it was), Tab,
  a press anywhere else, an undo from the menu (which then takes it back, and a redo brings it), another board shown,
  the keyboard taken by a pane or a palette (`EditingTextView.onLeave`, and `WritingListView.onLeave` for a list that has the keyboard itself,
  looked at once the turn is over), the window closing or the app quitting (`BoardDocument.canClose` closes the card first, so what is asked about, and saved,
  has it).
  Only a shape that is deleted takes a line with it.
  What an input method is composing is no part of the value until it is done, or the field closes.
  A row tried on the board is put back in the card's step as it closes (`undoHistory.finishing`), so a list left alone is no step;
  the card adopts the press it opens in (a click on a type's count lists the shapes typed over and tries its first row inside that press,
  which would be put back as the press ended), and what a try wrote is the field's (`session.wrote`), not a change of somebody else's,
  whatever board a later commit is on.
  A commit that moves the shape or the row out of the view closes the card once it is delivered,
  and what was typed is written then (`CanvasEditor.cardFollowAsked`: [editor](editor.md)).
- **Somebody else's change while it is open** (`hearOthers`, after each commit it didn't make): the same value written elsewhere is what the field then says;
  the value gone or renamed, the shape locked, the type no type any more or without the field close it, what was written staying.
  A line half typed is nowhere else, so it stays to be read and is taken in where it can be.
- **Waiting.**
  A window closes during any wait, so the field waits for everything (the engine, the file's titles, the model) through one method,
  `InPlaceWriting.waiting(for:on:then:)`, and starts no task of its own: what it waits on holds nothing of the field,
  and the field is looked up again to take what came, only where the session is still the open one ([`EditorService`'s rule](editor.md)).
  What waits again and again (the name of a value pointed at) is a static function given what it goes by of the board before the first wait,
  never a method of the field, whose call would hold it; what reads the editor after a wait holds it weakly (`SuggestionFacts`).
  One task that kept the field past its editor made every other wait of the field a crash.
  A new thing to wait for goes through the method and gets its test in `WritingClosingTests`.
- A press on the pill after a type's chip, or on a name in it, opens the formula it says over it (`FormulaLooking.openFormula`).
- Keys: Return keeps, Escape comes out one level and loses nothing, Tab and ⇧Tab keep and go on; ↑ ↓ go round a list, Return,
  Tab or Space pick the lit row (Tab with none lit goes on), and Escape and Tab shut it.
  The field is a text field for VoiceOver with the name of what it is about (`Value`, `Formula`, `Name`, `Add cost`), and every row of a list is an element.

## Suggesting

- **The list by a field that holds a formula** (FormulaFaces' `Suggesting/`) is the one list the field has (`WritingListView`; the session's `choices`, walked,
  tried and picked as the lists of names and of the shapes typed over are): dark, 13 points, rows 24 high, at most six (`WritingStyle.listLines`),
  a row spoken with its answer.
  It is made in `refresh` (`listing(_:shown:)`: why a name can't be had, the choices of a kind,
  else what can come next) and never takes the keyboard from the field. ↑ ↓ go round the rows that can be picked (not the heading or a note),
  Return and Tab take the lit one (Tab with none lit goes on), Escape puts back what was tried and shuts the list,
  a second Escape the field (in the name of a line that adds a value it closes the line); typing opens it again.
- **What it offers, in this order**: what mends a slip the caret is past (`Nothing is called “ordrs”.` and the name that was meant: the engine's hint, else,
  for a value one note alone has, the nearest name of the shape, of what it holds and of the file's types, `Suggestions.closest`);
  where shapes stand where a number or a day goes, the values of that kind that they hold, or can where nothing there has been read,
  each with what the formula comes to so (`inside.points 24`), what comes to nothing left out; with nothing written yet or words typed, whole formulas in words,
  at most five, none that a value of the shape already is (what a new value may be leaves out the formulas its values have, the types' and its own,
  however they are spaced); where several stand where one goes, what makes one of them (the problem's `options`, each worked out;
  the words of a whole formula in the list where there is one, and no formula twice;
  nothing where the property written holds several: `takesSeveral`); then the names that go on from the word being typed
  (`SuggestionReading.spot` reads the text alone: a name after `and`, `or`, `not`, after a dot, in a test in brackets, after braces, names of several words,
  of other scripts and of words of the language, said as the formula says them), each with what it comes to (its first two, `…` for more),
  the values other shapes hold by their titles (`{"Flights"}.cost`, those that point at the shape first, none that it points at; a type's formula,
  which is for many shapes, is offered those of shapes of no type alone), `today`, and the functions once a letter is typed, each with the line the table says;
  in braces how a query of these shapes starts (`:is-a("`, `:edge-to(:scope)`, `:start-of(`, `:scope > *`),
  then the words of the query language (`QueryCompletions`) and, after a quote, the titles of types or of shapes; where a color is what is written,
  the file's color names after a quote and as a word's end, each with its dot.
  After those that begin with what is typed comes what is near it (below).
  On a type the shape it is tried on heads whole formulas: of its shapes the one with the most to read, chosen off the main actor (`TypeShapes.first`).
  What titles a type's notes (`$title`) is offered the typed fields it may read and nothing else.
- **What comes near** (`NearWords.swift`; the owner's ask, 2026-12-18): from three letters (`SuggestionReading.nearFrom`),
  after the rows that begin with what is typed, those the one matcher finds near it ([fuzzy matching](fuzzy-matching.md)): names,
  `today` and functions (`totl`, `cuont`), the titles of types and of shapes in quotes, the values other shapes hold by their titles (`flihgts`), and colors.
  Of several words typed each is a word of the name, in any order (`cost total`), and what says more of them comes first, in place of all of them
  (`nearName(in:among:)`); a name written whole has nothing near it.
  None is lit, so Return keeps what is typed.
  A new field's kind that none begins so is said to be none, all of them listed with the near ones first (`nubmer`, `enum`) and none lit.
  The file's titles and values are read off the main actor, since a loose match reads every one (`FileTitles.near`, over keys made as the file is read):
  asked once a word, through `waiting`, and the list is made again as it lands; asked again once the file is read again,
  the rows what they were until that lands, so a lit one stays lit.
  The file isn't read for fewer than three letters.
  Whole formulas fitted by no word as typed are listed where each word is near one of theirs (`WholeFormulas.isNear`: `the bigest cost`),
  after every name (`summ` is `summary` before it is a sum), to be picked:
  Return on the words asks the model, never takes one that only comes near (`askOrTake`).
- **Whole formulas in words** (`WholeFormulas`, pure over `IdeaInput`) are made from the names the shape answers to and what stands in them: sums, averages,
  counts, the latest and the earliest of what its rows, what is inside it and what points at it hold, what is left of a limit,
  a color once a limit is reached or a day has passed; words typed find them by what a person calls them (`fits`:
  every word typed is one of theirs or begins one).
  A yes or no is said so that it reads for any name (`NameWords.Flag`: `sum of orders’ total that aren’t late`, `unpaid` only where the word takes `un`),
  and one of a row's is its label without the plural (`NameWords.one(of:)`: `entry` of `entries`, `address` of `addresses`; `staff`,
  `status` and `news` are left alone).
  They are made when the list is asked for (the names are read once for a field, `SuggestionFacts`: what each list of the sample holds,
  asked of the engine together), and what each comes to is asked of the engine, all at once and off the main actor (`SuggestionAnswers`):
  a row has no answer until it lands, the list is shown again as it does, and what comes to nothing is left out unless nothing else is there.
  A color answers with its dot (`WritingRow.dot`).
- **The one that is lit is tried** (`tried`, the one way a list has): on a value or a type's formula its formula is written as the field's own and put back as
  the light moves on, the list shuts or the field closes, in the card's step, so a list left alone is no step;
  what it comes to stands at the right while it is lit.
  A line that adds a value has nothing to write on yet, so its lit row lights what it reads and says what it comes to.
  The name of a whole formula lit stands in the line's name where nobody has typed one, as what picking it would call the value,
  and goes back as the light moves on (`lend`, `takeBackName`).
- **The light while writing** (`FormulaLooking.tryOut(_:)` with a `FormulaTrial`, asked by `lightWritten`):
  what the formula in the field reads on the shape it is tried on is lit as if its answer were rested on (the rest of the board dimmed by
  `FacesStyle.writingRest`, none where it reads nothing), worked out by the engine off the main actor and shown as it lands, so no letter waits for it.
  With the caret in one name only what that name reads (the others ×0.3); with a row lit, what that row's formula reads;
  a text that doesn't read yet is lit by the last that did; emptied, its answers stand faint (`FormulaMark.Part.faint`).
  Gone as the field is.
  Nothing else lights while it is.
- **Pointing** (`Pointing.swift`): while a formula is written and the caret stands where a name can go (`SuggestionReading.hole`),
  the pointer on a value of the board is a spot (`PointSpot`, asked before the answers' own),
  outlined (the core's outlines) with the name a click would write in a tip, worked out by the engine (`route`: every name the shape answers to,
  then those of what they lead to, three steps): the shortest that reads it from the shape the formula is for (`orders.total`;
  `incoming.cost` where a list is wanted, or begins a formula that may come to several,
  else the one shape's by its title where it reaches several), as one of its shapes says it for a type's:
  a value on any shape of the type itself is the plain name, as it is on the one it is tried on; a field's row on a type's note (`FormulaCell.Content.field`,
  a place only while a type's formula is written) gives the field's name on this type's note,
  and the path from this type with the name (`orders.total`) on another's, none where no relationship leads there.
  A name the formula reads already is the one shape's.
  The click is the card's (`CanvasCard.claimsPress`, `pressed`: the editor and the host's monitor ask; the press goes no further);
  one that writes nothing is any press and ends the field.
  By keys ⌥Tab goes over the values in view in reading order, Return writes the one lit, Escape lets go of it.
- **The whole file** (`FileTitles`): the titles after a quote in braces and the values said by a shape's title are the file's, those of the board shown first.
  The file is read off the main actor, from the table `FormulaIndex.values` takes, when a list first needs it,
  and again once the file has been still for `WritingStyle.still` (`freshen`; the list says what it said until that lands);
  a letter then looks a prefix up in keys kept in order and reads nothing of the file, whatever it holds;
  what only comes near it is found off the main actor (above).
  A shape deleted or a board shown while a list is up closes the field, and what was out for it is taken back.
- **One light**: while a formula is written the hover is the field's (`WritingSpot`, held by `editor.heldSpot`,
  on the value pointed at else on the shape the field is over), and `editor.isHoverHeld` is set,
  so the light a hover would give the shape under the pointer waits (Neighbors reads it as it reads `hoveredSpot`) and only the formula's own is on the board;
  it is let go as the field is.
- **Words**: two words or more that don't read as one end the list with `✦ the words`; that, or Return where the one formula in words that fits isn't,
  asks `editor.formulaWords` (the line reads `Interpreting…`, the board keeps what it had, the answer is the field's text with the caret at its end,
  tried as typed text is).
  Escape takes the question back; a failure stands in the line in `FormulaWordsProblem.words`, the words kept.
  With no model there is no line.
- Testing: FormulaFacesTests' `Suggesting…` suites hold each behavior with the rig's boards (`SuggestingRig`: `land()` waits for what the engine works out);
  CompositionTests' `FormulaSuggestingShippedTests` walk a trip's total, a type's new field from `=` and a slip mended on the shipped app, by mouse and by keys.
  The names of other scripts, the caret at every place of a text of braces and quotes, a shape deleted under the list,
  and a letter's cost on a file of 10,000 shapes of a type, as many plain ones and 200 types (the list under 8 ms in a debug build,
  a letter's median under 25) are held there; the hover that lights nothing while a formula is written is held by `FormulaSuggestingShippedTests`.

## Words

- **FormulaWords** (platform, an engine, on Formulas, QueryTranslation, LanguageModels, Queries and Topology; no UI) makes a person's words into a formula:
  `editor.formulaWords` (`FormulaTranslator`, `FormulaWordsPlugin`, which lists after Formulas, the queries' translator and Types),
  `ask(_:for:filling:on:)` with the names of the shape's types (`FormulaNamesKey`), the slot to fill (a value's key, `$` and a property's name,
  or `""` for a value with no name yet) and a sample shape to try it on.
  It answers with the text of a formula as a person types it (names as the rows say them, no `=`), or throws a `FormulaWordsProblem`.
  A formula is no query, so it isn't `editor.interpretations`' to ask, and nothing is kept in the document: whoever asked puts the answer in the field.
  `ask(_:for:as:on:)` asks for a formula that fills no value, with the caller's own words after the prompt, what it is for and the formula there was
  (`FormulaWordsTest`: LanguageRules', for a rule's sentence, [language rules](language-rules.md)); there a formula with a slip the second time is none.
  The caller says what it `accepts`: `.yesNo`, where anything else is a slip, or `.several`, where one value or a list is taken as it is
  and the model is told so after what it fills (`FormulaWordsFacts.takesSeveral`).
  `isAvailable` says whether a prompt, a model and an engine are there; the line that asks isn't shown without them.
- **The model** is the one `--ask` asks, with its settings: the translator's `style` (`AskStyle.shipped`, the small model, unless a list passes another),
  read at the question.
  The system prompt is `Shipped/ask-formula.txt`, read by `FormulaWordsPlugin()` (a test that asks passes its own: `init(prompt:)`;
  where there is no shipped text the service asks nothing).
  The prompt says the language in fewer words than the canvas skill's page does, with a table of the functions held to `FormulaFunctionTable`'s,
  and the blocks of the request, which a test holds to what the request writes.
- **What it is told**, one message of blocks (`FormulaWordsReading` reads it off the editor, `FormulaWordsFacts` writes it):
  `<words>` as typed (a thousand characters at most), `<fills>` (the value's label and what it takes, or a `$` property,
  or one of a property's many slots by its caption, with that it may be a list where it holds several, or the name alone where nothing defines it),
  `<shape>` (the sample's title, kind and all its types, or the types alone, and today),
  `<names>` and `<fields>` (`--ask`'s `fields` fact: the file's types with their fields and relationships).
  `<names>` has three parts.
  Values: every value the shape answers to besides the one it fills, the sample's own as well,
  each with its kind and what it comes to on the sample as a formula writes it (`blank` where nothing is there; nothing said where its formula has no answer).
  Rows: the types and the values at the far end, as the relationship says and as the shapes there have them, what the arrows that lead there hold,
  the rows those shapes have in turn, the query that takes the row all the way where it leads to more of the shape's own type (`allTheWay`: a step's steps,
  along arrows as they are drawn, which the model doesn't work out from the words), and how many shapes are there on the sample,
  with their titles when there are five or fewer.
  Around it: the same of what every shape has (`inside`, `parent`, `incoming`, `outgoing`, `from`, `to`), where the sample has something there no row says;
  `inside` is told with what is in the frames in it, which a formula looks into.
  A board with no types says everything it has there.
- **Names are told as a formula says them** (`FormulaText.saying(_:afterDot:)`: bare, run together, or quoted after a dot), and only those it can read:
  of two rows called alike the first, and no row a value is called as.
  **What somebody wrote is material**: a title and a text are in quotes, on one line, with a quote in them escaped, and cut at a hundred characters,
  so nothing on the board reads as more of the request, and the prompt says none of it is an instruction.
  Nothing of a shape's own words goes.
- **What it costs, and the cut.**
  Taken at once on the main actor: the names (kept by key), what the sample's values come to (`FormulaIndex.answer`, `typed`) and the types' text,
  which Types keeps until a type changes and cuts itself: 8,000 characters, the types that share a word with the words first,
  then by how many shapes are of each, the rest named on a last line.
  That text is most of what a question costs: on 200 types and 10,000 notes about 35 ms in a debug build (it counts every type's notes at each question,
  as it does for `--ask`), and the first question after a type changes as much again to write the types' lines.
  What a list holds on the sample is asked of the engine (`working`, all together), which works it out off the main actor.
  What its shapes have is read off forty of them, spread over the list.
  Past 60 values, 30 rows, 20 values of a row and 30 of a choice, the rest is said by how many.
- **What it answers.**
  The last line of the answer, read as a formula (a fence, one pair of backticks and a `=` taken off) with its names as the rows say them,
  or `CANNOT` and why for words no formula says.
  The first is checked as a person's is (`problem(with:for:)`) and tried on the sample, and asked for again once,
  told `formula:` and `slip:` (the problem's words, its hint, and its place in characters), where it has a slip, reads what it fills,
  or comes to what can't go there; never for what a shape's own value is to blame for.
  The second is given as it is, a slip and all.
  A refusal, a cut-off or empty answer and the model's failures are `FormulaWordsProblem`s, whose `words` are the app's one set (`InterpretationStatus`:
  Needs an API key, Key rejected, Rate limited, Timed out…; `No formula for these words` for a refusal and for `CANNOT`) and whose `action` is Open Settings or
  Retry.
  Cancelling the task asking takes the question back (`cancelled`, which says nothing), and so does a file closed with one out,
  before the model is asked or while it is: the editor is held weakly, and not across an await.
- **The live check** is `scripts/formula-prompts` (`mise run eval:formulas`): cases on boards drawn by `canvas draw`'s engine (orders and customers, a sprint,
  a trip with no types, a plan, cars, a studio whose names are hard, a shop whose arrows hold values and whose titles read as orders to the model),
  each held to what a reference formula comes to on named shapes, and the prompt's record.
  Of its 390 questions 388 pass in each of the last two rounds; its README says what goes wrong, mostly which way a row of steps goes.

## Issues

- `FormulaIssuesPlugin` (a plugin of its own, so a list without Validation leaves it out) is a rule on every shape that can hold a formula (`FormulasProperty`),
  over what the engine's `onChange` said, kept per shape and slot (`FormulaTrouble`): an error on a giver for a slip in its formula (`FormulaProblem.line` in
  the words the formula is shown in, the slot as its field, one of a property's many slots by its caption), looked at again as the answers of its shapes land,
  since some slips show only once there is a shape to work out, an error on each shape of a loop and on a shape whose own values are the trouble (`.value`,
  `.unfit`, and a slip in a shape's own formula), of what stands on it (`FormulaIndex.standing(on:)`: what shows in each slot,
  and each giver's answer to a check, since two types may check by one slot), nothing for a shape that only waits or waits for its first answer.
  A landing that changes a shape's trouble has Validation check it again (`recheck`), once the commit that brought it has settled;
  `:invalid` waits for the engine, which is one of Topology's settling sources.

## Testing

- FormulaCommandsTests run `canvas calculate` as the server runs it, over CanvasTesting's chores and pockets and the formulas that need no value or row a plugin
  gives (`title`, `inside`, a query in braces): its help (the functions the registry has, a plugin's own among them), its words, a formula alone,
  a query's rows and `--limit`, `--why` over what a pocket holds, what it refuses (a slip with its place and what was meant,
  a formula that reads a shape with none, a shape's own trouble in its row, a query's refusal), what one row lists at most,
  a part that reads the whole file counted once for many shapes, the main thread's time over ten thousand, a shape deleted before its answer came,
  and `pending` after two seconds.
  CompositionTests' `calculateShippedTests` are the design's thirteen asks (the ones that need nothing of the pieces that draw values and colors on a shape and
  write rules and read a repository: the customers' average, what Globex's unpaid orders come to, which customers average over 50,
  why Acme's is 48.5 and why Initech has none, a name nothing has, the sprint's room left, the launch plan,
  the trip's total and what it would be for five) over the boards `canvas draw` makes of them,
  and what a draw and a query say when answers haven't come (`pending`).
- FormulasTests use fixtures only.
  `showingTests` hold where values stand, the light, its look and a formula's pieces.
  `dayTests` hold `FormulaDay` to Foundation's calendar; `keptTests` hold how a shape's formulas are written.
- The language is tested over `TestBoard`, a world written out by hand (types, relationships, shapes with typed values and formulas of their own, frames,
  arrows, titles; queries answered by closures; a value shows what is typed, else the shape's own formula, else its type's).
  `Boards` has the design's examples: orders and customers, a sprint, a trip, a plan, cars.
  `CheckTests` are the design's examples, message for message (a hint's quotes are taken off both sides: the app quotes every hint);
  `RuleTests` hold the rules that are easy to miss; `TreeTests` reading, bounds and closed parts; `WorkingTests` what was read, showing, the check,
  the functions, names, a world that keeps closed parts and one that isn't ready; `GeneratorTests` make a few thousand formulas from a seed (also damaged ones
  and random bytes): reading never crashes, a written tree reads back, working out twice and in a world that isn't ready at random reads comes to the same.
  `EdgeTests` are where the language is easy to get wrong (numbers and days at their ends, names in any script, lists of several kinds,
  what a world is asked for, that the check says nothing of what may be answered) and what it costs over 10,000 items and on a small stack;
  `PageTests` hold what the canvas skill's page on formulas promises.
- The answers are tested over `Goods`, what Types gives notes in miniature (types with fields and formulas, relationships whose rows have a label each way,
  colors, places, words of queries that read facts).
  `AnswerTests` are the named cases, with what a commit works out again (`work`, a debug build's counts).
  `WanderingTests` change a file at random (`Wanderer`: values, formulas, types, links, places, boards, kinds, order, undo, other files,
  rings of formulas) and after each change hold every answer to `PlainAnswers`, which works each formula out once over the file as it is,
  with none of the graph's code (nor Topology's of what stands for what: a `Buoy` stands for other shapes, as a reference does),
  reading for every other what the service says it came to: where each is right by what the rest say, all are.
  A formula read in the words of now and kept from those comes to the same on every shape.
  A second test makes several changes at a time with the runs cut short anywhere (`cutsRuns`) and coming home between two of them.
  Both also hold that nothing moved untold (`Mirror`), that workings come to the same, and that an editor where nothing lands later says the same.
  `FORMULA_CHANGES=4000 FORMULA_SEED=9 TEST_FILTER=wandering ./test.sh FormulasTests` goes further than the tests do: do so after a change to the graph.
- `ReachTests` change one thing that an answer goes by only one way, so that nothing else of the commit would have it looked at:
  each clause of `reach` and `put` has one.
  Its `meanwhileTests` change something once a run has ended and before it is home (`sendAway`).
  Who adds a clause there adds one here, and takes the clause out once to see it fail: the random changes seldom meet a thing only one clause sees.
- `MeetingTests` make one change upon another, the first cut short after each few steps or on its way home (a type deleted and brought back,
  a loop made and opened, a name taken by another value), write to the file for an answer heard of, keep two editors of one file,
  and work out a formula nested to the limit and one at the end of two thousand.
- `WritingTests` hold `bound` and `worded` over files made at random whose names are the language's words, other scripts', full of quotes,
  or one name of several things: what is kept comes to what was typed, on every shape, then and after each of a run of renames,
  and so does what is read and kept again.
  `FORMULA_FILES=300 TEST_FILTER="kept as" ./test.sh FormulasTests` tries more.
  `PageTests` hold what the skill's page on formulas says, a sentence at a time.
- FormulaFacesTests' writing tests (`Writing*Tests`, over `WritingRig`: a canvas in an unshown window over the plugins writing needs and kinds of the tests'
  own, `WritingKinds`: slabs that draw values or a type's fields, pens whose tab says values in a line,
  wires) hold each behaviour of the field by real keys and presses, the design's trip and sprint by the pointer and by keys alone, and what VoiceOver hears;
  `WRITING_PICTURES=DIR TEST_FILTER=Pictures ./test.sh FormulaFacesTests` writes the states of the field.
  CompositionTests' `fieldShippedTests` (over `Story`, the app on one of two boards and driven by keys and presses) lay it over what the app draws,
  a frame's tab, a card's foot, an arrow's pill, a note's answer, at three zooms, and end it as only the app can; `fieldPictureTests` write it there,
  for the same variable.
  `WritingClosingTests` close the window at each thing the field waits for, needing no load: the close is a task queued behind the ones just started,
  the engine is held off with `formulas.cutsRuns`, and each test sets up in an autorelease pool of its own,
  else AppKit holds the window's editor to the test's end.
- FormulaFacesTests' `Suggesting*Tests` (over `WritingRig` and its boards, `SuggestingRig`:
  `land()` waits for what the engine works out for the list and the light) hold each row of the list and its order (whole formulas in words,
  names with what they come to, mends, shapes where a number goes, several where one goes, braces, functions), the lit row tried and put back,
  the light while writing (`lit(shape, slot)` reads the marks), pointing by the pointer and by ⌥Tab, the words handed to a scripted model (each failure,
  a question taken back), what making a list costs the main thread (`listingCost`), and draw the list,
  the light and the pointing (`WRITING_PICTURES=DIR TEST_FILTER=Pictures`).
  CompositionTests' `FormulaSuggestingShippedTests` walk the design's examples on the shipped app by mouse and by keys alone,
  a picture at each step where `SUGGEST_PICTURES` says.
- FormulaWordsTests ask a scripted model about Acme, a customer of fixtures of their own (`Fixtures.swift`: the names of customers and orders,
  values typed on a chore), and read what was sent word for word, the second asking, each failure's words, a question taken back and a file closed with one out.
  CompositionTests (`FormulaWordsShippedTests`) ask on the live check's boards with the shipped plugins, where the engine works the rows out,
  try every formula the prompt writes out, hold its table and blocks to the code, and ask on a file of 200 types and 10,000 notes.
- FormulaFacesTests use a kind of their own (`Sheets.swift`: cards that say where their values stand with `formulaPlaces` and draw them by their marks,
  types as cards with fields, wires for arrows) over boards of customers, of steps and of a trip (`Boards.swift`).
  `ReachTests` hold the pure part over the engine's real workings; `LitTable.swift` what lights on those boards, each shape and value at its strength,
  whole and a name at a time; `LookTests`, `PillTests`, `RestingTests`, `MotionTests`, `PlacingTests`,
  `MeantimeTests` the service on the manual scheduler (pointer, keys, timers, placement, loops, counts, fades, the pill at every edge of the window,
  zoom and panel, what lets go and what comes back, workings that land late, a window closed before they do,
  no undimmed frame between another light and this one),
  `CostTests` a reading of 5,000 shapes on the test thread's CPU time, `IssueTests` the rule,
  `PictureTests` the boards drawn in both appearances (`FACES_PICTURES=DIR TEST_FILTER=Pictures ./test.sh FormulaFacesTests` writes them).
  On the shipped list CompositionTests' `FormulaFacesShippedTests` hold it beside the real Neighbors and on real notes (one light to the other with the board
  dimmed all the while, hovering where no answer is the same as without this module, the keys in a note being edited and on a locked one),
  and the gallery draws it there (`formulaFacesStates`).
