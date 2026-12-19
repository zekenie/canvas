# Changing what a board stores

The owner's ask: "We need a robust but simple story for migrations. If we change the schema for a shape it should be simple for engineers to specify how to migrate a board's shapes to the new version. I don't want this to get in the way for simple additive changes that don't need migrations. Should be clear when to use and how to use."

## The rule

Add freely: a kind, a property, a member with a default at any depth, an enum case. Nothing else to do.
If boards already hold something and you rename it, remove it, or change its type or what it means, add one step at the end of that type's `migrations`. CompositionTests fails with the line to write.

## 1. Steps: one `Migration` type

`Sources/Canvas/Persistence/Migration.swift` replaces `PropsMigration.swift` and `PropertyMigration` (AddedProperty.swift). Kinds, added properties and file values all list `[Migration]`. The count stays the version. Append only, pure, JSON only, as now.

    .rename("columns[].onDelete", to: "onRemove")
    .remove("columns[].unread")
    .change("scale") { (scale: Double) in scale * 100 }
    .change("columns[].type") { (type: JSONValue) in type["words"] ?? type }
    .fill("dense", with: false)                     // what shapes saved before it hold, when that isn't the default
    .handOver("title", to: TitleProperty.self)      // kinds only, as now
    Migration("first and last come from name") { shape in … }    // anything else

- A path names a member: `a`, `a.b`, `a[].b` (each item of a list), `[].b` and `[]` inside a value that is a list. Missing or null is left alone; only `fill` writes there.
- `change` takes and gives a closed set of types the core adopts (JSONValue, String, Double, Bool, CGRect, CGPoint, CGSize), never one of the app's own: a step must do the same thing forever. A value that isn't what the closure takes throws, and the shape is kept aside. Returning nil takes the member away.
- The 6 real shipped steps are said with the verbs, so the code shows the pattern to copy. The 8 that rewrite nothing keep their places (files record the count) as `Migration("givenHeight") { _ in }` under one comment that says why they are there.

## 2. Reading never drops what it doesn't know

Why additions needed a version: an older build at the same version read the board as its own and dropped the new member when it saved. So the reader notices instead.

- `SchemaDefined.init(from:)` notes a key its list doesn't have, at any depth, in a collector the board's decoder carries (`userInfo`). It notes and doesn't throw: some lists swallow errors (constraints, file colors, formulas). Types coded by hand call a one-line helper (ArrowTerminal, APIRow, Constraint, KeptFormula, FileColor); ReferenceTarget and TypeRef become property lists.
- A shape with a noted member is kept aside whole and written back as it was: what happens today to a newer version, now only to the shapes that hold the member. In an added or a file value, only that value is kept aside. One outcome at every depth. Nothing is carried on a record; that could be added later without touching a file.
- `decodeData` gives back what it noted too: a board at an older version, a value handed over, a value kept aside earlier and tried again.
- The opening report counts it as from a newer version and names the member.
- File values get a schema, as added ones have (colors, drawings, kits; constraints has one).

## 3. The check

`Tests/CanvasTesting`, run by one test in CompositionTests over every kind, added property and file value.

The record: `Tests/CompositionTests/Fixtures/schemas/{kinds,added,file}/<name>.v<N>.json`, the type's JSON Schema as that version stores it (descriptions and bounds left out) and the names of its steps. The test writes it. Nobody edits it.

The baseline is main's record (`git show` at the merge base with `main`, else `origin/main`), never the working copy: a member that never landed is renamed freely, a step that never landed is edited freely, and editing a file can't hide a break. Where main has changed the same type since, it says to rebase. With no main to be found it fails and says how to get one.

From main's record it makes shapes: everything set (fractions in numbers, odd words and a look-alike mention in text), the least a shape can hold, each optional left out, one for each choice, branch and stated example. Each goes through the new steps and is read by today's code.

1. Everything a saved shape holds comes back as it was.
2. Leaving a member out still means what it meant (a changed default, an optional made plain).
3. A step takes nothing away but by `.remove`, `.rename` or `.handOver`.
4. Text still means what it meant: a changed media type (plain text that may now hold mentions) takes a step.
5. Steps on main stay first, in their order. A new step whose path names nothing, or that changes nothing, is refused.

Then every older record and every hand-written fixture there is now must still read with nothing left over, and an unknown member put into each object of every example must be kept, never dropped.

If it all holds, it brings the record up to date and passes. test.sh doesn't count a run that wrote a record as unchanged since it passed.

What it says, for a rename:

    table: boards already saved hold columns[].onDelete, and nothing reads it now. columns[].onRemove is new.
    Add to DatabaseTable.migrations:
        .rename("columns[].onDelete", to: "onRemove")    if that's its new name
        .remove("columns[].onDelete")                    if it should go

For an addition:

    table now stores columns[].comment. Nothing to write: tables already saved read none.
    If they should hold something: .fill("columns[].comment", with: …)

For one that isn't optional it adds that every table saved from now on holds it, so builds without it hide them all; optional, only those that use it.

For a step, what became of each value: `columns[].type  {"words": "uuid"} → "uuid"`.

## 4. What goes

- A step, a version and a fixture for an addition. Hand-written fixtures for new kinds and properties too.
- Whole-board fixtures that exist only because a member was added: 8 files, 2,176 lines, and the string patching in FramesShippedTests. Those tests compare what was read, and that what was written holds everything the file did.
- The fixtures there are now stay: real old shapes that must read.

## 5. A drawing's memory of its shapes

The `drawings` file value keeps each drawn shape's props with no version, and compares them member by member. After a plain addition, or any step, every drawn shape of that kind counts as changed by a person. That is so today. It records the kind's version and goes through the same steps, and a member it lacks reads as the default, before it compares.

## 6. Docs

The guide's part under "Boards on disk", the topic text and card, CLAUDE.md's two lines, the doc comment on `migrations`. Short: the rule, the verbs, what the check says.

## Proof

- Tests of each verb, each of the five checks, and an older build opening, saving and handing back a newer board at each depth.
- Every past change replayed: the 8 additions ask for nothing, the real ones are asked for by name.
- Two fresh agents, told nothing about migrations: one adds a field, one renames one. They should get it right from the messages alone.
- Every board file on this Mac read by the old reader and the new, read-only: nothing that shows today is hidden.
- bench: opening boards, with the check for unknown members.

## What nothing can catch

A new meaning under the same name and type (degrees for radians), and an addition that old shapes should read differently. The rule says both; renaming the member too makes the first visible.

## Not in this

- Cutting a whole kind or property: its data stays hidden in old files, as with the enum cards.
- A step that needs other shapes. None of the ten real ones so far did.
- Showing a newer build's shapes in an older one.
