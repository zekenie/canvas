# Formulas

## The idea

**A formula works a value out from other shapes. Type `=` where a value goes: on a type, every shape of the type gets its own answer; on one shape, only that shape does.**

- **Think of rows and columns.** A shape is a row, not a cell. `cost` on Flights, or `average order` on Acme, is the column, and types, arrows and frames are how one row finds others. So no shape is a number. It holds values, each with a name: the title says which thing it is, and the name what is measured.
- **On a type.** A Customer's `average order` is `= avg(orders.total)`: the orders that point at it with a Placed by arrow, and the average of their totals.
- **On one shape.** A note called Total has `cost = sum(incoming.cost)`. It needs no type.
- **On more than numbers.** A formula can give a color, a day, words, or yes or no: `color = if(due < today and not done, 'red')`.

On a type you see the formula. On its shapes you see the answer. Answers follow the board as it changes and are never saved in the file.

`orders` is short for a query, `{:start-of(arrow:is-a("Placed by"):ends-at(:scope))}`, where `:scope` is the shape the formula is for. Any query can stand in a formula, in braces.

## Mockup

**It is a page you can use: [Formulas mockup](https://claude.ai/artifact/QAEEFmGNTk23VXaeMmYDEr).** Rest on an answer, click it, type a formula, drag a task between sprints, press ⌘Z.

You never open a card or a panel. The board itself says where an answer came from, and you write in place.

[a-rest] **Rest on an answer.** The board dims to what Acme's 48.5 came from, and its type opens out to say the formula.

[a-own] **Their own.** Acme has a formula of its own and Globex a typed 90. What each stands over stays beside it, struck out: click it to go back.

[b-red] **Why a task is red.** A color can be a formula too. Resting on it shows the date that did it.

[c-total] **One shape, no types.** Total's cost is the sum of the costs that point at it. Insurance has none yet, so its arrow is dashed and it adds nothing.

[d-launch] **Down the arrows.** Launch's day comes from Test, Build and Design. Copy was never the one holding it up, so it stays faint.

[e-rule] **A rule with nothing to judge.** “At least 25 years old” is worked out, so no model is asked.

It leaves out the form in the panel, `Formula…` where a color is picked, and formulas a model writes from words.

## Decisions for you

**Two choices change what people see. Both come in the fourth of five landings (see Build order), and nothing before it waits on them.**

| Choice | Recommended | The other way |
|---|---|---|
| Does `[color="red"]` find a task a formula turned red? | Yes. A query finds what you see. The skill page is written this way. | Only a color set by hand, as a type's color is treated today. |
| Who turns an English rule into a formula? | The model, at once, with the formula shown under the sentence and one ⌘Z to go back. | The model offers it and you click. |

Smaller calls are made below, and each is easy to turn round:

- A shape of no type can hold values too, each with a name of its own. **Decided: yes.**
- A shape can hold a typed value and a formula for the same name.
- A title taken from a field becomes a formula for the title.
- Frames and subboards start being checked by the rules of their types.
- Words where a number goes (`TBD`) are left out of a sum, as a missing value is, and you see which one it was.
- A note that is given a type keeps the values and the color it had.
- A reference pill in a frame adds nothing to the frame's sum: the original counts where it is.

One effect is worth knowing: a board that reads `today` changes overnight, with no step to undo.

## How people use it

**A value is a name and what it comes to, the size of the words around it, with a faint `=` when it is worked out.** No shape shows a number without its name.

| On | Its values stand |
|---|---|
| A note | In rows under its words, as a typed note's do today |
| A frame | In its tab, after the title: `Sprint 12  points = 24  capacity 22`. Worked-out ones come first. The title is never cut: what doesn't fit is a quiet `+1 ›`, and the panel has them all. |
| A subboard | Along the foot of its card, under the small picture: `files = 133  lines = 28,649` |
| An arrow | In a pill on its line, which shows the first and opens the rest, as a relationship's does today |

[f-where] **Where values stand**, on a note, a frame, a subboard and an arrow.

Zoomed out, a shape shows its title and a bar for each row, as it does today. No number ever stands in for it.

**Rest on an answer to see where it came from. Click it to change it: on a shape, that shape's alone; on the type, every shape's.**

| You | What happens |
|---|---|
| Rest on an answer | The board dims to the shapes, arrows and values it came from, and the type's name opens out to say the formula. |
| Click an answer and type a number | Only that shape changes. What its type says stays beside it, struck out, and the type says `1 typed over`. |
| Click an answer, or an empty value, and type `=` | A formula for that shape alone. |
| Click a formula, on the type or where its name opened out | It changes for every shape of the type, and their answers move as you type. |
| Click a value's name | Type another. Formulas that read it follow. Where other shapes have a value of that name, a list offers `Rename it on the other 4 too` or `Only here`. |
| Click `2 typed over` on the type | A list of them, `Acme 50 → 48.5`, each tried on the board as you walk it. Return goes back to the formula for that one, or for all of them. |

**Adding one is a line you type as it will read.** Point at a shape, or select it, and a faint line shows where its next value goes: `add value`, or `add field` on a type, where every shape of it gets the row.

| You | What happens |
|---|---|
| Type `cost 1480`, or `owner: Dana` | A value, typed by hand. Return adds it and goes on to the next. `$1,480` and `8%` are numbers too. |
| On a type, type a name and Return | Its kind: Text, Number, Date, Yes or no, Choice, or `=` for a formula. `size: small, large` is a choice already. |
| Type `cost = 3 * 140`, or `color = if(…)` | A formula. Pressing `=` on a selected note starts one. |
| Click a value on the board while you write | Its name goes in: `orders.total`. A second click on the same value makes it that one shape's: `{"#1042"}.total`. |
| Type words, “the biggest paid order” | The model writes the formula, and the formula is what's kept. |
| Write “…and the average total of its orders” in a type's words | The model writes the field with its formula, as it writes the type's other fields. |
| Start a new rule with `=`, or type `=` under one's sentence | The rule is worked out instead of judged. |

[a-empty] **Where one starts.** `add field` opens a line for a name, and lists whole formulas in words, each with the answer it would give. The one you are on lights what it reads.

**Every value gets a name before it counts, and the likely one is filled in.**

- The likely name is the one the notes pointing at it use, or else the one the board used last. So a column of costs is numbers and Return.
- A number with no name is kept, with an amber `name` where one goes, and nothing counts it until it has one.
- A formula with no name offers the name of what it reads: `= sum(inside.points)` is `points` unless you type another.
- One that can't be used says why: `It has a cost already.`, `“today” is a word formulas use.`

**All of it by keys.** Tab stops on each answer, each `=` and the line that adds a value, named as VoiceOver says it: `total, add a formula`. Resting there dims the board as the pointer does. From an answer, Tab goes on to its formula, and Return opens either.

**Nothing you typed is lost.**

- Only Return takes a formula away. Empty its field and leave with a click or Escape, and the formula it had stays.
- A field that is filled in and gets its first formula asks: `Use the formula for all 5`, with their answers already showing, or `Keep the 5 as they are`.
- A formula left half written stays as you left it, with the slip marked. The board goes on with the one before.
- Every change is one step of ⌘Z, and ⇧⌘Z brings it back.

**Numbers in one field are written one way.** Once any of them has five figures, all of them get separators: `8,146` beside `28,649`. Where none is that long there are none, so a year stays `2026`. Units and formats are for later: `$1,480` is kept, and shown, as 1480.

Boards that want it:

| Board | Formula | What it does |
|---|---|---|
| **This repository**, drawn by `ingest` | A Module's `lines = sum({:is-a('File'):inside(:scope)}.lines)`, and `files`, a count | Says how big each module is on its card, where only its description says so today |
| **The orders codebase**, `ingest`'s example | A Table's `color = if(count(readBy) = 0, 'red')` | Shows the tables nothing reads |
| **The cars** the English rules are tested on | `milesAYear = mileage / (year(today) - year)` | Gives a rule about mileage the number it has to judge |
| A sprint and its tasks | `points = sum(inside.points)`, `color = if(due < today and not done, 'red')` | Says the sprint's points, and turns late work red by itself |
| A plan | `ends = max(after.ends, 0) + days` | Moves every later step when one slips |
| A trip, with no types | `cost = sum(incoming.cost)`, then `cost = incoming.cost / 4` | Adds up the notes that point at it, and splits it |

The first three are boards that exist. The rest are in the mockup.

## How agents use it

**A question gets an answer, and nothing is drawn. A value the person wants to keep gets a formula.** The mockup's last tab, For agents, has thirteen of these, twelve with the board beside them. Four:

**“What do Globex’s unpaid orders come to?”**

```bash
canvas calculate --board 2 '"Globex"' 'sum(orders[not paid].total)' --why
```

```json
{"query": "\"Globex\"", "formula": "sum(orders[not paid].total)", "count": 1, "rows": [
  {"id": "905B8802…", "title": "Globex", "answer": 130,
   "read": [{"id": "A763E0DA…", "title": "#1044", "total": 70, "paid": false},
            {"id": "1336D562…", "title": "#1045", "total": 60, "paid": false}],
   "leftOut": [{"id": "961922BC…", "title": "#1043", "paid": true}]}]}
```

The agent says: “130: #1044’s total is 70 and #1045’s is 60. #1043 is paid.”

**“Give every customer the average of its orders.”**

```bash
canvas draw --board 2 - <<'EOF'
sticky-note "Customer" formulas: {"averageOrder": "avg(orders.total)"}
EOF
```

```json
{"changes": [{"line": 1, "did": "updated", "kind": "sticky-note", "title": "Customer", "computed": {
  "averageOrder": {"shapes": 3, "blank": 1, "first": [
    {"title": "Acme", "answer": 48.5}, {"title": "Globex", "answer": 80}]}}}]}
```

The agent says: “Written once, on the Customer type: Acme’s average order is 48.5 and Globex’s is 80. Initech has no orders yet. Each follows its orders from here on.”

**“Flag any car that isn’t 25 years old yet.”**

```bash
canvas draw --board 5 - <<'EOF'
sticky-note "Vintage" rules: {"At least 25 years old.": "year(today) - year >= 25"}
EOF
```

**“Show how big each module of this repository is.”** The repository's lens gives Module its formulas once, and no script adds anything up:

```python
d.node(type_key("Module"), "sticky-note", {"title": "Module", "schema": schema("indigo", {}),
  "formulas": {"files": "count({:is-a('File'):inside(:scope)})",
               "lines": "sum({:is-a('File'):inside(:scope)}.lines)"}}, in_=types)
```

Five things are new on the command line:

| New | What it does | Landing |
|---|---|---|
| `formulas:` in a draw script | On a type, it fills the type's shapes. A name the type has no field for becomes one, and values typed before stay as they are. On any other shape it is that shape's alone, and so is `fieldValues:`, which no longer needs a type. | 1 on a type, 2 on any shape |
| `rules:` in a draw script | On a type, a sentence and the formula that checks it. The type's other rules stay. | 4 |
| `computed` in a row | What formulas came to, apart from the `fieldValues` that were typed. `--fields computed` gives those alone, and `pending` says some hadn't come within 2 seconds. | `computed` 1, the other two 5 |
| `canvas calculate '<query>' '<formula>'` | One `answer` for each shape the query finds: the query first, then the formula. `--why` adds what each was read from and what was left out; asked for a value by name, it also says the formula and whose it is. With a formula alone, one answer. | 5 |
| `:typed-over` in a query | The shapes with a value or a formula of their own where the type gives one. | 2 |

A test in a query reads what the shape shows, typed or worked out: `[fieldValues.averageOrder>50]` finds Globex.

**What a wrong one says.** One that can't be read is refused before anything is drawn. A name nothing has is refused by `canvas calculate`, `Nothing is called “ordrs”.` with the hint `did you mean orders?`, and drawn with that as a warning by `canvas draw`, since the next run may draw what it needs. `canvas draw` also warns when `fieldValues:` names a field a formula gives.

**The skill says this a level at a time**, and an agent that never needs a formula stops at the second:

| Level | What it gains |
|---|---|
| The skill's description, always loaded | The word “formulas” and two ways of asking: “total these”, “make the late ones red” |
| `SKILL.md`, read when the skill is used | Five lines: write the formula and never the answer, where answers are in a row, `canvas calculate`, typing over one, and the page to open |
| `reference/formulas.md`, opened to write one | The whole page, drafted in the [Skill page] tab. Its scripts run on today's app with the formulas taken out, and its answers are worked out by the mockup's engine. |

People and contributors meet it the same way. A person sees a type's words or `=`, then suggestions in words, then names, then a query in braces. Somebody changing the code sees one line in CLAUDE.md's map, then `.claude/rules/formulas.md` when they open its sources, then the guide's section.

## The language

**A formula reads like a spreadsheet's, with names and queries where a spreadsheet has cells.**

| Form | Means |
|---|---|
| `points`, `average order`, `averageOrder` | This shape's own value, as its row spells it or run together. Case doesn't count. A name that is also a word of the language, or starts with a digit, goes in quotes after a dot: `me.'2026 budget'`. |
| `orders`, `placedBy` | A row its relationships give it, as the row spells it or run together: a list of shapes |
| `title`, `color`, `inside`, `parent`, `incoming`, `outgoing`, and `from` and `to` on an arrow | What every shape has. `inside` is what you see in the place, without arrows: a frame there that has no `points` of its own is looked into, so a sprint's columns are only layout, and a subboard's card isn't opened. `:inside(:scope)` in a query goes all the way down. |
| `{…}` | A query, with `:scope` as this shape. It finds shapes by what they are and where they are. Their values and color are tested after it: `{:is-a("Task")}[points > 4 and color = 'red']`. It reads the file, so `:selected`, `:invalid` and the like are refused in it. |
| `orders.total` | One thing from each |
| `orders[paid]`, `orders[total > 50]` | The ones where a test holds |
| `lines.(quantity * price)` | Something worked out for each, from the item or the arrow that led to it |
| `[region = me.region]` | `me` is the formula's shape, where a bare name is the item's |
| `+ - * /`, `= != < <= > >=`, `and or not`, `&` | As in a spreadsheet. `&` joins text. |
| `today`, `yes`, `no`, `blank`, `2026-12-31`, `'text'` | A day less a day is a number of days. Text takes single quotes or double. |

The functions are `sum avg min max count any all first last sort unique join contains if round abs date year month day`. Those that take a list take several things too, as a spreadsheet's do: `max(after.ends, 0)`.

- **Blanks.** A blank in arithmetic leaves the answer blank, and so does dividing by 0. Functions skip blanks: the sum of none is 0 and the average of none is blank. In a test a blank is no.
- **Shapes where a number goes** are asked about, never guessed. `sum(inside)` says `“inside” is shapes, not numbers.` and lists what they hold, each with its answer: `inside.points 24`, `inside.severity 3`.
- **A shape without the name, or with words where a number goes,** adds nothing. While you rest on the answer its arrow is dashed, or its outline when it is inside a place. A name that nothing on any board has is said, never a quiet 0: `None of them has a “cots”; “cost”?`
- **Several where one goes** says `3 values where one fits.` and lists what makes one of them: the sum, the average, the largest, how many, each with its answer.
- **Each shape counts once** in a row, `incoming` or `outgoing`, however many arrows lead to it. A value the arrows hold is read off each arrow.
- **The formula's own slips are said once, at the type**, with a suggestion: `Nothing is called “ordrs”; “orders”?` While you fix one, the shapes keep their last answers.
- **An answer has to fit where it goes**: `Region is East or West.`, `A rule is yes or no.`
- **Words where one number goes** are said on the shape that reads them: `Total’s cost is “soon”, not a number.` One that only reads that shape is blank, and raises no issue.
- **It reads every shape the app can show**, private ones too. An arrow at a reference pill counts as one at what it stands for, as in any query.
- **An answer shows to two decimals**, or three figures under 0.1, and is kept whole.

## What can take a formula and who opts in

**Any property can take a formula once the plugin that owns it opts it in.** Named values come first, then `$color`, then `$title`.

| What | On a type | On one shape |
|---|---|---|
| A value with a name | `=` in its row, `add field` for a new one, or the schema | `=` in its row, or `add value` for a new one |
| `$color` | `color =` on the same line | `color =` on the same line, or `Formula…` where a color is picked |

The two names with a `$` are the ones the app acts on: it paints with one and calls the shape by the other. Every other name means what the person who typed it means, and that goes for a field called `value`.

**Some never should:**

- what formulas find shapes by: a type, an arrow's ends, a place, a group
- who may see or change a shape: private, locked
- where a shape is and how big
- what judges or fills shapes: constraints, autofill
- a note's words and a subboard's description

Two things use the engine their own way. A type's `$title` is written into the title as a field changes, because scripts, mentions, paths and Jump To find shapes by title; it reads the note's own typed fields and nothing else. A rule's formula answers yes or no, and no shape holds it.

The plugin writes one value, and nothing else in the app names the property:

```swift
// In Colors. A sketch: the names aren't settled.
struct ColorFormulas: FormulaTarget {
    static let name = "color"     // `color` in a formula, `$color` on a type
    func shown(by shape: ShapeID, in editor: CanvasEditor) -> FormulaValue? { … }
    func place(on shape: ShapeID, in editor: CanvasEditor) -> CGRect? { … }  // where it is rested on and written
    func answersDidChange(for shapes: Set<ShapeID>, in editor: CanvasEditor) { … }
}
registrar.forShapes(holding: ColorProperty.self) { $0.takesFormula(ColorFormulas()) }
```

For that it gets `$color` on every type, a formula on one shape, resting on an answer, writing in place, suggestions, errors, queries and `canvas draw`. A plugin made next year writes the same.

**The first of these that gives something wins:**

1. what was typed on the shape
2. the shape's own formula
3. its type's formula
4. what its type gives every shape of it, as Task's blue
5. the kind's default

A color or a title that comes out blank gives way to the next, so a task that isn't late is blue. That is how color works today, with the two formulas added. Any other value that comes out blank is blank. Of two types that give one name, the later wins, as with fields today. A shape can hold a typed value and a formula of its own: the typed one shows and the formula waits under it. Writing a formula takes a typed value's place.

## What already exists that should use it

**Four things should move to formulas, and `--ask` should name `canvas calculate`. The rest should stay as it is.**

| What exists | Verdict | Why |
|---|---|---|
| English rules that need no judgment (“At least 25 years old”) | Should | The model is asked what arithmetic can answer. |
| A type's `$color` | Should | A late task's red is set by hand today. |
| Roll-ups `ingest` writes in a module's description (“12 files, 3,400 lines”) | Should | They are right only on the day they are drawn, and nothing on the board shows them. |
| A title taken from a field (`x-canvas-from`) | Should | It is `$title` with that field's name for a formula. One way to say it is enough. |
| `canvas query --ask` on a sum | Change its answer | It says that no query can. It should name `canvas calculate`. |
| Constraints | Leave | They are queries, and they can test an answer: a sprint can accept only `[fieldValues.points<=8]`. |
| Autofill | Leave | It reads a note's words. A field with a formula is left out of it. |
| Counts the app draws itself (“12 shapes”, “Rules 2”, “9 of 63”) | Leave | They are right already, and nobody needs to change them. |

**Formula, rule, constraint or autofill:** a formula works a value out, a rule in English judges a shape, a constraint says what a place accepts, and autofill reads a value from words.

Rules in English get better without moving: they see answers as they see fields. And a rule on a type of frame can count, `= count(inside) <= 3`, which a constraint can't say. That needs frames and subboards to be checked by the rules of their types, which they aren't today.

## How it works

**One engine works out answers and knows no property. The plugin that owns a property opts it in.**

[diagram]

1. **A commit lands.** Every answer keeps a list of the shapes it read: those its query found, those a test turned away, and the shape itself. An answer is stale when one of them changed, when an arrow of a type it follows came or went at one of them, or when something moved in or out of a place it reads.
2. **All the stale ones are collected first**, however far they go. Then each is worked out once, after everything it reads. A loop shows up here, before anything in it is worked out.
3. **An answer that comes out the same stops there.** One that changed redraws its shape.
4. **Up to 1 ms of this is done at once.** The rest runs off the main thread, with the last answers still showing, and lands a slice at a time, what's in view first. Another keystroke drops the work it makes stale.

No undo step is made. A locked shape's answers still move, and only its formula can't be changed. Quick Look, `canvas capture` and a dry run work out on the spot the answers they show. When a type comes, goes or changes what it builds on, every formula that names a type is asked again.

**Speed.** The query engine needs one small fix first. Asked for 1,000 customers over 10,000 orders, the `orders` query in the idea above takes 2.9 s, measured on a copy of the app, because the engine finds every Placed by arrow before it looks at the customer. Starting from `:scope` it takes 20 ms, and what is `inside` 1,000 frames goes from 5.6 s to 17 ms. It is about five lines, tried on that copy, and English rules get it too.

| Budget | Main thread | Off it |
|---|---|---|
| A commit that touches one order, 1,000 customers | 0.3 ms | |
| A total changed at a shape 1,000 orders point at | 1 ms | |
| An arrow drawn at that shape | 0.3 ms | 4 ms |
| A key typed in a note 10,000 formulas read | 1 ms, then slices of 4 ms | |
| A key typed where 1,000 shapes each read all 1,000 | 0.3 ms | after a short quiet |
| Opening a board with 10,000 formulas | 20 ms | 150 ms |

**Loops.** A formula that would wait for itself is refused as you write it: `Total and Each of us wait for each other.` An arrow drawn later can close a loop as well, and then every shape in it says `loops`, and a shape that only reads them says what it waits for. Rest on one and the loop turns red and says who waits for whom. Click that and the arrow that closed it is selected, ready for Delete.

**Storage.** On a type, a formula sits where the constant would. On one shape, all its formulas are in one property, beside the values typed on it.

| Where | What is stored |
|---|---|
| A type's field | `"averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}` |
| A type's `$color`, `$title` | `"$color": {"const": "blue", "x-canvas-formula": "if(due < today and not done, 'red')"}` |
| One shape | What is typed is in `fieldValues`, as a typed note's values are today. Two properties are new. `formulas` is kept as `{"cost": {"formula": "sum(incoming.cost)"}}`, beside the ids of any shapes it names, and read and drawn as `{"cost": "sum(incoming.cost)"}`. `fieldOrder` keeps the order of the rows no type gives, which `fieldValues` can't. A name can be in both: the typed value shows, and the formula waits under it. |
| A rule | `{"says": "At least 25 years old.", "formula": "year(today) - year >= 25"}` |
| One left half written | Beside the one it would replace: `x-canvas-draft` on a type, `draft` on one shape |

Every name in a formula is kept with what it names: a field's key, a relationship's id, and for a title in a query, as in `{"Acme"}`, that shape's id. So a rename breaks nothing, and a copied board points at its own copies. Constraints do this for what the app writes. Formulas need it for what `canvas draw` writes too. No answer is in the file, so two copies of it can never disagree about one.

**When the board changes around a formula:**

| What changes | What formulas do |
|---|---|
| A field, a type, a relationship or a shape is renamed | They say the new name and come to the same. |
| A note with values is given a type | It keeps what it had, and what the type would give stands beside each, struck out. |
| Its type is taken away | What was typed stays, in rows of its own. The type's answers go. |
| A note is made a type | Its values become fields, formulas and all. Remove Type turns them back. |
| A shape is copied | What was typed and its own formulas go along. In a file without its type, the type's answers don't. |
| A shape named in braces is deleted | The formula says so: `No shape is titled Budget.` |
| A shape is dragged to a place with a constraint | It is judged by the answer it has as it moves. |
| A rule's sentence is changed | The model writes its formula again, in the same step. |

**Types on types.** A subtype takes its parent's formula and color each on its own. One that writes a field again takes its own definition, formula included, and its type says so: `average order is worked out by Customer; this type’s own definition has none.` A formula goes on a type's field that is text, a number, a date, yes or no, or a choice, and not on a group of fields or a list. Its answer is checked as a typed value is.

## Everything it touches, skill and docs

**It is about the size of Constraints, spread over five landings.** Constraints changed 267 files in one. The [Touch list] tab names the files. Outside the new modules, most of the work is in Types and Queries.

| New module | Rung | What it is |
|---|---|---|
| `Formulas` | Platform, an engine | The language, the answers, and the point a property opts in through |
| `FormulaFaces` | Platform | Formulas on one shape, resting on an answer, writing in place, suggestions, errors, words to a formula. The dimming is the board's own: the core does it for any plugin that asks. The core gains two small things: an outline can be dashed, and a picture waits for answers. |
| `FormulaCommands` | Platform, for agents | `canvas calculate` |

**Skills.** The canvas skill gains the page in the [Skill page] tab, five lines and three changed sentences in `SKILL.md`, and a line or two in two other pages. `SKILL.md` goes from 477 lines to 483 of 500, and its description stays at 1,016 characters of 1,024 by dropping “for plans, flows, architectures, roadmaps, retros”. canvas-ingest and canvas-digest say how a total is a formula.

**Docs.** A topic file, `.claude/rules/formulas.md`, a section in the guide with one worked example of opting a property in, and a line or a paragraph in about 30 other topic files.

**Prompts.** Two are new: a person's words to a formula, and an English rule to its formula. Two change: a type's words to its schema, and `--ask`. Each gets a small live check.

## Build order

**Five landings. The first puts the Customer board on screen, with its answers.**

| Landing | What you can do after it | Proven by |
|---|---|---|
| **1. A type's field** | Write the formula in a type's words or its schema, or draw it, and see every customer's answer follow the board. Rest on one to see what it read. | The Customer board in the app. After each of 10,000 random changes, every kept answer equals one worked out afresh. The budgets above. |
| **2. One shape alone** | Give any shape values of its own, `cost 1480` or `cost = sum(incoming.cost)`, and see them on notes, in a frame's tab and on a card. Type over an answer, change a type's formula in place, test an answer in a query or a constraint. | The sprint and the trip, by mouse and then by keys alone. This repository's board, with each module's files and lines on its card. |
| **3. Writing one faster** | Suggestions with their answers, clicking a value to write its name, words to a formula. | A first minute from each way in, rendered and read cold. The prompt's live check. |
| **4. Color, rules, title** | Late tasks turn red. A rule that needs no judgment stops asking a model. | A car from 2005 is flagged with no model on. |
| **5. Agents** | `canvas calculate`, `--fields computed` and `pending`, `--ask` on a sum, totals as formulas in any repository `ingest` draws. | Every block of the skill page runs as it says. |

Landing 1 starts with the engine alone, in three commits: the query fix, one query kept current for many shapes, then answers and loops. `canvas draw` takes a type's formulas from landing 1. Each landing brings its own part of the skill page, the topic file and the guide.
