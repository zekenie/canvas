# Types, values and rules

A **type** is a note with a `schema:`. A shape is **of** a type by naming it in `is:`, and then has the type's fields, whose values are its `fieldValues:`. Read this before you make a type, give a shape values, write a rule in English, or say what a frame accepts. A type whose arrows hold values is in [relationships.md](relationships.md), and a value or a rule worked out by arithmetic in [formulas.md](formulas.md).

```draw
sticky-note "Service" schema: "{\"type\": \"object\", \"properties\": {\"owner\": {\"type\": \"string\"}}}" text: "A service: who owns it"
subboard "Payments" below "Service" is: "Service" fieldValues: {"owner": "Ann"}
frame "Billing" right of "Payments" size: 400x240 is: "Service" fieldValues: {"owner": "Bo"}
```

## Making a type

- **Its name is the note's title**, never a `"title"` in its schema. Titles are how everything names it.
- **Write both `text:` and `schema:`, and make them agree.** `text:` says in words what the type holds; `schema:` says it as JSON Schema inside a quoted string, so escape each quote. What you write is taken as written: the app keeps the two in step only when the user edits one.
- **One type refers to another in both.** Its `text:` mentions the other by title, `@[Address]`. Its `schema:` points to it where that field goes, `{\"$ref\": \"urn:uuid:<id, lowercase>\"}`, the id from `canvas query`'s row. Only a `$ref` takes an id.
- **Its color is its note's `color:`**, and every shape of the type is drawn in it unless it says its own. `[color]` finds only shapes that say one themselves; `:is-a("Order")` finds the shapes of the type.
- **Only a note or a `data-type` can be a type.** A subboard, a frame and an arrow can only be of one. In a drawing of code, a type is a `data-type` ([engineering.md](engineering.md#a-type)), not a note with a schema.
- `sticky-note[schema]` finds the types on a board. Look before you make one, and change the one that's there rather than drawing a second.

## A shape of a type

- **`is: "Person"`** on a note, a subboard, a frame or an edge. Several are a JSON list, `is: ["Person", "Employee card"]`; a later one wins where two say the same. The title is found on any board of the file, or drawn by the same script. A shape that isn't a type is refused, and so is a cycle. A type may be of types itself.
- **`fieldValues:` is one JSON object, by field key, on one line**: `fieldValues: {"status": "paid", "shipping": {"city": "Leeds"}}`. A statement sets the members it names and keeps the rest, at any depth. A list is replaced whole. `null` clears a member, and `fieldValues: null` clears them all.
- **A shape of no type can hold values too**, each under a name you give it: `fieldValues: {"cost": 1480}`. On one with types, a member none of them names is kept and warned about.
- **The app may fill a shape's fields from its words** when the user edits them. `autofill: false` stops that; what a script writes never starts it.
- The run's row says what the shape still needs and what's wrong, in `problems`. `canvas query ':incomplete'` finds shapes with a needed field empty, and `':invalid'` those with a wrong value.
- `:is-a("Person")` finds every Person, however far (one of a type that is itself a Person). `:edge-to("Person", is-a)` finds only those that say so themselves.

## Rules in English

A type can carry rules that every shape of it should meet. The app checks each shape a few seconds after the file goes quiet, and marks one a rule flags: `:warned` finds them, and the row's `problems` say which rule.

They go in the schema's `properties`, each written as what should be true of the shape:

```json
"$rules": {"const": [{"says": "The description mentions no damage or wear."}]}
```

- **A rule with a number or a date to check is a formula, not English**: `rules: {"Within its capacity.": "points <= capacity"}` on the type ([formulas.md](formulas.md#a-rule-as-a-formula)).
- **A phrase of a rule can look shapes up**, and what it finds is shown to the checker: `{"says": "Unusual for someone representing the member's district.", "find": [{"phrase": "the member's district", "query": "subboard:edge-from(:scope-start, arrow)"}]}`. The phrase is in the sentence word for word. `:scope` is the shape being checked, and for an arrow `:scope-start` and `:scope-end` are where it starts and ends. One whose query can't be read is warned about.
- A `schema:` that says no `$rules` keeps the rules the type has.

## What a frame accepts

A type can say what its frames and subboards hold, as `$constraints` in its schema's `properties`. `says` is the words, `query` what every shape inside must match ([ask for it in English](query.md#a-query-to-keep)), and `reach` is `children` (directly inside, the default) or `descendants` (at any depth, boards included).

```draw
sticky-note "Bug" below "Payments" schema: "{\"type\": \"object\", \"properties\": {\"severity\": {\"type\": \"string\"}}}" text: "A bug: how bad"
sticky-note "Triage" right of "Bug" schema: "{\"type\": \"object\", \"properties\": {\"$constraints\": {\"const\": [{\"says\": \"only bugs\", \"query\": \":is-a(\\\"Bug\\\")\"}]}}}" text: "Where bugs are triaged"
frame "Open bugs" below "Bug" size: 420x560 is: "Triage"
```

```draw
sticky-note "Crash on save" in "Open bugs" is: "Bug"
sticky-note "Lunch order" right of "Open bugs" text: "Not a bug"
```

- **Moving a shape into a place that refuses it fails** (`cannot_contain`), and nothing is drawn:

```draw-error
// reason: cannot_contain
sticky-note "Lunch order" in "Open bugs"
```

- **A new shape that doesn't fit is drawn and flagged**, with an error on its line once the app's checks answer (`"Lunch order": Open bugs accepts only bugs.`). A dry run can't say it, so ask `canvas query ':invalid'` after a real run. Move out what doesn't fit, or leave it for the user.
- A `schema:` that says no `$constraints` keeps the ones the type has. Never write `names` in one: the app adds that itself.
- A frame's own constraints, and the board's, are the user's to write in the app.
