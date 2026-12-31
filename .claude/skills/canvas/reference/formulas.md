# Formulas

A **formula** is a value the app works out from other shapes: the average of a customer's orders, what a sprint's tasks add up to, whether a task is late. On a type, every shape of the type gets its own answer. On any other shape, only that shape does. The app works it out again when anything it reads changes, and saves no answer in the file.

**A formula always fills something with a name**: a field of a type (`averageOrder`), or a value of one shape (`cost`). No shape is a number by itself, so a formula says which of a shape's values it reads: `sum(inside.points)`, never `sum(inside)`.

A formula gives a value. A rule in English ([SKILL.md](../SKILL.md#titles-are-names)) says what should be true of a shape, and a model judges it. A constraint says which shapes a place accepts, as a query. When nothing has to be judged, write a formula, [for a rule too](#a-rule-as-a-formula).

The examples on this page are one story, drawn in order on a board of its own. A block tagged `draw` is a script run for real, one tagged `query` is a query as you'd send it, whose first line, a comment, says what it answers, and one tagged `calculate` is a formula worked out as `canvas calculate` does, its comment saying the answer (`/* answer: 48.5 */`) or, after one that says which shapes (`/* query: "Acme" */`), each shape's (`/* answers: "Acme" 48.5 */`). What prints is cut to what formulas add.

## Contents

- [On a type](#on-a-type)
- [On one shape](#on-one-shape)
- [A color and a title](#a-color-and-a-title)
- [What a formula can read](#what-a-formula-can-read)
- [Words and functions](#words-and-functions)
- [When something is blank](#when-something-is-blank)
- [Reading answers back](#reading-answers-back)
- [Asking without drawing](#asking-without-drawing)
- [A rule as a formula](#a-rule-as-a-formula)
- [When a formula is wrong](#when-a-formula-is-wrong)
- [Drawing one again](#drawing-one-again)
- [What will bite you](#what-will-bite-you)

## On a type

`formulas:` is a JSON object: what to fill, and the formula that fills it. On a type it is for every shape of the type. Orders are placed by customers, and a customer has the average of its orders' totals:

```draw
sticky-note "Order" schema: "{\"type\": \"object\", \"properties\": {\"total\": {\"type\": \"number\"}, \"placed\": {\"type\": \"string\", \"format\": \"date\"}, \"paid\": {\"type\": \"boolean\"}}}" text: "An order: its total, when it was placed, and whether it's paid"
sticky-note "Placed by" right of "Order" relationship: true schema: "{\"type\": \"object\"}" text: "Who an order is for"
sticky-note "Customer" right of "Placed by" schema: "{\"type\": \"object\", \"properties\": {\"name\": {\"type\": \"string\"}, \"region\": {\"type\": \"string\", \"enum\": [\"East\", \"West\"]}}}" formulas: {"averageOrder": "avg(orders.total)"} text: "A customer: its name, its region, and the average total of its orders"
edge "Order" -> "Placed by"
edge "Placed by" -> "Customer" text: "orders"
```

`orders` is the row the relationship gives a customer ([relationships.md](relationships.md#declaring-a-relationship-type-and-its-ends)), and `total` is a field of what is in it. A name the type has no field for, as `averageOrder` here, becomes one, of the kind the formula comes to. Draw the notes without the value:

```draw
sticky-note "Acme" below "Customer" is: "Customer" fieldValues: {"name": "Acme", "region": "West"}
sticky-note "#1041" below "Order" is: "Order" fieldValues: {"total": 32, "placed": "2026-11-03", "paid": true}
sticky-note "#1042" below "#1041" is: "Order" fieldValues: {"total": 65, "placed": "2026-11-20"}
edge "#1041" -> "Acme" is: "Placed by"
edge "#1042" -> "Acme" is: "Placed by"
```

A shape's row says what its formulas came to, in `computed`:

```json
{"line": 1, "did": "created", "kind": "sticky-note", "title": "Acme", "computed": {"averageOrder": 48.5}}
```

In the app an answer stands after a faint `=`, beside its name: in a row on a note, after a frame's title, along the foot of a subboard's card, in an arrow's pill. The type's own note shows the formula.

**On a type that is there already, read what it has first**: `canvas query '"Customer"' --fields schema` shows each formula as `x-canvas-formula` beside its field's `type`. What was asked for may be there: a bug that "should count double" may have `points` that are `severity * 2`, and doubling them again in the sprint's total counts it four times. Then name the type and write `formulas:` alone. It changes the formulas it names and keeps the rest of the type, where a `schema:` is replaced whole. One written inside a `schema:` works too, but a mistake in it isn't said; the `$formulas` there is the app's own, and can be left out:

```draw
sticky-note "Customer" formulas: {"lastOrder": "max(orders.placed)"}
```

The type's row says what its shapes came to, for each formula the type has, the first five by title:

```json
{"line": 1, "did": "updated", "kind": "sticky-note", "title": "Customer",
 "computed": {"averageOrder": {"shapes": 1, "blank": 0, "first": [{"title": "Acme", "answer": 48.5}]},
              "lastOrder": {"shapes": 1, "blank": 0, "first": [{"title": "Acme", "answer": "2026-11-20"}]}}}
```

**A frame and a subboard can be of a type too**, so a sprint can say what is in it, and whether that is too much:

```draw
sticky-note "Task" below "#1042" schema: "{\"type\": \"object\", \"properties\": {\"points\": {\"type\": \"number\"}, \"due\": {\"type\": \"string\", \"format\": \"date\"}, \"done\": {\"type\": \"boolean\"}}}" formulas: {"late": "due < today and not done"} text: "A task: its points, when it's due, and whether it's done"
sticky-note "Sprint" right of "Task" schema: "{\"type\": \"object\", \"properties\": {\"capacity\": {\"type\": \"number\"}}}" formulas: {"points": "sum(inside.points)", "over": "points > capacity"} text: "A sprint: the points it has room for, those in it, and whether they're too many"
frame "Sprint 12" right of "Sprint" size: 680x400 is: "Sprint" fieldValues: {"capacity": 12}
```

```draw
sticky-note "Fix login" in "Sprint 12" is: "Task" fieldValues: {"points": 5, "due": "2026-12-09"}
sticky-note "Search" right of "Fix login" in "Sprint 12" is: "Task" fieldValues: {"points": 8, "due": "2027-01-08"}
```

Sprint 12 comes to 13 points, and is over. **What is typed on a shape stands over its type's formula**, and of two types that give one name, the later wins.

## On one shape

A note, a frame, a subboard or an arrow of no type can hold values too, each under a name you give it (a table, a database and an API hold none: put a number about one on a note beside it). `fieldValues:` is what you type and `formulas:` what is worked out, and they are that shape's alone:

```draw
sticky-note "Flights" below "Task" text: "Flights" fieldValues: {"cost": 1480}
sticky-note "Hotel" below "Flights" text: "Hotel, three nights" fieldValues: {"nights": 3} formulas: {"cost": "nights * 140"}
sticky-note "Total" right of "Flights" text: "Total" formulas: {"cost": "sum(incoming.cost)"}
edge "Flights" -> "Total"
edge "Hotel" -> "Total"
```

Total comes to 1900. **The title says which thing it is, and the name what is measured**: Flights, `cost`. Give the same measure the same name on every shape that has it, since that name is how the total finds them. One without it adds nothing, and one that says words can't be added: write `1480`, never `"$1,480"`. The values stand in the order you name them. Write a name as one word, `unitPrice`: a formula reads it as `unit price` too, the app shows it so, and a query's test can't have a space in a name.

**An arrow holds values the same way**, and reads its two ends as `from` and `to`:

```draw
sticky-note "Berlin" below "Hotel" text: "Berlin"
sticky-note "Prague" right of "Berlin" gap: 260 text: "Prague"
edge "Berlin" -> "Prague" fieldValues: {"hours": 4} formulas: {"cost": "hours * 90"}
```

```json
{"line": 3, "did": "connected", "kind": "arrow", "from": "Berlin", "to": "Prague", "computed": {"cost": 360}}
```

Once several shapes hold the same names, make them a type: the formula is written once, and the next one gets it by itself.

**On a shape that has a type, its own formula stands over the type's**, for that shape alone. Search has to be done a week early:

```draw
sticky-note "Search" formulas: {"late": "due - 7 < today and not done"}
```

```query
/* matches: "Search" */
:typed-over("late")
```

**To change one**, name the shape and write `formulas:` alone, and the rest of the shape stays: `sticky-note "Hotel" formulas: {"cost": "nights * 150"}`. What it has now is in its row's `properties`, as you would write it again. What you wrote last shows: a `fieldValues:` member stands over the shape's own formula of that name until it is `null`, and `formulas:` takes the place of a value typed there. `formulas: {"cost": null}` takes the formula off, and the value goes with it.

## A color and a title

**A color can be a formula too**, written under `$color`: on a type it colors every shape of it, on any other shape that shape alone. This one turns a late chore red, and a chore that isn't late is the type's own blue:

```draw
sticky-note "Chore" below "Prague" color: blue schema: "{\"type\": \"object\", \"properties\": {\"by\": {\"type\": \"string\", \"format\": \"date\"}, \"done\": {\"type\": \"boolean\"}}}" formulas: {"$color": "if(by < today and not done, 'red')"}
sticky-note "Water plants" right of "Chore" is: "Chore" fieldValues: {"by": "2026-12-01"}
sticky-note "Sweep" below "Water plants" is: "Chore" fieldValues: {"by": "2026-12-01", "done": true}
```

```json
{"line": 2, "did": "added", "kind": "sticky-note", "title": "Water plants", "computed": {"$color": "red"}}
```

The answer is a color's name the file has, or `#RRGGBB`; a name it hasn't is a problem on each shape (`“rd” is no color here`, with `did you mean red?`), and the type's own note warns of a name its formula says that the file hasn't. Of a shape's colors the nearer wins: its own, then its own formula, then its type's formula, then its type's color, then the kind's default, and a formula that comes to nothing gives way to the next. `color: orange` on a shape beside a formula wins over it, and `formulas: {"$color": "'purple'"}` on a shape that holds a color takes the color's place. A color a person took away from a type leaves its formula.

**A query reads what is seen**: `[color="red"]` finds a chore a formula turned red as it finds a note colored by hand. What a type gives every shape of it is still held by none of them. `:typed-over("color")` finds the shapes that hold a color, or a formula of their own, over their type's. In a formula, `color` reads the same: `inside[color = 'red']`.

```query
/* matches: "Water plants" */
[color="red"]
```

**A title can be a formula of the note's typed fields**, in a type's schema as `"$title": {"x-canvas-formula": "make & ' ' & year"}` (a field's key alone titles by that field). It reads typed fields and nothing else, never a worked-out field, a row or another shape, and in the app it is written into the note's title as a person changes a field, while the title is absent or what the fields said before. `canvas draw` titles nothing by it: a script names its notes itself ([language](language.md#a-kinds-attributes)). A note's title never moves later by itself, because a script, a mention and a path find shapes by it.

## What a formula can read

- **Its shape's values**, by key or by the name a person sees: `averageOrder` is `average order`. Letter case doesn't count. One named as a word below, such as a book's `title`, comes before it. One that is part of the language, as `today` is, or that starts with a digit, goes in quotes after a dot: `me.'2026 budget'`.
- **Its relationships' rows**, by name: `orders` on a customer, `placedBy` on an order. A row is a list of shapes, each once, however many arrows lead to it. What the arrows hold is read off each arrow.
- **What every shape has**: `title` and `color`; `inside`, what is in a frame or on a subboard's board, without arrows, and `parent`, the frame or subboard the shape is in; `incoming` and `outgoing`, what its arrows come from and go to, where a reference counts as what it stands for; `from` and `to`, on an arrow.
- **What is inside is what a person sees there.** A frame in it with no `points` of its own is looked into, so `sum(inside.points)` on a sprint takes the tasks in its Doing and Done frames, and one that has `points` stands for what it holds. A subboard's card isn't opened, and a reference adds nothing, since its original counts where it is. Everything under a subboard, at any depth, is `{:is-a("Task"):inside(:scope)}`, where `:scope` is the shape the formula is for. `count(inside)` counts what stands directly in it, its frames and references among them, so count tasks with `count({:is-a("Task"):inside(:scope)})`.
- **Any query, in braces**: every match on every board of the file. `orders` above is short for `{:start-of(arrow:is-a("Placed by"):ends-at(:scope))}`. [query.md](query.md) says how a query is written. In braces, find shapes by what they are and where they are, and test their values and color after: `{:is-a("Task")}[points > 4 and color = 'red']`. Braces read the file, not the app: `:selected`, `:current-board`, `:invalid`, `:warned` and `:incomplete` are refused in them.

A row, `inside`, `incoming` and a query are shapes. Count them as they are, `count(inside)`, and for anything else say which of their values. After any of them:

| write | to get |
|---|---|
| `orders.total` | one value from each, however many steps on: `placedBy.region` |
| `orders[paid]`, `orders[total > 50]` | the ones where a test holds |
| `lines.(quantity * price)` | something worked out for each. A name is the item's, or the arrow's that led to it, so the price may be the product's and the quantity the arrow's. `arrow.quantity` says which when both have one |
| `[region = me.region]` | `me` is the formula's own shape. Inside `[ ]` and `.( )` a bare name is the item's |

On a plan, each step's arrows run to the steps it comes after, and `after` is those steps. So the day a step ends is `max(after.ends, 0) + days`, and what holds it up is `after[ends = max(me.after.ends)]`, the one that ends last; ask that of every step to follow the plan back from its end. Every step before it, the ones with days to spare included, is a query that follows the arrows: `{:is-a("Step"):downstream-of(:scope, arrow)}`.

A formula reads every shape the app can show, private ones too. It can't fill what formulas find shapes by (a type, an arrow's ends, a place, a group), who may see or change a shape (`private`, `locked`), where it is or how big, or its words.

## Words and functions

`+ - * /`, `= != < <= > >=`, `and`, `or`, `not`, and `&`, which joins text. `not` takes one thing: `orders[not paid]`, `not (late or done)`. Text and titles take single quotes or double. In a script write single ones, in braces too, and the script's own need no `\`: `formulas: {"points": "sum({:is-a('Task'):inside(:scope)}.points)"}`. `yes`, `no`, `blank`, and `today`, the day where the person is. A day is written `2026-12-31`, and a date with its time counts as its day. A day less a day is a number of days, `due - today`, and a day and a number is a day, `today - 30`. A field in a group is `shipping.city`, and a field that holds several is a list.

| function | comes to | of nothing |
|---|---|---|
| `sum(list)` | the total | 0 |
| `avg(list)` | the mean | blank |
| `min(list)`, `max(list)` | the least, the most: numbers or days | blank |
| `count(list)` | how many, of shapes or of values, blanks left out | 0 |
| `any(list)`, `all(list)` | yes when one is, when every one is | no, blank |
| `first(list)`, `last(list)` | one of them, in [file order](query.md#what-a-query-sees), blanks left out | blank |
| `sort(list, by)` | the list, least first: `sort(orders, placed)`, or `sort(orders.total)` for values | nothing |
| `unique(list)` | each once | nothing |
| `take(list, n)` | the first `n`, blanks left out: `take(sort(orders, placed), 3)` | nothing |
| `join(list, ', ')` | their words in one | blank |
| `contains(text, part)`, `contains(list, item)` | yes or no | no |
| `if(test, a, b)` | `a` when the test holds, else `b`, or blank without one | |
| `round(n, places)`, `abs(n)` | a number | blank |
| `date(year, month, day)` | a day, counted on past the end of a month: `date(2026, 13, 0)` is the last of December | blank |
| `year(day)`, `month(day)`, `day(day)` | a number | blank |

A function of a list takes several things, as in a spreadsheet, and reads them all together: `max(after.ends, 0)` is 0 for a step with none before it, and `first(region, 'none')` is the region, or none without one. So `avg(orders.total, 0)` counts the 0 as one more order. The newest order's title is `last(sort(orders, placed)).title`, and what is sorted, picked or kept once can still say what its arrow holds. `contains` looks for a part of one text, and for a whole item of several, so ask each thing of a row by itself: `any(orders.(contains(title, '104')))`. What `sort` goes by can be worked out too: the customer who owes most is `last(sort({:is-a('Customer')}, sum(orders[not paid].total))).title`. What none of them does, such as leaving weekends out, a formula can't say: tell the person so, with the nearest it can, instead of working around it.

An answer is kept whole, and shown to two decimals, or to three figures under 0.1. It has to fit the field it fills: a number where the field is a number, one of the choices where it has choices. A value of a shape's own can be a number, words, a day, or yes or no. A rule is yes or no.

## When something is blank

A value nobody typed is blank, and so is a member its group lacks. A blank in arithmetic makes the answer blank, and so does dividing by 0. A function of a list leaves blanks out: the average of 5, 3 and a blank is 4. It leaves words out too where numbers go, so a cost of `TBD` adds nothing. A blank answer is left out of `computed`.

In a test a blank is no, and so is an empty list; a shape is yes, since it's there. So `not placedBy` is an order with no customer, and `if(averageOrder > 50, 'big', 'small')` calls a customer with no orders small.

So "hasn't ordered in 30 days" is a count, `count(orders[placed >= today - 30]) = 0`. `today - max(orders.placed) > 30` is blank for a customer who never ordered, and leaves them out.

## Reading answers back

A query's rows keep the two apart: `fieldValues`, in `properties`, is what was typed, and `computed` is what formulas came to. A shape's own `formulas` are in `properties` too. In a test, `fieldValues.averageOrder` is what the shape shows, typed or worked out:

```query
/* matches: "Acme" */
sticky-note[fieldValues.averageOrder>40]
```

```query
/* matches: "Sprint 12", "Search" */
[fieldValues.points>=8]
```

`:typed-over` finds the shapes with a value or a formula of their own where their type gives one, `:typed-over("points")` for that value alone.

A word search reads what was typed: `:contains` never finds an answer. `--fields computed` gives each row's `id`, `title` and `computed` alone, which is what to ask for when only the answers matter:

```bash
canvas query --board 2 ':is-a("Customer")[fieldValues.averageOrder>40]' --fields computed
```

```json
{"query": ":is-a(\"Customer\")[fieldValues.averageOrder>40]", "count": 1,
 "rows": [{"id": "BF8B7288-…", "title": "Acme", "computed": {"averageOrder": 48.5, "lastOrder": "2026-11-20"}}]}
```

A query, and a draw, right after a change waits up to 2 seconds for the answers it makes, and says `"pending": true` when some hadn't come: what it says of them may change, so ask again.

**What an answer was read from** is a query too, the row's. An order you expected and don't see has no arrow to Acme:

```query
/* matches: "#1041", "#1042" */
:start-of(arrow:is-a("Placed by"):ends-at("Acme"))
```

## Asking without drawing

`canvas calculate ['<query>'] '<formula>'` works a formula out for each shape a query finds, in file order, and changes nothing: no shape is drawn, no step is made, no model is asked. A question gets an answer, and a formula goes on the board only when the person wants the value there. `--why` says what each answer was read from:

```bash
canvas calculate --board 2 ':is-a("Customer")' 'sum(orders[not paid].total)' --why
```

```json
{"query": ":is-a(\"Customer\")", "formula": "sum(orders[not paid].total)", "count": 1,
 "rows": [{"id": "BF8B7288-…", "title": "Acme", "answer": 65,
           "read": [{"id": "602E1766-…", "title": "#1042", "total": 65, "paid": false}],
           "leftOut": [{"id": "6768FE98-…", "title": "#1041", "paid": true}]}]}
```

A row is the shape's `id` and `title` and its `answer`: a number, text, `true` or `false`, a day as `"2026-12-31"`, a shape as `{"id", "title"}`, a list, or `null` for a blank. A shape the formula can't be worked out for has a `problem` in its place, saying why. **`--why`** adds `read`, each shape the answer was taken from with the values taken off it, by their keys, and `leftOut`, the shapes a test turned away with the values it tested, and the shapes that had no value of the name, with none. The values a test went by are in `read` too. A value that stands on the arrow that led to a shape is under the shape's `arrow`, and one whose key is `id`, `title`, `arrow` or `values` under its `values`. A shape in `read` is never in `leftOut`. Each lists its first 100, and `readCount` and `leftOutCount` say how many there were when there were more, as `answerCount` does for an answer that is a list. An order you expected and don't see in `read` has no arrow to the customer, or is in `leftOut`, with what failed the test. A formula that reads no shape of its own takes no query and has one answer:

```calculate
/* answer: 48.5 */
avg({:is-a("Order")}.total)
```

`avg(orders.total)` alone is refused, since `orders` is some shape's, and `message` and `hint` say how to mend it:

```calculate-error
/* reason: bad_formula */
avg(orders.total)
```

With a query before it the same formula is the answer for each shape it finds:

```calculate
/* query: :is-a("Customer") */
/* answers: "Acme" 48.5 */
avg(orders.total)
```

A name nothing is called is refused too, with the one like it and where it stands (`column`, counted from 1 by the characters a person sees, and `length`). Where only some shapes have no such name, each of those has the `problem` in its row:

```calculate-error
/* query: :is-a("Customer") */
/* reason: bad_formula */
avg(order.total)
```

`--limit` works the formula out for that many shapes, the first the query finds (100; up to 1,000), and says so in `warnings` when there were more. Either argument may be `-`, read from standard input as a query may be, and only one of them: a formula with quotes of both kinds goes through a heredoc. `canvas` waits 60 seconds for the answers; `--why` over a formula that reads the whole file reads it again for each shape, so ask that of a few.

**Why a value is what it is**: ask for it by name. The row adds the `formula` that fills it and `from`, the type or the shape that has it, and `read` is what that formula read:

```bash
canvas calculate --board 2 '"Acme"' averageOrder --why
```

```json
{"query": "\"Acme\"", "formula": "averageOrder", "count": 1,
 "rows": [{"id": "BF8B7288-…", "title": "Acme", "answer": 48.5, "formula": "avg(orders.total)", "from": "Customer",
           "read": [{"id": "6768FE98-…", "title": "#1041", "total": 32}, {"id": "602E1766-…", "title": "#1042", "total": 65}]}]}
```

A value that was typed has `"typed": true` in place of a formula, and where a formula stands under it, `typedOver` says which and what it would come to: `{"formula": "avg(orders.total)", "from": "Customer", "answer": 48.5}`. A blank answer with an empty `read` had nothing to read. Asked of every step at once, `':is-a("Step")' ends --why` says what each one waited for, steps that wait for each other have a `problem` that names them all, and one that only reads them says which it waits for (`Test is in a loop.`).

**What if.** Dry-run the change, and name on a line of its own any shape you want to see. It stays as it is, and its row says what its formulas would come to. This is also how to try a formula before you draw it, on shapes that are there; one that reads arrows you are about to draw is tried here:

```bash
canvas draw --board 2 --dry-run - <<'EOF'
sticky-note "#1042" fieldValues: {"total": 100}
sticky-note "Acme"
EOF
```

```json
{"line": 2, "did": "unchanged", "kind": "sticky-note", "title": "Acme", "computed": {"averageOrder": 66, "lastOrder": "2026-11-20"}}
```

In a type's row, `blank` counts the shapes it has no answer for, and `wrong` names the first five of those with something wrong, each with its `message`. An arrow has no title, so it is named by its `from` and `to`. A run waits up to 2 seconds for answers: when some hadn't come, its `warnings` say `Answers are still arriving`, and a type's row how many (`pending`). Ask again with a query.

**A total for each region**: rows are shapes, so ask for each customer's own: `':is-a("Customer")' 'sum({:is-a("Order")}[placedBy.region = me.region].total)'`. How many shapes a query finds is still `canvas query --count`.

**A question in English** that asks for a sum is no query: `canvas query --ask` says so (`unanswerable`), and its `message` ends with the `canvas calculate` command that answers it. Read the command, to check it asks what the person meant, and run it.

## A rule as a formula

"Warn me about anything that isn't done by its day" is something that should stay true, and arithmetic can check it. That is a rule with a formula, and no model is asked:

```draw
sticky-note "Task" rules: {"Done by its day.": "done or due >= today"}
```

`rules:` is a JSON object: a sentence that says what should be true of every shape of the type, and the formula that checks it. It keeps the type's other rules, and gives one with the same sentence this formula. A shape the formula says no of has the warning, here Fix login, and `:warned` finds it, with the sentence in its `problems`. One it is blank for has none. The type's row says how many each flags:

```json
{"line": 1, "did": "updated", "kind": "sticky-note", "title": "Task",
 "rules": {"Done by its day.": {"shapes": 2, "flags": 1, "blank": 0, "first": [{"title": "Fix login"}]}}}
```

A frame and a subboard of the type are checked as its notes are, so `count(inside) <= 3` is a rule a sprint can have.

`true` in a formula's place leaves the rule to the model, `rules: {"The listing mentions no damage.": true}`, and `null` takes the rule away. Either needs the sentence as it is: `canvas query '"Task"' --fields schema` has each in `$rules`, with its `formula` beside it. The same script run again changes nothing. A formula that isn't yes or no, or whose names are gone, is the type's error: `:invalid` finds the type, the `field` of its problem `$rule:` and the rule's sentence.

## When a formula is wrong

One that can't be read is refused and nothing is drawn. `message` says what, `hint` often what you meant, and `statement` is the formula itself, with `column` and `length` where in it. Every mistake of the script is told together, in `errors`:

```draw-error
// reason: bad_formula
sticky-note "Sprint" formulas: {"points": "sum(inside.points"}
```

A name nothing has is drawn with a warning, since the next run may draw what it needs. The type's row and its shapes' then have no answer for it:

| message | hint, as printed | why |
|---|---|---|
| `“inside” is shapes, not numbers.` | `did you mean inside.points?` | Say which of their values |
| `None of them has a “pionts”.` | | No shape on any board has a value of that name. Where one has, the rest add nothing and this isn't said |
| `An Order has no “totl”.` | `did you mean total?` | The same of a row, whose shapes are all of one type |
| `An Order has no “averageOrder”.` | `did you mean me.averageOrder?` | Inside `[ ]` and `.( )` a bare name is the item's. No order has this one, and the formula's own shape does |
| `Nothing is called “ordrs”.` | `did you mean orders?` | No value, row or word of this shape has the name |
| `There is no “average”.` | `did you mean avg?` | No function has the name |
| `There is no “sumif”.` | `put the test in brackets: sum(orders[paid].total)` | What another program's function does, done here another way |
| `“orders” is shapes, not dates.` | `did you mean orders.placed?` | `year`, `month` and `day` take a date |
| `region is never “Wset”.` | `did you mean West?` | Text compared with a choice that isn't one of the field's |
| `No shape is titled Acmee.` | `did you mean Acme?` | A title in braces that no shape has |
| `“averageOrder” is tested after the braces.` | `did you mean {:is-a("Customer")}[averageOrder > 60]?` | Braces find by what is typed, and formulas work this one out |
| `“due” is a date, not yes or no.` | `did you mean due != blank?` | A date, a number or words used as a test: compare it, `due < today` |

What one shape's own values make of a formula is in that shape's `problems`, and nothing is wrong with the type:

| message | why |
|---|---|
| `2 values where one fits: sum, avg, max, first…` | A list where one value goes |
| `Region is East or West.` | An answer the field can't hold |
| `Acme’s name is “Acme”, not a number.` | Words where one number goes. The shape that reads them says it |
| `Nov 3 is a date, not a number.` | A total of dates. The latest is `max`, the earliest `min` |
| `Acme waits for itself.` | A loop, and where it goes through others, `Design, Build and Test wait for each other.` None of them has an answer |

A shape that only reads a broken one is blank, and has no problem of its own.

## Drawing one again

The same formula again is `unchanged`, also when something it names has been renamed since: a query prints it as it is kept, with a value by its key, and the app the names as they are now. A formula names shapes and not their words, so to mean another shape of the same name, write it again once that one is there. `formulas: {"lastOrder": null}` takes one off, and its field stays, to be typed in. `null` where there is no formula changes nothing, and the run warns when the type has no such field, or the shape no such value, and when the formula is that of a type above it. One field written twice, as `averageOrder` and `average order`, is refused.

A type can give a formula of its own to a field of the type above it: its shapes alone take it, and its schema repeats the field, as the one above has it. A `schema:` written again without `formulas:` takes off the formula of every field it writes without one, so to change one formula write `formulas:` alone.

## What will bite you

- **Typing over a formula.** A `fieldValues:` member a formula gives is kept and shown in the answer's place, and that shape stops following the board. The run says so in `warnings`. Leave it out, and clear one with `null`.
- **Values typed before the formula stay.** Giving a field a formula changes none of the notes that already say it. `canvas query ':typed-over("averageOrder")'` finds them.
- **Two names for one thing.** `sum(incoming.cost)` leaves out a note whose `price` you meant, and says nothing as long as another has a `cost`. Query what is there first, and use its names. One that says words adds nothing either: write `1480`, never `"$1,480"`.
- **A worked-out value is tested after the braces.** A query in braces reads what is typed, so `{:is-a("Customer")}[averageOrder > 60]` finds the big spenders, and `{:is-a("Customer")[fieldValues.averageOrder>60]}` only those somebody typed, which the run warns of.
- **A number two formulas share** has to be changed in both. Look for a number in the other formulas before you change it, and give a shared one a name on a shape of its own, `people`, that both read.
- **`today` moves by itself**, at midnight where the person is, and no step says so. A lone day in a query (`[fieldValues.due<"2026-12-12"]`) is a day in UTC.
- **A fact is no formula.** How many lines a file has is a value. What a folder's files add up to is a formula.
