# Types

Types: a shape that holds a JSON Schema is a type, named by its title (making one with `/is-a type` and taking it back with Remove Type,
the file's types in `TypeIndex`, the Schema tab's JSON, its completions and issues); what a shape is (`is`, the `is-a` edge, `/is-a`,
the chips and the Types tab); a note that is one: its values (`fieldValues`), what its types give it (the chain, the field book),
the rows it and its type have under their words and the typing in them, the card a row with more in it opens, the form,
the panel's Fields and the one writer that changes a value; the check (needed and wrong), the title from a field (`$title`);
what agents read and write of all of it (draw, queries, `--ask`); the words and the schema kept saying the same thing by the model (`TypeSync`),
its highlights and their popovers; a note's fields filled from its words by the model (`FieldFill`), and whether a shape and a type's shapes do (`autofill`,
`$autofill`); a type's constraints, given to Constraints (`$constraints`, `TypeConstraintsPlugin`);
a field's formula and what a note answers to in one (`x-canvas-formula`, `$formulas`, `TypeFormulasPlugin`); and their tests.

Related: [relationships](relationships.md), [formulas](formulas.md), [build](build.md), [adornments](adornments.md), [topology](topology.md),
[language models](language-models.md), [prose maps](prose-maps.md), [mentions](mentions.md), [constraints](constraints.md), [titles](titles.md),
[publishing](publishing.md), [detail panel](detail-panel.md), [validation](validation.md), [slash commands](slash-commands.md), [editing](editing.md),
[shape references](shape-references.md), [find](find.md), [queries](queries.md), [command line](command-line.md), [neighbors](neighbors.md),
[editor](editor.md), [benchmarks](benchmarks.md), [testing](testing.md), [clipboard](clipboard.md),
[text editing](text-editing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Types](../plugin-system.md#types-shapes-that-hold-a-schema),
with [rows on a type's note](../plugin-system.md#rows-on-a-types-note), [the card and the form](../plugin-system.md#the-card-and-the-form),
[the values a type's fields hold, checked](../plugin-system.md#the-values-a-types-fields-hold-checked) and
[`TypeSync`](../plugin-system.md#keeping-the-words-and-the-schema-in-step-typesync); what agents read of it is in
[draw](../plugin-system.md#what-draw-takes-from-other-plugins) and [measure](../plugin-system.md#measure).

## The parts

Types is one module in nine parts, each a folder of `Sources/Types`, and a part names only what is in the parts its line in `Package.swift`'s table of parts
says it uses: the build type-checks each with those sources alone, so a file that reaches into another part doesn't compile ([build](build.md),
"The parts of a module").
The sections below follow them.

- Which part uses which is `Package.swift`'s table of parts, and the comment over the table says what each holds; `Rows` uses `Form`,
  since a row opens a card and never the other way.
- A new file goes in the part whose line already names everything it uses.
  What two parts share lives in the lower one: `TypesStyle` is declared in `Type` and each part adds its own constants in an extension (the inks a card and a
  row both draw with are the form's, `FieldFormStyle.swift`, since `Rows` is above `Form`); `PluginID.types` is with `TypeWords`,
  under the points that name it as their owner; `typeable()` is in `Fields` because it opts a kind into `fieldValues` too.
- A lower part that must tell a higher one something takes a closure and is registered for, as `TypeIndex.onChange` and `TypeSync.onSpotChange` are:
  `FieldChecks.onTypingChange` is how the cards hear that the caret moved.
  A use that has no such answer means the thing is in the wrong part, or the line in the table is wrong: change that, never the check.

## A type

A shape that holds `schema` is a type: its words say what the notes of that type have, and its JSON is the same thing written out.
This section is the type itself; what a shape is of a type, and what it holds for the type's fields, follow.

- Types (platform, a trait; what it imports and why: [build](build.md), Who builds on whom) knows no kind.
  A kind opts in with sugar its plugin calls: `typeWords(_:drawnIn:fitting:)` hands Types its words (a key path to its `MentionText`,
  the placement its render draws them in, and what a write of them changes besides: a note's height), a contribution to the `TypeWords` point (one per kind,
  its `words`, `placement` and `write`, the last a transaction's update that fits the shape as the kind fits it),
  and `canBeType()` opts the kind into `TypeSchemaProperty` (key `schema`, a `SchemaText`), which the registry refuses without `typeWords` (`TypeWords.check`);
  `typeable(fillsFromWords: Bool = true)` opts the kind into `is` and `fieldValues`, and into `autofill` only while `fillsFromWords`,
  which the registry refuses without `typeWords` too ("holds autofill but has no typeWords"; `typeable(fillsFromWords: false)` needs none: a kind with no words,
  a frame, is of types and nothing fills its values).
  StickyNotes calls both, so a note is the shipped type and can be of one; Subboards calls `typeWords(\.description, drawnIn: { _ in nil })` and `typeable()`
  (its description is its words, drawn nowhere), Frames `typeable(fillsFromWords: false)`, so a subboard or a frame is of types and never one;
  TypesTests' `Memo`, a box of words of the tests' own, shows Types needs no note.
  A kind whose shapes are types from when they are made, their own props saying the schema, calls `isAlwaysType(color:)` in place of both
  (`AlwaysTypes`, a point keyed by kind; `registry.isAlwaysType(kind)`): it needs no `typeWords`, Remove Type and `/is-a type` pass it by,
  VoiceOver is not told "Type" beside its own name, and until it is given a color it is in the kind's (`TypeIndex.hasOwnColor`, false),
  its title's pill its kind's own. It keeps its schema by a `keepsPropsInStep` rule declared before the call, as `$color` is read from what that writes.
  `buildsOnTypes()` lets such a kind hold `is` with no `fieldValues`. The engineering kit's type card is the shipped one ([engineering](engineering.md)).
  A shape is a type exactly while it holds `schema` (`record[TypeSchemaProperty.self] != nil`); nothing else marks it,
  and Type is in no list of a shape's types.
  Its name is its title (Titles' `TitleProperty`, `registry.title(of:)`): a type's schema keeps no root `"title"` of its own,
  and one the person types in the JSON is kept as typed and never the name.
  `SchemaText` is one string in a board, kept as typed (its order and half-typed text survive),
  and `ShapeNaming` through `urn:uuid:` `$ref`s (`SchemaReferences.refs(in:)`, `uri(of:)`, `target(of:)`, read in any case, whole or with a fragment),
  so a copy of a type with the types it refers to refers to the copies and one alone to the originals,
  and `canvas draw` warns of a `$ref` to a shape not in the file; the key `schema` is an ordinary id to the audit (`ORDINARY_IDS`), a board's own old member.
  `Fixtures/added/schema.v0.json` is its fixture.
- (Relationships, their ends and the service that keeps them, the mark `relationship` and an arrow's `endRule`:
  [relationships](relationships.md#what-is-stored).)
  The mark is not in the schema's text, so the sync never sees it and no prompt changes for it.
- The graph (`TypeGraph`) also keeps `types` (every shape that holds `schema`, titled or not) and `relationshipTypes` (those that hold the mark too);
  `TypeIndex.canBeEmbedded(_:)` is a type that is no relationship type (a field may hold its fields in place),
  and the one question the sync (`TypeSync.referenceNames`), the request for highlights (`TypeHighlights.placed`) and the `$ref` completion
  (`referenceTargets(from:)`) ask of a mention: a mention of a relationship type is plain words to the model (not in `<schemas>`, read as its label,
  never a highlight's context) and the completion leaves it out, while a `$ref` to one written by hand still reads as its word (the `name:` closure is
  unchanged); a relationship type's own words, naming its ends, are synced as any type's (`mentionedTypeTests`) once it has some,
  and one with empty words is never synced either way (`TypeSync.sides(of:)` is nil for it: no call, no status, no failure;
  a read out when its words are cleared is dropped; its schema is written by the field list and its words are not drawn;
  words typed later are ahead of the schema it has, and wait as an edit does: its panel's Description is where they are typed,
  [A relationship type is a pill](#a-relationship-type-is-a-pill)).
  `TypeIndex.onChange` delivers a `TypeChange` (each set is said on it) after each commit that changed anything it keeps;
  a flip of the mark alone moves the type's `revision`, not the chain, and with `everything` the other sets hold the union of before and after.
  `FieldChecks` and `RowBook` act on `types` alone, so what they do is what they did.
- Making one: `/is-a type` (the `Type` row of `/is-a`'s list: [What a shape is](#what-a-shape-is)) or `editor.makeType(_:)` (`makeTypes(_:)` for several,
  one transaction), one step "Make Type", on a shape that holds the property and none yet.
  Its schema is the starter (`TypeSchemaProperty.starter`, an object with no properties) unless the shape's words are a JSON object
  (`TypeWordsSchema.schema(fromWords:)`: nil if the words hold a mention, are empty, or trimmed are not an object; an array, a number or text get the starter;
  `{}` is a schema), in which case the schema is the words, trimmed of whitespace at both ends and otherwise as written, with no model call,
  and the sync then writes the words from the schema: `TypeSync.changed`, on a shape made a type by the person,
  sets the last-synced sides to the words and `{}` when the words equal the schema, so the next commit finds the schema ahead of the words and asks for the
  words (the `toWords` direction), and with `{}` words, which say nothing, nothing is asked.
  A type starts public, as any shape does (it is found by `/is-a` and by its title; `/private` is the person's to say, on a type as on any shape).
  `editor.removeType(_:)` (`removeTypes(_:)`), one step "Remove Type", takes the schema away and leaves the words, the title and whether it's private;
  undo brings the schema back.
  Each plural form leaves out the shapes that cannot take the change and transacts nothing when none is left; a read-only shape stays in,
  so the core refuses it and it shakes while the rest change.
  Is a ▸ in a shape's menu is the other way.
  An agent makes a type with draw's `schema:` (an added property's attribute, as every one is): a note drawn with it, named by its title.
- A type's note is white paper (StickyNotes': `NoteStyle.typePaper`, white in the light appearance and 0.92 in the dark,
  a note that isn't one is its color's paper, yellow without one, unchanged in both appearances, and a type's color doesn't show on it;
  the text's ink is the note's on both): its render and its skeleton fill it, the skeleton resolving the dynamic color once for the appearance drawn
  (`NoteStyle.typeSkeleton`; [benchmarks](benchmarks.md)) and, in the light appearance, ringing it just inside its edge with a hairline a view point wide at
  every zoom (`typeSkeletonEdge`, black at 16%, `typeSkeletonEdgeWidth`; clear in the dark, where the paper stands off every ground):
  the render's shadow is what parts its white from a frame's white surface, and a skeleton has none, so in a frame it was lost (the owner's report, 2026-11-05:
  "the skeleton view of types lose their border at least on light mode inside a frame"); and its cover's ink is chosen for it (`titlePillLook` with
  `coverSurface`).
  It is its color's paper (yellow without one) again once the schema goes.
- A type's color (`TypeColors`, public; Colors', [palette](palette.md)): the color the type's shape holds (`record.ownColor`,
  kept in `TypeIndex`'s entry) where the file has it (`ColorBook.swatch(for:)` answers; a name the file lacks, or no `ColorsPlugin` in the list, is not held),
  else one of eight built-in names by its id, so two types can share one: `TypeColors.names` (orange, yellow, green, teal, blue, indigo, purple, pink,
  in that order; never gray, which reads as no color, nor red, which reads as wrong) and `TypeColors.index(of:)`, the first eight bytes of the id's UUID,
  each summed with its position, modulo eight (never `hashValue`; TypesTests' `typeColorsTests` hold a table of ids that never changes and the spread).
  A type whose note holds no color is its id's color wherever its color shows: its pill and chips, its notes (`TypeColorsPlugin`, below),
  and its own symbol in a list and the panel's row (dimmed, as a default is), its note staying white.
  `editor.types?.look(of: id)` is how it is drawn, a `TypeLook` made once a swatch (so tints made again are equal,
  as Adornments keeps its fills by tint) (its members say what each draws; chips drawn on a note's paper are drawn light too, [adornments](adornments.md));
  `TypeColors.gray` (`TypesStyle.grayChip`) is what has no color: `Type` and an untitled type.
  `TypeIndex` asks for the book as it is made (so `ColorsPlugin` may come after Types in the list) and tells Adornments to make the chips of a type's instances
  again, and the readers of its name (the card's chip) hear it, when a commit changes the type's `color` (a color alone moves no revision and tells `onChange`'s
  observers nothing) and, through `ColorBook.onChange`, for the types that hold a named color when the file's colors change; the type's own pill is its shape's,
  which that commit names.
  `/is-a`'s rows are chips (`SlashChoice.chip`, [slash commands](slash-commands.md)): `Type` and an untitled type gray, the others in their color,
  the `{}` first.
  A type's pill is Titles' (`registrar.forShapes(holding: TypeSchemaProperty.self) { $0.titlePillLook { … } }`, [titles](titles.md)):
  its title after `curlybraces` (`arrow.right` for a relationship type, one that holds the mark), solid in its color; untitled,
  a dimmed gray `Untitled` placeholder (the neutral look every placeholder pill has); a note that holds no schema keeps the plain pill;
  Remove Type and its undo switch it.
- A type's color in its schema (`TypeColorDirective`, Type `TypeColorDirective.swift`, public): `"$color": {"const": "blue"}`,
  a directive in the root's `properties` beside `$title` (`SchemaDirectives`: no field, no row, nothing a note of the type holds),
  its `const` a literal as a shape's `color` holds one (`ShapeColor(_:)`: a name, a hex).
  It says what the type's shape's own `color` says (which `TypeColors` draws, unchanged), and the core's `keepsInStep` rule that `canBeType()` adds
  (`TypeColorDirective.keep`, [properties and schemas](properties-and-schemas.md), Added properties) keeps the two saying it through every write,
  whoever writes, in the write's own commit and step: a write that changes the member (or a type that comes, or a note made one,
  with one) gives the shape its color (a built-in name in its list's spelling; none when the member goes; nothing for one that isn't a color,
  and none for a member that says only a formula or a draft (`x-canvas-formula`, `x-canvas-draft`) or nothing at all;
  a member with other keys and no `const` (`{"colour": …}`) is `.notAColor`: `reading(of:)` is `.none`, `.color` or `.notAColor`,
  nil for text that isn't a JSON object, which changes nothing); else a write that changes the color (or a type that comes, or a note made one, with one:
  `makeType` on a blue note writes it into the starter) writes it into the text (`text(_:saying:)`: the `const` replaced,
  else the member put first in the root's `properties` on a line of its own, indented as the member after it, or a `properties` put in the root;
  none takes every `$color` out with its comma, so the starter comes back exactly; the rest of the text as typed); both changed, the member wins.
  Two that disagree with neither changed (a board from before) are left until either changes.
  So the panel's row, `/color`, Color ▸, draw's `color:`, and a file's color renamed or removed (Colors rewrites each shape's `color`) write the JSON;
  typing the member in the Schema tab, draw's `schema:`, words that are JSON and a paste set the color.
  A `$color` that isn't a color is a warning on the type, `“$color” isn’t a color.` (`SchemaReadings.issues`); a name the file lacks is held as the name,
  and Colors warns of it.
  A schema written whole keeps the `$color` of the one it replaces, as written, unless it says one (`HeldDirectives.carried(from:into:)`):
  draw's `schema:` (Types' `drawValueWriter` for `schema`, in `TypeNamesPlugin`), so a script run again says `unchanged`,
  and the model's answer and JSON words taken as the schema (`TypeSync`).
  The model is never sent it (`HeldDirectives.stripped`: the sync's schemas, and the highlights' through `SchemaReadings.shownModelText`),
  and the sync takes a change to it alone as no change (`TypeSync.changed`, `means`).
  It is the type's own: a type built on it keeps its own color (the chain's `directives` carry it, and nothing reads it there).
  **The member may say a formula as well**: `"$color": {"const": "blue", "x-canvas-formula": "if(due < today and not done, 'red')"}`, both,
  either or neither (`x-canvas-draft` beside it for one left half written; its names in the type's `$formulas` under the key `$color`, as a field's are).
  The `const` is the type's own color and keeps step with the shape's as before; the formula is never the type's own color:
  a member with a formula alone reads `.none` (not `.notAColor`), taking the color away (`text(_:saying: nil)`,
  through `HeldDirective.clearing`) leaves the formula and the member where it has one, and giving a color puts the `const` beside it
  (`HeldDirective.text(_:saying:isSaid:)` appends).
  A schema written whole keeps the formula and the draft of the member it replaces unless it says its own (`HeldDirective.carried`),
  and a change to them alone moves the type's chain revision (`TypeFormulaBook.heldDiffers`) so names are told again.
  ColorDirectiveTests (`colorDirectiveTests`, `typeColorStepTests`, `colorSyncTests`) and ColorFormulaTests hold it.
- A type's color on its shapes (`TypeColorsPlugin`, Type `TypeColors.swift`, a plugin value of its own after Colors and Types,
  so a list without Colors leaves it out; the report's `inherited color → every shape holding is`):
  a shape of a type that holds no color of its own (a note's paper, a relationship's arrow, a typed subboard's card in place of its indigo,
  a typed frame's border and surface) is drawn in its type's color, the one its type's pill shows, through Colors' `InheritedColors` ([colors](colors.md)),
  wherever its color shows (its render and skeleton, its title's cover, its symbol in a list, the panel's row, dimmed as a default is).
  `TypeIndex.color(inheritedBy:)`: the first color the file has of those its chain's types' shapes hold,
  in the order its fields resolve (a type before what it builds on, a later type in its list first, through types alone as the field book's chain goes:
  a name that is gone, or a shape that is no type now, ends its branch, so a note of a type taken away takes nothing of what that was built on,
  where `lineage(of:)` and `:is-a` go on through it), else the one its first type's id says (the later type's, of several),
  so a color set anywhere up the chain comes before one an id says (Cy, an Employee, is blue from a blue Person while Employee's pill keeps its id's color);
  for a type itself, the one its id says (what its pill, its symbol in a list and the panel's row show while it holds none; its note stays white,
  and a type built on another keeps its own); nil for a shape of no type.
  Nothing is written to the shapes: a type given another color, its undo, a type deleted, a link taken away recolor them with no step of their own.
  What a list's chain gives is worked out once a list (`chainColors`: the colors its types hold and the color its first type's id says,
  kept by the list as the shape holds it while `chainRevision` and `colorRevision` stand: a type's color coming, going or changing moves the second),
  so a frame asks a dictionary lookup a shape (`chainColorsRead`, debug builds); the index tells Colors (`inheritedColorsDidChange()`,
  in `onceHeard`) after a commit in which a type that has shapes of it (or went) was recolored, came or went,
  or was given another list of its own (which can put another type first for a shape of it and of a type it is built on now),
  after the file's colors change while a type that has shapes of it holds a color by name (which they take, or pass over while the file lacks it),
  and after a file put in place.
  The owner's asks: "if you set a type's color, it applies to the instances as well" (2026-10-21),
  and of a type's notes left yellow while its pill had its id's color, "this is a bug. it should adopt color from the top" (2026-11-04);
  a shape's own color wins.
  TypesTests' `instanceColorTests` (`InstanceColorTests.swift`) hold it.
- Whether a type's shapes fill their fields from their words, in its schema (`TypeAutofillDirective`, Type `Autofill.swift`, public):
  `"$autofill": {"const": false}`, a directive in the root's `properties` beside `$title` and `$color`, its `const` true or false.
  It says what the type's shape's own `autofill` says (`AutofillProperty`, below), kept in step by a second `keepsInStep` rule `canBeType()` adds
  (`TypeAutofillDirective.keep`), as `$color` and the color are: a write that changes the member (the JSON typed, draw's `schema:`,
  words that are JSON) gives the shape its say (none when the member goes; nothing for one that isn't true or false: `reading(of:)` is `.none`,
  `.autofills(Bool)` or `.notABool`), else a write that changes the say (the panel's box, draw's `autofill:`) writes the member (`text(_:saying:)`),
  both changed the member winning.
  One that isn't true or false is a warning on the type, `“$autofill” isn’t true or false.` (`SchemaReadings.issues`); the Schema tab completes it (`$autofill`,
  written saying false, selected, then `true` or `false`, `TypeCompletions`).
  What `$color` and `$autofill` share is one implementation (`HeldDirective`, Type `HeldDirective.swift`: the member read, written,
  carried and stripped as typed text, the rest of the text as typed; `HeldDirectives`, the two together, and those other plugins hold in a schema:
  `registrar.typeDirective(name)`, the `TypeDirectives` point, a word once and none of Types' own or `title`,
  LanguageRules' `$rules` ([language rules](language-rules.md)) and `$constraints`, Types' own plugin's below; `registry.heldDirectives` is the list,
  Types' two then the plugins' in plugin order, which the sync takes as it is made, the index and the highlights' request read,
  and draw's `schema:` writer is handed with the registry): a plugin writes the one it holds with `HeldDirective(name:).text(_:setting:)` (the `const` replaced
  or the member put first, nil taking it away, the rest as typed: LanguageRules' `RuleWriter`); the model is never sent either (`HeldDirectives.stripped`:
  the sync's schemas, the highlights' through `SchemaReadings.shownModelText`), a schema written whole keeps those of the one it replaces unless it says them
  (`carried(from:into:)`: draw's `schema:`, the model's answer, JSON words), and a change to them alone is no change to the type (`sameButHeld`:
  no revision moves in `TypeIndex`, the sync takes it as in step, and `means` reads neither).
  A type built on one says the same unless it says otherwise (`TypeIndex.autofillInherited`, below).
  AutofillTests' `autofillDirectiveTests` and `autofillStepTests` hold it.
- A type's constraints (`TypeConstraintsPlugin`, Type `TypeConstraints.swift`, id `type-constraints`, a plugin value of its own after Constraints and Types,
  so a list without Constraints leaves it out; [constraints](constraints.md) is the model,
  Types fills its two points as `TypeColorsPlugin` fills Colors' `InheritedColors`).
  **Held aside**: `"$constraints": {"const": [{"says": "only tasks", "query": ":is-a(\"Task\")", "reach": "children"}]}` in the root's `properties` of a type's
  schema, `registrar.typeDirective("constraints")`: held as `$rules` is (never sent to the model, kept by a schema written whole unless it says it,
  a change to it alone no change to the type's fields and no revision of the type), the JSON of Constraints' one codec (`ConstraintList`, read leniently).
  `TypeConstraintBook` reads it (`constraints(inSchema:)`: none for text that isn't JSON, no member, or no list) and writes it (`text(_:setting:)`,
  the rest of the text as typed, none taking the member away; the list's text is Constraints', `ConstraintList.jsonText`:
  a constraint a line's worth of JSON as a person types it, `says`, `query` when interpreted, `reach`, `names`),
  through `HeldDirective(name:)` (`constant(in:)` reads a member's `const` as written).
  **A type note is a holder** (`ConstraintHolders`, scoped to shapes holding the schema): `read` is its list (nil for a shape with no schema:
  a note that isn't a type; empty for a schema that isn't JSON yet), `write` puts a list in its schema inside the transaction Constraints' writer hands it
  (false for text that isn't a JSON object: nothing to write into; the writer's own step is "Add Constraint" and the like, never one of this plugin's),
  and `name` is "each sprint" (`TypesStyle.each(_:)` over `TypeNoun.of(_:)`, nil for an unnamed type), which Constraints heads the section with,
  "Inside each sprint".
  `TypeNoun` (Type `TypeNoun.swift`, public) is a type's name as a noun in a sentence (first letter lower-case unless the name reads as an acronym or is written
  so, "PR", "iPhone"), moved here from LanguageRules (`RuleBook.noun(of:)` calls it) since both plugins head a section of the type's Rules tab with it:
  "Each sprint" (the English rules, LanguageRules'), "Inside each sprint".
  The holder point registers the Rules tab's section in the scope it is called in, so the section comes in the order of this plugin,
  which the shipped list puts after LanguageRules' `RuleDetailsPlugin`: "Inside each sprint" follows "Each sprint".
  **A typed frame or subboard has its types' lists** (tested on frames and, shipped, on subboards,
  which go through the same point and kind check) (`inheritedConstraints`, scoped to shapes holding `is`, asked of those of a constrainable kind):
  `TypeConstraints.sources(of:)` (public, `editor.typeConstraints`; and `readers(of:)`, a type's instances of a constrainable kind,
  which Types passes as the point's `readers` so a run that writes the type reaches the members of its frames) reads each type along `TypeIndex.lineage(of:)`,
  reversed so the most general type's first, that holds a list as a `ConstraintSource` whose holder is the type note and whose swatch is the color its pill is
  drawn in (`look(of:).swatch`; the pill's name is the type's title as it is, read by the panel, so a rename tells nobody),
  read as the index has the type's schema now, so what a commit's hearers ask is current wherever services are in order (the parse is kept per type until its
  text changes; while the text isn't a JSON object, a schema typed halfway, a type keeps the list it last had, so its frames keep their lists,
  rings and refusals, and fixing the JSON tells nobody); a chain goes on through a name that is no type now (the frame is still Work through a Task whose schema
  is taken away) and ends at one that is gone.
  For a type note it is the lists of the types it is built on, asked through the same point (`inheritedConstraints`, registered once;
  the index asks it of a holder as it is): a Task built on Work shows Work's list in its Rules tab under Work's pill, dimmed and read-only,
  above its own rows and the box that adds one, going to Work on a click, and live as Work's list is written (it is told like a frame of Work) or Work is
  renamed.
  Constraints judges a place by each constraint value once, the first origin first, so the same words from a type and the type it is built on are one issue.
  **What changes with no commit to the frame** is told to Constraints (`editor.constraintIndex?.inheritedConstraintsDidChange(of:)`,
  what reads through the type, `TypeIndex.affected(by:)`, through `TypeConstraints`, a service that keeps what it last saw of each type that holds a list:
  its list): a type's list written (the index's `TypeHeldChange.held`, since a change to `$constraints` alone is no `TypeChange`),
  a type recolored while it holds one (its pill's swatch: `TypeHeldChange.recolored`, which says too a color of the file a type names changed),
  a type that came, went or whose own `is` list changed while any type holds one, and a shape that is no type but has instances whose own `is` changed (the
  chain goes on through it), the frames and subboards, and the types built on it, whose Rules sections show the lists they have from it (holders:
  told to what observes their sources, never asked), and the type itself; a note of a type is no place and is not asked,
  a file put in place read afresh (Constraints reads every place itself then).
  A change to a type's fields, a rename, or a change to a type that holds no list, tells nobody.
  A commit to the frame (its `is` changed, a retype) is heard by Constraints itself.
  `TypeIndex.onHeldChange` is the second observer beside `onChange` (`TypeHeldChange`: `held`, types whose schema changed in what it holds aside alone;
  `recolored`): `TypeChange` is unchanged and a commit that moved only these tells `onChange` nobody.
  **A rename changes nothing:** a stored query names a type by its name (`:is-a("Task")`),
  and a constraint remembers which shapes the titles in its query named (`Constraint.names`, bound by Constraints' writer as it writes the query,
  carried in `$constraints` by `ConstraintList.jsonText` as `"names": {"Task": "7C1E…"}`), so a type renamed Chore is the type the list named:
  no chore is flagged, none refused, nothing written, and its Rules tab shows `:is-a("Chore")` ([constraints](constraints.md)).
  A list written without names (`canvas draw`'s `$constraints`, typed by hand) is judged by its titles as written until a person writes that constraint's query
  again.
  A copy of a type is pasted with its list's names mapped to the copies of the shapes copied along (the schema text's `ShapeNaming` maps the `names` of anything
  held aside in it, constraints, formulas and rules, as it maps `$ref`s: `SchemaReferences.heldNames(in:)`).
  A type whose schema isn't JSON yet takes no constraint: Constraints' writer shakes the type note and says why (the holder's `reason`,
  `TypesStyle.schemaNotJSON`: "Schema isn't JSON yet.", or `schemaTakesNoList`, "Schema takes no list.",
  for JSON whose root isn't an object or whose `properties` isn't one: no type named, each short enough for the bar's label,
  which a test measures in the bar's font), the add box keeps the words with that line under it, and `/constrain` says it in the bar.
  Agents write a type's list through `canvas draw`'s `schema:` as `$rules` (kept, unless the schema says it).
  TypesTests' (a big board costs an unrelated commit, a move and a reworded constraint no whole-file ask,
  and a rename of an unlisted type the one ask of Types' name-reading words; a file put in place forgets what each type was last seen with,
  a named file color changing moves the pill's swatch, a rename tells no frame of the type and the pill reads the new name) `typeConstraintBookTests`,
  `typeConstraintInheritanceTests`, `typeConstraintPanelTests` (a type built on another: its pill and the list under it,
  shown in an unshown window with the faces, the add box moving as the list grows and shrinking, the pill going to Work),
  `typeConstraintNamesTests` (`TypeConstraintNamesTests.swift`: Task renamed Chore, the chores inside unflagged, a chore dragged in accepted,
  a plain note refused, the type note's Rules tab through the real panel (an unshown window with the faces,
  `RulesWindow`) showing `:is-a("Chore")` through `ConstraintBoxes.shown`, and undo, a frame's own list and the root's the same, a supertype's list,
  a note made in the frame made a Chore by the fit, a schema written whole judged by its titles as written,
  a type deleted and the delete undone) and `typeConstraintPathTests` (`TypeConstraintTests.swift`, `TypeConstraintPathTests.swift`,
  fixtures in `TypeConstraintFixtures.swift`: the corral as a frame of types, memos, Queries and its words, Colors, Constraints and its rule,
  a harness) hold it: held aside, the codec, the holder and its heading, a chain's lists general first with their swatches and origins,
  told for each change above and not for those that tell nobody, and the whole path (a misfit dragged into a frame of the type refused with no step and the
  type's words, a shape retyped inside flagged with Move Out and Show Constraint, a constraint added to the type reaching a full frame,
  a note placed there made a task, the types along a chain written general first).
- The file's types: `TypeIndex` (`editor.types`, an `EditorService`) reads every board's types as the file opens (the kinds that `canBeType` only,
  a lookup a shape), then keeps them by each commit's `ChangeSet` alone (added, removed, changed, `elsewhere` with the kind first, `replacedDocument`,
  and a whole file put in place, `boardDidChange`'s `isFileReplaced`).
  It reads nothing per frame and nothing on a move.
- Readings: `SchemaReadings` keeps a reading per shape and text, its `shown` the last that was a JSON object while the text isn't one;
  kept for every type of every file open: `capacity` is what the open files' indexes say they hold (`SchemaReadings.expect(types:from:)`,
  told by each `TypeIndex` as its `entries` change and as it goes: `isolated deinit`) and a quarter more for the texts typed and the copies of a file beside its
  original (which count twice), never fewer than `minimumCapacity` (4,096), so a file of 11,000 types (the generated board of 100,000 shapes has 11,392) is read
  once as it opens and a second window over it reads none, where a fixed 4,096 read every one again each time the sync or a panel came round to it (and sorted
  every reading kept each time it passed); past `capacity` the reading used longest ago goes, one at a time (the readings are a list in the order of use,
  each use moving one to the front: O(1)), and closing a file cuts what is kept to what is left; a shape keeps up to `versionsPerShape` (4) texts;
  `issues` are Validation's (`TypeValidationPlugin`, `forShapes(holding: TypeSchemaProperty.self) { $0.validate { … } }`): not JSON or not an object an error;
  `required` naming no property, a `type` that isn't JSON Schema's, and whatever else the meta-schema refuses (`MetaSchema` through the core's
  `SchemaValidator`, its own sentences, a `type` left to the rule of its own), warnings, 20 at most.
  `SchemaValue` is a schema as it was written: `JSONValue` with an object's members in the order written (a name twice: the last value at the first's place;
  equality is order-sensitive, as a property moved is a change to its rows), `SchemaValue(node)` from a reading,
  `.json` for the core's validator (the one function, where `SchemaReadings` and the chain each had a copy).
  `SchemaPositions` (`named`, `definitions`, `single`, `lists`) is where a schema holds a schema:
  what walks one (`SchemaWalk`) and what rewrites one (the chain's reading of a level) go by it.
- The panel (`TypeDetailsPlugin`): every shape that holds the property has the Schema tab (`TypeSchemaTab`, `.after(NeighborsTab.self)`:
  a type's panel opens on what is connected to it, the owner's ask; in a list without Neighbors, where Connections would go,
  after the other tabs and before Style), its JSON section (`TypeSchemaCode`): `SchemaCodeEditor` (public, for any schema kept as a shape's text:
  colored by `JSONReader.tokens`, `SchemaCodeColors`; completed by `TypeCompletions.completions(in:at:types:extra:)`,
  the meta-schema's keywords with no root `title`, a `required` list's names, a `$ref`'s targets, its own definitions then the file's other titled types,
  the root's `$title` directive ([A title from typed fields](#a-title-from-typed-fields)), the root's `$color` (`"$color": {"const": ""}`, `const` alone in it,
  and the colors as its value with their hex, `colors`: the book's names in the Schema tab, the built-in ones without one), a `contentMediaType`'s examples,
  and what a caller adds where a value goes, `extra`), its issues a status line each, and the sync's line (`TypeSyncLine`: Retry, Open Settings…, or nothing).
  Writes through it are one step a run, "Change JSON".
  The header is the kind's (a note's title).
- StickyNotes: the note's render fills the highlights under its text; its editor (`NoteEditor`) follows the sync,
  read-only and faint while the model writes the words, showing what lands (`MentionTextView.show`, typing's undo dropped), ⌘↩ ending editing while read-only,
  and asks for the highlights' popovers as the pointer rests.
  Every list that installs `StickyNotesPlugin` installs `TypesPlugin` (the registry refuses an owner not installed).
- Composition: `TypesPlugin(), TypeValidationPlugin(), TypeDetailsPlugin()` right after `PublishingPlugin()`, so a note's commands list `title`, `lock`,
  `private`, `is-a`, then Moving's.
  The schema card, its tool, its `schema-link` channel and the Schemas module are gone: a board that holds a card keeps it aside
  ([boards on disk](boards-on-disk.md)).

## What a shape is

A shape is of the types its `is` list names; the chips above it, the menus and `/is-a` read and write that list.

- What a shape is: `is`, an added property (`IsAProperty`, key `is`, an ordered `[TypeLink]`, none twice: `uniqueItems`; empty is none,
  so emptying it takes the property off), on the kinds that call `typeable()`: a note, an arrow, a subboard and a frame (only a note can be a type).
  `TypeLink` is a one-field wrapper of a `ShapeID`, `ShapeNaming`, coded by hand as the bare uuid string,
  `contentMediaType` `text/x-canvas-type` (`TypeLink.mediaType`, what draw and queries read the entries by): a name, not a binding,
  so a copy of an instance copied with its type is an instance of the copy, one copied alone stays an instance of the original,
  and a type that is deleted leaves its name behind (its chip dashed) until the delete is undone.
  `ShapeID` itself must not be `ShapeNaming` (an arrow's bindings are ids).
  The order is the order added: a later entry wins where two say the same (the chain reads it so: [A note that is one](#a-note-that-is-one)).
  `Fixtures/added/is.v0.json` is its fixture.
  Types declares the `is-a` edge type (`IsAEdge`, a root, "from a shape to each type it is,
  in the order of its list") and derives it with Topology's property rule (`registrar.edges(in: IsAProperty.self, as: IsAEdge.self)`: slot `is`,
  from the instance to each type, a name of a pill forwarded to what it stands for, a move reading nothing).
  `build.sh`'s `ORDINARY_IDS` holds `is`.
  A kind that `canBeType()` or is `typeable()` with `autofill` says where its words are: an arrow's `typeWords` places its label against the shapes around it
  (`typeWords(_:drawnIn:fitting:)` has an overload whose `drawnIn` is given the `ShapeContext`; the contribution's `placement` takes it).
- `/is-a` (`registerIsACommand`, every shape that holds `is`, `forShapes(holding: IsAProperty.self) { $0.slashCommands { … } }`: a note, an arrow in its label,
  a subboard in its description's empty line, a frame in the command bar alone (it has no line); Types' one command,
  after `title` and the other plugins' commands for many kinds): a slash command that takes one choice
  (`SlashCommand.together(_:argument:choices:otherwise:step:perform:)`, the form handed every shape the command acts on: [slash commands](slash-commands.md);
  `argument` `type`).
  Its rows (`TypeChoices.rows(for:in:)`, in `TypeChoices.swift`, asked once when the list opens; for one shape, a line of its text or a selection of one, these,
  as `rowsForOne` makes them; [on several shapes](#is-a-on-several-shapes) the next bullets) are `Type` (group 0, title `TypesStyle.typeChoice`,
  symbol `curlybraces`, step "Make Type") only while the shape can be a type (`registry.canBeType`) and is not one, never on an arrow's label or a type,
  then the file's types the shape may be (`TypeIndex.choices(for:)`, group 1, the same symbol, step "Add Type"):
  every type for which `TypeIndex.admits(_:for:)` is true (a type, never the shape itself, one it is already, however far (`reaches`: myCar, a Toyota,
  is offered no Car, Toyota being built on Car, and `addTypeLink` writes none), one that reaches the shape (`reaches`: no cycles), a pill (a stand-in kind),
  a shape that isn't there), on any board, ordered by name (lowercased once and compared as plain text, the id the tie:
  the locale's collation cost most of opening the list), an untitled one last and called `Untitled`; the first type is `isPreferred`,
  so with nothing typed it is the highlight, and `Type` is when there are none.
  A row's id is `type` or the type's uuid (`TypeChoice`).
  A pick runs at once: `Type` calls `makeType`, a type `addTypeLink(_:to:)` (the type goes at the end of the list, a later line wins, one step, "Add Type",
  on a shape on any board; `addTypeLink(_:to: [ShapeID])` for several shapes in one step); a read-only shape is offered nothing (the state),
  and the core refuses and shakes the one that became so.
  `editor.removeTypeLink(_:from:)` is the one way an entry goes (one step, "Remove Type", the property off with the last; the plural form for several),
  the chips' and the panel's Remove call it, so what follows from a type being given or taken back (a note's title from a field:
  [A title from typed fields](#a-title-from-typed-fields)) happens inside these, in the person's own step.
  `@` typed on `/is-a`'s line is a letter (Mentions asks `listsChoices(at:)`).
- New type (`/is-a company`, TypesStyle `newType`, "New Type"): for what was typed, `/is-a`'s `otherwise:` offers the row `New type “Company”`
  (`TypeChoices.newRow(typed:owners:editor:)`, `TypeChoice.new(name)` in the row's `id`), which the list puts last, after the ranked matches,
  and not at all where a row is titled what was typed (`/is-a type` on a shape that has the `Type` row, `/is-a company` with a type called Company: case aside,
  spaces folded) or nothing is typed ([slash commands](slash-commands.md)); where nothing matches it is the only row and highlighted,
  with matches the best match stays the highlighted row (`/is-a co` with a Company lists Company and then `New type “Co”`, and Return picks Company).
  The name is the typed text folded to one line (`TitleProperty.folded`) with its first letter capitalized and the rest as typed, in the typographic quotes;
  none for nothing typed, a name over a title's 80 characters, the list's own word (`type`, case aside:
  on a shape that is a type already `/is-a type` offers nothing), no kind that can be a type, or one with no placement (`registry.placement(for:)`,
  read from a kind's tool).
  The pick is `editor.newType(named:besides:)` (public, discardable result; beside one shape, or [several](#is-a-on-several-shapes)): one group,
  "New Type" (what it does, said on it).
  The note is selected and edited as any placed note is, which ends the owner's editing, and the step stays open while the new note is edited,
  so words typed into it before that ends are in New Type and one undo takes them with the note and the link;
  a read-only board or a container that refuses it puts nothing down (the core refuses; nil, no link, no step, and the board's owner or container shakes),
  as does an owner not on the board shown.
  The new type is public, as any shape starts, and its words are empty, so the sync has nothing to read until the person writes.
  TypesTests' `newTypeTests` (`IsALine`, Support.swift: `IsAView`, a text view that hosts slash commands over a memo, in an unshown window,
  so the real list is typed into and picked from) and CompositionTests' `typesShippedTests` hold it, and the gallery's `Flow2-p4-list-match-and-new-type`;
  `Budget.newTypePick` ([benchmarks](benchmarks.md)).
- <a id="is-a-on-several-shapes"></a>`/is-a` on several shapes (the shapes selected, which the command bar types for; the command is `.together`,
  so it is handed every shape it acts on: those of the selection that hold `is`, less a read-only shape, which only a declared command reaches,
  [slash commands](slash-commands.md)): `TypeChoices.rows(for:in:)` lists what Is a ▸ lists for a selection, less what would add nothing.
  `Type` only while every shape can be a type and none is one (the menu's checks take the rest), `Relationship Type` the same for its mark,
  then each type some shape would gain, by name, in one group, the first the highlighted when nothing is typed.
  Which shape gains which is the role partition (`TypeRole`) and `admits`, so a type every shape is already, or is through another, or may not be (a cycle),
  is not listed, and a type only some would gain says how many in its row's detail, `2 of 3` (`TypesStyle.reach`, Types' words,
  counted over the shapes the command acts on; an arrow that is an end of a relationship type is one of them and gains nothing).
  A mix gets the rows of its roles: a bond and a memo are offered the relationship types for the bond and the plain types for the memo, each `1 of 2`,
  and no `Type`.
  The cost is the distinct role and `is` list the shapes come in, never one ask for each shape and type: they are grouped by role and list,
  the index is asked what a group may be once for each (`TypeIndex.admitted(to:replacing:)`, counted in debug builds by `choicesAsked`),
  the counts are summed and the types ordered once; a type's own note (never offered itself or a type built on it) and a shape some list still names (a type
  taken away), whose answers depend on which shape it is, are asked on their own, types being few.
  `Budget.isAListOpenSelection` ([benchmarks](benchmarks.md)) holds 1,000 notes selected in twenty lists over fifty types.
  A pick runs on the shapes the command found less any arrow that is an end (`TypeChoices.takers`), in the one step its row names: `Type` is `makeTypes`,
  `Relationship Type` `makeRelationshipTypes`, a type `giveType` (relationship types to the arrows among them, replacing theirs, plain types to the rest,
  and `admits` leaves out whoever can't take it, as Is a ▸'s pick gives it "to the rest that may take it").
  Taking a type off stays the menu's and the chips' (there is no `/is-not-a`).
  The rows follow the role partition as the one-shape list does, which offers a type's own note every type, relationship types too,
  though `giveType` gives a relationship type to arrows alone: a count can include a type's note that its pick does not reach (as the one-shape list's pick does
  nothing there).
  TypesTests' `isACommandTests` hold it.
- New type for another plugin's words (K12: an endpoint's body, "New type Problem"): `newType(named:of:besides:givingType:editing:)`
  (`of:` the kind to make, where the caller has one of its own; nil for `newTypeKind(for:)`'s),
  the same placing beside the owners (one or several), with `givingType` false making none of them an instance (what names the type is the caller's,
  an endpoint's `TypeRef`) and `editing` false putting it down settled (the core's `Placement.settled()`: settled into its container at once, nothing selected,
  nothing edited, the tool kept), so the keyboard stays where it was; still one group, "New Type",
  which the caller's own write joins in an outer group of that name.
  Settled with the view full, `keeping:` (the caller's: an API and the types its line names) says what the person works with:
  the spot is the one whose least pan into view takes none of that, the owners or what is joined to it out of view,
  and the reveal keeps all of it where it fits, else its first ([placing](placing.md); UX walk 5 apis-5-1).
  Types gives another plugin a type's chip by its id too (`TypeChips.label(forType:named:in:onPaper:)`, public: the type's name now in its chip's tint,
  `TypeChips.tint(of:in:onPaper:)`, the light appearance's roles where `onPaper`, for a sheet light in both; while the id is no type of the file, or none,
  the words it was named by in a dashed pill, `missing()`) and the types of a name (`TypeIndex.types(named:)`, folded as a title is, in no order,
  by a table made when first asked after a type came, went or was renamed: a class's method is read against the names on every keystroke).
  TypesTests' `newTypeTests` hold both.
  The kind a new type is made of is `newTypeKind(for:)` (public; with no owners, the first kind that can be a type and has a tool to place it: a note,
  as shipped), what a plugin that makes types without New Type names the kind by, never a literal.
- New type beside several shapes: the row is offered while the shapes share a role, all arrows of a kind that relates or none (so it is one kind of type:
  a relationship type for arrows, a note otherwise), and not with an arrow that is an end among them; its kind is the first shape's that can be a type,
  else as for one (`newTypeKind(for:)`).
  `editor.newType(named:besides: [ShapeID])`, of which the one-shape form is the case of one (beside that shape itself, as ever),
  puts the note down beside the box around the shapes (`Surroundings.near(_:avoiding:within:)` for a box that is no shape of the board,
  avoiding each one's frame), makes every shape that may take it one of it (`giveType`) and selects it, in the one step,
  "New Type" ("New Relationship Type" for arrows), which stays open while the new note is edited.
  A shape not on the board shown is left out, and one with nothing drawn adds nothing to the box; nil, with nothing changed,
  when none is left or none has a box, the board or the container it lands in is read-only, or no kind can be put down.
- Is a ▸ (`TypeMenus.swift`, `registerTypeMenus`: an item for the canvas in the scope of the kinds that hold `is`,
  `forShapes(holding: IsAProperty.self) { $0.contextMenuForCanvas { MenuItems(in: StateMenuGroup, id: "is-a") { … } } }`,
  so in Lock's group with no line between them, after it in plugin order): a submenu `Is a` in the menu of every shape the selection holds,
  made when the menu opens (`IsAMenu`).
  Items: `Type` (group `ShapeMenuGroup`, only when every selected shape can be a type), a line (the group `IsATypesMenuGroup`, after `Type`'s,
  as the submenu lists them), then the types some selected shape is or may be (`TypeIndex.menuChoices(for:)`, in `choices(for:)`'s order),
  each titled by its name or `Untitled`.
  A check by an item every selected shape is (`Type`: all are types; a type, by its list or through a type it is, an arrow by its own list alone);
  there is no mixed state, so a type some are is unchecked and choosing it gives it to the rest that may take it (a shape that is it through another is left as
  it is).
  On an arrow a pick replaces its relationship type (`setRelationshipType`), so its lists judge a relationship type as in that one's place
  (`TypeIndex.admits(_:for:replacing:)`, `TypeRole.replacing`): the one its own builds on is offered.
  An unchecked item calls `makeTypes` or `addTypeLink(_:to:)` (steps "Make Type", "Add Type": one step for the whole selection),
  a checked one `removeTypes` or `removeTypeLink(_:from:)` ("Remove Type").
  Never dimmed: a read-only shape is refused by the core and shakes while the rest change in the one step.
  The submenu is left out for a selection with a shape that holds no `is` (a kind that is not `typeable()`: the scope's, so `IsAMenu` asks no kind),
  and where it would hold nothing (an arrow in a file with no types).
  An arrow's menu has it with its relationship types, no `Type` and no `Relationship Type`.
  For one shape it ends with `Go to “Person”` for each type of its list in the file (group `IsAGoToMenuGroup`, after the types as the submenu lists them;
  `IsAMenu.goTos`): the type chip's click, by keys, on a note as on an arrow.
  A list that installs `TypesPlugin` installs `ContextMenusPlugin` too (the registry refuses a contribution whose owner isn't installed).
- The mark by hand, and what the lists offer (IsA: `TypeLinks.swift`, `TypeChoices.swift`, `TypeMenus.swift`).
  `/is-a` has a row `Relationship Type` (group 0, after `Type`, symbol `arrow.right`, step "Make Relationship Type") on a shape that can hold the mark
  (`registry.canBeRelationshipType`) and is not a relationship type, and Is a ▸ an item `Relationship Type` after `Type`,
  checked while every selected shape is one: unchecked it calls `makeRelationshipTypes(_:)` (a plain note first becomes a type as `makeType` makes one,
  a plain type is marked; one step, "Make Relationship Type"), checked it calls `makePlainTypes(_:)` (the mark off alone, the type and its words stay;
  "Make Plain Type").
  Remove Type (`Type` unchecked) clears the mark with the schema.
  The new type's title may not be `Relationship Type` either (`newTypeName`).
  A relationship type's pill (`titlePillLook`) carries `arrow.right` where a type's carries `curlybraces`, and so does its row in the list.
  `editor.typeChoices(for:)` is the list `/is-a` and Is a ▸ show, in the role partition: an arrow of a kind that relates is offered relationship types only,
  each with a `fit: ChoiceFit` (`taken` when both sides hold and one fits by a drawn end, `open` when no end is drawn or the arrow is not bound at both ends,
  `no` for a misfit; the order is taken, open, no, each by name, and `no` is group 2 of the list); any other shape that is no type,
  plain types only (`TypeIndex.canBeEmbedded`); a type's own note, every type; an arrow that is an end of a relationship type, nothing (no rows, no new type,
  no Is a ▸).
  Every non-arrow's choices are `open`.
  `TypeIndex.choices(for:)` and `menuChoices(for:)` stay what they were and list every type that `admits`: nothing is refused,
  and `addTypeLink` still puts a plain type on an arrow and a relationship type on a note (a script can; `canvas draw` warns for the first).
  `setRelationshipType(_:of:)` replaces an arrow's relationship type with another (a group round `removeTypeLink` and `addTypeLink`, one step "Add Type");
  `/is-a` and Is a ▸ go through it for an arrow (`giveType`, internal), and `newType(named:besides:)` for an arrow's label makes a relationship type with no
  ends (the mark set through the placement, `newTypeKind(for:)` the first kind that can be a type and hold the mark,
  the step "New Relationship Type") and replaces the arrow's own.
- Chips (`TypeChips`, an `Adornment` and `ClickableAdornment`, aboveTopLeft, `.after(TitlePill.self)`, on every kind that holds `is`; a group, tagged;
  on a subboard after its title pill, on a frame over its title's tab, the row lifted clear of it: [adornments](adornments.md)): one chip per entry of `is`,
  in order, light (Adornments' `tinted(_:)`) in the type's color (`TypeIndex.look(of:).light`) with its type's live title (`TypeIndex.name(of:)`;
  an untitled type a gray placeholder "Untitled", no color), `.missing()` (dashed, italic, gray) for a type that is gone or no longer a type,
  with the last title it was known by, else "Deleted"; the ones that don't fit whole fold into Adornments' "+N" (gray).
  A type's note shows its own pill and then the chips of the types it builds on; there is no Type chip (Is a ▸ Type in the menu makes and unmakes one).
  The index tells Adornments to make the chips of a type's instances again when it is renamed, deleted, brought back or no longer one.
  A click (`TypeChipMenus.menu(for:in:)`, popped up below the chip's rect with `editor.popUpMenu`): on a type's chip `Go to “Person”` (`editor.goTo`,
  left out for a type that isn't in the file) and `Remove “Person”` (`removeTypeLink`, left out while the shape is read-only); on "+N", those for every type,
  a separator between types.
  Nothing is shown on a shape drawn as a skeleton.
  VoiceOver hears the chips with the shape: `TypeAccessibility.swift` (IsA) adds the types a shape is to its description, after its kind ("Checkout, Note,
  Feature"; a frame's and a subboard's too, "Q4 launch, Frame, Project"), and a type says it is one ("Type", "Relationship Type"),
  through the core's `accessibility`.
  On an arrow the row sits above its label (Adornments' anchor); the first relationship type of an arrow of a kind that relates is not a chip but the pill that
  leads its label (**The pill between notes**, below), and a second relationship type on one stays a chip, with its number as it was.
  **The chip of a relationship that is a misfit is red with a wave** (`AdornmentLabel.wrong()`):
  `RelationshipPill` and a chip alike ask `RelationshipHooks.tone(arrow)` (IsA's closure, filled in `TypesPlugin.swift` from `FieldChecks`:
  `.wrong` while `check(of: arrow).isMisfit`, a wrong problem at an end; a warning, a free end or an end that cannot be read,
  turns nothing) and makes the chip of each marked relationship type on the arrow wrong, a plain type's chip beside it as it was;
  with no check in a list the tone is plain.
  `FieldChecks` tells Adornments to make the chips of the arrows a `RelationshipChange` names again (`adornmentsDidChange(for:)`),
  so a verdict that moves with no commit to the arrow (a note given a type, a type unmarked) moves the chip.
  The pill in a note's row is wrong the same way (`ShownPill.isWrong`, red with the wave, in the row of the end that fits:
  the arrow's check has a wrong problem at the end the pill stands for); it is let go with the row when the arrow is named.
- What is of a type, in Neighbors' Connections tab and hover ([neighbors](neighbors.md)): `TypeLightsPlugin` (Engines `TypeLights.swift`, id `type-lights`,
  a plugin value of its own after Mentions' lights and before the tab in the shipped list) gives two lights,
  both pink (`TypesStyle.instancesLight`, #C2307A and #F07AB5: a shape is one or the other, and both are what is of the type;
  the lists' titles tell them apart), while the shape is a type (Remove Type empties both, though the names stay): Instances (`TypesStyle.instances`),
  `:is-a(#id[schema]):not([schema])`, the shapes that are of it however far and never a type (myCar, a Toyota, under Car; a relationship type's arrows,
  and those of a relationship type built on it), and Subtypes (`TypesStyle.subtypes`), `[schema]:is-a(#id[schema])`,
  the types built on it however far (Toyota under Car: a kind of Car, and no Car).
  A type's tab lists them, on any board, and hovering it with ⌥ held outlines them in pink (the subboard whose board holds one):
  what is of a type has an `is-a` edge to it, so it is shown as what points to a shape is (`keys: .option`, said as the key hint "⌥ Hover a Type",
  "Show Its Instances and Subtypes").
  No light goes the other way: a shape's chips and Types tab say what it is.
  They ask Types' own word, `:is-a` (`TypeQueriesPlugin`, in every shipped list), so they follow it through a shape that is no type now (Remove Type on Toyota:
  myCar is still under Car's Instances, as `:is-a("Car")` finds it), where the Types tab, `/is-a`'s offers and the rows follow the chain, which stops there;
  and `[schema]` is false for a schema emptied to nothing, which the index still counts a type.
  TypesTests' `typeLightTests` hold the queries, their keys and the hint, and the refusal without Neighbors;
  CompositionTests' `neighborsShippedTests` and `connectionsShippedTests` what it lights and lists.
- The panel's Types tab (`TypesTab`, where it first appears, before Connections, a section "types" over `IsAProperty`, `enabledWhileReadOnly`):
  a row per type in order, a click on it goes to the type (`editor.goTo`, on the scheduler), a minus removes it (`removeTypeLink`;
  off while the shape is read-only), named for VoiceOver for its type (`TypesStyle.removeType(named:)`, "Remove Type Person"),
  the row dimmed with the last title once the type is gone; then a row for each type the shape is through those (`TypeIndex.builtOn(of:)`:
  what they build on however far, through types alone as the chain goes, in the chain's order, `BuiltOnRow`),
  its title with `through Toyota` (`TypesStyle.through`, the first of its own types that leads to it) and no minus, a click going to it;
  drawn again when a type's own list changes (`observeChanges`).
  A type that has supertypes has this and then the Schema tab.
- Duplicating a typed shape (⌘D, a ⌥-drag, copy and paste, cut and paste: [clipboard](clipboard.md)) keeps `is`; copied with its type,
  the copy's names are renamed among the copies by the paste's one map (`TypeLink` is `ShapeNaming`),
  so the copies are the copy's instances and the original keeps its own; pasted into another file the names point at shapes it lacks (dashed chips).
- What is what: `TypeIndex` (`@Observable`, `editor.types`) also says what is what (`links(of:)`, `instances(of:)` (direct: what names it),
  `allInstances(of:)` (however far, never a type: what is of it, as `:is-a` finds it), `hasInstances(_:)` and `forEachInstance(of:in:_:)`, the walk's,
  Topology looked up once for it, `lineage(of:)`, `affected(by:)`, `name(of: TypeLink)`, each said on it), as Topology has it:
  the `is-a` edges as drawn (the literal view), so only of shapes on boards the app can show (the owner's choice, 2026-10-19:
  a type on a board the app can't show passes on nothing of what it builds on, and a note there is of no type; on the boards it can show nothing changed).
  A shape's list is kept in the graph as a value (`TypeGraph.links`, in the order of its list: a query reads it off the main actor,
  the relationships' fit with it, and a run lays the lists it writes over a copy), read from Topology's edges for each shape a commit names,
  never from the record (a list that names a type twice, which only a file written by hand holds, `uniqueItems`, is each once, the first, as draw writes one;
  a record no index holds yet, a run's, is read the same way, `TypeIndex.links(of:)`, which a test holds to the `is-a` edges Topology's rule emits for the
  record, by the run's relationship graph and by the chain over a reading, `ReadingTypes`, which reads a type the run left as it was from the index itself,
  so a run's chain stops where the commit's does); a type's instances are asked of Topology (the carriers of the `is-a` edges into it),
  so the index keeps no second index of them.
  Which shapes are types, their names, schemas, colors and marks are the index's own, read from the records on every board.
  `lineage` is `TypeOrder.linearized`, C3, Python's method resolution order; where C3 has no order, as when a note was given Employee and then Person,
  a depth-first walk breaks the ties and the rule still holds, so Person never beats Employee.
  `TypeGraph.reaches(_:from:)` is reachability alone, no order: what `admits` and the query ask.
  Kept by each commit's `ChangeSet` as the types are (a shape that only moved reads nothing: `recordsRead` in debug builds), read again for a file put in place,
  its observers (`onChange`) and the readers of a name told once it has the commit (`editor.onceHeard`),
  and it tells Adornments (`editor.adornmentsDidChange(for:)`) to make the chips of the instances of every type again whose name or being a type changed
  (renamed, deleted, brought back, no longer one).

## The release of a port's drag

What a port's release makes of the arrow it drew, and the drag between two types ([relationships](relationships.md), [arrows](arrows.md),
[connections](connections.md)).
IsA: `RelationshipRelease.swift`, `RelationshipMenus.swift`.

- Types answers every connection's release (Connections' one list, `ConnectionMade`, K14) as a plugin value of its own after `PortsPlugin` (`TypeReleasePlugin`,
  id `type-release`; Types imports Connections): `editor.relationshipAnswer(arrow) -> ConnectionAnswer` is settled for a type taken,
  an end or a relationship type made, offers the types that fit as rows of the one list (their pills, a rule before the open ones),
  and nothing for a plain arrow; so a release that Connections' titled channels also fit lists the channels first, a rule, then the types.
  `editor.connectionDrawn(arrow) -> ConnectionOutcome` (`.plain`, `.took(type)`, `.offered(taken:open:)`, `.end(type)`,
  `.madeRelationshipType(type)`) is the same answer with the list opened (`presentConnectionChoices`, Connections'), for a caller outside a release (TypesTests,
  which have no Connections plugin).
  Either is asked from inside the press, after the transaction that completed the arrow and before the press's step closes (`ArrowConnecting.finished`,
  which asks Connections' `connectionMade`), and then counts the arrow (`connectionReleased`, always).
  It reads the arrow's two literal end records with `ArrowRole.of` and the types it fits with `graph.fitting` (the arrow is left alone when it holds a type
  already, is not bound at both ends, or is not a kind that relates): between two notes with exactly one relationship type taken by a drawn end (both sides hold
  and one fits by a drawn end), the arrow is given that type by `addTypeLink` alone, inside the press,
  so the step is still `Add Arrow` and one Undo takes back the arrow and its type (`setRelationshipType` is for outside a press:
  its group would rename the press's step); several taken, the list opens at the arrow and the arrow is selected while it is open; none taken,
  or only open ones (no end drawn on either side: offered by `/is-a` and Is a ▸, never taken alone), the arrow stays plain and no list opens;
  an arrow drawn against a type's direction fits nothing and stays plain; between a type and a relationship type it is an end (the index counts it) and nothing
  else, and the arrow is left as drawn; between two types it is replaced by a relationship type between them (`newRelationshipType`, below),
  and so is one from a type back to itself, the type related to itself (a port's drag let go on its own shape is a loop, Arrows', and so is ⌘L on one shape;
  `editor.canRelateToItself(_:)` is whether a type's loop is made a relationship type, a type that is no relationship type, which Relate to ▸ asks too;
  a relationship type's loop is plain, a note's takes what fits as any arrow between two notes, and a type's that can't be replaced, in a locked frame,
  stays plain); a relationship type to a relationship type, a type to a note and a note to a type are plain.
  An end through a pill is judged as `EndReading` reads it (a pill that finds shapes, stands for nothing or may not stand for it yet is not).
- The list (Connections' one release list; Types' rows are `RelationshipMenus.choices(taken:open:for:in:)`,
  popped with `presentConnectionChoices` under `editor.adornmentAnchor(of:)`, which is the middle of the outline for an arrow with no label,
  or under the dashed pill clicked): the taken types in `fitting`'s order (by name, untitled last), a rule when both are there, the open ones,
  a rule and a gray `Plain arrow` (`ConnectionsStyle.plainArrow`); a row is the type's pill as the arrow would wear it (its name, `Untitled` for none,
  in the type's color), its title the name for type-select and VoiceOver.
  The first taken type is highlighted so Return takes it (whether AppKit highlights the positioned item is not verified without the app on screen;
  ↓ then Return works either way).
  A pick is `setRelationshipType`, its own step `Add Type` after the press's `Add Arrow` (one Undo returns to the plain arrow, a second removes it);
  `Plain arrow`, Esc, a press elsewhere, and a pick made after the arrow was deleted or typed some other way, change nothing.
  TypesTests' `releaseTests`, `endDrawTests`.
- The drag between two types (`newRelationshipType(from:to:replacing:)`, IsA `RelationshipWrites.swift`; `.madeRelationshipType(type)`):
  one `undoHistory.group("New Relationship Type")` that stays open past the press while the type's name is edited in place.
  In one transaction the arrow the drag drew (`replacing`) is deleted, a note of the first kind that can hold the mark and has a tool to place it (the first
  type's own kind if it can) is inserted with the starter schema, the mark, no words and no title, and settled (the in-or-out rule where it lands),
  and two connections are made as `canvas draw` makes an edge (`registry.drawConnection`: first type to it and it to the second, one head each,
  bound at their centers); a body that throws (nothing makes connections, a connection refused, a read-only container) commits nothing,
  opens no step and leaves the arrow.
  It is a pill ([A relationship type is a pill](#a-relationship-type-is-a-pill)), so its stored box is the placement's, centered on where it lands:
  `Surroundings.between` the two, read `TypesStyle.relationshipRowGrowth` taller (30: the dashed line and one row both types are about to gain) with
  `TypesStyle.endArrowRoom` (120) of clear arrow each side, sized as it is laid out (the pill),
  then moved onto the straight line between the two types' middles, as they will be (a row taller),
  when the landing is across the gap and so within a pill's height of it (a landing beside the middle, clear of something in the way,
  stays where the solver put it); one end may be on another board ([relationships](relationships.md#relating-from-a-row)).
  A type related to itself (`from == to`) is two arrows, never a two-headed one: the same pair joined twice,
  the second asked of the connection maker beside the first (`beside:` names it, so the two are stored bent apart),
  and the new type lands beside the type (`Surroundings.near` a box grown to leave `endArrowRoom` clear), there being no gap between a type and itself;
  NewRelationshipTypeTests hold both arrows, the row on both sides and the one Undo, and ArrowPortsTests' `releaseBetweenTypesTests` the port's drag from a type
  back onto it (and the plain loop a relationship type's or a note's makes).
  Then it is selected and edited in place at once (`beginEditing`, inside the group, as a placed note begins its own:
  the editing session's step goes on as the group's, so what is typed joins it and one Undo takes the type, both arrows and the name); zoomed out,
  where nothing can be seen to edit, it is made, selected and untitled.
  Both end types gain their row at once, announced after the commit with the instances laid out.
- Deleting a relationship type deletes its end arrows, in the same step, but a locked one; what is left behind, and a type related to itself:
  [relationships](relationships.md#deleting-a-relationship-type-and-what-is-left-behind).
- The name, typed in the pill (`TypePillEditor`, Rows; the kind's `makeEditingView` for a shape that has a pill, StickyNotes' `NotePill.swift`):
  one line over the capsule in the pill's font and ink (`FieldCellEditor`, every substitution off), the caret at the end of the title,
  the capsule drawn under it with the count and not the name.
  It edits the title (Titles' `TitleProperty`, `TitleProperty.folded`: not capitalised, a blank is none so the placeholder returns), never the words:
  each keystroke writes it through `EditContext.transact` (the core's, an editing view's commit in the session's step,
  named `Name Relationship Type` where nothing else names the step: a group the session began in, as the drag's, keeps its own name),
  so nothing here wakes the model.
  Its keys are read through `KeyMeaning` (Return, with any modifier, and ⌘↩ end it: a name is one line).
  Return and Escape end editing keeping what was typed (Escape on nothing typed leaves it untitled with both arrows);
  Tab does too and then asks for the card that defines the type, `RelationshipHooks.openDefinition` (a closure the plugin fills),
  called after editing has ended; ⇧Tab does too and goes to the previous note at its last stop ([relationships](relationships.md#the-pills-keys)),
  never the card.
  A double-click on the pill begins it (Selection's open, as for any note); a press elsewhere, an Undo or a deletion ends it;
  the host's save point splits the step (what is typed after it is a step of its own).
  NotePillTests' `notePillEditingTests` and TypesTests' `relationshipTypePillTests` hold it; ArrowPortsTests' `releaseHookTests` hold the real press.

## A relationship type is a pill

A relationship type (the mark on a shape that holds `schema`) is drawn as a pill on the line between its two types, not as a note.
Nothing of it is stored: the title and the schema are the shape's own, and the pill is a layout input,
read by the kind that draws the type's note (Types' Rows part: `Rows/TypePills.swift`, `Rows/TypePillEditor.swift`; StickyNotes' `NotePill.swift`).

- The input is `TypeRows.pill` (`LayoutInputKey<TypePill>`: `title` (nil while untitled), `fields` (what `FieldBook.fields(types: [it])` gives,
  its chain's) and `size`, the text measured), provided by `RowBook.providePill` for every shape that holds `schema` and the mark,
  of a kind that says where its rows go (`typeRows(drawnIn:)`), whatever it holds (words and fields are kept and not drawn); none for any other shape,
  so a plain empty type stays a full note.
  Mid-transaction its fields are resolved over the shapes as the transaction leaves them (`ReadingTypes`), as the rows' extent is.
  It replaces `TypeRows.isCompact`, which is gone.
  A change of the title or the schema is the shape's own commit, and a change that comes from a type it builds on is announced with that type's layout
  (`RowBook.typesChanged`: the changed types and their instances, near and far, which a relationship type that builds on it is).
- The size is `TypePills.pill(title:fields:)`: the text (the name, or `Untitled`, then ` · N` with fields) in `TypePills.font` (13 semibold) measured once for
  each distinct (text, count) (`TypesStyle.pillWidthsCapacity` kept), the padding either side (`pillPadding` 12),
  `pillMinimumWidth` 40 at least and `pillMaximumWidth` 240 at most, `pillHeight` 24.
  Drawn past 240 the line ends in an ellipsis, its count going first (`TypePills.draw`, Core Text).
- The note lays itself out at that size, about the middle of the box it stores: the core's `LaidOutBox` answers an anchor (`laidOutAnchor`,
  a point of the box in unit coordinates that stays where it is, (0.5, 0.5) here, (0, 0) for everything else) besides its size, kept with it (`LaidOutSize`),
  so a longer name grows both ways and the line through it stays put.
  Everything that asks how much room it takes reads the capsule: its geometry, hit testing, the area query, an arrow's end,
  the outline (`StickyNoteDefinition.indicatorPath`: `NoteStyle.capsule`) and the editing frame.
  It has no resize handles: a note resizes, but a pill's size is its name's, so the note's `CustomSizing` says it doesn't (`isResizable`:
  `NoteLayout.pill` is nil).
  `canvas draw` places it by its laid-out frame and writes the box that puts the frame there (`ShapeItem.roomOffset`).
- It is drawn by the kind from the input alone (`renderPill`): a capsule filled with the type's own color (`TypeIndex.look(of:).row`, its title pill's,
  as that read; the text in `rowInk`), its name in that ink (the placeholder dimmed) and the count softer after a dot; no paper, words, rows or hairline.
  Zoomed out it is the capsule in its color with no letters (`NoteSkeleton`, a skeleton asks no text).
  A relationship type shows no title pill above it (`titlePillLook`: `hidesPill`) and no type chips (`TypeChips`).
  (A hidden pill is no pill for Find to ring, so Find does not list a relationship type by its title.)
- Its name is typed in the pill: [The release of a port's drag](#the-release-of-a-ports-drag).
- **The card that defines it** (Form's `DefinitionCards`, `DefinitionView`, `DefinitionModel`; the face in Rows' `DefinitionFace.swift`):
  a click on the pill (a Selection face over the whole pill: the press is the shape's, so a drag still moves it,
  and a double-click edits the name in place and takes the card down) opens the core's `CanvasCard` about the type, 4 points under the pill's laid-out frame,
  which it follows (`moveCard` after each commit); Tab in the name opens it at its first line past the name (`RelationshipHooks.openDefinition`,
  `enteredByKey`), and so do the pill's part (⌥Tab, `DefinitionFace`, "Fields") and Open Fields (at the name).
  A second click on the pill closes it.
  From the top: the name (the title, one coalesced step `Name Relationship Type`, placeholder `Untitled`), a line for each field (its name,
  and its kind at the right: Text, Number, Date, Yes or no, Choice; the list of kinds opens under the line, ↑ ↓ and Return pick, a click picks),
  a Choice's options as indented lines and an empty indented line that adds one, `add field`, a hairline, and a line for each end arrow (from ends first):
  the end type's chip, the row's name (the arrow's words' first line, one coalesced step `Name Row`, the rest of the words kept;
  the placeholder is the row's derived name), Needed and Only one (`editor.setEndRule`, its steps).
  Fields and options are written only through `editor.fieldDefiner`, each a step (Add Field, Rename Field, Change Kind, Remove Field, Add/Rename/Remove Option):
  a name or option is written when the caret leaves it, and one emptied and left (or Backspace on an empty line) removes it.
  A held ⌫ or ⌦ is one press (`HeldKey`; `removeFocusedLine(repeating:)`), here and in the form:
  the repeats neither take out the line the keyboard moved on to nor the name it lands on.
  Keys are the form's: Tab and ⇧Tab move (off either end the card closes and the card's owner says where the keyboard goes:
  [relationships](relationships.md#the-pills-keys)), Return goes on (on a typed `add field` it adds the field as Text and lists its kinds;
  picking one goes on to `add field`, or to a Choice's options), Esc closes the list of kinds, else writes what is typed and closes, ↑ ↓ go by lines;
  the one cell editor is `FieldCellEditor`.
  It holds no step of its own (`stepName` nil).
  A commit from elsewhere reloads it (`DefinitionModel.read`, compared); it closes when the type goes or loses the mark (the second a turn after the commit that
  took the mark, since what was typed is written as it closes and nothing writes while a commit is delivered), on a press elsewhere (keeping what was typed),
  an undo, editing.
  A locked type (or board) opens it read-only: it can be walked (Tab, ⇧Tab, ↑ ↓, ← → take any stop, which draws its mark; the card has the keyboard itself,
  with no cell editor), while Return, Space, Delete and typing shake the type and nothing is written; a locked end arrow refuses its row's name.
  By keys (keyboard navigation's P1 to P9, on `KeyMeaning`): ← and → on a stop that is no text (a kind,
  a check) go to the previous and next stop on the same line and stay at its ends, in a name they are the caret's; Backspace or Delete on a field's kind,
  and ⌘⌫ in a field's name or an option, take the field or the option out in one step (`Remove Field`, `Remove Option`),
  the keyboard going to what slid into its place; ⌘↩ (the cell editor's `onCommit`, and at a stop that is no text) closes the list,
  writes what is typed and closes the card, as Esc at the top does; Escape closes the list of kinds, then the card.
  VoiceOver: the card is a popover element (`CanvasCard.accessibilityLabel`, "Fields of <the type's title>") whose children are the stops in Tab's order
  (`DefinitionAccessibility.swift`: name, field, "Kind of <field>" as a pop-up button with the kind as its value, option, "New option", "add field",
  "Row name, <type>", Needed and Only one as check boxes); the shared cell editor is named for the stop on every `focus(_:)`.
  A string field with an empty `enum` (what a Choice is written as before its first option) reads as a Choice of none (`FieldKindReader`), not `Other`.
- **Its words, in its panel** (StickyNotes' `NoteHeader.swift`, the note's own panel, since the pill draws none of its words):
  a Description section in the type's Schema tab (`TypeSchemaTab`), above the JSON (a kind's own sections come before every shape's),
  shown while the note holds the mark and `schema` (`shownWhile`, the record alone), the note's words in Mentions' `MentionTextArea` (pills, the `@` picker;
  each run of typing one step, "Change Description"), read-only and dimmed while the sync writes the words (`detailUpdating`).
  It is the way to say a relationship type in natural language: the type's sync reads the words as it reads a type's words on its note (with the relationship
  type's literal, `toSchemaRelationshipType`), once typing pauses (`TypeSync.idleDelay`) or at once on Return or the keyboard leaving the box (`onCommit`,
  `TypeSync.commit`), and the fields it writes show in the JSON under it and in the pill's card; a field the card changes rewrites the words,
  as a schema edit does for any type with words.
  A relationship type's first words wait as an edit does (`TypeSync.changed`: it was not followed while it had none, so it is seen anew,
  its last-synced words said empty and its read left to the wait or the commit, never the next turn, so the box's first letter asks nothing).
  StickyNotesTests' `relationshipDescriptionTests` (the section above the JSON, none for a plain type;
  typing and Return writing the words in one step and the model's fields arriving, told it is a relationship type),
  TypesTests' `syncTests` (the first words waiting), and the gallery's `Rel3-panel-description`.
- Tests: TypesTests' `relationshipTypePillTests` (the input with and without a title, words and fields, none for a plain type and an instance, the size,
  the follow of a parent's field, the editing line), `rowSpotTests` (no rows whatever the read says);
  CompositionTests' `notePillTests` (the layout about the middle and growing both ways, the stored box untouched, mid-transaction, the bitmap and the skeleton,
  the outline, hit testing, no pill or chip, an arrow's end) and `notePillEditingTests`; CanvasTests' `laidOutTests` hold the anchor.
  The gallery: `Rel1-p3-landed`, `Rel1-p5-named`, `Rel1-p6-fields`, `Rel1-p12-zoomed-out`, `Rel1-p19-long`; the card's: `Rel3-card-empty`, `Rel3-card-kinds`,
  `Rel3-card-kinds-list`, `Rel3-card-fields`, `Rel3-card-only-one` (`GalleryDefinition.swift`), and its tests TypesTests' `definitionCardTests`,
  CompositionTests' `notePillCardTests`.

## A note that is one

A shape of a type holds `fieldValues`, and what its types give it is the chain of them: which fields, in which order, from which type,
and what each field's kind is.
The vocabulary under the rows, the card, the panel's Fields and the check is in `Sources/Types/Fields` (and the check's answer in `Checks`),
so they cannot disagree.
All pure but the services; each file is small.

- What a shape holds for its types' fields: `fieldValues`, an added property (`FieldValuesProperty`, a `FieldValues`: one JSON object over `JSONObject`,
  coded as the bare object) on the kinds that call `typeable()` (it opts in beside `is`; `isTypeable` still means "holds `is`";
  a subboard's and a frame's values are in the panel's Fields, some of them said along a subboard's foot and after a frame's title ([subboards](subboards.md),
  [frames](frames.md)), no rows drawn for them).
  A value that is empty is not kept, at any depth (`FieldValues.pruned`, the one rule: null, text with no characters,
  a list left with no items and a group left with no members once their own empties are dropped; `false`, `0` and text of spaces are values),
  and every way in prunes (`init(_:)`, `init(from:)`, the subscript; `values` is `private(set)`), so `isNone` is `isEmpty` and a board read,
  a draw or a set that is only empties holds none.
  Written by people and agents, never `readOnly`; `canvas draw`'s `fieldValues: {…}` is joined with what the shape holds,
  member by member at every depth (a list replaced whole, `null` clearing the member it is written at; [Agents](#agents)), an edge takes it;
  a query reads a path into it (`[fieldValues.status="paid"]`).
  Nothing reads a type for it: it knows no field, so a value no type names is kept.
  `Fixtures/added/fieldValues.v0.json` is its fixture.
  Beware `JSONValue` is `ExpressibleByNilLiteral`: a `nil` beside a `JSONValue` in a ternary is `.null`.
- Whether a shape of a type fills its fields from its words: `autofill`, an added property (`AutofillProperty`, Type `Autofill.swift`, a Bool,
  `false` a value) on the kinds that call `typeable()` with `fillsFromWords` (beside `is` and `fieldValues`; a note, an arrow and a subboard, never a frame,
  which has no words; a type's note is one, and there it is the type's say for its shapes, kept in step with its `$autofill`).
  None means the shape does what its types say: `TypeIndex.autofills(_:)` is its own say, else `autofillInherited(by:)`,
  the first a type of its chain holds in the order its fields resolve (`lineage(of:)`, as a type's color is taken; for a type,
  what the types it builds on hold), else true.
  The index keeps each type's say in its entry (no revision moves for it) and tells the views that show it once a commit changed one (`observeAutofills`).
  Its one writer is `FieldFill.setAutofill(_:of:)` (the panel's box): the shape holds its own say only where it differs from what its types say,
  so one that agrees follows them, one step `Change Autofill` on the shape's board, a read-only shape refused (the core shakes it).
  Draw's `autofill:` writes it on a note, an edge or a subboard.
  `Fixtures/added/autofill.v0.json` is its fixture (`false`).
- The chain (`Chain.swift`, pure: `Chain.resolve(types:in:)` over a `ChainCatalog` of `ChainNode`s, so one answer serves a shape,
  every shape with the same types, and a test with no editor): what an instance's types give it, as a `Resolved`.
  `order` is `TypeOrder.linearized` of the instance's list read latest first (each type once, the first,
  as the index and `canvas draw` read a list that names one twice), less the shapes the catalog has nothing for (a gone name,
  or a shape that is no longer a type, ends its branch: its notes keep their words and show a dashed chip, while `:is-a` still follows its list).
  A field's winner is the first type in `order` to name it, and its whole `ChainField` is used (nothing merged, `required` with it, which is the root's own;
  a `required` name with no property names no field).
  `fields` is in row order: `order` reversed, each type's fields in the order written, a name taking the place it first appears at,
  so a field a more specific type restates keeps the more general type's place with the restater's definition (`source` the winner,
  `introducedBy` the type whose block the row sits in).
  A type cannot take a field away.
  `rules` are every type's root keywords across fields (`allOf anyOf oneOf not if then else dependentRequired dependentSchemas`, none overridden,
  in row order of their types), `directives` the root's `$title`-like properties, raw, one per name,
  the first in `order` (so an Employee gets Person's `$title`; `TitleSource` reads `title`,
  and `SchemaDirectives` is the one place a root `properties` key is told a field from a directive).
  The root's `patternProperties`, `$ref`, `additionalProperties`, `unevaluatedProperties`, `propertyNames`,
  `minProperties` and `maxProperties` are none of these: they speak of the whole object, which holds every type's fields and values no field names,
  and those are never wrong.
  `schema` is the as-written composition (`properties`, the winners' `required`, `allOf` of the rules; what is empty is left out) for the check.
  A level is read from a type's JSON (`ChainLevel(schema:)`) with every `#` reference written out at the reading (`SchemaInliner`, over `SchemaPositions` alone:
  `enum`, `const`, `default`, `examples`, `contentSchema` and what is no schema are copied as written; siblings win over the target, the target's order kept;
  a reference to nowhere is dropped; one that leads back into itself or past six deep is dropped and the field's `holdsItself` set; `$defs`, `definitions`,
  `$schema`, `$id` and `$anchor` are left out of what is written).
  A `urn:uuid:` `$ref` (another type, bare or into a part of it) is kept as written: a bare one is "another type's fields",
  one with a fragment gives no rows (rows read it as Other), and the check answers both with the type's own composed schema.
  `Resolved.Field.field.schema` is a `SchemaValue`, so a group's rows and a type's card have their order.
- The field book (`FieldBook`, `editor.fieldBook`, an `EditorService` registered right after the index; it reads nothing as it is made,
  so `typeIndex10k` does not see it): `fields(types:)` (and `fields(of:)`, a record's `is` list) is the chain's `Resolved` for a list,
  resolved once for each distinct list as the shape holds it (the same types in another order are another list:
  the order decides who wins) and kept while `revision` (the index's `chainRevision`) stands.
  A list is resolved when first asked, never eagerly, so a type's edit costs the lists asked afterwards, not all:
  each valid keystroke in a type's Schema tab drops every kept list (held by `Budget.fieldListsResolved`'s second figure, [benchmarks](benchmarks.md)).
  A type's own note asks `fields(types: [itsID])`, the list an instance of it asks too.
  `ChainBook` (internal) is the catalog under it: each type's level read once per text through `SchemaReadings`' `shownRoot`,
  so a type whose JSON is broken mid-edit keeps the rows of its last good JSON (this session's: a file opened with a broken schema has none until it's mended,
  and undo back to a good text is that text's rows) and a type whose text was never an object has none; `prune()` forgets the levels of shapes no longer types.
  `resolutionsMade` (debug builds) counts resolutions, as `TypesPlugin.schemasRead` counts reads.
  It keeps nothing per shape or per board, so a switch is nothing to it (`boardDidChange`'s default) and follows a file put in place through the index's stamp.
  A type that is gone, its name and its color are the index's, not the book's.
  Nothing here draws; the check is [Checks](#checks).
- `FieldPath` (`steps`: `.key` by the field's key, never its title, `.index` by the *stored* index; the list is dense, empties are pruned,
  so a card maps its display line to the stored index by counting the non-blank lines before it): `FieldName`:
  `words(of:)` is the field's own `title` trimmed of surrounding spaces, else its key in lower-case words (`lineItems`, `line_items`,
  `postalURL` is `postal url`), `stepName(of:)` the undo step of every write of that field, whatever the surface: `Change Line Items`.
  `FieldWords` holds every string a row, card or panel says, beside `FieldKind.typeLabel`'s.
- `FieldKind` (`FieldBook.kind(of:)`, a pure function of the field's schema: it reads no other type, so a gone type still reads as `typeFields(target)`;
  a reader that wants it often keeps it): the first of `FieldKindReader`'s rules that fits, in the order said there; `hasMore`, `opensOnType`,
  `typeLabel(memberCount:)`, `field(at:types:)` and `branches(of:)` are said on them.
- `FieldValues.value(at:)` and `setting(_:at:)`: the pruning rule at any depth (setting empty takes the element out and the rest shift up;
  an index at or past the count appends; a parent that holds the other shape of value is replaced, but removing from under one changes nothing,
  and a path that starts with an index changes nothing).
  A note with no title and no words is named by its values: `FieldValues.name(of:)` (record-only, for the note's `untitled:` closure:
  the filled top-level text and number values and a ticked box's field name, in key order, joined by ` · `, 60 characters at most;
  nil for a type's own note and for a note with none), so the first-minute Layer reads `1 · expose foobar · foundation` wherever a shape is named.
- `FieldText`: what typed text is stored as, and how a value shows; every function takes a defaulted `locale:`.
  A number is stored as one only when it reads back as typed (`9.50` is 9.5, `12.00` is 12; `02134`, `1e3`, `1.`, `-`, a 17-digit id are text);
  a date is a full date however it is written (`2026-03-03`, `Mar 3, 2026`, `3 Mar 2026`, `3/3/26` in the locale's order), stored `2026-03-03`,
  and in a `dateTime` field (`format: date-time`) as UTC midnight, `2026-03-03T00:00:00Z`, which a date-time format check accepts; both forms show as the day;
  a part of a date stays text; nothing is refused.
  The locale's formatters are made once per locale and kept (a `DateFormatter` costs far more to make than to use), since rows draw dates every frame in view.
  `shown` of a value of another JSON type shows it as its own type would (the check is what calls it wrong).
  `value(from:asOneOf:)` and `shown(_:asOneOf:)` are for a field that takes either of two plain kinds.
- `FieldSummary.of(_:field:in:types:)` is what a row with more in it reads (a group leaves out a member edited as JSON: a sentence is not a value).
  `RowList` (`init(_:own:)`, `count(of:own:)`): nine fields or fewer all show; past nine, two rows or more inherited (introduced by a type not on the shape's
  own list) fold into one `from Person` row in the place of the first, and of what is left nine or fewer show, else eight and `+N more`:
  a fold shows only when it hides two rows or more, so a note has at most ten rows.
- The services that keep what is written, checked and opened (`FieldWriter`, `FieldDefiner`, `FieldChecks`, `FieldCards`;
  the writers and the cards keep nothing per board, so a switch is nothing to them (`boardDidChange`'s default)) are registered after `TypeSync`,
  each reached through an accessor on the editor that is nil without `TypesPlugin`.
  `FieldWriter` is [the one writer](#the-one-writer) of values and `FieldDefiner` of field definitions
  ([the one writer of definitions](#the-one-writer-of-field-definitions)), `FieldChecks` the check ([Checks](#checks)),
  `FieldCards` and `FieldForm` the card and the panel's form ([Cards and the form](#cards-and-the-form)).
  `FieldCardRequest` is the card's whole request, a public init with `folded` and `rowRectNow`.

## Rows on a type's note

A type's note has, under its words, a hairline and one row for each field its chain gives it (`fields(types: [id])`,
so an Employee with none of its own has Person's); a note that is one has its fields there with its values ([next](#rows-on-a-note-that-is-one)).
Types owns it, a kind opts in, and the core learns nothing.

- A kind says where its rows go: `registrar.typeRows(drawnIn: { shape, context in … }, starting: { shape, context, isEdited in … })` (`starting` says where the
  rows of a shape that has none would begin, as `BareRows`: its paper and the room under its words, which where its first value goes is told by;
  a note's is `NoteLayout.bare`) (`TypeRowsPlaces`, a `KeyedExtensionPoint`, one contribution a kind, `Registry.typeRows(of:)`;
  `check` refuses a kind that holds neither `schema` nor `is`) and its render calls `context.drawTypeRows(of:in:)` (StickyNotes: `NoteLayout.block`,
  after the highlights, before the editing guard, so the rows draw under the editor too).
  Only such a kind is given `TypeRows.extent` (and `TypeRows.pill`): an arrow has no rows (an arrow with no relationship type says its values on its pill,
  [arrows](arrows.md)), and nor do a subboard and a frame, which are of types and show them as chips, after a frame's title,
  along a subboard's foot and in the panel's Fields.
  A relationship type has no rows: `RowBook.provide` answers none for a shape that holds the mark,
  and it is a pill instead ([A relationship type is a pill](#a-relationship-type-is-a-pill)).
- `RowList` is the fold, pure.
  `RowBook` (`editor.rowBook`, a service registered last in `TypesPlugin`, made with the others,
  reading no shape as it is made) keeps a template for each distinct (list of types, isType);
  stamped with the index's `chainRevision` and dropped whole when it moves (a rename moves no size: only a template that says a type's name, `from Person`,
  is made again, by a rename count).
- The spot (`RowSpot`), in order, for a shape that holds `schema`: its template has rows: `.rows`; the sync's status is `.updating(.schema)`:
  `.reading` (three bars); `.failed`: the reason with `.retry`, `.settings` (a key missing or refused) or no action (`TypeSyncFailure.Remedy.editByHand`:
  too long, declined, no model); its words are empty: nothing (blank, no hairline); an edit is waiting and no read has answered (`isWaiting`, `hasAnswered`):
  nothing, so `No fields` never flashes under the first words typed; else `.noFields`.
  Rows win over a read in progress: a type with rows read again keeps them, the last good ones, and no bars show.
  A read that failed is said under them, as the plan has it ("the reason and Retry when it failed",
  "a type too long for the model to write says so in the rows' spot, as any failure does"; too long only ever happens to a type that has rows):
  `RowBook.foot(of:)` is a `.failed` for a type with rows whose sync failed to write the schema from its words (`TypeSyncFailure.writing == .schema`: no key,
  a refusal, an error, too long), drawn as one row more at the foot of the rows in the empty spot's own look (`FailureLayout`: the reason,
  then `Retry` or `Settings…`, none for too long), and nil for a failure to write the words,
  under which the rows say what the schema says (the panel has that one).
  A frame asks it of every type's note in view, full or skeleton, so it reads `TypeSync.failure(of:)`,
  which does not observe (`status(of:)` makes a key path a call: 0.5 ms on `Budget.typeRowBars`' 350 skeletons,
  which put it over) and is one compare while nothing is syncing or failed.
- The extent is `RowsExtent(height: (hasLead ? rowsLead : 0) + rows × rowHeight (22), wordsLine:, formulas:)` (`height` with every row one line; `formulas`,
  the rows that say one, each as `FormulaRowWords`, which take the lines their words need at a width: `height(at:)` is what a kind's layout asks,
  `NoteLayout.size` and `blockTop` with the rows' own width; the rows read at the width the kind has and never widen it, so a note keeps the width it stores,
  [editing](editing.md)), `hasLead` being words over the rows or the shape being edited (`RowBook.hasLead`, which every place that lays a row out goes by:
  the faces, the drawing and its hairline, the rows shown), and `wordsLine` the shape being edited (`isEdited`: `editor.editingShapeID`;
  the core lays the edited shape out afresh as editing begins and ends), so its kind keeps its words a line however empty they are and the caret sits above the
  rows rather than under them (StickyNotes' `NoteLayout.wordsHeight`, one line `NoteStyle.oneLineHeight`,
  which the first letter typed fills without moving the rows); `RowBook.extent(ofShape:edited:)` is the extent at rest or edited,
  and a note's editor takes the difference of the two layouts' rows' tops (`NoteLayout.blockTop`) as how much further down the rows sit while edited,
  adds it to a press that began the session, made on the note at rest (`NoteEditor.movedByEditing`), so a press on a row's value still begins in that row,
  rows 3 for reading, 1 for `No fields` and a reason, a type's rows and one more while a failed read is said at their foot (so the laid-out note is tall enough
  for it; mid-transaction too, since the foot is the sync's, by the shape's id); none for a shape that is no type and has no types with fields.
  The provider (`RowBook.provide`) tests the cheapest first (no `schema` and no `is`: nil, two added-value lookups, which is every plain note),
  then the book's kinds; answered from the committed index when `reading.isCommitted`, else (a draw, a paste, a duplicate, `/is-a` itself,
  a type and its instance written together) resolved over `reading.shape(inFile:)` with no template and no text measured:
  a type's level is the field book's own (`FieldBook.level(of:)`) while the text is the committed one,
  so a type whose JSON is broken mid-edit gives a pasted instance the rows of its last good JSON, else read from the text once, by (id, text).
- Announcements: `RowBook` is told by `TypeIndex.onChange` and `TypeSync.onSpotChange`.
  A type's change that moves `chainRevision` drops the templates and calls `editor.shapesDidChangeLayout` once for the changed types,
  their instances near and far (`affected(by:)`) and the instances the commit itself added or changed (the index has filed them before it tells),
  so no size laid out against the index of the file before is kept.
  A rename redraws.
  A status or wait changing lays a type's note out again with no commit (`spotChanged`): one with no rows has another spot;
  one with rows only when the failure at their foot came, went or reads otherwise (`feet`, the failure each was last laid out for),
  so a wait or a call announces nothing for it.
  An edit to a note's own record needs none: the core lets its size go.
  A file put in place drops the tables.
- The sync reports for the spot (`onSpotChange`, told once the sync has the change being delivered, `editor.onceHeard`; `isWaiting`, `hasAnswered`:
  [The model](#the-model)); a shape the person makes a type shows the bars at once, with no 3 s wait.
- Drawing (`RowsDrawing.swift`): clipped to the block widened at the left by the tick's room (`tickInset` + `tickWidth`, in the paper's padding): the hairline,
  then the spot (bars, one row of text) or the rows: tick, name, the amber dot after it, and from the right `›`, the chip,
  the label (an inherited row is faint all through).
  Text is Core Text lines kept by (text, style, width cut to) in `FieldLines`, fixed colors since the paper is light in both appearances;
  the chip is Adornments' (`AdornmentLabel.draw(at:in:)`, drawn as in the light appearance), built with `TypeChips.label` so untitled,
  gone and renamed types read as above a note.
  `RowGeometry` is the one place that says where a row's parts are (the name column is the longest name,
  at most the row less the widest of the fields' kinds' words and the gap where none is a pill, there are no relation rows,
  the shape has no values of its own and no formula gives one, since an answer, `1 typed over` and a value no type says the kind of run longer than a kind's
  word (`RowTemplate.valueColumn`: "amount_cents" isn't cut beside "Number", U8, paste 5), else at most `nameShare` (45%) of the rows' width;
  the same on a type's note and on a note that is one, so a name is cut at the same place, a note's typed value cut at its end where it runs past).
  Constants are `TypesStyle`'s.
- **A field a formula fills says the formula** (`Rows/FormulaRows.swift`; the formulas [formulas](formulas.md), the answers below):
  on a type's note the row says `= avg(orders.total)` where its kind would stand: at the right of the name when both fit with `formulaGap` (26) between them,
  else on lines of its own under the name (a `formulaTop` point under the name's row, `formulaLineHeight` 19 a line, `formulaBottom` 2 under),
  from the names' left edge, broken at words (CTTypesetter).
  It is worded for `FormulaNamesKey([type])` (`FormulaIndex.worded`, kept in the template: a rename of a type or a row,
  and a commit that changes a shape the formula names by title, makes it again, `usesNames`, `wordingHolders`); what it reads is in full ink,
  the `=` and what is between at `quietStrength` (.6), words in quotes at `quotedStrength` (.8),
  what is wrong underlined with the wrong value's wave (`slip(ofGiver:_:for:)`, in the words the row says;
  kept by what was asked until a slip lands or what a type resolves to moves: `RowBook.slips`);
  one left half written (`x-canvas-draft`) is shown in the formula's place with its `=` marked.
  `RowGeometry` takes a height for each row from the template when any row says a formula (`span(_:)` the whole row, `rect(_:)` its first line,
  which holds the name and what stands on it) and none else: a template with no formula costs what it did.
  The layouts and the faces are kept by what they were asked (`FormulaRows`, 2,048 each).
  A face's click on the formula is the note's; zoomed out a row is a bar however many lines it takes.
- Clicks (`RowFaces.swift`, one `shapeFaces` Types registers; `RowFace { shape, row, part, at }`): nothing in a type's rows is edited.
  A row whose kind `opensOnType` (`›`) and a fold ask `editor.rowBook?.openCard` for a read-only card (a `FieldCardRequest`: `mode: .kinds`, `isReadOnly`,
  the row's rect, a fold's `folded` rows, `rowRectNow`, which finds the row again by its field or by which fold it is and answers nil once it is gone);
  the book does the asking for every door (`opened`, debug builds, is what it asked), and `FieldCards.open` is the card's: a click or Return on a `›` row,
  on the fold, on a type's note and on a locked note opens the real card, read-only on the last two.
  A click on the value of a `Choice` or `Choices` row pops `RowMenus.options` (the options in the schema's order, every item disabled) under it;
  `Retry` is `typeSync.retry`, or `refuseChanges` (the shake) on a read-only type; `Settings…` is `ModelSettingsView.showSettings()`, locked or not.
  Anywhere else a press is the note's.
  A face is asked on every move over a shape and costs the provider's lookups (a note that is one has the values' faces, [Typing in a row](#typing-in-a-row);
  never for the shape being edited or a skeleton).
  `doubleClick` runs the same for `›` and options, so the second press of a fast pair does not begin an edit, and does nothing for Retry and Settings….
- By keys (keyboard navigation's P1 and P3): the same faces are parts of the shape (Selection's `ShapeParts`, `RowBook.parts(of:)`,
  listed by `registerRowFaces` in the scope of `schema` for a type's note and of `is` for a note that is one):
  a type's note's `›` rows and folds (their whole row), choices (the value) and relation rows, and Retry or Settings… (the words),
  each titled by its row's name (`FieldWords.retry`, `.settings`), its press the click's `perform`; and a read-only note that is one, where Return can't edit:
  its rows with more in them, its JSON rows and folds (the card, to be read), its relation rows' pills (the note) and `›` (the card).
  An editable note lists none: Return edits it and Tab walks its rows.
  None while it is edited or a skeleton. ⌥Tab walks them in the rows' order (Selection reads a row of parts as those within half the shortest one's height);
  Escape out of the card lands on the part, then on the note.
  Retry is also a command, `retryTypeSync` (`registerRetryCommand`: enabled while a selected type's last read failed with `.retry` and it can change;
  in the selection's menu, so the Shape menu), as the row's words and the panel's button run it.
  TypesTests' `typePartsTests` and CompositionTests' `typesKeysShippedTests` hold them.
- While the words are edited (`RowsView`, `Sources/Types/Rows/RowsView.swift`): the note's editing view covers the paper,
  so a press over the rows would put the caret at the end of the words.
  A kind's editing view lays a `RowsView` over its rows (`RowBook.makeRowsView(for:host:)`, a `RowsHost` of the editing frame's origin, `end`, `keepInView`,
  `focusWords`; StickyNotes' `NoteEditor` adds it above its text view).
  It draws nothing but the focus outline (the render under it draws the rows), shows the arrow,
  does what a click on the canvas does for the part under the press, and nothing elsewhere in the rows: a press there moves no caret.
  On a note that is one it is the rows editor ([Typing in a row](#typing-in-a-row)).
  The book keeps one weak (the session's) and calls `reposition()` after each commit and each layout change it announces;
  the note's editor does after a size change and a keystroke.
- Zoomed out (`fillTypeRowBars`, `showsTypeRowBars`, `RowBook.bars`): a kind's skeleton asks `context.showsTypeRowBars` (zoom at least `skeletonRowsZoom`, 14%,
  where a row is three pixels tall) before it works out where its rows are, then fills one bar a row (`skeletonRowBarHeight` 8,
  as wide as the name's columns by `SkeletonText.columns`, `FieldRowTemplate.barWidth`, never the measured width: no skeleton shows a letter,
  and SkeletonsShippedTests holds two boards that differ only in letters to one picture), a fold as three dots, the reading state as its three bars,
  `No fields` and a reason as one bar (`spotBarShares[0]` of the block; a reason at the foot of a type's rows is that bar under theirs),
  through `fillSkeletonText`.
  The cover title of a titled note is drawn by Titles over the bars, as it is over any skeleton.

## Rows on a note that is one

The same rows, with the note's values at the right (`RowShown.swift`, `RowsValuesDrawing.swift`): the name muted at the left,
the value left-aligned in the column after it (`›` follows a summary), as the gallery draws them.

- `RowBook.rows(of:)` for a note that is one pairs its template with its `fieldValues` (`ShownRows`, kept by shape, 2,048 at most then the lot is let go;
  rects from the block's top-left so a drag lets go of nothing and `rows(of:)` after it adds the block's origin; let go of for the shapes a commit added,
  removed or changed other than by moving, and those of `changes.elsewhere`, whole with the templates, and when the width,
  the lead or the rename count it was built for moved; `rowsShown` counts the builds).
  Each row's `content`, by the field's kind: a plain value `.text` (as `FieldText.shown`/`FieldSummary` say it, kept to `longestShown` characters;
  the cut to the column is the drawer's), a yes or no `.box` (unticked for none and for `false`), a choice `.choice(label)` (`nil` for none,
  a value no option names as itself), either of two plain kinds `.text`, anything with more in it `.summary` (a list or choices cut to the column with the rest
  counted, `gift, mugs +2`, by measuring; the rest as `FieldSummary.text`), `.empty("add gift note")` for none (no `›` while empty),
  `edited as JSON in the panel` for what no control suits (empty or not), and `.gone(type)` for another type's fields, or a list of them,
  whose type is gone (its dashed chip, the value kept and not checked).
  A default fills nothing.
- Marks are not kept: each draw reads `check(of:)` once a note (`FieldChecks.check`, or `RowBook.checks` in debug builds,
  which tests set to draw marks before and beside the check, with `typing`'s path taken out of its answer as the real one does) and `mark(at:)` once a row (a
  fold: the worst of its folded fields).
  `RowLook.of(content:mark:)` is the whole of what a mark does to a row: `.wrong` is the red ink with a wavy line (1 point, a 4-point wave, 1.25 high,
  under the text), `.needed` on an empty row the same words in amber, `.neededInside` a summary or fold in amber, a box is never needed,
  a gone type is never marked.
  The text inks are the dot's amber and the wrong red darkened until each reads at 4.5 to 1 on a note's yellow and on white (`neededTextInk`, `wrongInk`;
  the dot stays `neededInk`).
  The value of the row `FieldChecks.typing` names for this shape is not drawn (the row's own field draws it).
  A relation row is marked by the note's check of that row (`check.mark(at: row.relation)`,
  [relationships](relationships.md#the-check-on-a-notes-rows-checksrelationchecksswift-fieldchecks)):
  an empty Needed row reads `add layer` in amber, a row that breaks Only one has all its pills red with the wave,
  and on a type's note a row whose end is Needed has the dot after its name (`RelationRowTemplate.isNeeded`,
  which the name column makes room for as a required field's).
- **A field a formula fills shows its answer** (`Rows/RowAnswers.swift`, `ShownRow.Content.worked(Worked)`): where nothing is typed under it,
  the answer the engine has (`editor.formulas?.answers(of:)`, asked once for a shape's build): `= 48.5`, a quiet `=`, `answerGap` (4),
  then the value as a typed one of its field reads (`Worked.of`, in Fields: a day `Mar 3, 2026`, a choice by its option's label,
  a number as the field writes its numbers, a shape as its title); yes or no is the box after the `=`; an answer that is nothing says why,
  quietly (`FormulaAnswer.nothing`: `no orders`, else `–`); trouble has no `=` and says `short`, in the wrong red, or faint where it only waits (`.waits`);
  nothing is drawn until the first answer has come (`.coming`).
  A value typed there shows as typed and is edited as any is.
  The kept rows of a note are let go of when answers land for it (`answersDidLand`, told by `TypeFormulaRowsPlugin`'s service as `onChange` says),
  and no other's; the spots of the select tool are asked again (`shapeSpotsDidChange`), since a value's width is where it stands.
  Nothing here lays a note out again: no answer changes a note's height.
- **Every value stands somewhere** (`formulaPlaces`, registered by `TypeFormulaRowsPlugin` for the kinds that hold `is`, and for `schema` for a type's formulas,
  `.formula`): the words with `placeOutset` (4) to each side, `placeHeight` (19) high in the row, typed values too (what formulas read),
  a relation row's pills left out, an empty row none.
  Where `editor.formulaMark(of:)` gives a mark the value is drawn in its look (`FormulaMarkLook`: a box, and the ink of the words over it) by the render,
  which draws under the editing view, so in the editing view alike.
- **An answer is a still stop** (`RowClass.answer`): Tab, ↑ and ↓ take it in their turn, Return and Space are `formulaLight.press` (whoever lights the board
  says what an answer leads to) and, where that does nothing, open the field over it (a character typed opens it with that character),
  ← and → go to `formulaLight.step(by:)`, and while it has the keyboard `formulaLight.focused` is its `FormulaCell` (its own outline shows only while nothing
  lights it).
  The pointer over it, in the editing view, sets `editor.hoveredSpot` (`RowsView` sees what the canvas can't).
  In a note that can't be edited, and on a type's note, it is a part (⌥Tab): `ShapePart` with the `FormulaCell` as its id,
  whose press is `formulaLight.press` and nothing else, its `adjust` the light's step.
  After an answer that has a formula to say comes the pill that says it (`RowsView`'s `Part.formula`, known from `formulaLight.pillWords(of:)`):
  Tab goes from the answer to it and on to the next row, ⇧Tab and Escape (one level out) go back to the answer,
  Return and Space open the formula over it through `formulaLight.openPill` (the type's, for every shape of it;
  the keyboard comes back to the pill as the field closes, and Tab out of the field goes on), and VoiceOver says `Formula of average order, avg(orders.total)`;
  a loop, whose Return selects its arrow, and an answer with no formula have no such stop.
  In a note that can't be edited the pill is a part right after the answer (`FormulaPillStop`, `follows`: Escape on it goes to the answer).
  VoiceOver says `average order, 48.5, worked out` (a problem's whole message in the value's place),
  and on a type's formula `average order, worked out: avg(orders.total)` with its slip.
- **The numbers of one field are written one way** (`Fields/FieldNumbers.swift`, `editor.fieldNumbers`, registered before the rows):
  once any shape of the type that gives the field (near or far) shows 10,000 or more, or -10,000 or less, under its key, typed or worked out,
  every number of the field has separators (`8,146` beside `28,649`); where none does there are none, so a year stays `2026`.
  It keeps the shapes that show a number of five figures by key, from what a commit changes and what a landing of answers moves,
  and takes a file up in slices (1 ms of thread time each); what is asked is asked of the shapes' types and cached by field,
  and a field that turns one way or the other has its shapes drawn again (`onTurn`: the rows let go of, the arrows' pills made again).
  A commit reads the shapes it changed (`shapesRead`), and where answers are worked out as they are asked for (`answersAtOnce`: a picture) what is typed,
  since an answer asked of every shape as a file is taken in would work them all out inside the commit, and,
  when a field no typed number sets apart is first asked about, the answers of the giver's shapes on the board shown, in the board's order,
  up to 64 of them and stopping at the first of five figures (`holdsByAnswers`), so `lines = 10,430` is not beside `lines = 2,164` in `canvas capture`,
  Quick Look or Copy as Image; within a run of the engine (`FormulaIndex.isRunning`) there are no answers and nothing is kept of what was read then.
  The row, an arrow's pill and Find ask it (Find has the number as its row writes it for its first text and the digits as it is kept for a second,
  so the issue list's row says it once; a worked-out number as the answer says it; the shapes of a field that turned are told to what says values as text,
  `valuesWereWorded`, once every service has the change); the field being typed in shows its digits.
- **An arrow's pill says an answer the same way**: `= 48.5`, or what the trouble says (`RelationshipPill.firstValue`; its card is the form's).
- The outline of the row whose card is open (`FieldCards.openTarget`, a fold by `openFolded`) is drawn while the note is not edited: 1.5 points in the accent,
  round the value as it hugs it (`hug(_:)`, at least `fieldFocusMinimum`).
  A row skips drawing its value only while its own field has the caret (`typing` a path of one step); a caret in a cell of the card it opened is a deeper path,
  and the row's summary stays drawn behind the card.
- Zoomed out a filled row has a second bar, `skeletonValueShare` of the value column (a box's width for a box), never as wide as what it says;
  none for an empty one, red (`skeletonWrong`) for a wrong one; a fold's dots are red when it carries a wrong one.
- **⌘F finds a value** (`FieldFind.swift`, `FieldFindPlugin` after Find and Types; Types depends on Find):
  a shape that shows its values gives Find a text for each, typed or worked out, its types' and its own,
  a note's as its row shows it (a row with more in it every text under it); a hit marks the row's value (the fold for a folded field),
  and off a note the value where it is said: on a frame's tab, along a card's foot, in an arrow's pill.
  `RowBook.reached(by:)` is its `affected`, asked once every service has the commit, so the index has told the book what it reached;
  the rules for it are in [find](find.md).
- **A row's first value in the issue walk's list** (`Engines/IssueRowValues.swift`, `IssueRowValuesPlugin`, id `issue-row-values`,
  a plugin value of its own listed right after `TypeDetailsPlugin`, so a list without Validation leaves it out;
  the report's `IssueRowValues → every shape holding fieldValues`): a flagged shape's row in Validation's list ends in the first thing it holds
  ([validation](validation.md)), the thing the issue is about.
  `registrar.forShapes(holding: FieldValuesProperty.self) { $0.issueRowValue { record, editor in … } }` fills Validation's scoped point:
  a shape gives the first text of `RowBook.findTexts(of:)`, a note's the first field of its row order that holds a value,
  as its row shows it (a date `Mar 3, 2026`, a choice its label), that of one whose kind draws no rows (an arrow, a frame, a subboard:
  `registry.typeRows(of:)` nil) the first of its values in its fields' order, its types' and then its own (a Vote arrow reads `Nay`, a Project frame its owner),
  and a shape with no value, or a type's own note, none, so its row is its name alone.
  A text equal to the shape's title (folded, as `TitleProperty.folded` compares) is skipped for the next field's,
  so a type whose `$title` is its first field does not repeat the name, and so is a text with nothing in it (spaces are a value, but fold to none),
  with a title or without; nothing is left when no other field holds a value.
  The point folds the answer to one line and caps it ([validation](validation.md)).
  Read from the record and the types alone, as Find reads them, so the row of a stop on a board that is not the one shown reads the same;
  asked for the rows the list draws, never the file.
  Validation owns the point and knows no value; Types knows no list.

- **Rows of values a shape has of its own** (`RowSubject.own`, a list of `OwnRow`: a name and what the value is, `OwnShape`):
  a note of no type that holds values, or formulas, shows them in rows as a typed note's read (`FieldBook.ownRows(of:)`; the kind of a row is that of its value,
  or of the answer of its formula), after its types' fields and before its relation rows, so a note's template is made for its types and the names and kinds of
  its own values and is shared by every note that has the same (`ownTemplateCapacity` 512 are kept: past them the templates of own values go,
  so a board with a name for each note keeps a bounded few).
  `RowList` takes the own fields with the types' (`ownValues`, never inherited): past nine rows the first eight show and `+N more` folds the rest,
  as for typed ones.
  A list of the shape's own and the fold open the same card as a type's (`FieldCards.open`, `FieldFormView.resolve`):
  the form keeps each own value as the field it was when the card opened, since nothing but what it holds says what it is,
  and reads what is typed by what it looks like; a group has no card and goes to the panel.
  A note with no values and no types costs the lookups of its properties (`mayShowRows`, which a skeleton asks first) and has no rows.
- **What a row says of what is its own.**
  Typed: the value as its kind reads it.
  A formula of the note's own, on a value of its own or on a field its type gives and fills with no formula,
  says the answer after the quiet `=` (the row is an answer, never typed in).
  A draft is `= ` and its words, the `=` marked as a type's row marks a draft, with what is wrong underlined (`.draft(text, equals:, wrong:)`);
  a value with no name yet is its words alone with `name` in amber, italic and dotted where its name goes, and nothing counts it.
  Where what the shape says itself, typed or a formula of its own, stands over a type's formula the row says it and,
  16 points after it (8 between the boxes of the two), what the formula comes to, struck out in half the ink (`ShownRow.covered`, `FieldBook.covered`):
  cut to what is left of the column, and gone when less than 16 points are, never at the value's cost.
  It stays while the value is typed in, clear of its field.
  A draft stands over nothing: it works nothing out, and the type's answer shows.
- **A type's formula row says how many are typed over it** (`FormulaRowWords.typedOver`): `2 typed over` in 12 points, 60% ink, on the name's line,
  at the row's right when the formula is under the name, else just before the formula; the row's layout counts it (the formula goes under the name when it no
  longer fits with it).
  `RowBook.overs` keeps the shapes that say something over each such field (`FormulaIndex.shapes(over:_:)` once,
  then `shapes(_:over:_:)` for the shapes an answer moved on, as answers land, less the shapes a commit took away, of which nothing lands);
  a count that changes makes the type's template again and lays its note out.
- **Places** (`RowBook.places(of:)`): a value's (typed ones too, a draft's), the name of each value of the shape's own (`.name`),
  the struck-out answer (`.covered`), on a type its formulas and counts (`.formula`, `.overs`),
  and for every shape that holds values the one for the next (`.new`, slot `""`): the 22-high line under the last row,
  centered at `min(rowsBottom + 11, paper.maxY − 9.5)` and no lower than 16 high; with no rows,
  where the first would stand under the words and after the hairline (`FormulaPlace.rule`) while that fits in the paper,
  else at `maxY − 9.5` with no hairline (`RowBook.newLine`).
  Presses on them are Writing's (the light's `open`); a typed value in a row is the rows' own,
  and a press on a struck-out answer or on the name of a value of the shape's own is no face of the rows.
- **The rows view of an edited note** (`RowsView`) is given the stops that are no row (`EditedRows.stops`, a `FormulaStop` each: its cell, its box,
  what VoiceOver calls it).
  A shape with no type that has a value of its own, and is not read-only, has one, the line that adds the next after its last row,
  outlined when it has the keyboard, drawn faint (`add value`) by the view (`RowBook.viewRect(of:)` holds the line wherever it stands).
  A note with no value has no view and no stop ([formulas](formulas.md#writing-in-place)):
  nothing is under its words, and Tab goes on from them to the next note.
  A type with no fields yet has the view over its line alone.
  Where the last of a note's rows goes with the keyboard on it (its only value taken away), the caret goes back to the words (`RowsView.reposition`).
  **A type's** are its formulas, each after how many say something over it, and `add field` (`RowBook.formulaStops(of:subject:in:)`,
  the same list its parts at rest are): Tab from its words goes to the first and walks them, ↑ and ↓ go past the counts, and Return, Space,
  a press and a character open one as on a note (a character on a count does nothing: it is no text).
  Tab walks a value of the shape's own by its name, its value and its struck-out answer, then on to the next row, and last to the adding line,
  and off it past the shape; ⇧Tab is the way back.
  Return, Space or a click on a name, a struck-out answer or the adding line, a click or Return on an answer that the light has nothing to do with,
  and a character typed on a name, an answer or the line, open that cell through the light (`formulaLight.open`: `.name`, `.covered`, `.value` with `typed:`,
  `.new`), and the keyboard comes back to the stop as the field closes (`.kept` and `.escaped`: the same stop, or the line after an addition; `.tabbed`:
  the stop after or before; `.left`: none).
  `=` typed first in a typed row's field hands the row over with `typed: "="` (`RowField.onEquals`). ↑ and ↓ go from value to value,
  and ← and → step what an answer was worked out from only with the keyboard on a value or a formula.
  What the light lights goes by that too (`formulaLight.focused`: no name, struck-out answer or line).
  Where the light opens nothing the keyboard stays where it was.
  A name that is the shape's own no more (a type gives it now) hands the keyboard to the value.
- **The row typed in stays what it is** (`RowBook.typing(_:of:)`, `TypedRow`): a value of the shape's own emptied as it is typed keeps its row and its place
  among the others, with its field, until the keyboard leaves it, and goes then if nothing was typed again (the place comes back with the value:
  `FieldWriter.set(order:)`); one over a type's formula shows no answer under the caret until then.
  What is typed in a value of the shape's own is what it looks like, whatever it was (a number, a day, words).
- **A formula written over a type's row** (`formulaLight.writing`, its `height`): the row has the room the field takes,
  on the name's line while that fits a line and under the name once it doesn't (`FormulaRowWords.writtenIn`), and a field with no formula yet the same;
  the type's note is laid out again as the height changes (`RowBook.writingDidChange`) and as it closes.
  Under any field open over a row, the render draws nothing of what is being written.

## Relation rows

What a relationship type's ends give a note (the model is in [relationships](relationships.md)): shown, and set from the row (typing,
Space or a click lists the notes and Return draws the arrow: `RelationPicker`; a pick in an Only one row replaces what is there;
a pill is deleted from the row).

- **Which notes.**
  A note gets a row for each `RelationshipRow` of `relationships.rows(for: its types, isType:)`: every note of a type at a drawn end (or one that builds on it),
  on every board, and both type notes (a type's own note lists the rows of itself and of the types it builds on, those faint and ticked);
  never a relationship type's own note nor an instance of one.
  The template is a function of the types and the drawn ends, so a note's height is too: `RowsExtent` counts relation rows,
  the committed way through the template and mid-transaction through `relationships.graph(in: reading)` (for a transaction,
  the committed graph with what the run has written put back, so a transaction that writes an end and the notes of its types together sizes the notes with the
  new rows, as the commit then has them).
  The dashed line (`relationRuleHeight`, 8 points, `relationRuleDash`, drawn in fixed ink) shows only between a field or a fold and the first relation row,
  and is no row: `RowGeometry(block:hasLead:template:)` carries its offset to every site that places a row (`rect(_:)`, `row(at:)`, `ruleY`).
  Relation rows never fold and the fold counts fields only.
- **A row's name** is `RelationshipRow.name(in:)` (a typed name as typed; else on a from end or both sides merged the relationship type's title,
  else the one other type's title; on a to end the one other type's title, else the relationship type's title; else `untitled`, lower case:
  car's row of `owner` is `owner`, person's is `car`, and a type related to itself unnamed has one row called by the relationship type).
  A rename of the relationship type reaches rows, checks' words and templates as a rename of an end type does (`usesNames`, `RelationshipChange.rows`);
  the later of two relationship types' rows of one name adds ` · Employment`.
  A template that says a title is made again after a rename (`usesNames`); the template also goes when `relationships.revision` moves (two integer compares an
  ask), with the rows built from it.
- **On a note that is one** (`ShownRow.Content.related([ShownPill], more:)`, `.empty("add layer")` with none;
  `ShownRow.relation` is the row's key and `isFold` what `path == nil` used to mean): the pills of `relationships.relations(of:in:)` sorted by the name each
  shows (case aside, then the arrow's id), as many as fit with room for `+N`, the first always.
  A `ShownPill` is `{ target, via, arrow, state: EndReading, label, text, x, width, isLive, isWrong }`: every state of the far end is a pill,
  solid for `.note` and dashed for the rest (`.notAdmitted` the note's live name, the others the name the pill keeps, else `Deleted`, `Not available`, `Notes`,
  a blank), `isWrong` false until the check's slice.
  `destination` is where a click goes: the note while live, else `via`.
- **`›` and the row's card.**
  A row that holds a relationship ends in `›` after its pills and their `+N` (`RowBook.chevronRect(of:)`, public;
  `pills(of:among:width:)` leaves it `chevronRoom`; the row's `hug` includes it); an empty row has none.
  Return on a focused relation row opens the card of its relationships (`EditedRows.opensCard(_:)`: a row with more in it,
  or a relation row that holds a relationship) and the list when it holds none; Space and a click on the value elsewhere still list the notes the row may name.
  A press on the `›` is `RowFace.Part.chevron`: a read-only note opens the card to be read,
  any other begins the session in the row and `RowsView.begin` asks for the card on the scheduler's next turn (as `.more` does).
  The card is [below](#cards-and-the-form).
- **On a type's note** (`.relationType(direction:chips:more:)`): the name faint with the tick when inherited, and from the right `+N`, up to two chips, `→`,
  `←` or `↔`; `→ any` for an open side.
  Not edited.
- **What nothing announces.**
  `RowBook` observes `RelationshipIndex.onChange` (`relationsChanged`): `shown` is let go of for `notes` and for the entries whose `arrows` meet `arrows` (not
  `values`: the arrows only their own words, values or look changed, whose ends, types and fit are as they were,
  which `RelationshipIndex` names without their end notes, so a keystroke in an arrow's card or a row's card rebuilds no row);
  `layout` lays out `layout ∪ affected(by: layout)` (the end types, their instances near and far; a relationship drawn or deleted names none);
  `everything` lays out the end types before and after with their instances; a redraw for the rest.
  A pill is laid out with the name of the note it stands for, which nothing announces: `pillLabels` (by note) and `holders` (by note,
  the notes whose rows show a pill for it) are filled as rows are built, cleared with `shown` (capacity, a template dropped, a file put in place),
  and `letGo` compares what a commit changed with them, so a rename of a far note remakes exactly the rows that show it and a keystroke below its first line
  remakes none.
  The width of a pill is kept by what it is made of (`pillWidths`: the name it shows, whether it is live, the room the column gives it;
  the style is the relation pills' alone), so a hub's thousand rows measure its pill once and not once a row (an attachment, its font and its text,
  to read one number); it goes only over its capacity (`shownCapacity`).
  Every relation a row sorted is filed, the ones counted in `+N` too (any of their names decides which pills are shown).
  `viaHolders` (by pill, the notes whose rows read a far end through it) is filled and cleared the same way,
  and a commit that changes a pill lets go of those rows, though it changed no arrow.
  A type that comes or goes (`TypeChange.membership`), or a list that is no type's whose instances remain (a type taken away that notes still name),
  moves `RelationshipIndex.revision` (so the rows kept for a list go) and names its instances in `notes` and in `layout`,
  so they are laid out with the rows they have now.
- **Faces.**
  A click on a pill goes to `destination` (a read-only note goes too); on a type's relation row, anywhere in it,
  to the relationship type (`RowFace.Part.relationType`); on the value of an empty relation row begins the session in the row (`RowsView.Focus.relation`,
  which Tab and the arrows walk) and opens its list on the scheduler's next turn ([typing in a row](#typing-in-a-row)).
  A click on the dashed line is no face.
- **Zoomed out** a relation row is a name's bar (`RelationRowTemplate.barWidth`) and nothing else: a skeleton reads no relations,
  and the dashed line has no bar.
  Find does not search a relation row's pills.
- Tests: TypesTests' `relationRowTemplateTests`, `relationRowBookTests`, `relationShownTests`, `relationFaceTests`, `relationWriteTests` (over `RelationScene`:
  slips, bonds and relays; a row's presence writes no property of the note and no step), `rowValueTests`' pill cases;
  CompositionTests' `noteRelationRowsTests` (real notes and arrows, so not StickyNotesTests', which may not import Arrows: the arithmetic, the drawing,
  skeletons, a press on an empty row); the gallery's `relationStates` (`GalleryRelations.swift`); `Budget.relationRowsFrame`, `relationEmptyRowsFrame`,
  `relationSkeletonFrame` ([benchmarks](benchmarks.md)).

## Typing in a row

A note that is one has two places for the caret in its one editing session: the words, and a row.
Types' `RowsView` (`makeRowsView`, which StickyNotes' `NoteEditor` adds over the rows) is the rows editor; Types imports TextEditing for it.

- **A typed value** (text, a number, a date, either of two such kinds) is edited by a `RowField` (`RowField.swift`):
  an `EditingTextView` on TextKit 2 with a container that never wraps, no autocorrect, smart quotes or dashes, replacement or spelling marks,
  no slash commands (`/` is a letter) and, where the value may hold them, mentions ([below](#mentions-in-a-value)),
  laid over the value in a clip view as wide as the text hugs it (`fieldFocusMinimum` to the
  value's column, 4 points out each side) and slid so the caret stays in it (`RowsView.scrollCaret`, from where the field is,
  not from where it was last slid to).
  The view draws the outline (`fieldFocusWidth`, the accent).
  Its text is a text value as it is, a number or a date as the row shows it (`RowsView.text(of:kinds:)`);
  while it has the caret it holds what was typed (`9.50`), and the row shows the stored form (`9.5`) once it leaves.
  A value written from outside (an agent's draw, an undo) while the caret is there is shown in the field (the view remembers what it wrote and compares it to
  the stored value at each commit), and drops the field's own undo.
- **A line break** is never in the field's text: where a value has one (`\n`, `\r\n`, `\r`, `\u{2028}`,
  `\u{2029}`) the field has one space that carries `RowField.lineBreak`, the break it stands for; `RowField.value` puts each back.
  Three rules keep it apart: `typingAttributes` always answers the row's plain attributes (nothing typed beside a stand-in takes the attribute),
  every real break in the storage (only a paste or a drop brings one) is swapped for a stand-in after each change,
  and the field's undo carries attributes (it is plain text, and still does).
  A stand-in is deleted, selected and stepped over as the one space it shows as.
- **Each keystroke is a commit** through the one writer (`RowBook.write`: `FieldWriter.setTyped`, or `set` of `FieldText.value(from:asOneOf:)` for an either),
  so typing in one field is one undo step named for it (`Change Email`), another field another; the writer's run key does it.
  A row's commit ends the words' `Typing` step and the next word starts another (`undo.md`): accepted.
  Nothing is refused, clamped or changed (`FieldText`).
- **The check is told** which field is typed in: a field's becoming first responder sets `editor.fieldChecks?.typing = (shape, path)`; its resigning clears it,
  and only if `typing` still names that shape and path (the panel's boxes set it too, and only whoever sets it clears it),
  so does the view's going out of its window.
  A box, a choice and a summary never set it.
  The render skips the value of the typed row (the field draws it); `RowBook.check(of:)` takes the typed path out of an overridden answer as `FieldChecks.check`
  does of its own, so nothing under the caret is red.
- **Wherever the note is**: the rows editor finds its note in the file (`RowBook.editedRows(of:)`, `rowsRect(of:)`, `rows(of:)`, `extent(ofShape:edited:)`,
  `makeRowsView`: `editor.shape(inFile:)`), so a note typed into through a mirror on another board ([editing](editing.md)) has its rows typed into there,
  the writer writing it on its board.
- **Where a session starts**: `NoteEditor` takes `EditContext.startPoint` into the rows view (`begin(at:clickCount:)`):
  a press on a typed value gives the field the keyboard with the caret at the character pressed (a double-click, the word),
  one on a row with more in it focuses the row and asks for its card on the scheduler's next turn (only if the session is still this one),
  anywhere else (a name, the paper, a box, a choice) the words take it.
  `EditingView.firstResponder` is that responder.
  A click on the canvas that begins it is the faces' (`RowFace`, below).
- **Keys** (the table is in `RowsView.swift`): Tab and ⇧Tab, ↓ and ↑ walk every row, typed or not, folds included (Tab onto a row with more only focuses it);
  off the last row Tab goes on past the note (`RowsHost.tabbedOut`: the note's editor edits the next note, at its words,
  or with no other note comes back round to its own words), ⇧Tab and ↑ from the first go back to the words, ↓ on the last does nothing;
  Tab in the words focuses the first row, and ⇧Tab from the next note's words comes back to the last row (`focusLastRow`,
  the session `NoteHops` begins at its end), so Tab and ⇧Tab undo each other across notes; ↓ from the words' last line (the caret first moves as it always has:
  if it stayed on its line there was no line below) focuses the first row; Return and Escape end editing, ⌘↩ too,
  but Return and Space on a row with more ask for its card (`openCard`, whose `closed` focuses the row again and whose `tabbedOut` goes on);
  Space toggles a focused box and pops a focused choice's menu (`RowMenus.choice`: the options in the schema's order, a check by the stored one, a separator,
  `None` last), and Return pops it too (a box and a gone type's row keep Return as the fast way out: macOS checkboxes toggle on Space only);
  with a pill focused on a relation row (← → between the pills), Return or Space goes to its note, as a click on the pill does (`mentions.follow`),
  where Return with no pill focused opens the row's card; ⇧Return, in a row's field or on a focused row,
  adds a note beside the note and edits it (`RowsHost.addBeside`, which `NoteEditor` builds beside `tabbedOut` and the words' ⇧Return shares).
  Return, Space, Backspace and ⌘↩ act once for a press: `isARepeat` is ignored for them (a held Backspace on a two-pill row focuses the last pill and goes no
  further), where Tab and the arrows repeat.
  The keys are read through `KeyMeaning` (`RowsView.keyDown` as an event, `RowField.doCommand` as a text command),
  the one key table ([keyboard navigation](keyboard-navigation.md)).
  A row that is not typed is focused with the view itself as first responder, outlined (a choice with `▾` after its value),
  and **swallows every key it has no use for**: up the responder chain are the canvas's shortcuts, where Backspace deletes the selection,
  which is the note being edited (`noteRowEditingTests`).
- **VoiceOver** reads the rows: `RowsView` is a group (`Fields`) whose `accessibilityChildren` are one element per row, built when asked from `EditedRows`,
  each kept while its row is as it was made (`rowElements`; the frames made again) so the focused element is one of the children by identity,
  and the focused one made for its row alone (role by `RowClass`: a box a check box with 1 or 0, a choice a pop-up button, a typed row a text field,
  a row with more, a fold and a summary a button, a relation row a group with its pills as button children; label the field's name; value the shown value;
  help `needed` or `wrong` by the row's `RowLook`).
  `accessibilityFocusedUIElement` is the row's field, the focused pill, or the focused row, and `focusRow` and the pill moves post `focusedUIElementChanged`.
  A row's field is a `RowField` with the text field role and the row's name as its label ("price, text field, 12").
  StickyNotesTests' key walk (`KeyWalk`) holds the stops, their names and the keys with no use at a stop.
- **While the note is edited** a press in the rows is the rows': on a typed value it moves the caret there, on a box it toggles it and focuses the row,
  on a choice it focuses the row and pops its menu, on a row with more it focuses the row and asks for its card; on a name, the lead or the paper nothing,
  and the caret stays where it was.
  The pointer is the I-beam over a typed value and the arrow over the rest.
- **If the rows change under a focused row** the focus stays with the row of the same field (a fold by which fold it is);
  if that row is gone or folded the caret goes back to the words.
  A note that becomes read-only ends the session (the core's) and the view goes with it.
- **A click on a value acts at once** (`RowFaces.swift`: `RowFace.Part.value`, `.name`; `valuePart(at:on:)` finds them from the shape's kept rows alone,
  so a hover builds nothing it does not find kept).
  It selects the note alone and then, by the row's `RowClass`: a typed value, a row with more in it and the fold begin the note's session
  (`editor.beginEditing(shape, at: face.at)`, so `NoteEditor` starts it in that row as above); a box writes the other of ticked and not (`RowBook.toggle`);
  a choice pops `RowMenus.choice` below its value; a row that reads `edited as JSON in the panel` asks `openCard` and begins nothing.
  A click on a field's name, or anywhere in a row off its value, only selects the note, also when it is the only one selected (where a click elsewhere on it
  edits its words); its double-click is `editor.open(…, clickCount: 2)`, which edits the words.
  A box and a gone type's chip are value faces only on the thing itself, and a gone type's chip (`.still`) has no value face (a click there is the note's);
  a relation row's value (`.relation`: none yet) begins the note's session in the row and opens its list.
  Their names, like every name, are `.name` faces, so a click on one only selects, also on the only selected note (a plain click on the note would edit its
  words).
  On a read-only note a typed value or a box or a choice shakes it and writes nothing (`beginEditing` and the writer refuse, `refuseChanges` for the menu),
  but a row with more opens its card to be read (`isReadOnly: true`, `closed` and `tabbedOut` nothing) and does not shake: reading is no try.
  `doubleClick` on a value is the click again (two clicks on a box are two writes), so the second press of a fast pair begins no edit by accident.
  The cursor over a value stays the arrow on the canvas; it is the I-beam only once the row is edited.

## Mentions in a value

Text in a value may mention shapes, as a note's words may: a text field's, an item of a list, a member of a group, a pair's value, the text of an either,
and a value of the shape's own.
It is part of the text: no field is of a kind that names a note, and nothing says which shapes a field takes (a relationship does that).
In a number, a date or a choice, and in a pair's name, `@` is a letter.

- **Stored** in the value's own string, in mention text's form, with no migration.
  The property's schema says it (`field-values`' members are `types.field-value`, a definition that holds itself, `contentMediaType` mention text),
  so Draw, Queries and `canvas kinds` know it by the schema ([properties and schemas](properties-and-schemas.md), `TextPlaces`) and name no Types.
  `FieldValues` is `ShapeNaming` (`FieldMentions.swift`): a copy mentions the copies, and each mention is an edge, quoted in Connections with the field's
  name first (`owner: @Ann`, Mentions' `CaptionedMentionText`).
- **Read** as `@` and the name: `JSONValue.plain(label:)`, by the name the mention holds, and `FieldBook.live(_:)`, by the name the shape has now.
  What shows a value says the live name (rows, the card, the panel, summaries, Find, a queries' row, a rule's facts, a prompt's card);
  a check, a title and a formula read the name it holds, as they read the record alone, so a rename works nothing out again.
  Nothing that reads values shows a token, an id or an escape.
  A value left with no name yet is a draft of mention text, and says the names too (`FieldBook.liveWords(ofUnnamed:)`).
- **Written by who was told it plain** (the fill's answer): `keepingMentions(of:label:)` leaves each mention the held value has
  wherever its `@name` still stands, the longest name first, and writes every other `@[` as the characters.
  Of two shapes of one name, a member takes those the same member held, each in turn, so two people called Ann stay two.
- **In a row** the content is `.mentioning(RowMentions)` (`RowMentions.swift`): `MentionFit` lays the text on the row's one line, as many of a list's items as
  fit with the rest counted, and a pill the line is too short for cut with `…`, where string drawing would leave all of it out.
  It drops the space a pick leaves at the end, which a line no wider than its pill has no room for.
  The pills are those of a note's words (the shape's surface), and `registerRowMentions` tells Mentions where they are (`mentionTexts(in:)`),
  so a double-click goes to the shape, hovering lights it, ⌥Tab stops at it and VoiceOver names it, as in the words; a click elsewhere in the value edits it.
  `RowMentionStyle` pins the line's height to the font's: a line of words and a pill is otherwise a point taller where pills are looked for than where they
  are drawn, and the pill is drawn but never found.
  A rename finds the rows that say the shape by `pillLabels` and `holders`, as a relation row's pills do.
  An open card or a list in the panel is made again for it too (`FieldFormView.mentioned`, which `FieldCards` asks at a commit).
- **Typed** in Mentions' own view: `RowField` in a row, `FieldCellEditor` over a cell of a card, a `DetailTextBox` over a `MentionTextView` in the panel,
  and FormulaFaces' `WritingText` in the field laid over a value on a frame's tab, a card's foot or an arrow's pill and on the line that adds one
  ([formulas](formulas.md#writing-in-place)), each with `takesMentions` by the value's kind (`FieldBook.takesMentions(_:)`),
  so there is one `@` picker and one way to make a note of a name nothing has.
  A box whose value changes kind while it is typed in stays the same view (`DetailTextBox`'s `update:` sets `takesMentions`), so it keeps the keyboard.
  The line that adds a value of the shape's own reads `name value`: the first mention begins the value, and so does an `@` where a word starts,
  before anything is picked (`NewValueLine`): a name mentions nothing.
  A tab, a card's foot and a pill say a mention as `@Ann` in words, and a pill only while the value is typed in.
- TypesTests' `fieldMentionsTests` (the reading, the merge, the fit, titles, checks, formulas, the fill) and `fieldFormMentionTests` (a card's cells),
  StickyNotesTests' `noteRowMentionTests` (the row: its pill, its clicks, typing, the picker, a rename, undo),
  FormulaFacesTests' `writingMentionTests` (the field laid over a value, the line that adds one, `/value`), CompositionTests'
  ValueMentionsShippedTests (the command line, a copy) and the gallery's `value-mentions-*` hold it.

## Cards and the form

A row with more in it opens a card, the form it holds is values first, and the panel holds the same form.

- The form a card and the panel hold is values first:
  `FieldSheets.sheet(path:field:kind:values:check:book:types:mode:isReadOnly:presentation:drafts:open:back:branch:locale:)` and `foldSheet(_:…)`
  (`FieldSheet.swift`, pure; the view is `FieldFormView`'s) answer a `FieldSheet`, one level: `layout` (`rows`, `column`, `table(names)`, `pairs`, `checks`),
  `back` (`‹ shipping address`), the type's `chip`, an either's `branches` and the `branch` picked (the one the value fits, the first with none;
  `branch:` picks the other and its control is empty, even when the stored value is another shape: an object stored and Text picked shows nothing,
  not the object as JSON), `lines` and `stops` (reading order: the branch picked as a stop at line -1, then each line's cells that take the keyboard,
  or the line as a whole, column -1, for a check line, a triangle and a row with more that is its line's only cell; words alone, a kind's on a type's note,
  are none).
  A `FieldLine` and a `FieldCell` say their members on them (a line's `isPair`, the list being pairs as drawn,
  is what an either of pairs and text with nothing stored cannot say by its kind).
  A list is dense, so the lines of a list, a table and pairs come from a `FieldDraft` (`slots`: `stored(key:)` for an item or a pair by its key,
  `blank` for the waiting line and a line whose text was deleted, `pair(name:value:taken:)` for half a pair or a name another has),
  which the form keeps for each level by its path: `storedIndex(ofLine:)` is the stored slots before it,
  so a line that is not stored has the path of the item it would be, `reconcile(with:)` follows what something else wrote (a list whose count differs is all
  stored again with one blank waiting; pairs lose a gone key's line and gain a new key's as the last stored line, before the waiting one;
  a half-typed pair stays), pairs show in name order as made and `init(_:waiting:pairs:)` has no blank when read-only (an empty read-only level reads `None`).
  On a type's note (`mode: .kinds`) a level's lines are its members' names and kinds (`typeLabel`), a `›` (`more`) only where `opensOnType`;
  a list of groups or of a type's fields shows its item's members as rows, pairs two rows (`name`, `value`).
  In the panel (`presentation: .panel`) a field is a line with a triangle and its summary; open (`open[path]`,
  else open while a problem is at or under it) the next level is under it a depth down, a member with more has its own triangle,
  a list of groups is a line an item (summary and triangle, opening to its rows) and the `add` line, an either shows the branch its value fits,
  `Other` is the JSON box.
  `FieldSheets.draft(at:kind:values:isReadOnly:drawnAsPairs:)` is the default draft.
  A `note` cell is a stop only while editable; no field makes one yet.
- `FieldFormView` is the form drawn and keyed: AppKit, one `NSView`, so the card hands it to the core directly (nothing the canvas hosts is SwiftUI) and the
  panel's `FieldForm` is a thin face of it.
  It draws a `FieldSheet`: a header that stays put (the line back, the type's chip, an either's branch names, a table's names),
  under it the lines in a scroll view that draws only those in view with string drawing (a wrong cell red and wavy, a needed empty one amber,
  an items summary cut to what fits and ended `+N`, a number set right in a table); it owns the one text editor (`FieldCellEditor`,
  an `EditingTextView` of one line in a clip view of the cell's size, so a long value scrolls sideways under the caret, with every substitution off,
  no spelling and no list; a pasted line break is kept and the cell shows its first line),
  which it moves over the focused text cell and forgets the undo of each time it moves (`undoManager?.removeAllActions()`,
  since the window clears a text's undo only when the keyboard changes hands).
  `focus` is a `FieldStop`: a text cell has the caret (the editor first responder, its text selected), any other stop the form itself, and Tab, ⇧Tab, Return,
  Space, Esc, Up, Down, Left and Right on a stop that is no text, Backspace on an empty line and ⌘↩ are the form's,
  read through `KeyMeaning` (TextEditing's one key table) whether they arrive as the editor's text commands (`textView(_:doCommandBy:)`: `insertTab:`,
  `insertBacktab:`, `insertNewline:`, `cancelOperation:`, `moveUp:`, `moveDown:`, `deleteBackward:`, `deleteToBeginningOfLine:`,
  with ⌘↩ the editor's `onCommit`) or as `keyDown` on a stop that is not text (a test's ⇧Tab is `\u{19}`, what a real one types).
  **Left and Right** on a stop that is no text go to the previous and next stop on the same line and stay at its ends (on the branch names they pick a branch);
  in a text cell they are the caret's.
  **Removing a line by key** (P10, the menu's Remove): Backspace or Delete on a stop of a removable line (`removableLine(at:)`,
  the predicate `contextMenu(for:)` uses: a line of a list, a table or pairs, never rows, the waiting line, or read-only) and ⌘⌫ in a cell of one take it out,
  in one step, the keyboard going to the line before; on a note's line in a row's card they take the relationship out.
  **⌘↩** (`finish()`) is Esc at the top from any depth: every level is left and the card closes (`.escaped`); the panel's form has nothing to finish.
  **Escape's depth**: a level in a card goes back to the stop that opened it, the top closes the card (`.escaped`) and gives the canvas the keyboard,
  with a note's pill list closed first; in the panel Escape is the panel's.
  **The one stated exception to the exact way back** (P4): the stops inside a nested level belong to it,
  so Tab off a level's last stop lands on the stop after the opener and ⇧Tab from there lands on the opener, not on the level's last stop.
  **Return on a live pill** goes to the note (`mentions.follow`; a blank line lists the notes).
  **VoiceOver** (`CardAccessibility.swift`, `FieldFormAccessibility.swift`): the form is a group named "Fields of <the shape's title>" whose children
  (`CardStopElement`s, in Tab's order) are its stops: a role by control (text field, check box for a box and a check line, pop-up button for a choice,
  button for a row with more, a note and `None`, disclosure triangle, radio button for a branch name), the field's words as the label,
  the cell's text as the value, `needed` or `wrong` as help, the frame from `rect(of:)` on the screen, and pressing one is Return;
  `accessibilityFocusedUIElement` is the cell editor while a cell has the caret, else the stop's element; `focus(_:)` names the shared cell editor for the stop,
  on every move, and posts `focusedUIElementChanged` when the stop changed.
  Off the first stop or the last at the top the form asks to close (`onClose(.tabbed(forward:))`; Esc `.escaped`;
  Return on a blank last line `.returned`) and the card's owner does it; inside a level they go back to the stop after (or at) the one it was opened from;
  in the panel they go on to the next or previous key view.
  A row with more opens in the same card (`levels`, a line to go back, Esc goes back, Return on a blank last line goes back),
  a fold's card holds a field's step while a row is open in it (`setCardStep`); `Other` and a read-only try are the panel's tab (`FieldCards.revealInPanel`) and
  `refuseChanges`.
  Every write is the one writer's with the level's step (`.card(key:)` in a card, `.ownRun` in the panel and at the fold's own level):
  each keystroke is a commit; a cell of a line that is not stored writes the whole list with the item put in at the line's stored index,
  never an index of its own, a stored line emptied turns blank and takes its item out, an item emptied by its last cell the same;
  a pair is stored only with both halves and a name no other pair has.
  It follows the file through `FieldCards` (each form tells it of itself and is kept weakly):
  a commit to its shape reloads it once every service has the commit (`documentDidSettle`),
  what the relationships tell once every service has settled (`onceSettled`), and any commit schedules one pass a turn later (`editor.scheduler`) in which a
  form reloads if the book's or the check's revision moved, since a type's change is a commit to the type's record, which names no form's shape;
  the editor keeps its typed text unless its own cell's stored value was written by something else.
  Sizes are the sheet's, kept until it changes (`fittingSize(anchorWidth:room:)`, by `FieldFormStyle`'s sizes, then the lines scroll;
  the row it hangs from sets no width).
  The cell with the caret tells `editor.fieldChecks?.typing` and is not marked while it does.
  A note cell (`FieldFormNotes.swift`) draws Mentions' outlined pill (`MentionTextStyle`, the rows' dark ink: it is white in either appearance;
  a wrong one red with the wave, a gone note's dashed) and is a stop that has the form's keyboard: a click on a live pill goes to the note (`mentions.follow`:
  editing ends, so a card closes; also in a read-only form, which has no stop), a printable key, Space,
  Return or a click off the pill opens the cell's list under it with the one cell editor laid over it holding the query,
  nothing written and the check told nothing until a pick; Return or a click on a line picks and closes it, Tab and ⇧Tab close with nothing stored and move on,
  Escape closes keeping the focus (a second goes back a level or closes the card), Backspace on the empty query closes it.
  `FieldCellEditor` (`picking`, `caretListWindow`) has its own `doCommand`: it asks `NotePicking.perform` before `EditingTextView`'s,
  which would hand Tab to the list.
  A press on the grid closes an open list first.
  VoiceOver's two forms (`FieldFormView`, `DefinitionView`) keep an element for each stop (`stopElements`,
  made again in place by `stopElement(reusing:)`) and give the editor over the stop with the caret in its place among the children,
  so the focused element is always one of them by identity, and it is made for its stop alone.
- **Formulas in a card** (`FormulaSay.swift`, `FieldSheet.swift`, `FieldGridView.swift`, `FieldFormWrites.swift`).
  The sheet is given what formulas say of each root value (`says`, by key, `FieldBook.says(of:fields:)`; a row's card gives each line's from its arrow's):
  a text, yes or no or choice cell with nothing typed in it has the answer in its place (`FieldCell.say`: a quiet `=`, the answer in the value's ink,
  nothing quiet, a trouble short in the wrong red, a yes or no a box that a click types the other over),
  and one typed over a type's formula has what it stood over struck out 8 points after it (a press on it is `useFormula`).
  Under a value that has a formula is a line of its own, no name, its words after a quiet `=` (`FieldCell.Control.formula(FormulaSay.Line)`):
  the shape's own is a text stop typed where it stands (written as it is typed, `writeOwnFormula`, as the panel's is; Return keeps it and goes on,
  and on one that doesn't read stays; emptied, Return takes it away and the keyboard goes to the value's cell, leaving or Escape puts back what there was;
  what is wrong is waved under the part that is wrong, said on a line of its own under the formula (`Control.problem`,
  no stop) and the stop's help for VoiceOver, once the caret is past it or Return is pressed), a type's is quiet and no stop, unless a value is typed over it,
  where it is the stop that Return on goes back to the type's formula by (`Use the formula's, 8`).
  An `=` first in a value's cell begins one (`FormulaCaret.isBegun`: its line is there before it holds a formula, with `formula` faint in it,
  and the keyboard is in it); in a table, whose lines are an arrow each, the formula is typed in the value's own cell,
  which says the answer again once it is left, or the draft.
  The keyboard is in a cell, not at a place (`focusPlace`), so it stays there as lines come and go above it,
  and an own value emptied keeps its line until it is left, as in the panel.
  An open card hears the engine (`FieldCards`), so an answer that lands is said in it.
  And a shape's card ends in the line that adds a value (`Control.newValue`, `add value`, `FieldSheets.foldSheet(adds:)`):
  Return adds what it says (`FieldWriter.addValue(_:to:step:)`, of the line as `NewValueLine.read` reads it,
  [the panel's](#the-panels-fields)) in the card's step and the keyboard stays on the line,
  a name that can't be had is said under it in the wrong red and the text kept.
  An own value resolves as a field of its path (`FieldBook.field(at:of:types:)`), so its row opens the card its kind has.
- `FieldCards.open(_:)` (`FieldCards.swift`) shows the card a row with more in it opens, the core's `CanvasCard` ([editor](editor.md)) about the note with a
  `FieldFormView` in it, hung from the request's `rowRect`: false for a plain field, a path no field names, a fold with nothing in `folded`,
  a shape not on the board shown and, in a type's note, a kind with no `›` there (`opensOnType`); true with no card for `Other`,
  which selects the note and chooses the panel's tab where its JSON is (`revealInPanel`: the Types tab of a note, the Schema tab of a type); and,
  asked for the target that is open, closing it and telling that request's `closed`, true (a click on the row of an open card).
  The card's id is `FieldCardID { shape, target, folded }` (`folded` the first folded field's key,
  so a note's two folds are two cards) and the key of the step its writes join (`.card(key:)`);
  its step is `FieldName.stepName` of the *top-level* field of the path, whatever depth it is at, none for a fold,
  a type's note or a read-only note (`isReadOnly`, `mode: .kinds`, `editor.isReadOnly`).
  The form's `onClose` maps Esc, Return on a blank last line and ⇧Tab off the first stop to the request's `closed()` and Tab off the last to `tabbedOut(true)`,
  always after the card is taken down; a press elsewhere (`.pressedElsewhere`) is told `closed()` too, and no other closing is (editing, the board, an undo,
  the zoom, the row leaving the view, the shape gone, `close()`): the row's editor may be gone then,
  so the card forgets its session (`openTarget` nil) before anything hears.
  The form's `onGone` (the field left its type, or its kind has no card; every level is resolved again from the type, on a type's own card too,
  so a member added shows and one lost goes) closes the card, `onReadOnly` (a commit froze the note) lets the card's step go,
  `onResize` tells the core the card wants another size.
  In the pass a turn after any commit the card is hung from its row again: `request.rowRectNow` (nil closes it) or, with none,
  the offset from the note's frame it opened at; `openTarget`, `openFolded` and `openForm` are the card's state for the row that outlines it,
  a note's two folds, tests and the gallery.
  The line back from inside a fold's card names the fold as its row does (`from Person` or `from 2 types` when the rows are inherited, `+12 more` otherwise).
  A form for a shape a commit changed reloads at once, so what was just typed shows.
  The check moving with no commit (`FieldChecks.typing` set or cleared by a surface that is no form of this shape's) reaches the forms in the same pass
  (`FieldCards.checkDidMove`, told through `FieldChecks.onTypingChange`, which the cards register for as they are made:
  the check is in a part under the form's and names nothing of it), and a form that set it itself already shows it (`showsCurrentCheck`,
  kept current across its own set) and is not taken apart for it.
  A row's view asks the service whether a card of its shape is open (`openTarget`) and not a flag of its own:
  a card goes down in ways that tell the row nothing, and a row that thought one open would never let go of its focus.
- **The pill between notes** (`RelationshipPill.swift`; [arrows](arrows.md), [adornments](adornments.md) **A label's lead**):
  an arrow of a relationship type (a kind that relates, whose `is` names a marked type) carries a pill where a label sits,
  and the line is cut around it as it is around a label.
  `RelationshipPill` is an `Adornment` and a `ClickableAdornment` at `inLabelLead`, one label made by `RelationshipPill.label(of:in:)`:
  the first relationship type of the arrow's `is`, tinted in the type's color (`TypeChips.label(for:in:)`,
  so a type with no title is the gray "Untitled" and the look is the chip's), after its name `noted(_:)` the first value the arrow holds (`firstValue(of:in:)`:
  the arrow's types' fields in the chain's order (`book.fields(types:)`), the first with a value that is not empty, as `FieldSummary` says it,
  whitespace folded, cut to `TypesStyle.pillValueLimit` (24) characters; none filled, none), no field count (the type-level pill keeps that),
  and its narrower faces, widest first, the name alone (when it had a note) and a dot (`AdornmentLabel.mark(.dot)`, tinted, tagged);
  a misfit's is `wrong()` (the red with the wave, the dot red) as the chip was, the check telling Adornments as before.
  The face drawn is the one whose room the arrow's geometry gave it ([arrows](arrows.md)); a name is cut at 240 points (`AdornmentStyle.leadMaxWidth`),
  its note kept.
  A click on it is `TypeChips.opensCard`'s: the arrow's card, hung from the pill (below), else the chip's menu (Go to, Remove).
  `RelationshipOfferPill` is the dashed empty pill at the same place (`mark(.ghost)`, `.after(ChannelPill.self)`):
  on an arrow of a kind that relates with no `is`, bound at both ends to notes (`ArrowRole.notes`), the only selected shape,
  where `RelationshipGraph.fitting` has a taken or an open type (`RelationshipOffers.fitting(_:)`, the service `connectionDrawn` asks the same of);
  a click lists them (`RelationshipMenus.menu(taken:open:for:in:)`, popped up below the pill with the first highlighted), a pick is `setRelationshipType`,
  "Add Type", and Plain arrow leaves it.
  `RelationshipOffers` (a service, Types') knows the only selected shape (`SelectionObservers`, Selection's: `registrar.selectionChanged`,
  told as the selection changes) and tells Adornments for the arrow it left and the one it took (`adornmentsDidChange`,
  which also lays the arrow out again where what the pill says moved its room).
  TypesTests' `chipCountTests` (the name alone with nothing filled, the first value in the chain's order whatever order they were filled in, no number;
  a rename, a field taken away or put before the first filled one and an undo reaching the pill and its room with no commit to the arrow;
  a misfit's red pill and a plain type's chip above), `pillOfferTests` (the dashed pill shown on the only selected plain arrow a type fits and gone on
  deselecting, with another shape, with a type, where none fits and with a free end; the list under it and a pick; Plain arrow),
  ArrowsTests' `arrowPillTests` (the label's frame, the cut, the words after it, slanted, a short line, zoomed out, editing, the bend handle),
  AdornmentsTests' `leadTests`.
- **An arrow's card** (`ArrowCards.swift`, `editor.openRelationshipCard(for:)`): the pill of a relationship type that has fields (the chip of one that is a
  second type on the arrow) opens `FieldCards.open` with `FieldCardRequest.Target.shape` and `FieldFormRoot.shape(fields)`:
  every value of the shape (`FieldCards.cardFields(of:in:)`): those of its relationship types where it has any (`cardTypes`: `book.fields(types:)` over those,
  the chain's order: a plain type beside them holds nothing of the relationship), else of all its types, then its own;
  with none of these there is no card and no line, the lines of a fold with the type's chip for a header when one type brought them all and no line back,
  hung from the pill that leads the arrow's label (`relationshipCardAnchor(of:)`: its frame, in world units,
  widened about its middle to the width an anchor has so the card is as wide as it was, else `editor.adornmentAnchor(of: arrow)`; 4 points under it,
  following it as the notes it joins move: `rowRectNow`).
  The arrow is selected while it is open, opening makes no step, each field is its own step named for it (`Change Role`: the form is a fold's, `isFold`,
  whose depth 0 writes `.ownRun`, so the field's step coalesces its keystrokes and Tab goes on to the next field's), a locked arrow's card is read-only,
  and one is refused among skeletons (a card is) or where the arrow's types have no fields (`false`: the chip's click then pops its menu, as a plain type's,
  a note's and "+N"'s do).
  The card is revalidated as the fold's is (`revalidate`), a shape's with every field the types have now, and closes when none is left or the arrow goes.
  Asked for again while open, `FieldCards.open` closes it; the pill is the rect the card hangs from,
  which the core treats as the card's own ground (`pressIsOnCard`), so a press on the pill of an open card does not close it and its click does,
  as asking again does (a third opens it afresh), where a chip above the label was a press off the card.
  The chip's own menu (Go to, Remove) is not reached by a context-click (the adornment tells no secondary click);
  `Go to` the relationship type is in Is a ▸ in the arrow's menu (`IsAMenu.goTos`, one shape, as every type is in a note's), and Remove is Is a ▸'s unchecking.
  The chip reaches it through `RelationshipHooks.openCard` (IsA's closure, filled in `TypesPlugin.swift`), so IsA names no card.
- **Where the chip sits on a slanted arrow** (a second relationship type's, a plain type's; the pill is in the line,
  centred on the body's middle at every slope): above the arrow's anchor, slid along it clear of the arrow's own body (Adornments' **Slanted open shapes**,
  [adornments](adornments.md)); a level arrow's is where it was, and the arrow's card and the list at an arrow hang from the row,
  the anchor moved along with it (`editor.adornmentAnchor(of:)`).
- **The number on the chip** (a second relationship type on an arrow, one on a note: the first relationship type's pill says a value, above):
  the first of a relationship's values is said on its pill, the rest in its card.
  The chip of a relationship type on an arrow (a kind that relates) says after its name how many fields the type gives the arrow
  (`TypeChips.fieldCount(of:in:)`: `fields(types: [type])`, its own and those of the types it builds on; none for a type with none),
  with Adornments' `counted(_:)` ([adornments](adornments.md)), and a click on it opens the arrow's card, where the values are.
  A plain type's chip beside it and a note's chips have none (a note's fields are its rows), and a misfit's red chip keeps its number.
  The number follows a change to the type with no commit to the arrow (`RowBook.typesChanged` tells the instances, `adornmentsDidChange`).
  Nothing is stored for it.
- **The line through the pill** (`IsA/EndArrows.swift`, `EndArrow`, `EndArrows`, `registerEndArrows`):
  the two arrows at a relationship type read as the halves of one line, `car ——[owner]——> person`,
  and there is no `from` or `to` on either (`EndSideMark` is gone), nor their words (they name the row; the card edits them).
  What Types says of an arrow is the layout input `EndArrow.input` (provided for the kinds that relate, from the relationship index): the type (`hub`),
  the side (`from`: the arrow's end is at the pill; `to`: its start) and, when the type has exactly one end on each side, the `partner`, the other half.
  Arrows lays the half out from it ([arrows](arrows.md)); this is the whole of what Types says, so the shapes the halves read (a far type, the partner,
  the pill) are the geometry's own lookups, which the index of shapes follows (a move of one re-lays the halves that read it, and nothing else).
  The `EndArrows` service (registered after `RowBook`, so after the relationship index) keeps what each end was last told and, on each `RelationshipChange`,
  announces `editor.shapesDidChangeLayout` for the arrows whose answer is another now (an end that came, went, was re-aimed,
  or whose side gained or lost its second end), O(the ends the change names); a name or a rule on an end, a rename of the type and a move tell nothing.
  `editor.straighten(hub)` (Straighten in the menu of a type with one end on each side whose ends run to two different shapes, `straightenable`) is one step,
  "Straighten", that moves the pill so its middle is the middle of the line between the middles of the two shapes it joins;
  and a relationship type made between two types (`newRelationshipType`) is straightened, in the same step, once the types have their new rows,
  when it landed on the line between them.
  Types also tells `canvas measure` of a document which of its edges make such a line (`Engines/RelationshipLines.swift`,
  filling Draw's `DrawLines` from `FieldValuesPlugin`: ends read from their end records by `ArrowRole`, one on each side, two different far shapes),
  so a layout sees the arc ([drawings](drawings.md)).
  TypesTests' `endArrowTests` hold the input, the announcements and Straighten; ArrowsTests' `endLineTests` the drawing;
  CompositionTests' `applyReviewTests` the measure's lines against the arc `apply` draws.
- **A relation row's card** (`FieldCardRequest.Target.relations(RelationshipRowKey)`, `FieldFormRoot.relations(RelationCardRoot)`, `FieldSheets.relationSheet`,
  `FieldFormRelations.swift`): the `table(names)` layout with an `owner` on each line and cell (nil everywhere it exists elsewhere,
  so the panel and every other card are what they were), headed by the one type at the other end (else `note`) and a column for each field of the relationship
  type, under the relationship type's chip with no line back.
  A line for each relationship in the row, sorted as its pills are (`relationships.relations(of:in:)`): the note at the other end as a pill (not re-pointed:
  remove and add; Return or a click goes to it), then a cell for each field, written to that line's arrow (`FieldWriter` reads and writes `inFile`,
  so an arrow on another board is edited in the same step), a locked arrow's cells read; the pill is red with the wave where the arrow is a misfit.
  Last, unless the card is to be read, a blank line whose first cell lists the notes the row may name (`RelationPicker`, made by the request's `makePicker`,
  which the rows fill with `RowBook.makePicker`, so Form names no row) and whose others wait:
  a pick draws the arrow (`editor.relate(note, to:, in:, step: .card(key))`, the same writer as the row's) and the caret goes to the new line's first cell;
  Backspace or Delete on a line's pill, which is a keyboard stop though its note is gone (dashed; Return goes nowhere), takes the line out (`editor.unrelate`,
  the arrow, its values and the pill it empties; a refusal shakes the note).
  Everything done in it while it stays open is the card's one step, named for the row (`Change Layer`, `FieldName.stepName` of a field named for the row):
  cells on several arrows, a pick, a removal; a commit from elsewhere splits it.
  `FieldFormView.owner(of: cell)` is whose values a cell is (its own, else the level's, else the form's shape's): every write, draft and check goes by it,
  a level drilled into from a cell keeps it, and `typing` names the arrow.
  `FieldCards` reloads the form when a commit names the note, a line's arrow or the note at its other end (`owners`, also those in `changes.elsewhere`),
  or when the relationship index names them (`relationsChanged`: a relationship drawn writes nothing to the note),
  and the card closes when the row is gone from the note (`revalidate`).
- `FieldForm(_ context: FieldFormContext)` (`FieldForm.swift`) is the same form in the panel, `presentation: .panel`: a SwiftUI face (`FieldFormHost`,
  an `NSViewRepresentable` over a `FieldFormView(context)`; `updateNSView` hands it the context and reloads it) as tall as what it holds (`contentHeight`;
  the form's `onResize` sets a `@State` height a turn later, since SwiftUI may not be told in the middle of its own update).
  A section places it whole on a line of its own under the field's name, never in a `LabeledContent` control column;
  it draws no name of its own and works from 140 points ([detail panel](detail-panel.md) holds the exception to the panel's own-primitives rule).
  Closed until opened: one line with a triangle and the summary; what is open is the person's,
  kept for the session by shape and path in `FieldCards.panelOpen` (not in the file; a deleted shape's entry goes),
  and while they have not touched a node it opens by itself when a wrong value is at or under it (a needed field left empty is no error:
  it has the amber dot by its name, and opening it would only put an `add` line under it).
  The form says no problem in words (the Fields section's lines under the field do): the cell is red or amber, and a node with a wrong value in it is open.
  Tab off the last stop and ⇧Tab off the first are `window.selectKeyView(following:)` and `(preceding:)` (SwiftUI's hosting gives the next form its keyboard,
  tested), Esc is the panel's (the form answers no `cancelOperation:` there and the editors set no `onExit`),
  a triangle is a stop (Space and Return open and close it).
  A field `Other` is a box of its JSON (`FieldJSON.pretty`: indented, members in key order): monospaced `DetailStyle.textFont`'s size,
  76 tall and growing with its lines to twelve (`TypesStyle.formJSONMinHeight`, `formJSONMaxLines`),
  the one `FieldJSONEditor` (an `EditingTextView`) over the focused box as the cell editor is over a cell and the box drawn as static text when it is not;
  a member that is `Other` has the same box under its own name's row, so a line may be taller than a row (`FormMetrics.offsets`,
  only while a box is in the sheet, so a table of thousands is still a division).
  What is typed stays a draft (`jsonDrafts`, shown even after a reload from elsewhere) until it is done: ⌘↩, or the keyboard leaving,
  which `EditingTextView` does for a view with `onCommit`; JSON that parses (`FieldJSON.reading`:
  a bare number or string too) is stored as one step named for the field, empty clears the field, and JSON that does not is kept in the box, nothing is written,
  and `Not JSON` is said under it until it is typed in again.
  The cell with the caret in the box tells the check, as a cell does; clicking back into a box or cell the keyboard has left (a control beside the form) takes
  the keyboard back (`focus(_:)`).
  A form's field leaving its type, or its kind having no form, makes `reload` stop (`onGone`).

## The panel's Fields

The Types tab's second section (`FieldsPanel.swift`; id `fields`, title `Fields`), registered by `TypeDetailsPlugin` after the Types rows
(`registerFieldsPanel`, right after `registerTypePanel`, which is in a part under the form's).
For a shape that holds no schema and is some or holds a value or a formula of its own (`shownWhile`: `FieldBook.givesFieldsOrValues`, a kept lookup), so a note,
an arrow, a subboard, a frame, a shape that was some and is none now, and a shape of no type with values of its own; a type's own note has none.
`.enabledWhileReadOnly()`, so a locked shape's form can be opened to be read; the plain controls dim themselves.
Several shapes selected: the summary, no Fields.

- `FieldsPanelModel.rows(of:book:)` decides everything with no view: a row for each value the shape has,
  those its types give it in the chain's order and then its own (`book.all(of:)`, [a shape's own values](#a-shapes-own-values); `FieldsPanelRow`:
  `.plain` for `FieldKind.plain` and an either of two plain kinds, `.form` for every other kind, with no fold;
  an own value that a formula fills with a group is words to type over, `FieldKind.typedOver`).
  A value no field names inside a group or an item is stored and not listed.
  The panel asks for the rows with the own value that is typed in (`typing: OwnValueTyping?`), which keeps its place among the others though it is emptied.
  A row is told from the others by the name it was first shown under (`FieldsPanelState.row(of:on:)`),
  so a value that is renamed keeps its boxes and the keyboard.
- The control: text a half-height `DetailTextArea(asTyped: true)` (line breaks kept), a number, a date and an either one line (`TypesStyle.fieldLine`),
  parsed as a row's is (`FieldText.value(from:asOneOf:)`); yes or no a `DetailCheckbox` (a click writes `true` or `false`, no way back to absent);
  a choice a `Picker` of the options by label, a stored value no option holds before a divider, `None` last (clears; written as `Optional<JSONValue>.none`,
  a bare `nil` there is `.null`); a `FieldForm` (`presentation: .panel`) under the name, full width, for the rest.
  A read-only shape is handed `isReadOnly: true`.
- Typing: each keystroke is a write (the writer's run for the field: one step, `Change Price`).
  The box holds its draft while it has the caret and takes the stored form only when the value changed from outside (undo, an agent),
  on Return and when the keyboard leaves; nothing is refused, clamped or changed.
  The first keystroke tells `FieldChecks.typing` (this panel has no focus event), and only the box that set it clears it (Return, the keyboard leaving,
  the box going away).
  An undo in the same turn as the keyboard leaving can beat SwiftUI's redraw and leave the box showing its draft; it takes the stored form at the next change.
- **Formulas** (`FieldsPanelFormulas.swift`; what a value says of them is `FormulaSay`, `FieldBook.say(of:field:)`, pure over the engine's answers).
  A value a formula fills where nothing is typed has the answer standing in its box after a quiet `=` (`FormulaSay.standing`, the box's `standing:`,
  [detail panel](detail-panel.md): nothing quiet, a trouble short and red; a choice's answer is the menu's empty choice and a yes or no's the box's state,
  each after its `=`), and the formula under it: a type's said quietly (`FormulaCaption`: `FormulaPiece`s, what it reads in full ink, what is wrong underlined;
  the type's to change, in its Schema tab or on its note), a shape's own in a box (`FormulaBox` over `FieldsTextView`,
  as tall as its text at its width up to two lines, `FittedBox`), with what is wrong in words on an error line under the row (the answer's trouble where there
  is no slip).
  The value's control is the same view whatever its formula does, so an answer landing, a formula coming or going and a value struck out beside it leave the
  text typed in it, the caret and the keyboard as they are.
  - **Typing over**: the usual write (`Change Doubled`).
    What a typed value stands over is struck out after it, cut, then left out, before the value is (`coveredRoom`),
    a button that goes back to it (`useFormula(ofTypeFor:on:)`, `Use Formula`).
  - **A formula typed**: a text that starts with `=`, typed or pasted, begins one of the shape's own (`FieldTextBox.begin`, `FieldsPanelState.begun`):
    its box comes under the value's and takes the keyboard (`takesKeyboard:`), with what came after the `=` in it, or the formula the value has.
    What a text typed there writes is `Fields/FormulaEntry.swift`'s, the panel's and the cards':
    `FieldWriter.writeOwnFormula(_:ofValue:on:isDone:before:step:)` keeps one that reads, bound, in the typed value's place,
    and one that doesn't as a draft beside the one before; the words of the formula that is kept are that formula and write nothing,
    and changed ones go on meaning the shapes it named.
    Emptied, it puts back `before`, what the value held when typing began, so a formula emptied and left leaves everything as it was;
    only Return (`isDone`) takes a formula away, and gives the keyboard back to the value's box.
    What is wrong is underlined and said once the caret is past it or Return is pressed (`FormulaSay.Line.said(whileTypedAt:)`),
    never while it is being written.
    A value and its formula are a step each, `Change Doubled` and `Change Formula`.
  - **Answers land** with no commit to the shape, so `FieldsList` reads `FieldsPanelState.observe(_:)` (a service of `registerFieldsPanel` that listens to the
    engine's `onChange` when first asked and tells of the one shape asked about).
    The state also holds what the person is in the middle of, which no document does, one of each since one box has the keyboard:
    the own value typed in (`typing`, which also keeps the section shown, `holds`), the formula being begun (`begun`) and the value the keyboard goes back to.
- A shape's own values are rows like these, not dimmed, with a minus after each that takes the value and its formula out (`Remove Nickname`, one step, `put`).
  Its name is a button (`OwnValueName`): pressed it is typed over, and Return, or leaving it, gives the value the name (`FieldWriter.renameValue`,
  `Rename Value`) where it can have it, else the row says why not; Escape leaves it the name it had.
  One with no name yet says `name` in amber there, is its words and no box, and the name typed makes it a value (`FieldWriter.nameValue`, `Add Total`:
  a number or a day by its looks, else a formula); a shape has one at most.
  Typed in, an own value is read by its looks and stays as it is typed; emptied, its row stays until the keyboard leaves it,
  and a value typed there again stands where it stood (`Fields/OwnValueTyping.swift`).
  The last row is the one that adds a value (`NewValueRow`, a box with `add value`; none on a shape that can't change): a line typed as it will read,
  `cost 1480`, `owner: Dana`, `due Nov 3`, `cost = 3 * 140` (`NewValueLine.read`: the name ends at an `=`, a `:` or a space before a number, an `@`,
  a currency sign or a day; a name alone waits for its value; a value or a formula alone is kept as a draft under no name), added by Return,
  or by the keyboard leaving, as one step (`FieldWriter.addValue(_:to:step:)`, of the line as `NewValueLine.read` reads it),
  or refused with why under it (`FieldBook.problem(withName:on:)`) and the text kept.
- Problems: under a field, once, a `DetailStatusLine` for each wrong problem at its own path (`check.problems(at:)`, an error), with the place in the message;
  a needed field left empty is no error and is said nowhere in words: it has the amber dot by its name, as a type's row has (`FieldNameLabel`,
  the dot a `FieldNeededDot` view of its own so a test can find it; `FieldsPanelModel.isNeeded`: the worst mark at the field or under it is needed,
  so a field with a wrong value inside is red there and has no dot).
  A problem deeper, in a group or an item, is said at its own row by the form (the lines above it carry the mark too, as a row above a wrong cell does),
  not here.
  A rule across fields has no field here; it is said in the Issues tab.
- `FieldsList` reads `FieldsPanelState.observe(_:)` and `TypeIndex.observeChanges()` (public:
  an observed count `tell` bumps for each commit that changed a type; LanguageRules' Rules tab reads it for the rules a type inherits),
  so a field added to a selected instance's type shows without a commit to the instance; a form must read it too.
  It reads `editor.isReadOnly` in its body as `TypesRow` does, so it runs again on every commit while its shape is selected, O(fields);
  the panel itself draws again for its shape's commits only (`panelsDrawn`).
- Where the shape's fill is, at the foot of the fields (`FillLine`, observing `FieldFill.status(of:)`, so it comes and goes with no commit):
  `Filling fields…` with a spinner (`TypesStyle.filling`), or the failure in the warning's tone with Retry, or Open Settings… for a key,
  or nothing for Claude declining; nothing while there's nothing to say.
  Here and not by the box that turns filling off, which is folded away ([below](#the-box-that-says-whether-a-shape-fills)),
  so folding it hides nothing that happens.

## The box that says whether a shape fills

`AutofillPanel.swift` (IsA, `registerAutofillPanel`, registered by `TypeDetailsPlugin` after the Fields):
one `DetailCheckbox` in a section called `Advanced` (`TypePanelText.advanced`), collapsed until the person opens it (the panel's `collapsedUntilOpened()`,
[detail panel](detail-panel.md); once opened it stays as they leave it for the window's session, for every shape it reaches), at the foot of two tabs.
The owner, of the box when it sat open under the Fields: "this is not burried enough".

- A shape of a type's Types tab (`forShapes(holding: AutofillProperty.self)`, id `autofill`),
  shown while it is no type and its types give it fields (`shownWhile`: the book's kept lookup), after its Fields:
  `Fill fields from words` (`TypePanelText.fillFromWords`).
  A type's own note has none.
- A type's Schema tab (`forShapes(holding: TypeSchemaProperty.self)`, id `type-autofill`), after its JSON,
  shown while the shape holds a schema and its kind holds a say (`FieldFill.holdsAutofill`): what its shapes do unless they say otherwise,
  so its box says `Notes fill fields from words` (`notesFillFromWords`: the type itself fills nothing); a click writes its `$autofill` (the rule above).
  A section of its own: opening a note's Advanced leaves a type's folded.
- `AutofillBox` shows what holds (`TypeIndex.autofills`) and a click says the other (`FieldFill.setAutofill`);
  it draws again when a type says otherwise with no commit to the shape (`observeAutofills`).
  A read-only shape's box is off (the section is not `enabledWhileReadOnly`).
  AutofillTests' `autofillPanelTests` hold the sections, the fold (collapsed for every note and for a type until opened) and the box (a press on it
  is its own say; the writer is held by `autofillStepTests`), and the fill's line at the foot of the Fields while Advanced stays folded.

## The one writer

`editor.fieldWriter` (`FieldWriter`, `FieldWriter.swift`) is the only thing that changes a shape's `fieldValues`: a row, the card,
the fold and the panel all go through it, so a field is changed one way and its step is named one way.
Called from key and mouse handlers, never inside a transaction or while an undo is applied (`transact` refuses both).

- Its door.
  `set(_:at:of:step:)` (`setTyped` is `set(FieldText.value(from:as:), …)`, `remove(at:)` is `set(nil, …)`),
  `rename(_:to:under:of:)` (a pair's value moves to its new key in one commit; false for an absent, empty, same or taken name and for the root).
  All four end in one `apply`: a path that starts with no key (the root included), a shape on no board of the file and a kind that is not `typeable()` are
  false; a shape that can't change (`isReadOnly(inFile:)`, on any board) is `editor.refuseChanges(to:)` (services hear it, Selection shakes it) and false,
  before any transaction, so no empty step; else one `transact` with one `update(inFile:)` of the record.
  The writer reads and writes whichever board the shape is on (`values(of:)` is `shape(inFile:)`'s),
  so a far arrow's values are written in the same step as the card that edits them (a row's card).
  A write that changes nothing is true, and `Transaction.update` keeps a record only if it differs, so there is no commit, no step,
  and what there was to redo stays.
  `editor` is internal: the panel builds a `FieldFormContext` from it.
- Its steps.
  `.ownRun` is named `FieldName.stepName` of the field the key names on the shape's types (`Change Shipping Address`;
  a key no field names by the same word split, `Change Nickname`) and coalesces by `FieldRunKey { shape, field }` of the top-level field: typing in one field,
  however many commits and at whatever depth under it, is one step; another field, `UndoHistory.seal()` (the host seals on every mouse-down and move of the
  keyboard) or a commit from elsewhere ends the run.
  `.card(key:)` is nameless and joined by the card's key.
- The title is set in the same `update` (`titling`, last): see [A title from typed fields](#a-title-from-typed-fields).
  Nothing else belongs in it.

## A shape's own values

Any shape that holds values may have some no type of it names: a note of no type has only those (`cost 1480`),
and one whose type is taken away keeps what was typed on it.
A formula can fill one on that shape alone ([formulas](formulas.md), the added property `formulas`, which every kind that holds `fieldValues` holds:
`TypeFormulasPlugin`).

- **Read as fields** (`Fields/OwnValues.swift`): `fieldBook.own(of:)` is each of them as a `Resolved.Field` (`isOwn`),
  its kind that of the value it shows (`OwnValues.schema(of:)`), and `all(of:)` is the types' fields and then these,
  so whatever shows a shape's fields shows them all.
  `fields(of:)` is the types' alone.
  A type's own note has none.
  A draft with no name yet is the slot `""`, and comes last.
- **Their order** is the added property `fieldOrder` (an object's members have none; unlisted, so no script reads or writes it),
  written by the writer as one comes, goes or is renamed by hand; names it leaves out come after it, by name.
  A name a type gives is passed over where it stands, so a type taken away (`removeTypeLink`) puts its value back there.
- **Written** through the one writer (`Fields/OwnValueWriting.swift`), each call one `update` of each shape it names, in one step:
  `put(_:as:)` makes what shapes hold under a name exactly a `HeldValue` (what is typed, which shows, and a formula, which waits under it), `setFormula`,
  `useFormula(ofTypeFor:on:)` (goes back to the type's), `addValue(_:named:to:)`, `nameValue(_:of:)` (the one with no name),
  and `renameValue(_:to:of:)` or `(_:to:onAll:)`, which respell every formula of the file that reads the value (`FormulaText.renamed(.value)`,
  `FormulaIndex.renamingOwn`).
  A formula a person typed is bound here (`bound(_:on:)`).
  `FieldBook.problem(withName:on:besides:)` says why a value can't be called something.
- **What they are called** elsewhere: `editor.ownNames` (`OwnNames`) keeps which shapes go by each name,
  read in slices as a file opens and by each commit's shapes after, for a rename offered on the others and for the likely name of the next value (the one the
  shapes that point at it use most, else the one last given).
- **Said in a line** (`Fields/SaidValues.swift`): `fieldBook.said(of:)` is what each value says,
  with what its type's formula comes to under one that stands over it (`covered`), and `SaidValue.inALine` the order a line says them in: worked out,
  half written and typed over first, what has nothing in it left out; `isOwn` says the shape has it of its own.
  A frame's tab, a card's foot and an arrow's pill say them: [values where a note's rows are not](#values-where-a-notes-rows-are-not).
- **Made a type, and not one** (`IsA/OwnFields.swift`, in `makeTypes` and `removeTypes`, one step each):
  a shape made a type has each value of its own as a field of the type, after the fields its schema has, in their order, of the kind each is (text, a number,
  a date, yes or no, else as the value reads), a formula or a draft of its own in the field (`TypeFormulaBook.text`, its names in `$formulas`);
  a name the schema has a field for already keeps it.
  Words that are a schema with such fields added are in step with neither: the schema is ahead and the words are written from it (`TypeWordsSchema.isAdded`,
  in `TypeSync`); plain words are left as they are and ask nothing.
  A shape made a relationship type has its values as fields the same way.
  The record keeps what it held, hidden while it is a type.
  Taking the type away turns the fields it defined back: a formula or draft a field says becomes the shape's own, a field with none takes the shape's away,
  and the order of the fields is the shape's `fieldOrder`; a field with neither a value nor a formula holds nothing of the shape's.
  A note with no title and no words and of no type is called by its values with their names, in their order, each as its row says it (`cost 1480 · nights 3`,
  `leaves on Nov 3, 2026`, a ticked box by its name alone: `FieldValues.name(of:)`, which reads the record and so says no answer of a formula),
  and so is its row in the table of contents; one of a type, as before, by its values alone.
- TypesTests' `ownValueTests` and `ownRowTests` (the rows, the templates shared and bounded, a formula, a draft and a value with no name,
  what is struck out and counted, the places, Make Type and Remove Type, the name) hold them; `fieldTextTests` what a typed text is read as (`$1,480`, `8%`,
  a day).

## Values where a note's rows are not

A frame, a subboard and an arrow say their values (`fieldBook.said(of:)`, `SaidValue.inALine`: what is worked out first, then what is typed;
[a shape's own values](#a-shapes-own-values)) in a line, where a note says them in rows: `TypeFormulaElsewherePlugin` (id `type-elsewhere`, `Elsewhere.swift`,
a plugin value of its own after the rows' and the engine's, so a list without Titles, Adornments or Formulas leaves it out).
It knows no kind: each kind opts into a place that says values (`titleTab` and a follower, `valuesFoot()`, an arrow that relates) and Types goes by that.
A value is one part of its shape, its id the `FormulaCell`.

- **The words** (`IsA/ElsewhereWords.swift`, beside the pills that say them; one value as an `AdornmentPart`): its name quiet (a place of its own,
  `FormulaCell(_, _, .name)`, only where the shape has it of its own: a name a type gives is changed at the type; with none yet, an amber `name`), 5 points,
  a faint `=` where a formula worked it out, 3 points, the value in full (a number as its field writes its numbers, yes and no as words, nothing as `–`,
  a slip in a few words in red, or quiet where it only waits, a formula left half written quiet after its `=`),
  and where the shape says something of its own over its type's formula, that answer struck out 8 points after it (`.covered`).
  A name and a value are each cut at `pillValueLimit` characters.
  Spoken whole, as `points, 24, worked out` (a slip says its message; one typed over, `x, 50, typed over 24`).
- **A frame's tab** says them after its title (`titleTabFollowers`, [titles](titles.md); 10 points before each, 11-point type as the tab has),
  the part for the others `+1 ›` (`MoreValues`), which opens the panel's values (`FieldCards.revealInPanel`: the shape selected, its Types tab);
  how many show and how the tab is as long as them is Adornments' ([adornments](../plugin-system.md#parts-of-a-label)), so a title that is cut,
  and a tab turned down the frame's left edge, has none after it and no `+n ›`: the panel has them.
  Its words are made again when a commit names the shape, when answers land for it or the numbers of a field turn (`ElsewhereValues`,
  which listens for them and tells Adornments of those shapes alone), and when a type changes (RowBook does for the instances of a type).
- **An arrow's pill** (`ValuesPill`, an adornment at a label's lead, after a relationship's pill and before its channel's and the dashed offer of a type that
  fits, the first contribution that shows something taking the lead): where no relationship type gives the arrow a pill,
  its first value in a pill of its own (gray, the canvas's ink; `AdornmentLabel.saying`), and `+n ›` for the others; on a line too short for it,
  a dot that stands for them all (`standing(for:spoken:)`) and opens the panel's values.
  On a titled channel (the engineering kit's `writes`) they follow the channel's word on its own pill (`ChannelPill.label(of:in:)`, "writes qty 3"),
  the word alone where the line is too short for both, and a line drawn for several (`writes · 9`) says none,
  a value being one connection's (CompositionTests' `formulasBesideKitTests`).
  It is no button, so a press off a value is the arrow's.
  A relationship's pill keeps its look (`owner · 2021`), the first value with something in it, its types' fields before its own,
  a part (`noted(_:part:spoken:)`, the id `FormulaCell(arrow, key)`), pressed before the pill that is a button.
- **A card's foot** (`ValuesFoot.swift`): a kind that draws a card says so (`shape.valuesFoot(edge:in:)`, the `ValuesFeet` point,
  `edge` the width of the card's border, which the foot is inside, and the closure, where a kind gives one, the card a shape has now, nil for one with no
  room for a foot, whose values then have no parts and no places; without it, the frame the shape is laid out at) and draws the foot where it draws its picture:
  `context.valuesFoot(of:in:)` is the foot laid out (nil where none is to say, or the kind has none), `.above(_:)` what it leaves of the card,
  where the small picture is fitted, and `.draw(in:)` draws it: `ValuesFootStyle.height` (30) tall, 12 in from the edge, 13-point type, 14 between values,
  6 and 5 points between a name, `=` and value, in world units, in the canvas's label color, a lit value in its look for the appearance.
  It is the line of parts a label has (`AdornmentPartsLine`) in type of its own.
  What a card says is kept by shape (`ElsewhereValues.foot(of:kind:in:record:)`), its words set once and laid out once for a width, until a commit names it,
  another board or file is shown or an answer moves.
  Nothing of it zoomed out (a skeleton draws none), and no look under the pointer, as on a note's rows.
- **Where each stands** (`formulaPlaces`, [formulas](formulas.md#showing-one)): a place for each value (the box round its `=` and value), a name of its own,
  what is struck out, and one `.new` with slot `""` for where the next value goes: after a tab's end,
  or where a tab would begin on a frame with no room for one; at an arrow's pill, else the middle of its line; after the last value of a foot.
  `wordsSize` is 11 times the zoom's unit for a tab (it keeps its size on screen), 11 in a pill (it follows the zoom as its words do), 13 on a foot,
  and `wordsInset` the room a word has to each side there (3 in a tab and a pill, 4 on a foot).
  None zoomed out.
  A note's are the rows'.
- **Lit** by the mark each has (`registrar.adornmentPartLooks`, `FormulaMarkLook(mark, onDark:)` for the ground it is on: a label's, a card's),
  with no commit and no label made again.
  A tab's values are lit whether or not its frame is selected: its tab comes before the side it lies along ([selection](selection.md)).
- **Pressed**: a part of a tab or a pill is a face (`shapeFaces(atPart:click:)`, [selection](selection.md)): the press is the shape's (its group's first,
  then its own), a drag moves the shape, or an arrow's label along its line; released it opens the value (`formulaLight.open(FormulaOpening(cell))`, Writing's,
  which refuses a locked shape; `+n ›` the panel).
  A value of a foot is on the shape itself, so Writing's presses are asked as they are for a row; its `+n ›` is a face of Types'.
  **By the keys** each is a part (⌥Tab, `shapeParts`): named as above, Return opens it (a loop's pill pressed first, `formulaLight.press()`),
  Tab out of its field goes on to the next part (`closed: .tabbed`), ← and → go over the names its formula reads (`step(by:)`), `+n ›` opens the panel.
  The handles of a frame lie level with its tab, so ⌥Tab, which goes by where parts are, takes its values and the top side's handles in turn, left to right.
- **In a picture** (Quick Look, `canvas capture`, Copy as Image) a frame, a card and an arrow say them as on the canvas:
  its editor has the same plugins and works the answers out as the file is put in place.
  A subboard's small picture and the minimap have none: they draw the shapes as silhouettes.
- TypesTests' `elsewhereTabTests`, `elsewherePressTests`, `elsewherePillTests`, `elsewhereRelationshipTests` and `elsewhereFootTests` (over `Pen`,
  a box whose title is a tab, and `Ledger`, a card with a foot, and the bonds: the words and their inks and ids, what is worked out,
  typed over and half written, `+n ›` and the panel, the places and their sizes at three zooms, the lit box's pixels,
  a press that opens and a drag that doesn't, the key walk, the pill, the foot, what is made again when one value lands among 1,000 frames),
  `chipCountTests` (a relationship's value a part); CompositionTests' `elsewhereShippedTests`, on the shipped list in a window (each button and key held,
  the hand, a group, a locked frame, resting and leaving, a walk with real keys, arrows straight, curved, short and looped, a picture of the board).
  The gallery (`GalleryElsewhere.swift`, `Elsewhere-…`): a frame's tab, lit, read, folded, crowded, drafts and zoomed out; a subboard's card, typed,
  lit and narrow; an arrow's pill, with more, lit and on lines of every shape.

## The one writer of field definitions

`editor.fieldDefiner` (`FieldDefiner`, `Fields/FieldDefiner.swift`) is the only thing that edits the fields a type defines (its root `properties`,
and `required` in step): a field's name, its kind and a choice's options.
Nothing else writes a field definition by hand; the model writes a schema from the type's words, and the Schema tab is typed JSON.
The relationship type's card is its face; any type's could be.
Shaped like `FieldWriter`: called from key and mouse handlers, never inside a transaction or while an undo is applied.
A formula is typed through it too (`writeFormula(_:ofField:in:isDone:joining:)`, public, as `writeOwnFormula` is a shape's: bound for the type as it is kept,
a draft beside the one before where it doesn't read).
The relationship type's card shows a field's formula on a line of its own under the field's (`DefinitionLine.formula`, the stop `.fieldFormula(key)`,
`= ` before its words, a draft quiet, what is wrong waved and said on a line under it) and lists `Formula` last among what a field can be
(`DefinitionChoice.all`: the five kinds and a formula): picking it puts the keyboard in the line,
which is there from then and written when the caret leaves it (a step, `Change Formula`; Return on one that doesn't read stays in it,
in an emptied one takes it away).
A Text field's first formula gives it the kind the formula most likely comes to, in the one step (with a card, the card's, joined;
a group of its own where there is none, since a group would close the step the card holds).
Any other type's fields are defined in its Schema tab (a formula is `x-canvas-formula` there) and on its note's rows.

- The edits are pure, in `SchemaFields` and `DefinedKind` (`Fields/FieldDefinitions.swift`; no editor): a schema as `SchemaValue` in,
  the schema after out (itself when nothing would change, nil when it can't be done).
  The five kinds are `DefinedKind` (`text`, `number`, `date`, `yesNo`, `choice`; `label` is `Text`, `Number`, `Date`, `Yes or no`, `Choice`,
  the words `FieldKind.typeLabel` uses) and each is written as the schema `FieldKindReader` reads back as it: `{"type": "string"}`, `{"type": "number"}`,
  `{"type": "string", "format": "date"}`, `{"type": "boolean"}`, `{"type": "string", "enum": [...]}`.
  A choice starts with an empty `enum`, which `FieldKindReader` reads as `Other` until the first option is added (`DefinedKind(reading:)` still says Choice).
  `DefinedField` (`key`, `name`, `kind`, `options`, `isRequired`) is a field as the card lists it; `definer.fields(of:)` reads them.
- The door: `addField(named:kind:to:)` (answers the key), `renameField(_:to:in:)`, `changeKind(of:to:in:)`, `removeField(_:from:)`, `addOption(_:to:in:)`,
  `renameOption(at:to:of:in:)`, `removeOption(at:of:in:)` (an option is named by its place among the field's options in the order written;
  a `null` in the `enum` is no option).
  Each is one `transact`, named `Add Field`, `Rename Field`, `Change Kind`, `Remove Field`, `Add Option`, `Rename Option`,
  `Remove Option` (`FieldDefiner.Step`), and false (nil for the add) when nothing was written: a shape that holds no schema; a schema that isn't a JSON object,
  or `properties` that isn't one (no shake: a no); an empty name or option; a field that isn't there; an edit that changes nothing (the same kind,
  name or option), which makes no commit and no step.
  A type that can't change is `editor.refuseChanges(to:)` before any transaction (services hear it, Selection shakes it).
- Keys and names.
  A typed name's key is camelCase in plain ASCII for a Latin script (accents dropped), a script's own letters otherwise,
  as the sync is told to write names (`SchemaFields.key(forName:)`: `since`, `primaryOwner`), unique among the type's properties (`since2`).
  The name typed is the field's `title` unless the key's own words (`FieldName.words`) already say it; a rename keeps the key and sets the `title`,
  taking it off when the key's words say the new name.
  A kind change replaces the field's schema with the kind's, keeping `title` and `description` (a choice that becomes another kind loses its options).
  Removing a field takes its name out of `required` (the member goes when that empties it); a note's values under the key stay, as a value no field names.
- The write is the whole schema, re-laid out (`SchemaValue.pretty`: two spaces, members in written order, an array of scalars on one line,
  the way the starter is laid out), as the shape's `schema`.
  Hand formatting elsewhere in the schema is not kept.
  Numbers are doubles.
  Rows, instances' rows, the field book and the check follow by the paths a schema edit already takes (`TypeIndex.onChange`);
  the sync hears it as it hears one typed in the Schema tab, and asks nothing of a type whose words are empty.

## Checks

What a note's values are checked against, and what the check says.
The whole answer is a `FieldCheck` ([A note that is one](#a-note-that-is-one)); `FieldChecks` (`editor.fieldChecks`) makes and keeps it;
two rules in `TypeValidationPlugin` read it (and `:incomplete`, Validation's word, reads what the first says: [queries](queries.md)).
A note's relationship rows are checked too, and a subboard's and a frame's, which draw none (`FieldChecks`' `endKinds`,
the kinds that are typeable and do not relate, made in `TypesPlugin`): a Needed row left empty is needed and a row that breaks Only one is wrong,
at the row ([relationships](relationships.md#the-check-on-a-notes-rows-checksrelationchecksswift-fieldchecks)).
Needed is amber and is an issue of Validation's third level, `.incomplete` (valid, and shown nowhere on the board: no ring, no Issues line,
no table-of-contents dot, not `:invalid`, but `:incomplete`, and a run says it of a shape it did not write); wrong is red and an error;
a warning (a type whose JSON refers to a type that is gone, or whose `$title` titles nothing) is an orange ring and an Issues line, no red and not `:invalid`.

- The one pure part is `FieldChecker` (one for each distinct list of types, over a `FieldBook`, no editor: a type's name and schema text are the book's,
  `FieldBook.name(of:)` and `schemaText(of:)`): it runs the core's validator (`SchemaValidator`,
  `formats: .standard`) over the list's composed schema without its `allOf` (`main`) and over each type's rule object (one validator each,
  so a problem on the root names the rule's type), each made checkable first, and says each violation as a problem of a class.
  A `$ref` to a type is served by a resolver (`Resources`): `urn:uuid:T` is T's checkable resolved schema with T's own root `$defs` and `definitions` laid in
  (read from the last good JSON), so a ref with a fragment and the `#/` refs inside are checked too;
  a type that is gone is served as nothing and recorded as gone (a type that comes back makes the checker stale).
  `isCurrent()` re-reads the list's resolution and each served input, and compares them: an edit that changes nothing the check reads (a root `description`,
  whitespace, text broken mid-edit) leaves the checker and every answer it made standing.
- `FieldSchemas.checkable` (public, pure) rewrites a schema on a copy, at every place that holds a schema:
  T1 drops a `pattern` or a `patternProperties` entry ICU cannot read (the type's fault, not the note's); T2 drops `additionalProperties`, `propertyNames`,
  `patternProperties`, `unevaluatedProperties` and `maxProperties` from an object with `properties` (a value no field names is never wrong, at any depth;
  `minProperties` stays, as an unnamed member can only help meet it), and T2b an `additionalProperties: false` from anywhere (a pairs field's schema
  `additionalProperties` and its counts are its own rules); T3 turns `dependentSchemas` into an `if/then` (the core ignores it);
  T4 rewrites an `if` that has `properties` into `{if: presence, then: {if: X, then: T, else: E}}`,
  so a condition asks only once the fields it tests have values (an empty Order is not asked for a gift note,
  and its `else` is not applied to a note that never said; an `if` with only `required` is the author's);
  T5 turns an `anyOf` or `oneOf` of required-only branches into "if none holds, ask for every field of them" (and for a `oneOf`,
  the author's `oneOf` only when one holds, so two is the validator's own violation at the node).
  Limits: an `if` through `anyOf`, `not` or `$ref`, and an applicator's branch under an object that has no `properties` of its own,
  keep the validator's reading.
- Classes.
  `required` and `dependentRequired` are needed, at the missing member, dropped when no field is there (a name no type has,
  a path under an `Other`) and for a yes or no (an unticked box is a value); inside an absent group nothing is asked.
  `type`, `enum`, `const`, the bounds, lengths, `pattern`, `format`, the list limits, `minProperties`, `propertyNames`, `not`, `anyOf`,
  `oneOf` and `false` are wrong, at the value's path (the list's, the object's, the member's); a path no row has is clamped to the deepest row above,
  and dropped when even its first step names no field.
  A needed list is needed while empty (never `minItems`: an empty list is no value); one filled short of `minItems` is wrong.
  A violation at the root is a rule across fields: wrong, keyword `rule`, no row.
  `$ref` (a gone type, a loop) is dropped.
  Problems are deduped (a field asked for by the root and by a rule is one; two wrongs at one path are two),
  capped at 100 keeping at least one of each class (so `isWrong` and `isIncomplete` never change), and sorted by row, then path (a key by its text,
  an index by its number, the root last).
- Words (`FieldCheckWords`): a wrong problem is its place and the validator's own tail (`line items › Plate › quantity is 0, and should be at least 1`:
  one wording across the app; the place is the rows' names, an item named by its first plain value cut to 24 characters, else `item 2`, a pairs key as written),
  a needed one `<place> is needed`, a root one `Order rule: the note <tail>`, a refused pair name `labels › Size 2 isn’t a name labels allows`.
  `SchemaViolation.detail` is the tail.
- `FieldChecks` (`@Observable`, `revision` is what a view tracks; an `EditorService` in an extension with its own `boardDidChange`):
  `check(of:)` is the answer with `typing`'s path left out, `fullCheck(of:)` the whole (queries); both `.clean` for no `is`, a type's own note, an opaque shape,
  and a list none of whose types is a type.
  It keeps one `FieldChecker` for each distinct list (at most 1,024, then all dropped) and one answer for each shape asked.
  An answer is never invalidated; it is trusted while the record's own list and values are the ones it was made from (two compares that end at the storage's
  identity) and its checker is current (`FieldBook.revision` against the checker's stamp, rebased when a re-read finds it equal).
  A note with no values takes the checker's one check of no values, kept with the rename count it was made at:
  one that holds a root problem (a rule across fields that fails on an empty note) says its rule's type by name, so a rename makes it again.
  `documentDidChange` reads no record and checks nothing: it forgets what left the file, moves `revision` if a changed shape has an answer (a move changes no
  answer), and clears everything for a document put in place.
- `typing` (`(shape, path)?`): set by whoever has the caret in a field when it gets it and cleared by them when it leaves, one at a time.
  The field's path and below are left out of `check(of:)`, so a half-typed value is never red and never rings.
  Setting it moves `revision`, has Validation check the old and the new shape again (`ValidationEngine.recheck`) and redraws.
  It is also cleared when its shape goes from the file, when that shape's editing ends (the ring is Validation's,
  drawn once editing ends) and on a board switch or a file put in place; a board switch tells Validation too (`recheck`),
  which files the shape under the board it keeps, so the answer stashed with that board, made with the path left out,
  is made again when the board is taken back.
- A type's change reaches shapes through `TypeIndex.onChange`, told once the index has the commit:
  if only names changed (`chainRevision` stands) only the answers that name a type (a root problem) are checked again, so a rename costs what its chips do;
  otherwise `TypeReferences` (the core's `ReverseIndex`: the types each type's text refers to, both ways,
  a gone target kept so its return reaches the types waiting for it) is updated, and the reached set is the changed types, their instances,
  the types that refer to them, and so on to a fixpoint; it is what the rule over values answers Validation's `affected` with once every service has the commit
  (`FieldChecks.affected(by:)`, kept by the commit's revision; the arrows whose sentence quotes a renamed note too),
  but not an instance whose answer's checker is still current once asked (the edit changed nothing the check reads of it: a description, whitespace,
  a field it doesn't have) and whose answer names no type: each reached list is made current inside the commit and the instance keeps its answer,
  so an edit that reads nothing costs the types alone (2.7 ms over 10,000 instances, against 57 to 73 when all were named).
  Which shapes are reached matters only to Validation: the answers are found stale by themselves.
  `goneReferences(of:)` is a type's refers-to-a-gone-type list.
- The check of a run (`FieldChecks.check(of: record, reading:)`, public; `FieldClass.word` says a class to an agent):
  a shape's values against its types as a `LayoutReading` has the file, which for a transaction's `shapes.reading` is the file as the transaction leaves it
  (draw's script, a paste, a dry run), where the committed answers would be of the file before.
  The committed answer (`fullCheck`) when the reading is the editor's, and when neither the shape nor any type it reads is `reading.isChanged` (the list,
  what each builds on and the types their JSON refers to, over and over, from the committed index and `TypeReferences`, kept per list until the chain moves;
  a type the file never had and the reading lacks too differs in nothing): a restated note costs a lookup.
  The kept checker when only the shape's values are new, checking them and keeping no answer (`typing` is not left out: it is the full check).
  Else a `FieldBook` over the reading (`init(reading:record:shared:)`: it resolves each list over `ReadingTypes` for its own life,
  reads a type's name from Titles and its text from the shape, shares the editor's book's levels,
  whose `level(readFrom:of:)` is `RowBook`'s read of a type mid-transaction, lifted) and a `FieldChecker` over it,
  kept in `scratch` by list with what it read (each type's text, title and `is` list, and the types its `$ref`s met) and found again while the reading still has
  those the same, at most 16, let go by the next commit or board change; `scratchMade` counts them in debug builds.
  A type the reading deleted is a gone type's: nothing.
  For an arrow of a relating kind the answer also has the relation part over the run's own graph (`RelationshipIndex.graph(in:)`,
  [relationships](relationships.md#the-service-fieldsrelationshipindexswift)): a misfit, an end that cannot be read, a free end,
  for what the run wrote (the committed part is left out of whichever answer it comes from).
- An arrow of a relationship type carries one more part, apart from the validator's: what its ends say
  ([relationships](relationships.md#the-check-on-an-arrow-checksrelationchecksswift-checksrelationwordsswift-fieldchecks)).
  A `FieldProblem` has a `locus` (a field, an end of the arrow or a row), and `placeName` and `pointer` are the one mapping Validation,
  draw and the queries say it by.
- The rules (`TypeValidationPlugin`): the one over values asks `FieldChecks.affected(by:)` for its `affected:` (above);
  a wrong value is an error and a warning (`FieldClass.warning`: an end that cannot be read, or is not there) is orange, each with the problem's message,
  the row's key as `field` and its JSON Pointer as `path` (both nil for the root); a needed one is an issue of the third level,
  `ValidationIssue.incomplete` with the same message, field and path (a needed field with no value, a Needed relationship row left empty;
  the caret's field left out of a wrong one, as nothing red should turn up under the caret, but not of a needed one: what a shape still needs shows nowhere,
  so `:incomplete` lists a note while its empty needed field has the caret); a type whose JSON refers to a gone type carries a warning,
  `Refers to “Address”, which is gone.`, never the instances, and so does one whose `$title` titles nothing
  ([A title from typed fields](#a-title-from-typed-fields); it asks the `FieldBook`, so draw, which has none, says nothing of it).
  Where the context has no editor (draw's check, which `registry.validationIssues(of:in:)` runs over the transaction's shapes) the value rule asks the service
  through `context.reading` and `check(of:reading:)`, so a wrong value is in draw's warnings, against a type on the board or drawn in the same script.
- Known limit: the Issues tab refreshing when a caret leaves a row (the ring and the dot do, immediately; the tab on the next time the panel is made).

- **What a run's writes reach.**
  The rule over values has a `touches:` ([validation](validation.md)): `FieldChecks.touched(by:reading:)` (`Checks/RunTouches.swift`) names,
  for writes that have not committed, the shapes whose values' or relationships' issues they may change without writing them,
  so `canvas draw` warns of what it breaks on a shape it did not write ([command line](command-line.md#what-a-run-brings-to-shapes-it-did-not-write)).
  For values: a type the run restates (its text, title, own list, mark, or its coming or going) reaches what `typesChanged` reaches after a commit
  (`FieldChecks.reached(byTypes:)`: its instances, and the types whose JSON refers to it, over and over), near and far,
  and the shapes whose answer says a type's name; an instance the run does not restate whose held value the restated fields refuse (an `enum` narrowed) is then
  an error of that note, said on the type's line, and a field made needed is what each instance still needs (the third level, `severity` `incomplete`,
  said once on the type's line for each instance the run does not restate, near and far; past twenty, counted).
  The check of such a note is `check(of:reading:)`, which reads the type as the run leaves it (a scratch checker over the reading).
  A type's own warnings (a `$ref` to a type that is gone, a `$title` that titles nothing) are said over a reading by `typeWarnings(of:reading:)`,
  which the third rule asks where it has no editor: the types gone are those the reading no longer has as types, named as the committed index knows them.
  The relationships' part is in [relationships](relationships.md#what-a-runs-writes-reach).
  The compiling of relationship types the run redid is walked only when the writes asked of include a type or an arrow at one,
  so asked of each statement's writes alone (to find a warning's line) a statement that writes neither names nothing through it.
  TypesTests' `runTouchesTests`.

## The list of notes a row or a cell hosts

- Carried over from the pointer, which is gone (an old board's token is the text it is, and a schema that was a pointer reads as text):
  the form's own host (`FieldFormView.makePicker`, `.note` cells) has nothing that makes a list yet,
  and `RowBook.makePicker` makes `RelationPicker` in the product.
  `NotePicking` (`NotePicking.swift`, headless as `ReferencePicker` is: `query`, `list`, `setQuery(_:)`,
  `pickNote(row:)`) is what lists notes for a field to find one in; its extension's `perform(_:)` is the one rule of the keys,
  which both text views that host a list call before their own handling (`RowField.doCommand`, `FieldCellEditor.doCommand`;
  `EditingTextView`'s would give Tab to the list): ↑ ↓ ⌃P ⌃N and Page keys move the highlight,
  Return picks the highlighted line and with none is taken and does nothing (so nothing typed is stored and no newline goes in),
  Tab and ⇧Tab are never a pick (the list closes, the field goes with what was typed and the key goes on: the next row, the previous or the words),
  Escape closes it (the row stays focused; a second Escape ends editing), Backspace on an empty query closes it.
  **Only Return or a click picks**, and a pick closes the list and writes nothing: the host shows the list in a `CaretListWindow` under the value
  (`TypesStyle.relationPickerMetrics`), a `RowField` over it taking the characters and `RowBook.picking` having the render skip the value under it
  (`RowsView.startRelating`: typing on a focused row of class `RowClass.relation`, any key with no ⌘ or ⌃ that makes a printable character,
  or Space or a click on the value opens it; a read-only note shakes), and the form's note cell the same (`FieldFormNotes.swift`: `startNotePicking`,
  the one cell editor laid over the cell).
  Where the list comes from is `RowBook.makePicker` (`RelationPicker`, below, in the product; a test may replace it) and `FieldFormView.makePicker` (nil:
  no cell is `.note` until the relationship's card, which brings the row a picker needs).
  The pill a row shows for a relationship is `ShownPill` ([Relation rows](#relation-rows): `RowBook.pills(of:among:width:)` over `Relation`s,
  `RelationPills.style`, Mentions' outlined pill drawn straight, `TypesStyle.pillGap` apart; `RowFace.Part.pill`) and `notePill` in the cell.
  TypesTests' `notePickingTests` hold the keys with a list of fixed lines.

### Typing in a relation row, and the list it opens

- On a focused relation row (class `RowClass.relation`; the rows view, `RowsView`): typing (any printable key with no ⌘ or ⌃) or Space opens the list under the
  value with the characters typed, and so does a click on the value (the row's `begin` and `performValue`, on the scheduler's next turn),
  and Return where a list can be made (something draws connections: `registry.drawsConnections`, else Space and typing are swallowed and Return ends editing);
  a read-only note shakes and opens none.
  In the list (`NotePicking.perform`) Return picks and Tab never does, Escape closes it (the row stays focused;
  a second Escape ends editing) and Backspace on an empty query closes it.
  A pick closes the list and is written by `RowBook.relate` ("Add Relationship", one step;
  the note shakes when it is refused). ← and → move a focus between the pills the row shows (clamped; from none, ← goes to the last and → to the first),
  Backspace or Delete focuses the last pill and a second removes that pill's relationship (`RowBook.unrelate`, "Remove Relationship"; a read-only note,
  a locked arrow or pill shakes the note and writes nothing), Escape clears a pill's focus before it ends editing, and anything else clears it.
  A pill folded into `+N` is reached from a card.
- `FarVerdict` and `FarVerdicts` (what a pick of a note on another board takes) and the pill a far pick lands are Draw's (`DrawFar.swift`:
  [command line](command-line.md)); Types calls them from `relate` and `newRelationshipType`, and `RelationPicker` asks the verdicts,
  and `FarNotes.swift` holds the writers.
  `RelationPicker` (`Form/RelationPicker.swift`, headless as `ReferencePicker` is; `RowsView.openList` and `focusedPill` are for tests):
  the notes of `relationships.instances(for: row)` less the owner, the notes the row shows (one it shows as a dashed pill too,
  a pick of which would add a second relationship to it, but in an Only one row, where a pick replaces what is there, the dashed one is offered, to be made so:
  `EndReading.offeredNoMore(replacing:)`) and those `farVerdict` says `cannot` (a slot array made once a commit, `editor.revision`),
  ranked by Mentions' one ranking with `among:` and `listingUnnamed: true` (an open side: `kinds:` of the kinds that draw rows,
  with a rule for what a pick cannot reach, which is asked of a note once a commit, `editor.revision`,
  and kept by note with the notes the row shows and one `FarVerdicts`: a keystroke asks the rule of every candidate,
  so the answer is a dictionary hit and not the note's board and its kind's rules again).
  `FarVerdicts` (a class made for a commit) holds the file, the stand-in rules and their makers, and what each board says of itself (its contents,
  whether it can be shown, whether it is read-only), so a note costs its own record: the board's path is walked once a board, not once a note;
  and a note on a board that cannot be written, which no stand-in kind admits as it is, is `cannot` without asking whether it could be made what the kind needs
  (a copy of the record for the same no; with more than one kind that stands in the question is asked,
  as the first kind that admits or can be made to is the one used).
  It never filters by the board shown: each line says where the note is when that is not the board shown (Mentions' place:
  the path of the frames and boards it is inside, "Alpha › Beta", else its board's name; `MentionChoice.items`, cut at the start when too long),
  a query of several words also finds a note by its path (`annex d`, the note "Down" on the pocket Annex's board: Mentions' ranking, [mentions](mentions.md)),
  and `· will be made public` (`TypesStyle.willBeMade(needs)`, the word from the stand-in kind) when the pick would do that.
  A keystroke that extends the query ranks the notes the last one matched, while that was all of them (fewer than a list holds) and the matcher forgave no typo
  (`MentionCandidates.forgave`: its second pass reads every label), the query before it had a character that is not whitespace (a query of spaces takes
  Mentions' empty-query path, which ranks nothing, so no later query narrows from it), and it has as many words as the last (`MentionCandidates.words`,
  `MentionMatcher.words(in:)`: a second word also names a container, so `annex` matches no Layer note and `annex d` the one on Annex's board,
  which the last answer, none, could not hold; and the matcher's typo pass nearly always runs for a query of words, whose names with all of them are few,
  so `forgave` is true and such a keystroke ranks the set again, as a query it forgave does), so the list is always the one a fresh picker gives;
  `held` and `lastRanked` say what it holds and read.
  Empty: `No Layer notes` only while no note of the one other type exists anywhere, else `No notes`; with text, `No matches`.
- A note with no title and no words is named by its values and so is in the list: a typed note reads `1 · expose foobar · foundation`,
  one of no type with each value's name (`cost 1480 · nights 3`), a note with nothing in it `Untitled Note`.
- Tests: TypesTests' `relationPickerTests` (and its narrowing across a change in the number of words),
  `relationPickEdgeTests` (a query that begins with a space, a row on both sides whose sides hold different types, the list over three boards, an open side,
  a note that cannot be picked left out, refusals heard once, the far reuse and delete steps undone exactly), `farVerdictTests`,
  `farRelateTests` (a far note whose title another shape has too: its pill told where it sits, as a run's), `farUnrelateTests`, `farReadTests`, `farCheckTests`,
  `farRelationshipTypeTests` (the far type's pill told the same), `relationshipFirstMinuteTests` (over bonds), the unit costs `farCostTests`;
  CompositionTests' `relationshipPickShippedTests` (board 1's steps 6 to 8 and every key, real key presses), `relationshipPickEdgeShippedTests` (a real click,
  two picks and two Undos in one editing session, the keys on a row with no pill, a note named by its values renamed in the row,
  the pick against `canvas draw` beyond the first pill, a far pick from the `to` side, a file whose other board was never shown,
  acceptance steps 14 and 15 as they stand), `relationshipsFarShippedTests` (the far-notes acceptance steps 1 to 13 on a two-board file;
  the app's pick and `canvas draw` leave the same pill in the same place, and for a title another note has too the same pill saying where its note is),
  `relationshipLandingShippedTests`; the gallery's `pickStates` (`GalleryPicks.swift`); `Budget.relationshipDrawn`,
  `relationPickerKeystroke` (typed side and open side), `relationPickerWorstCase`, `relationLabelRename`, `relationLabelEdit` ([benchmarks](benchmarks.md)).

## A color that is a formula

A type's `$color` formula and a shape's own `$color` slot are Colors' `ColorFormulasPlugin`'s ([colors](colors.md), [formulas](formulas.md));
Types keeps them and shows them:

- **Storage and reading**: `ChainLevel.directiveFormulas` (by the member's key, `$color`, `$title`: each a `KeptFormula`,
  its names from `$formulas` under that key) and `Resolved.directiveFormulas` (the first type of the chain that says one, with its source:
  a type that sets a color and a type it builds on that gives the formula each give what they say).
  `TypeFormulaBook.text(_:setting:ofDirective:)` writes one (the member made where there is none, taken away when nothing is left in it),
  `FieldDefiner.formula(ofField:in:)` and `setFormula(_:ofField:in:)` take a directive's key as a field's (so Writing's field for a type's formula works on
  `$color` unchanged), `FormulaBinder` binds a formula of a directive that takes one (`editor.formulaTargetSlots`) as it binds a field's,
  and `renameValue` respells it.
  A shape's own is slot `$color` of `formulas` (`FieldWriter.writeOwnFormula(_:ofValue:on:isDone:)`, which takes a color the shape holds away,
  as a value typed gives way to a formula): never a row, never in `fieldOrder`.
- **Names**: `TypeFormulaNames.names` gives the engine `FormulaNames.targets` (`$color`: the giver and its formula) for the directives some plugin's
  `FormulaTarget` takes, and nothing for `$title`, which no engine works out.
- **Where it shows**: a type's note has a `color` row after its fields, outside the fold (`Resolved.propertyFields(takingFormulas:)`,
  appended to the template's items and counted by the extent; a row like a field's with a formula, named by the property,
  with a dot of each color the formula names: `FormulaRowWords.dots`, `FormulaRows.spelled`),
  the chip of the type whose formula gives a shape its color has a dot of it (`ColorDots`, `TypeChips.coloredChip`: the chip's note, `AdornmentLabel.dotNote`,
  a part whose id is the `FormulaCell` of slot `$color`, inked in the color by the part look),
  a shape's own formula gives the dot to its title's pill (`TitlePillLook.dot`) or its tab (before its values),
  and each is the answer's place (`ElsewhereValues.places`), so resting on it lights what the formula read (the dot itself is left as it is:
  a box over it would hide the color it says; the file's colors changing makes the dots of shapes that hold a color again) and a press opens the formula
  (`part: .formula`).
  An arrow's is in the pill of its relationship type, before the value the pill says (`RelationshipPill`), and gives way with the value where the line is short;
  an arrow with no type has it before its values, and none where it says no value.
  Spoken `Task, red by its formula`: the color as the file calls it (`ColorDots.Given.name`).
  A shape with no title, or whose title's pill is hidden by a field's value, has no place for the dot of a formula of its own.
  The line that adds a value takes `color = …` as a property's formula (`editor.formulaProperty(named:on:)`),
  on a type through `FieldDefiner` and on a shape through `writeOwnFormula`.
- **Agents**: `formulas: {"$color": "…"}` on a type and on any shape (`FormulaDraw`: a name that starts `$` is refused unless a property takes a formula,
  saying which; one of a property's many slots, `$pick:a`, is written on a shape whose kind takes it and never on a type,
  and a shape that holds no values takes a property's slots alone),
  a `color:` beside a formula in one statement keeps the type's `const` (`TypeColorDirective.text`),
  a shape that holds a color a formula would give is warned of by the statement that writes the color (`DrawnFields.propertiesGiven`, or a formula of its own),
  `computed` in a row says what it came to under `$color`, the way the formula is written (on a type's row how many, as a field's;
  one it comes to nothing on is counted blank: `FormulaDraw`), `:typed-over("color")` finds the shapes that hold a color or a formula of their own over their
  type's (`FormulaTypes.properties`), and `[color="red"]` reads what a formula gave (`registrar.queryShownValues(properties:property:)`, [queries](queries.md)).

## A title from typed fields

A type's `"$title": {"x-canvas-formula": "name"}`, a member of its root `properties`, says what titles a note that is one:
a formula of the note's own typed fields (`"make & ' ' & year"`), one field's name alone being the plainest.
The most specific type's wins whole (an Employee gets Person's; one that writes its own replaces it, even naming a field only Person defines).
The note's real title is a copy of what the formula comes to, never read live: scripts, mentions and paths find shapes by title,
so it is written in the step that changes a field, while the title is absent or is what the fields said before.

- `SchemaDirectives` (`JSON/SchemaDirectives.swift`: the readings under the chain use it too):
  `isField(key)` (no `$` first) and `name(key)` (`title` for `$title`, nil for a field and a bare `$`); `Chain` uses it,
  and so does everything that counts or lists fields as the slices go on, so a `$` key is never a field.
- `TitleSource.of(resolved)`: the `title` directive's `x-canvas-formula` (`Resolved.directiveFormulas`), when it reads typed fields alone:
  every name a typed field of the chain (a worked-out field, a row, a query in braces or another shape is `A title is made from typed values.`,
  `TitleSourceProblem.notTyped`), a formula that is one field's name alone titling as that field does, which must be a kind that can: `titles(_:)` is text,
  a number, a date, a date-time or a choice (`PlainKind`), never a yes or no or anything that is not plain (a list, a group, another type's fields, pairs,
  an either even of two plain kinds, what no control suits).
  Nil for a `$title` that is no object, says no formula, doesn't read, names no field (a name only `allOf` or `patternProperties` gives is none),
  reads what is not typed or names alone one that can't title: nothing is then titled and no pill hides, never a crash or a partial title.
  `problem(_:writtenBy:)` says why for the type that wrote the winning directive, and nil for a child that inherits it.
  A `$title` inside a group's `properties` is a member of that group, never a directive.
  A field a more specific type restates as something that can't title makes the source nil for its notes, silently.
- `FieldBook.titleSource(types:)` and `titleSource(of:)`: `TitleSource.of` the list's resolution, kept beside `kept` and emptied with it.
  `titleSource(of:)` is nil for a type's own note, **before** it reads the `is` list: Employee's type note holds `[Person]`,
  and without the guard it would be titled by Person's `$title`.
- `$title` is never a field.
  The chain, `RowList`, `FieldsPanel` and the schema the check validates read `Resolved.fields`, which has none.
  At the root, `SchemaDocument.fields` filters the resolver's (so "N fields" and TypeSync's two `fields.isEmpty` tests don't count it:
  a type holding only `$title` and words was never answered), `SchemaReadings` leaves `$` keys out of the names a root `required` may use
  (`“$title” is required, but isn’t a property.`), the `required` completions (`TypeCompletions.requirable`) skip them at the root,
  and `SchemaTarget.locate` answers nil for a pointer into `/properties/<a $ key>` so a highlight of it is dropped (the net under the prompt telling the model
  to link nothing there).
  In a group's `properties` a `$` key is an ordinary member, and a `"$title"` member of `fieldValues` is a value no field names (dimmed, never wrong).
- `FieldTitling` (`FieldTitling.swift`, pure, the locale passed): `shown` (a bare field's value as its row shows it,
  else the formula worked out with the language's evaluator over the record alone, `TitleWorld`: a world that answers the typed values and nothing else;
  folded to one line; nil for none and for a list, a shape or a group), `fits` (80 code points, as Validation counts),
  `retitle(held:old:new:_:)` and `firstTitle`.
  `retitle` in order: what the formula says did not change, leave (a write to another field never titles); no title held, write the new one if it fits;
  the title held is what the old values said, write the new one if it fits and else take the title off (a title never outlives the values it was made from);
  anything else is a title set by hand, leave.
  A title typed by hand that equals the value when the field is next written is the same as a copy, and follows from then on.
- The write: `FieldWriter.apply`'s one `update` reads the old values from the record inside the closure (never `values(of:)` before it), changes them,
  then asks `titling`, which answers nil (leave) unless the kind holds a title (`registry.properties(for:)` has `TitleProperty.key`:
  a set on another kind would be dropped silently, and an arrow is typeable and holds none) and `fieldBook.titleSource(of:)` is there (never a type's own note);
  then `FieldTitling.retitle(held:old:new:_:)` with the stored title (`TitleProperty.folded(record[TitleProperty.self])`:
  a title a kind derives is not a title held).
  A row, the fold's card, the panel's Fields and the form all come through `apply`, so all of them title with no code of their own,
  in the field's own step (`Change Name`, or the card's held step): undo puts back the value and the title together.
  A read-only shape is refused before the transaction, title included.
  Draw never calls the writer and titles by statement; paste and duplicate copy a title with its values (both then carry Titles' duplicate warning);
  a script or test that sets `FieldValuesProperty` titles nothing; a type's `$title` or its field changing re-titles nobody (a title is a copy).
- `/is-a`, Is a ▸ and `newType` all end in `addTypeLink`, which in its one `update` titles a note once: when its title is empty, it is no type's own note,
  its kind holds a title and the new list's source (`fieldBook.titleSource(types:)`, from the committed index,
  which has the type added) gives a value that fits (`firstTitle`).
  The same step (`Add Type`), on any board, once for each shape of a selection.
  A note with a title is left alone, whatever it is; a type added to a titled note changes no title.
  `removeTypeLink` writes `is` alone: the title stays, and with no type to source it, it reads as set by hand.
- A `$title` that titles nothing is a warning on the type that wrote it (`TitleSource.problem(_:writtenBy:)`: the winning directive's `source` is this type,
  so an Employee inheriting Person's bad one says nothing and Person's note does), `field: "schema"`,
  joining the third rule of `TypeValidationPlugin` beside the gone-reference warning (so no new line in the registry report).
  It is asked of `fieldBook.fields(types: [type])`, the type with what it builds on, so a field Person defines counts for Employee's own `$title`;
  a change to a type it builds on asks again through `FieldChecks.typesChanged` (a child is an instance of its parent).
  Words (`FieldCheckWords.title`): `“$title” has no formula.`, `“$title” doesn’t read: …`,
  `“$title” reads “nme”, which isn’t a field. A title is made from typed values.`, `A title is made from typed values.`,
  `“$title” is “address”, which isn’t text, a number, a date or a choice.` Without an editor (draw's check) there is no `FieldBook` and it says nothing;
  an instance shows nothing.
- On the type's note: `title = make & ' ' & year` typed on the line for its next field writes `$title` (FormulaFaces' `property(named:on:)`,
  beside the properties that take a formula), said wrong as it is typed where it reads what is not a typed field (`FieldBook.problem(withTitle:of:)`),
  and a row `title` after the fields says it and goes on with it (`Resolved.propertyFields(takingFormulas:)`).
  One that is a field's name alone has no row: the field has one, and `title =` still goes on with it.
  No engine works it out, so it has no answer and no typed-over count.
  Its names are the fields', kept by key and said as each is called now, so a field given another name changes no title.
- A title's formula changing writes no title: a note titled by what the formula said before holds a title the new one doesn't say,
  so it counts as set by hand until it is cleared.
- The Schema tab completes the directive at the root (`TypeCompletions`, over `JSONCompleter`):
  a key in the root's `properties` (`path == [properties]`) offers `$title` when there is none,
  written `"$title": {"x-canvas-formula": ""}` with the caret in the quotes and the list asked again;
  in `properties/$title` only `x-canvas-formula` belongs (`belongs` drops the keywords of a property's schema the meta-schema would offer),
  written `"x-canvas-formula": ""`, asking again; its value (`offers(at:)` beside `required` and `$ref`: the schema lists no values there,
  and the engine asks the client where it offers nothing) is the root's fields that can title (`TitleSource.titles` of `FieldKindReader.kind`,
  a `#` reference read through one step), each with its type (`SchemaFieldType.label`), none from a group's `properties`.
  A field inherited from another type is not offered (the tab sees this type's text); typed by hand it works through the chain.
  The seam is the engine's one generic hook for a key the schema doesn't list, `JSONCompleter(keys:)` returning `JSONCompletionKeyOffer`s (key, detail,
  the value it starts as and where the caret lands in it, `reopens`), appended after the schema's keys, those the object holds left out,
  written as `keyItem` writes one (the key alone where its colon is there).
- No second pill.
  A note that is one shows no title pill for a title copied from its field: the type's chip above it and the name in its row.
  `FieldBook.fieldTitled(record, title:)` is the test: `titleSource(of:)` is there and its title is that field's value as shown (a lookup by the list,
  one `FieldTitling.shown`, a compare; nil for a title set by hand, for a type's own note and for a title formula that is more than one field's name alone,
  `make & ' ' & year`, whose whole no row says: that note keeps its pill, and Find the title's text).
  Types registers a second pill look, on the kinds that hold `is` (`forShapes(holding: IsAProperty.self) { $0.titlePillLook { … } }`, the three-argument form,
  [titles](titles.md)) that hides the pill when the record is no type's note, has an `is` list, its kind draws rows (`RowBook.kinds`, the kinds with `typeRows`:
  a property of the kind alone, so **a folded name's pill stays hidden**: the fold is a place rows show,
  and a type gaining a ninth row must not bring the pill back on every instance) and `fieldTitled` answers.
  A kind that draws no rows (an arrow, a subboard, a frame) keeps its pill or tab: nothing else says the name.
  The guards that cost nothing come first, since Find's build asks the look of every titled shape.
  A cover is asked with no services, so zoomed out the cover still says the name.
  A title by hand shows its pill as any title does; typing the name into the field to match hides it again and the title follows from then on.
  Find leaves out a hidden pill's title text (the row's hit, `FieldFindPlugin`, is the same text, marked on the fold where the name is folded);
  a type edit that drops `$title` or changes its field names the instances (`FieldFindPlugin.affected`),
  so the title's text comes back with no commit on the note.
- The label is kept by shape and made again only for a shape a commit added or changed other than by moving;
  a type's change that names no instance (its `$title`, or the kind of the field it names) leaves labels stale, so `RowBook.typesChanged`,
  where it has the instances the chain's move reached (`index.affected(by:)`), calls `editor.adornmentsDidChange(for:)` on them:
  it forgets by id and reads no record, and the labels in view are made again at the next draw.
  Nothing per frame.

## Formulas on a type

A field of a type can hold a formula ([formulas](formulas.md) is the engine, the language and the answers): what Types keeps of it, what a note answers to,
and what shows a value.
The faces (rows, the card, the panel's drawing) and the model's prompts are the engine's and the faces' own.

- **Stored**: beside the field's kind, `"averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}`, and a formula left half written beside it,
  `"x-canvas-draft"` (`TypeFormulaBook.keyword`, `draftKeyword`).
  Both are read through the chain, so a change to either is a change to the type's fields (a chain revision).
  The formula is the field's as any keyword is: the model is sent it, and writes the words again when it changes.
  The draft is nobody's but the person's: where `$formulas` is held, `HeldDirectives` holds each field's draft aside too (never sent,
  no words written again for it, and a schema written whole keeps it on a field that still holds one value).
  What the formula's names mean by id is **held aside** in the same schema as `$constraints` is:
  `"$formulas": {"const": {"averageOrder": {"names": {"orders": "7C1E…"}}}}`, by field (`registrar.typeDirective("formulas")` in `TypeFormulasPlugin`:
  never sent to the model, and in the Schema tab as the rest of the JSON is; a schema written whole keeps the entries of the fields that still say a formula,
  and no others, since a name left behind would be the next formula's: `TypeFormulaBook.settled`),
  so a rename changes nothing the formula says and a copy of the type names the copies of what it was copied with:
  `SchemaText`'s `ShapeNaming` maps `$formulas`' ids as it maps a `$ref` and `$constraints`' names.
  Names and drafts are held, but a change to them alone is a change to the chain (`TypeIndex` does not count it as held-only: `TypeFormulaBook.heldDiffers`),
  since a field's `formula` carries its names and its `draft` is read beside it.
- **Read** (`ChainField.formula`, a `FormulaText`, and `draft`; `FormulaKinds`, Fields): a field says its formula and draft where its kind takes one,
  as the chain reads the kind (`FormulaKinds.takes`): text, a number, a date (a date-time too), yes or no, a choice.
  On any other kind (a list, a group, another type's fields, an either, what no row can show) the keyword does nothing and is read as none;
  so it is in a member of a group and in a list's elements, where nothing warns of it.
  The first type to name a field supplies its whole definition, the formula with it: a type that writes a field again takes its own definition,
  and one with no formula has none.
  Text of nothing but spaces, or that isn't text, is none.
  `FormulaKinds.kind(of:)` says what a formula in the field must come to as the engine says it (`FormulaKind`: a choice with its choices as words,
  a date as a day, what none of these is as any).
- **What a formula's field is not**: never needed (`ChainField.isRequired` is false while it has one, and so the composed schema's `required` leaves it out:
  no amber dot on the type's row, no `needed`, nothing in `:incomplete`), and never filled by the model (`FieldFill` leaves it out of the fields it tells and of
  what it writes, a formula given while the call is out too, and a note whose every field has one is not read at all;
  no formula and no draft is in what it tells, on a kind that takes none either).
  A value typed on a shape under such a field is checked as any typed value is: it stands over the formula.
  `FieldFit` (the `makes:` of a placed shape, `[fieldValues.cost=4]`) writes nothing for it.
- **What the type's JSON says wrong**: a formula or a draft that isn't a string is a warning of the meta-schema (`MetaSchema` holds both keywords,
  `x-canvas-when` any single-valued kind, so ⌃Space offers the formula in a field of such a kind, or in one of the schema's own `$defs`, and never the draft,
  which the app writes: `TypeCompletions.belongs`); a formula on a field of a kind that takes none,
  and a field the type writes again without the formula a type it builds on gives it, are warnings on the type that wrote them (`FormulaIssues`,
  in the rule of a type's own warnings with `$title`'s, and in `FieldChecks.typeWarnings` for a run's reading):
  `“tags” has a formula, and a field of its kind takes none.` and `average order is worked out by Customer; this type’s own definition has none.` (said where
  the definition it stands in for, the nearest type's, has a formula: a type two steps down from one that dropped it is told nothing).
  A slip in the formula's own words is the engine's to say (`FormulaIndex.problem(with:for:)`).
- **Written** (`TypeFormulaBook.text(_:setting:ofField:)`, pure, on the schema's text, and `FieldDefiner.setFormula(_:ofField:in:)`, the door,
  one step "Change Formula"): a formula or a draft of nothing but spaces is none; the keyword is put after the field's other members (parted and spaced as the
  last is, in a compact text and a spread-out one), a changed one replaced where it stands and a removed one taken with its comma,
  the field's names written to `$formulas` (sorted by name; with none the entry goes, and the directive with its last entry), the rest of the text as typed,
  so taking every formula away brings the text back as it was.
  A kind that takes none is refused (it may still be given none), and a type that can't change shakes as the other doors do.
  Changing a field's kind (`FieldDefiner.changeKind`) keeps its formula and draft (every kind it offers takes one),
  removing a field takes its entry in `$formulas`, and renaming it (its `title`; the key never changes) changes neither.
- **Kept with what its names mean**, whoever wrote it (`FormulaBinder`, a service of `TypeFormulasPlugin`): the step that writes a type's schema (JSON typed,
  a type made, drawn or pasted, the one writer, the model's) or a shape's own formulas ends with each of them bound (`FormulaIndex.bound`:
  names held in `$formulas`, or beside the formula in `formulas`, a value by its key), by a commit of its own inside that step (`undoHistory.finishing`,
  [undo](undo.md); on a board that isn't shown too), an agent's where nobody but an agent wrote it.
  No writer has to bind for that, but one that has a formula a person typed does, since only it knows that the names are read by what they are called
  (`FormulaText.order`).
  A formula that is wrong when it is written, or that the answers say has become so, is tried again as each later step ends and is bound by the one that puts it
  right (an arrow that makes its row, a shape titled so); until then nothing is written to it,
  and no name it holds is ever dropped for having nothing to name now, so a deleted shape that comes back is named again.
  Undo, redo, a file put in place and moves bind nothing.
- **What a note answers to** (`TypeFormulasPlugin`, id `type-formulas`, Fields `TypeFormulaNames.swift`, a plugin value of its own after the engine's,
  so a list without Formulas leaves it out; `registrar.formulaNames`): the key of a shape is its types in the order it lists them,
  each once (nil for a type's own note and for a shape kept aside; a kind that holds no values can't be told from a note with none by its record,
  and gets the key of no types); the names of a key are its fields in the order of its rows (`Resolved.fields`,
  the most general type's first) each with the label its row says (`FieldName.words`), its kind, the type whose definition it is and that definition's formula,
  then a row for each relationship row its notes get (`RelationshipIndex.rows(for:isType:)`), each with the name its row shows (`RelationRowNames`,
  which `RowBook` makes its rows' names by: the later of two rows of one name says `· Employment`), the arrows that declare it (`RelationshipRow.carriers`),
  its **searches** and the keys of the types at its other end (`others`; none: anything).
  A shape of no type answers to what is typed on it and nothing else (`typed`, `typedKeys`: its `fieldValues`, the keys as `OwnValues.typedKeys` has them,
  in its order).
  Names are made once for each list the engine asks for, from the field book and the relationship index's kept rows, never for a shape.
  A row's searches say its arrows by the relationship types that count for it, each by the arrow's own list,
  `:edge-to(#type, is-a):starts-at(:scope)` for the from side and `:ends-at` for the to side, a row on both sides finding both: not `:is-a(#type)`,
  which also finds the arrows of a type that builds on a relationship type and is none, and of one whose mark was taken away, where the index shows none.
  TypesTests' `formulaSearchTests` hold the searches to `RelationshipIndex.relations(of:in:)` on 30 random boards (marks taken away,
  an unmarked type built on a relationship type, a relationship type built on another, rows named and not, deleted arrows and ends, undo),
  and on 40 more with the far shape of each arrow (through pills that may stand for their note, may not, stand for two or for none,
  ends drawn to a type's pill or left open, types and relationship types built on each other four deep, notes of several types, arrows to the note itself).
  The two part at one place, held by a test: a pill that finds shapes (a reference with a query) stands for each of them to the query engine,
  whose edges are the resolved ones, and for none to a row, which reads the recorded ones,
  so a search gives a note the arrows at a pill that finds it and the note's row shows none of them.
- **Said to have changed** (`TypeFormulaNames`, a service): the names of a list change with no commit to a note that has it when a type changes (a field,
  a label, a formula, its names, its name, what it builds on: `TypeChange.types`, or a mark:
  `marks`) or a relationship changes rows (`RelationshipChange.layout`, `rows`, `everything`), and `editor.formulas?.namesDidChange()` is said once,
  as the commit settles, however many of these a commit makes.
  A note's words and values, a note made, retyped or moved, an arrow drawn between notes, deleted or retyped,
  a board shown and a drag say nothing (a drag of an end's arrow, once where it is let go).
  `formulaNamesKeptTests` hold it: after each step of 24 random runs over everything that changes a type or an end, the names kept are the names made afresh.
- **What a value reads as** (`FieldBook.shown(of:)`, `ShownValues`: the typed values with the answers of `editor.formulas` laid over the slots that have none,
  each saying whether it is worked out, and the trouble where an answer is a problem; a shape an answer holds reads as its title;
  a property's `$color` is none of the values; a reading's book holds no answers): **what shows a value reads `shown`, and what writes one, checks one,
  fills one, sends one to a model, titles a note or merges what a script drew reads the record** (`FieldValuesProperty`): an answer is no shape's,
  is never saved and is gone with its formula.
  The readers that only read text are Find's texts of a note's values and of an arrow's or a frame's (`FieldFind`),
  a row's first value in the issue list (`IssueRowValuesPlugin`, through the same texts) and the first value an arrow's pill shows
  (`RelationshipPill.firstValue`); each says itself over again for the shapes whose answers moved when answers land (`TypeFormulaNames.answersLanded`,
  through `editor.formulas?.onChange`): `FindState.textsDidChange(of:)` reads their texts again, `IssueWalk.rowTextsDidChange()` draws the list's rows again,
  `adornmentsDidChange(for:)` the pills of the arrows.
  The rows and the form are the faces' own.
- **The model writes one** (Sync `SchemaFormulas.swift`, `FormulaReads.swift`; only where `held.holdsFormulas` and the editor has `formulas`,
  so a list with neither sends and keeps what it did): words that ask for a value other shapes or fields give ("and the average total of its orders") come back
  as the field with its formula, `"averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}`.
  The request for a type's schema carries `<reads>` (after `<schemas>`: `FormulaReads.text(of: FormulaNamesKey([type]), in:)`,
  the values the type's notes answer to by what their row calls them with their kinds, and each relationship row with the types at its other end and their
  values, once each), and its system prompt `toSchemaFormulas` (what a formula is, that one is written only where the words ask for a value that others give,
  never for a typed value that only sounds like a total, that names are written as `<reads>` lists them and a field written with none of them has no formula,
  the functions, the field's type, that a formula the schema has stays letter for letter unless the words now say it another way).
  A schema is sent with each formula worded as a person reads it (`SchemaFormulas.worded`: `FormulaIndex.worded`,
  so a value is its row's label and a title in braces what the shape is called now, the key and the names held aside never sent),
  and what the model wrote is kept as formulas are (`SchemaFormulas.kept`): a formula that is the one it was sent is the type's own again, text and names,
  whatever the model did with its spacing; any other is bound for the type (`FormulaIndex.bound` over the names it was sent,
  so a value is kept by its key and a row by the arrow that declares it), written with its names in `$formulas`, a draft beside it kept.
  One that does not check is kept as it is and the field stays: the engine says what is wrong with it (`problem(with:for:)`, `problem(ofGiver:_:)`),
  and the sync never drops a field for it.
  The other way, `toPromptFormulas` (in the request only when a schema sent says one) has the formula said in the words a person would use, never its text;
  a formula only written another way is no change to the schema (`said` compares each field's formula as `FormulaTree.canonical` writes it),
  and one changed alone asks for the words with the formula before and after, which the prompt answers `NO_CHANGE` to when the words still say it.
  Tests: `formulaWordsTests` (`FormulaWordsTests.swift`) over a Customer, Order and a row `orders` with the scripted model;
  the live check is `scripts/schema-prompts/formula_evals.py`.
- TypesTests' `formulaKeywordTests`, `formulaEditTests`, `formulaWriterTests`, `formulaIssueTests`, `formulaFieldTests`,
  `formulaSyncTests` and `formulaDrawTests` (`FormulaTests.swift`: the keyword read in a chain of types, never needed, never filled,
  the text edits in a compact and a spread-out text, copies with their names mapped, the writer's step, undo, refusals, the warnings, completions,
  what the sync sends and what a schema written whole keeps, by the model and by a script run twice) and `formulaNamesTests`, `formulaNamesChangeTests`,
  `formulaNamesMoreChangeTests`, `formulaNamesKeptTests`, `formulaSearchTests` and `formulaShownTests` (`FormulaNamesTests.swift`: the names of a list of types,
  their order, labels and kinds, the words a note's drawn rows have, rows from each side of a relationship, the counts of `namesDidChange`,
  the searches over random boards, the answers laid over values), `formulaBinderTests` (`FormulaBinderTests.swift`: names kept in the step that writes,
  by a run, a group, an agent and on another board, and by a later step that gives them something to name) `formulaAnswersTests` (`FormulaAnswersTests.swift`:
  real answers as they reach Find, an arrow's pill and its room, the issue list and `shown`) and `formulaWordsTests` (`FormulaWordsTests.swift`:
  the model's formulas).

## Agents

What draw, queries and `--ask` read and write of Types, through Types' own `TypeNamesPlugin` and `FieldValuesPlugin` (`TypeNames.swift`,
`FieldValuesDraw.swift`), which fill Draw's points, and `TypeQueriesPlugin` (`TypeQueries.swift`), which fills Queries' ([command line](command-line.md),
[queries](queries.md)): each a plugin value of its own, so a list without the draw engine or the query engine leaves its words out,
and neither engine knows Types.

- In draw and queries (`TypeNamesPlugin`, `TypeQueriesPlugin`): an edge's `is` tells two arrows of one pair apart
  (`registrar.drawEdgeIdentity(IsAProperty.key)`, Draw's `DrawEdgeIdentities`: Types names it, not Connections, which makes the edges);
  `is: "Employee card"` on a shape or an edge is a `drawTextFormat` for `TypeLink.mediaType`:
  the title names a type as draw finds titles (`context.shape(called:admitting:)`, file-wide, or drawn in the same run,
  `writing` carrying the keys the statement writes, so a note given `schema:` there is a type),
  and what it admits is `TypeIndex.canBeNamed(_:registry:writing:)`, the one pure function over a record and the registry that says which shapes a script may
  name in `is` (a type that is no pill), anything else refused "which isn't a type or a shape"; it writes the id (the entry's coded form),
  and refuses the shape itself (`DrawTextContext.owner`, the shape whose attribute it is: "can't be its own type") and a shape already built on the owner (a
  cycle through shapes of the file, by the index's `graph.reaches`, read through `DrawTextContext.service`: "is already built on this shape,
  which would make a cycle"; a cycle between shapes a single script draws isn't checked, `reaches` is cycle-safe).
  A quoted value for a list of text is a list of one (Draw's `KindVocabulary.value(of:)`), several are JSON.
  Text in `fieldValues: {…}` mentions shapes as a note's text does, `"@[Ann Lee]"` ([command line](command-line.md),
  [mentions in a value](#mentions-in-a-value)).
  Queries: `:is-a(S)` is `queryRelation(… reads: .file, transitive: true, namesTypes: true)` over `TypeFacts`, a `QueryFileFact` of `TypeIndex.graph`,
  a `TypeGraph` (`links` and `names`, copy on write, kept by the index beside its own tables, so a query takes it up in O(1); its revision,
  for a standing query, is `TypeIndex.graphRevision`, which moves when a type comes, goes, is renamed, remarked or its schema changes,
  when a type's own `is` list does, when the list of a shape that is no type but that another's list names changes or goes with it (`:is-a` follows the chain
  through it: myCar is a Car through Toyota after Remove Type), and for a file put in place, never for the words of a note or the list of one no list names,
  which only that note reads; `RelationshipFacts`' is `RelationshipIndex.graphRevision`, the types' and every write of the ends: [queries](queries.md),
  Standing queries; TypesTests' `typeFactRevisionTests`); `related` is `TypeGraph.parents(of:)` (a shape's types, later first),
  and `TypeIndex.lineage(of:)` is the same graph's `lineage(of:)`, the order rows are read in, where `:is-a` asks only reachability (`graph.parents`,
  transitive: no order).
  `:edge-to(S, is-a)` stays direct.
  A `queryTextFormat` for `TypeLink.mediaType` reads an entry as its type's title (`TypeGraph.names`; a gone type stays its id),
  so `[is~="Person"]` and a row's `is` read titles; `.Person` is refused toward `:is-a("Person")`.
- `:is-a` writes as well as reads (`IsAFit`, `Engines/TypeQueries.swift`, the `makes:` of `TypeQueriesPlugin`'s relation,
  which Queries' `fit` calls with the alternatives of the word's argument: [queries](queries.md)): `:is-a("Task")` adds Task to a shape's `is`,
  at the end as adding a type adds it, so a shape made where only Tasks are accepted is one.
  A type is named by its title (folded as a title is, with a kind said before it if there is one) or `#id`;
  a title more than one type has names none (nothing is written: which is meant is no one's to say, and `#id` still names one),
  and of several alternatives the first that names a type the shape may be is the one written.
  Nothing is written for a kind that holds no `is`, a shape already of any type an alternative names (however far: of a type built on it counts),
  a shape that is no type, a gone type or a pill, a type its role may not take (`TypeRole.offers`: an arrow's relationship types, a plain shape's plain types),
  the shape itself, or a type that is the shape in turn (a cycle).
  The type goes in as `editor.addType(_:to:)` (what `addTypeLink` does to a record, a note with no title and a value there titled once as its field titles it).
  It reads `TypeIndex.graph` and the editor alone.
  A path into a note's values is written typed by the field (`FieldFit`, the `makes:` of the `fieldValues` path check, over the chain of the note's `is`;
  so after the type is given): text stays text whatever it looks like, a number is a number (whole for an integer),
  a choice is the choice as spelled (`i` finds it), a day or an instant, a yes or no; a member through a group, another type's fields or pairs is walked,
  and nothing is written for a member no field names, a list or a group itself, a value the field doesn't take or a note of no type.
  TypeQueriesTests' `isAFitTests` and `fieldFitTests`.
- `FieldChecks.check(of:reading:)` ([checks](#checks)) is what a run's shapes are checked by.
  `FieldChecks.drawn(_:written:reading:)` adds what a statement wrote: `DrawnFields` is the `check`,
  the `unnamed` members and the types' titles in the list's order (`Untitled` for one with none).
  `FieldBook.unnamed(in:types:)` (public) walks a written object beside `fields(types:)`, `members(of:)` and `item(of:)`:
  a key no field names is an `UnnamedMember` (its `FieldPath` and the row it sits under, nil at the top; a list's item names its list's row), never looked into,
  so a member under it is not listed twice; it looks into a group, another type's fields and a list's items and no further (pairs, `Other`, an either,
  a plain value, a `$ref` to a gone type or to a part of one); a member written `null` is never one.
  `drawn` leaves `unnamed` empty while any type of the shape's chain is gone, however far up (`Resolved.gone`:
  its values are kept and not checked) and for a shape with no types; `FieldValuesPlugin` says that one itself.
- `FieldValuesPlugin`'s one `drawReports` closure declares the members `is`, `endOf`, `fits` and `relates` and adds them (`RelationshipDrawReport`,
  `Engines/RelationshipDraw.swift`) to the row of an arrow a run draws, restates or deletes, and of a relationship type,
  with the warnings of an arrow that says nothing: what they say, and when, is in [relationships](relationships.md#what-agents-are-told).
  A misfit is drawn and its `problems` come from `FieldChecks.drawn` over the run's own graph.
- **Formulas** (`AgentFormulasPlugin`, id `agent-formulas`, `Engines/FormulaDraw.swift` and `FormulaQueries.swift`,
  a plugin value of its own after Formulas and Draw, so a list without Formulas leaves it out).
  `formulas: {"averageOrder": "avg(orders.total)"}` is a `drawAttribute` that writes `schema`, `formulas` and `fieldValues`.
  On a type (`writtenOnType`) each field's formula is set (`TypeFormulaBook.text`), `null` takes one off and leaves the field,
  and a name that is no field's key nor what one is called becomes a field, in the order written: one a type it builds on has (by its key,
  then by what it is called) as that type says it, less its formula (`SchemaFields.repeating`), else a new one (`SchemaFields.adding`,
  a name written as a key being the key itself) of the kind the formula most likely comes to, else text.
  On any other shape (`writtenOnOne`) they are that shape's own: under the key of the value so called,
  its types' first and then its own (those the statement leaves it: at the second writing the file has what the first made, which knew no type the run draws),
  names told apart by letters and digits (`OwnValues.plain`), else the name if it is written as a key, else its key (`SchemaFields.key`);
  each takes the place of what was typed there, but for what its own statement types, and stands over its type's.
  An edge takes them as a shape does.
  `:typed-over`, `:typed-over("total")` (`TypedOver`, `FormulaQueries.swift`) is a shape with a value or a formula of its own where a type of it gives a
  formula, never a type's own note: it reads the shape's record and the file's types as values (`FieldBook.typesAsValues()`, kept until `chainRevision` moves,
  the fact's revision too), never an answer, so a standing query asks it of the shapes a commit changes; a name nothing gives matches nothing and says nothing.
  Values of a shape's own stand in the order the script says them, its `fieldValues:` and `formulas:` as they are written (`registrar.drawOrder`,
  in `FieldValuesPlugin`: `OwnValues.keepOrder(in:was:given:coming:)`); `fieldOrder` is unlisted, so no script writes it.
  A value written where the shape has a formula of its own is kept, and the draw warns of it as it does of one over a type's (`FieldValuesDraw`),
  and of a value said beside another that reads the same (`line total` where the shape has `lineTotal`), since `fieldValues:` takes each name as it is.
  On either, two names of one value in one object, and one name twice, are refused; `null` for a name that is no value's, or for a formula a type gives it,
  changes nothing and warns.
  Names are bound keys first (`FormulaIndex.bound`), and one kept already stays what it was,
  unless its shape is called something else by now and another is called so (`meant`).
  A formula that doesn't read is `bad_formula` with its column; a `$` name and a kind that takes none are `invalid_value`;
  what reads and is wrong (`problem(with:for:)`) is a warning with what was meant as its `hint`, and so is, once the answers have come,
  a slip that only working it out found (`FormulaAnswersSaid`'s `warnings`: of the types and the shapes the run drew), each said once.
  The type's text is left as it was where what is written says the same, so a run again is `unchanged`.
  `computed` (`FormulaAnswersSaid`) is, on a shape, what it shows that is worked out (`FieldBook.shown(of:)`), blanks left out,
  with what its own values did to a formula in `problems` (never a slip, the type's, nor a wait); on a type, for each of its formulas,
  the shapes it shows on (`shapes`), the ones with no answer counted (`blank`), the first five others by title (`first`),
  the first five it has something wrong to say of (`wrong`) and how many have not been answered yet (`pending`), each left out with none;
  an arrow is said by its ends (`from`, `to`) in a title's place.
  A `fieldValues:` member a formula gives is kept and warned of (`DrawnFields.workedOut`).
  Queries read `formulas.table` (`queryShownValues`): `[fieldValues.averageOrder>50]` finds what is typed and what is worked out,
  rows have `computed` and a shape's `formulas` as a script writes them (`queryReading`, `FormulaQueries.written`: each one's text, no names' ids, no draft),
  and the service `FormulaQueries` passes on which slots moved as answers land.
  What `--ask` is told of a field a formula fills (`FileFields.text(for:)`) says `worked out` after its kind,
  and its prompt says a query tests it as a value typed and that a sum is `canvas calculate`'s ([queries](queries.md));
  `canvas calculate` is [formulas](formulas.md)'.
- `FieldClass.word` is how a problem's class is said (`needed`, `wrong`, `warning`).
  A `FieldProblem` becomes a Queries `ShapeProblem` in the word plugins, `FieldValuesPlugin` and `TypeQueriesPlugin` (`field` the path's first key,
  `path` its JSON Pointer, both nil for a rule across fields).
  `:incomplete` (Validation's word, `ValidationQueriesPlugin`) lists a shape's issues of the third level as its rows' `problems`, `class` `needed`:
  the ones Types' rule over values handed Validation from this check.
- `FileFields` (`editor.fileFields`, `FieldBook.fileFields`, kept until `chainRevision` moves) is what every type of the file says of the members a note's
  values can hold, by key at each depth: the union of each type's own fields (`fields(types: [t])` with `source` `t`; a `$`-key is a directive, never one),
  a group's members, another type's fields' and a list's items'; a step past a plain value leads to nothing, past pairs, `Other`, an either,
  a `$ref` to a type that is gone or to a part of one, or beyond six levels, to anything.
  `unknown(_:)` is what `TypeQueriesPlugin` answers `queryPathCheck(attribute: fieldValues)` with:
  the first member of a path nothing of the file can hold and the members that could be there,
  nil while any note lists a type that is gone (`TypeIndex.listsAGoneType`: its fields are unknown, and its notes' values are kept),
  and for a name at the top the plugin asks `OwnValues.names(in:)` too (what shapes of no type hold and what shapes' own formulas fill: one walk of the file,
  made only for a name no type has), so a typo in `[fieldValues.stauts]` is the query's `unknown_field` warning.
- `FileFields.text(for: question)` is what `--ask` is told, as `<fields>` (`TypeQueriesPlugin`, `queryAskFact(tag: "fields")`):
  a line for each titled type (made once, kept with `FileFields`): `Title: key "name" (kind), …`, `Title builds on Parent: …`, `Title: no fields`;
  a relationship type's line says `relates A to B` after its name (and `builds on`), A and B the titles of the types at its from ends and to ends joined by
  ` or ` (the ends its arrows are judged by, `sides(of:)`: one with none of its own says those it takes, while its `; rows:` clause is its own ends' alone,
  `ownSides(of:)`), `anything` for a side no end names, `an untitled type` for an untitled end type,
  and ends with `; rows: Person "jobs" (only one), Company "staff" (needed)`: for each row its ends give that has a name typed on an end's arrow or a flag,
  the end type, the name in quotes and the flags in parentheses (a derived name is not sent; no clause when no row has either),
  the end types' titles and the typed names among the line's words for ranking; an untitled relationship type is told as `#` and its id,
  an untitled plain type not at all; the quoted name only where the field's own `title` is another than the key's words (`FieldName.words`);
  the kinds in `FileFields`' words; at most 60 fields a type (`, +N more`) and 8,000 characters, types ranked by a word the question shares with the title,
  a field's key or its name, then by how many notes are one, however far (`TypeIndex.allInstances(of:)`: never a type), then by title,
  whole types dropped from the end and the rest named on `and N more types: A, B` while that fits, then `…`.
  Never a value, and of an arrow only what is typed on a relationship type's end and its flags.
  Made again when `TypeIndex.stamp` moves (a type's schema, name or own types) or the relationship index's `revision` does (an end drawn,
  taken away or re-aimed, its words or rule edited, a mark flipped): `FieldBook.fileFieldsKept` holds `(stamp, revision)`.
- `FileFields.instancesText(for: question)` is what `--ask` is told of which shapes are of which type, as `<instances>` (`TypeQueriesPlugin`,
  `queryAskFact(tag: "instances")`, after `<fields>`), since without it the model took every note for a type's (it called "coaches" unanswerable for want of a
  coach type, and put plain notes in a Student type that fit them): a line for each titled plain type with a shape of it, however far (`allInstances`,
  as `:is-a` finds them), `Pet: "Bubbles", "Finn", and 4 more` (titles in quotes as the language writes one, by title, 20 a line),
  in `<fields>`' order of types; then `Of no type:` and the titled notes of the kinds that can be of a type that are of none and are no type,
  on every board the app can show, those sharing a word with the question first, then in the boards' order, 20 and `and N more`; 4,000 characters at most,
  whole lines; empty with no titled plain type.
  Read afresh at each question (one walk of the file's shapes on the main actor: a note given a type, or renamed, moves no stamp).
  Titles only, which `<titles>` sends already: never a value.
  QueryPromptTests hold it on the story, and the eval's school board (`QuerySchoolBoard`) what the model does with it ([queries](queries.md)).
- `FileFields.connectionsText(for: question)` is what `--ask` (and every translation: a reference's words,
  `/query`) is told of how arrows join the file's shapes, as `<connections>` (`TypeQueriesPlugin`, `queryAskFact(tag: "connections")`, after `<instances>`),
  since without it the model couldn't follow a phrase across an arrow ("the member's district" went from 0 of 4 answers to 4 of 4 in the chips' live check):
  a line for each pair of ends of the file's connections (Topology's resolved snapshot, an arrow through a pill read as into what it stands for),
  `Person → Company: 2 Employment arrows`, each end its first type's title (`an untitled type` for one with none), else its kind,
  then how many and the arrows' own type when they have one; ends that are types themselves left out; most first, then by name, 30 lines at most;
  empty with no connection.
  TypesTests' `FileFieldsTests` and QueryPromptTests hold it; the prompt's bullet for it is `Shipped/ask-prompt.txt`'s,
  evaluated in `scripts/query-prompts` round `connections-1`.
- `canvas measure` and `canvas draw`'s own handling of a note's values are [command line](command-line.md)'s:
  draw joins a statement's `fieldValues` with what the note holds, member by member, and its result and warnings say what each shape's values still need and
  what is wrong (`FieldChecks.drawn`, above); `canvas measure` reads the types of the board in front,
  so a tool can size a typed note with its rows before it draws it (`namesBeyond:`, laid out over that editor's own context,
  with a warning where an `is:` names nothing), and reads the script's own edges too, so the types,
  the ends and the notes of one script measure as a run of it draws them.

## The model

Types asks the model for three things, each from the person's text: the schema from the words and the words from the schema,
which words say which part of the schema (the highlights), and a note's values from its words (the fill).

- The sync: `TypeSync<Schema>` (`editor.typeSync` for a type's, `TypeSync<TypeSchemaProperty>`) keeps a shape's words and a `SyncedSchema` property (one whose
  value is a `SchemaText`: the property it writes, the prompts it sends, `SchemaSyncPrompts`, its update step's name,
  and whether the shape's name is the schema's, `namesTheShape`) in step through `editor.languageModel`: only the person's edits sync (not its own write,
  a board read again, a move, a lock, a rename, an agent's write, `ChangeSet.byAgent`, which is taken as in step),
  on a commit (editing the words ended however it ended, `editingDidEnd`, an edit still waiting committed the next turn;
  ⌘↩ or the keyboard leaving in the panel's JSON) or 3 s after the last (`TypeSync.idleDelay`, `editor.scheduler`),
  the wait held while the JSON's completion list is open (`completing`); words that changed rewrite the schema (whole: past 34 KB never sent,
  "Schema too long to rewrite", `TypeSyncFailure.tooLongMessage`), else a schema changed in meaning (its root `"title"` left out of the comparison) rewrites the
  words; never for text that isn't a JSON object, a read-only shape (`editor.isReadOnly(inFile:)`, asked as the sync starts and as an answer lands),
  or a shape with no fields and no words; with no model at all (a plugin list without LanguageModels) a side to write fails,
  saying `No language model` (`TypeSyncFailure.noModelMessage`, no Retry).
  A shape seen for the first time is in step, but words over a schema with no fields, never answered, are ahead;
  a shape the person makes a type (`/is-a type`) waits as an edit does and is committed on the scheduler's next turn (an undo or a draw in the make's turn lands
  first, and a shape that is no type then asks nothing): the read starts at once, with no 3 s wait.
  A rows' spot reads the sync through `onSpotChange` (told a shape's id for each status change and each flip of the wait),
  `isWaiting` and `hasAnswered` (its words at the last sync are not empty: a read has answered).
  The name: the type's title goes in as the root `"title"` of each schema sent (`TypeNaming.titled`, unless the schema has one the person typed),
  the model's comes out of what it writes back (`TypeNaming.untitled`), and an untitled shape is named by it in the same step.
  While a call is out the side it writes is read-only (the JSON, `detailUpdating`; the note's editor, read-only and faint, showing what lands);
  its answer is dropped if that side changed.
  The file closing (the editor going, and the sync with it: the `isolated deinit` of its `SyncShapes`, a class apart and not generic,
  since Swift's optimizer crashes on an isolated deinit of a generic class built for macOS 14) cancels every call out and every edit's wait,
  so none runs on spending tokens on an answer nothing lands.
  Its write is a step of its own ("Update Schema", "Update Text"), on the shape's board shown or not (`transact(on:)`),
  the words through the kind's `TypeWords.write`; undo and redo start nothing (`restoredStep`) and the pair last synced goes back with the steps
  (`UndoParticipant`).
  Its status (`TypeSyncStatus`, `TypeSide` `.words`/`.schema`, `TypeSyncFailure` and its remedy) shows under the JSON ("Updating schema…", "Updating text…").
  What it asks is `SchemaPrompts` (the file name, constant names and prompt literals byte for byte, since `scripts/schema-prompts` parses them;
  they still say "prompt" for the words): the small model at `medium`.
  A system prompt is `SchemaPrompts.system(_:schemas:relationship:formulas:)`: the direction's base,
  then what it says of titles (`toSchemaTitle` and `toSchemaNewTitle`; `toPromptTitle`), on every request, then what it says of formulas (`toSchemaFormulas`,
  `toPromptFormulas`: [the words that ask for a value worked out](#formulas-on-a-type)), only in a request that has some to say or to write,
  then what it says of other schemas (`toSchemaReferences`, `toPromptReferences`), only in a request that names some, each a blank line apart;
  highlights get no titles.
  A rename keeps the field's key and puts the new name in the field's `"title"` (the words are written by it);
  a word the prompt gives as a part of the thing ("its @Address") or as a bare `@` word is a `$ref` to the type's word,
  and a phrase that relates the thing to it ("is in a @Layer", "links to", "points to", "refers to") writes no property and stays in the words through every
  rewrite (no literal the model reads names a pointer, a link or a `contentMediaType`: `pointer-like` fails any answer that writes one);
  a `$title` (`{"x-canvas-formula": "make & ' ' & year"}` or one field's key, last in `properties`) is written on request,
  and for a new type whose first field is plainly its name, and the words say nothing of one the person never said;
  an `if` names its field under its own `properties`.
  Tests pin the text without a model (`promptTests`: each JSON example in it parses, the `$ref` the prompt shows reads back as the type's id,
  and no references or title literal names a pointer).
  The model never sees an id: each type the texts name is `@` and a word (`SchemaReferenceNames(words:schemas:name:isType:)`),
  a mention of a type its word and a `$ref` that word as its URI; a mention of a shape that isn't a type reads as its label, words.
  Words that are a JSON object never go to the model as a prompt (at every edit and when a note first becomes a type):
  when words that changed parse as one (`TypeWordsSchema.schema(fromWords:)`: no mention in them) they are the schema as written, in one "Update Schema" step,
  none if it already says so (`adopt`), and the words are then written from it, as when a note becomes a type, the pair said to have been these words over `{}`;
  that request has no `<prompt>` (the model writes the words from nothing), and its answer's preamble is judged against no words.
  JSON still being typed (`{`, then `"` or `}`, or only `{`) asks nothing; words in braces that are no JSON (`{name, age} for each guest`) are a prompt.
  With no key the schema is the JSON and the rows show, the status asks for a key, and one saved asks for the words.
  The words are answered inside `<answer>` and `</answer>` (`SchemaPrompts.answerTag`; the schema is answered bare, as ever),
  and only what is inside them is the words, since Haiku sometimes opens with a remark and asking it not to made that worse (`parse`, `tagged`):
  the last complete pair, trimmed; after an opening tag never closed, what follows it; with no tags the whole answer, as before;
  `NO_CHANGE` judged outside the tags (first word or last line) and inside them; tags with nothing in them a failure.
  `<answer>` and not `<prompt>`, the request's own block, which a remark names ("There is no <prompt>, so I write one").
  A rewrite of the words that reads like a preamble, a fence or `NO_CHANGE` inside text is unusable,
  unless the words it replaces read so themselves (`SchemaPrompts.parse(_:_:words:)`): a note that begins "Here are the fields" is a note.
- The to-schema system prompt is its base, the two titles literals, and, only for the words of a relationship type (`record[RelationshipProperty.self] == true`,
  passed by `TypeSync` as `relationship:`), `toSchemaRelationshipType`, then, only for a request that names other schemas,
  `toSchemaReferences` (`SchemaPrompts.system(_:schemas:relationship:)`).
  The lite eval of the relationship phrases failed `s_reltype_vague` 0 of 3 (for the one word "employment" the model wrote an `employer` field) and no wording
  of the references could say that a type is a relationship, so this is the ladder's last rung: it says the type describes a relationship between two things,
  that who or what it relates is drawn as arrows and is never a property, and that the properties are only what the relationship itself holds.
  The to-prompt direction is told nothing of it.
  `evals.py` sends it for the cases that say they are a relationship type's (`relationship` in `cases.csv`, set in `gen_cases.py`:
  the `s_reltype_*` cases) and its `--check` holds that it is sent after the titles, before the references, to those and no other;
  `promptTests` pin the text and the order, and `syncTests` that the sync sends it.
- A pill in a type's words that names another type offers `Relate to <Type>` on a click (IsA `RelateOffer.swift`, a face asked before Mentions'): one click,
  one writer (`newRelationshipType`), no model asked, neither the words nor the schema of either type changed;
  [relationships](relationships.md#relating-from-the-words-the-offer) holds when it is offered and what it does.
  The sync, the highlights and the `$ref` completion ask `TypeIndex.canBeEmbedded` of a mention, so a relationship type is never a mention-as-type.
- Highlights: a prose map of the words into the schema (`SchemaTarget`, its guide `SchemaPrompts.highlightsGuide`,
  `highlightsReferences` its context when the words name types), asked once the shape is drawn in full and in step,
  read through `ProseHighlights` (generic over a target whose addresses are JSON Pointers, keyed by shape and target: the texts as the model reads them,
  made once per text, and the map moved onto the drawn text, `MentionReading.drawnRange`; `forget(_:)`, `forgetEverything()` in debug builds).
  A kind's render calls `context.fillTypeHighlights(of:in:)` with the placement it draws its words in, between its fill and its text (a note's),
  which costs one added-value lookup on a shape that isn't a type: a field's pale blue, a rule's pale amber (`TypesStyle`).
  Resting the pointer on them shows that part of the schema, or of the type a `$ref` names, in the core's popover:
  on the canvas through Selection's `shapePopovers` (`TypeHighlights.popover(at:on:in:)`),
  in a note's editor through `EditContext.hoverPopover` (the editor asks `editor.types`).
- The fill (`FieldFill`, Sync `FieldFill.swift`, `editor.fieldFill`, an `EditorService` and `UndoParticipant` registered after `FieldWriter`;
  the Sync part uses Fields for it): a shape of a type has its fields filled from its words by the model (a note's text, an arrow's label,
  a subboard's description; a frame has none), one way, where it autofills (`TypeIndex.autofills`),
  the owner's ask of 2026-10-21 ("the feature card should use a prompt like the json schema gen one to fill out this object").
  Its write, as a sync's, is the app's by itself (`editor.byItself`, [undo](undo.md)).
  What starts one is the person's edit of the shape itself, never an agent's write (`byAgent`), undo or redo, a board opened or read again,
  or a change to its type (which would ask once for each of its shapes): its words changed (filled once editing ends, `editingDidEnd`, else `idleDelay`, 3 s,
  after the last change), a type given to it (`is` gains one) or its own say turned on, both read on the scheduler's next turn from the words whole,
  and editing it ending with words that were never read over fields none of which holds a value (a note written before its type had fields).
  Nothing for a type (its words are its schema's), a read-only shape, empty words, or types that give no fields; with no model at all it fails saying so.
  The model is told the fields (`fields(_:book:)`: a JSON Schema object of the fields in row order,
  another type's fields written out in place of a `urn:uuid:` reference, two deep), what they hold, today (`FillPrompts.day(of:)`,
  the weekday and the day in the person's calendar; `FieldFill.now` is the clock a test sets) and the words, mentions in both as their names,
  with the words the values were last filled from (`filled`, by shape; a shape seen first is taken as filled from the words it had when the person first edited
  them; a fill from the words whole sends none, and takes nothing away): what changed between the two is what it is asked for.
  Its answer is the changes (`FillPrompts.parse`: a JSON object, unwrapped, `NO_CHANGE` none; a refusal is "Model declined" with no Retry,
  anything else unusable), written field by field (`FieldValuesMerge.merged`, moved from Engines to Fields for it: a group member by member, a list whole,
  `null` taking a value away, empties pruned) to the shape's fields alone (a key no field names passed over) and only where the person left the value as it was
  sent (theirs stands), through the one writer (`FieldWriter.fill`: one step, `Fill Fields`, on the shape's board shown or not, `transact(on:)`,
  never joined to another, a title from a field written in the same update, nothing shaken).
  A shape locked, made a type or turned off while the call was out takes nothing.
  Words typed while a call is out wait and fill once it lands, against the words it asked about.
  The words each shape was filled from are kept as services hear the write (`writing`), so the step holds the words before as it begins and these as it ends,
  and go back and forth with undo; undoing a fill leaves the words ahead of the values, and nothing reads them until the person edits them.
  Status (`FieldFillStatus`: idle, filling, failed with a `FieldFillFailure` and its `TypeSyncFailure.Remedy`) is observed a shape at a time (`status(of:)`);
  a sign-in in Settings retries the shapes that failed for want of one, and the file closing cancels every call and wait (`FillShapes`' isolated deinit).
  While a call is out the note's empty field rows draw a bar of the reading bars' gray where their `add …` words would be (`RowsValuesDrawing`, `isFilling`,
  an unobserved read; a status change redraws, nothing moves).
  What it asks is `FillPrompts` (Sync `FillPrompts.swift`: the system prompt a raw literal byte for byte, `fill_evals.py` reading it): the small model at
  `medium`,
  4,096 tokens, no temperature.
  FillTests' `fillTests` and `fillPromptTests` hold it over memos with a scripted model.
- `scripts/schema-prompts` (`evals.py`, `highlight_evals.py`, `fill_evals.py`, `formula_evals.py`, their cases, `evalkit.py`, what they share (the key,
  a literal and a setting read out of the Swift, the call, unwrapping), and a README that says how to run them and what each round found) are the lite evals of
  the prompts (`formula_evals.py` reads the three formula literals and sends `reads` as `FormulaReads` words it, which its cases write as data): read the Swift,
  so there is one copy, and never run by a test or without the lead (no key is printed: `--check`, which `evals.py` runs with a self-test of every check,
  returns before one is loaded).
  Each runs as a mise task (`eval:type-prompts`, `eval:highlights`, `eval:fill`, `eval:formulas:schema`), and `eval:check` runs their `--check`s.
  A prompt's change reruns every case; a new check is shown able to fail in `selftest()`; `evals.py`'s `parse` copies `SchemaPrompts.parse` (the words read from
  their `<answer>` tags, the tag's name out of the Swift), and `selftest()` reads the answers `promptTests` reads,
  so a change to how an answer is read changes both; the new cases go in `gen_cases.py` (then `python3 gen_cases.py`) and `highlight_cases.py`,
  never in `cases.csv`.

## The gallery and tests

Read [testing](testing.md) first.
Every test over a kind goes through `Memo`, the tests' own box of words, so Types is shown to need no note;
the shipped list's tests (CompositionTests) hold what needs StickyNotes, Clipboard, the canvas view or a socket.

- TypesTests: every test over `Memo` (`MemosPlugin`: titled, mentionable, `typeWords`, `canBeType`) with `typePlugins(model:)` (a scripted model always;
  `SCHEMA_LIVE=1`, which test.sh never sets, runs `liveTests` against Claude), `typeRecord`, `addType`: the JSON reader, caret,
  completer and meta-schema as they were (`readerTests`, `caretTests`, `completionTests` with a type's `$ref` targets and `extra`,
  `metaSchemaTests` pinning the media types offered, `fieldTreeTests`); the sync (`syncTests`: both ways, timers, completing, failures, too long, read-only,
  an agent's write, the name put in and taken out, an untitled type named, a typed root title kept, a rename asking nothing, `/is-a type` waiting,
  JSON words made a type asking for the words, an agent's or undo's type in step, Remove Type dropping its call,
  the file closing cancelling a call out and an edit's wait), the prompts (`promptTests`), undo (`undoTests`), boards not shown (`schemaBoardsTests`),
  the panel (`panelTests`, `panelCompletionTests`, `TypePanelWindow`), highlights (`highlightTests`, `highlightShownTests`), references (`referenceTests`,
  `referenceNameTests`, `referenceSyncTests`, `referenceShownTests`), `makeType`, JSON words as the schema and Remove Type (`commandTests`, with `Slip`,
  a kind that can't be one and one refused without `typeWords`), the index (`indexTests`),
  the rules and reading (`ruleTests`) and the words' write (`wordsTests`); the fill (`fillTests`, `fillPromptTests`: `FillBench`,
  a fixed today) and `autofill` (`autofillDirectiveTests`, `autofillStepTests`, `autofillPanelTests`).
- What keeps TypesTests' CPU down (it is among the largest executables): `typeEditor`, `rowEditor` and `rowFieldEditor` take their `model` as optional,
  and with none and plugins that are structs with no stored property (Pockets, Bonds, Relays, RowSlips,
  Echoes) every editor of a list is over the one registry made for it (`typeRegistry`; a registry is frozen); a test that hands a model, or a plugin with a log,
  a probe or a switch of its own (`FreezingPlugin(log:)`, `Contributor`, `SlipsPlugin(words:…)`), gets a registry of its own.
  The seeded runs that hold a kept answer to a second editor opened on the same file (`relationshipAgreementTests` and the rules' seeds,
  `relationAgreementTests` and its kin, `neededFieldAgreementTests`, `relationRuleVerdictTests`' far changes) open it through `FreshReads`
  (`RelationshipFixtures.swift`): a step that leaves the file as one of the last three had it is given the editor that read it then,
  with a `Memo` of what the pure check said of each arrow, note and shape (functions of the file),
  and the comparison with the run's own editor is made at every step all the same.
  `relationshipRunFuzzTests` makes each seed's run once for the three tests that hold different respects of it (`manyStands` shapes the writes).
  A test that scans a render for colors reads it through `PixelColors` (`Support.swift`), each distinct pixel value converted once,
  not `colorAt` pixel by pixel.
- TypesTests' `isAPropertyTests`, `isAEdgeTests` and `typeLinkTests` (over `Memo`, which is `typeable()` too; `instanceRecord`/`addInstance(_:of:)`, `typesOf`;
  a local `Echo` that stands for the shapes it cites): the property (declared, opted in, the report line,
  `typeable()` holding `autofill` refused without `typeWords` and `typeable(fillsFromWords: false)` not, the schema's `text/x-canvas-type` and `uniqueItems`,
  saved as the bare ids in order and read back, empty is none, `ShapeID` not `ShapeNaming`, a copy renaming the ones copied along and keeping the rest,
  a delete leaving names dangling and undo whole), the edges (one per entry in the order of the list, slot `is`, followed commit by commit,
  forwarded through a stand-in, a move reading no record), and the index (three boards, each commit, a move reading nothing,
  a shape moved to another board and a board taken and brought back, the lineage in one order with cycles and a deleted type, `affected(by:)`,
  names live and missing and heard by their readers, a file put in place).
- TypesTests' `rowFormulaTests` (over `Shop`, customers and the orders each placed, with the formulas plugins and `TypeFormulaRowsPlugin`: the answer,
  its kind's reading, nothing before it, a slip's trouble, what a landing builds again and what it keeps (`rowsShown`),
  the numbers written one way (`shapesRead`), a type's formula row, the extent at any width (falling as the width grows) against the ink the rows draw,
  the places against the pixels, a lit value's look, `FieldBook.worked`) and `fieldFindTests`' number found as written and as its digits;
  CompositionTests' `formulaRowsShippedTests` (an answer's stop in a note being edited, the light, a part in a locked note and on a type's note, VoiceOver,
  the pointer on it) and the gallery's `formulaStates` (`GalleryFormulas.swift`: the Customer board, lit by hand, a type's formulas beside, under and wrapped,
  a slip, widths, trouble, the numbers, zoomed out).
- TypesTests' `indexTests` also hold that a type whose own `is` list changed is told (`onChange`) and an instance whose list changed is not,
  and `admits` over `reaches`.
- TypesTests' `fieldValuesTests` (over `Memo`: declared and opted in with no `readOnly`, a kind that isn't `typeable()` (`Pocket`) without it,
  saved as the object it is, the table of empties at any depth read, made and set, a record of only empties holding none, a write and its undo);
  `PersistenceTests` its fixture and the kinds that hold it; CompositionTests' `drawTypesTests` the draw and query of it.
- TypesTests' `wordlessTypeableTests` (`WordlessTypeableTests.swift`, over a wordless `Folio` kind that is `typeable(fillsFromWords: false)`:
  it takes a type and holds values the field writer sets, no `autofill` and no model asked; the rules of a relationship's ends checked on it with no rows drawn,
  Needed amber and Only one an error) and IsATests' refusal test (`typeable()` holding `autofill` refused without `typeWords`,
  `typeable(fillsFromWords: false)` not, `canBeType()` still refused).
- CompositionTests' `TypedContainersShippedTests.swift` (Suite "Typed frames and subboards", over the shipped list:
  the chips above a frame's tab and after a subboard's pill and their menu, each chip a part ⌥Tab reaches whose press pops it,
  Is a ▸ and `/is-a` on both (the command bar's, a subboard's Description line), the panel's tabs and Fields through the one writer,
  Needed and misfit issues with no rows drawn, a type's color, VoiceOver, a subboard filled from its description and a frame never,
  draw's `is:`/`fieldValues:` and queries, turning a frame into a subboard, copy and paste, and the issue list's first value of each in its fields' order).
- TypesTests' `isACommandTests` (the command: a choice command offered on a note-like shape, a type or not, never on a kind with no `is`;
  the order of a memo's commands; its rows (`Type`, the types by name, `Untitled` last, the preferred first type, what it leaves out,
  including a type on another board; `/is-a type` typed into the real list has the `Type` row alone, never `New type “Type”`);
  each pick one step with undo exact, a stale pick doing nothing, a type that is also an instance, nothing on a read-only shape, the plural forms,
  opening the list over a thousand types (`CPU` under 25 ms in debug; some 8 ms), `addTypeLink` and `removeTypeLink` on a shape on a board not shown;
  for the shapes selected, through `commands(for: .selection(ids))`: three memos' rows and a pick to all three in one Add Type, undone whole,
  a type some already are counted `2 of 3` (and one a shape is through another), `Type` and `Relationship Type` only while every shape can be one and none is,
  New type beside three memos (one note beside the box around them, all three made one of it, one step), a bond and a memo (the role partition,
  each type `1 of 2`, no New type), two bonds (New type as a relationship type), an arrow that is an end (counted, given nothing, no New type),
  a frozen memo left out of the shapes it acts on, one memo's rows the same through its text and a selection of one,
  a type's own note asked on its own and a shape some list still names (a type taken away) too,
  sixty random worlds holding the rows and a pick to each shape's own list (`typeChoices(for:)`) summed,
  and a thousand memos in twenty lists asking the index twenty times, `choicesAsked`), `chipTests` (the chips: one per type in order after the title,
  light in the type's color, none on a type that is none, live titles and renames, a deleted type's dashed chip and undo, "+N",
  each menu's items and what they do, read-only, none at 30%, a click with the pointer) `typePillTests` (the pill: solid in the type's color with the mark,
  untitled gray and dimmed, plain after Remove Type, two types of one title apart in color) and `typesPanelTests` (`TypePanelWindow`:
  the tab's coming and going, a row's click and its minus, read-only); ArrowsTests' `labelTypeTests` (`/is-a` in an arrow label in an unshown window over
  `Gloss`, a fixture box that `canBeType()`; its chips above the label) and CompositionTests' `typesShippedTests` (`/is-a` and a type picked in a note's editor
  and an arrow's label (no `Type` row) in the app's canvas view, a copy renaming a type copied along,
  `/is-a co` with a Company type in the file listing Company and then `New type “Co”`, `/is-a` on ten notes selected with a frame (the frame not one of the
  shapes it acts on) and `New type “Feat”`: one note, ten Feats, one step, `canvas draw` with `is:` and a query by the `is-a` edge).
- TypesTests' `isAMenuTests` (over an `EditorHarness`, reading the menu with `secondaryClick(at:)` and `outline`, choosing with `choose("Is a", "Person")`:
  the submenu's items and line, the checks, one step for three selected and undo exact, `Type` as Make Type and Remove Type,
  a type listed when a shape may be it, no `Type` for a kind that cannot be one, none for a selection with a shape that holds no `is` (a kind that isn't
  typeable), none where empty, and read-only shapes shaking while the others change), and CompositionTests' `typesShippedTests` hold Is a ▸ beside Lock in a
  note's menu, an arrow's and a frame's (the plain types, no `Type`), and a locked note's.
- TypesTests' `fieldPathTests`, `fieldNameTests`, `fieldKindTests` (one case for each kind of field: its kind, label, `hasMore` and `opensOnType`,
  and the type's note's column over the `everyKind` fixture), `fieldAccessTests`, `fieldTextTests` (pinned to `en_US` and `en_GB`), `fieldSummaryTests`,
  `fieldCheckTests`, `rowListTests` and `fieldStubTests` (the file's name is its first form: the writer's steps and refusals, typing's redraw,
  the card request as a value, each service present with Types and absent without): the shared vocabulary above, all over `fieldEditor()`.
- The shared fixtures are `FieldFixtures` in CanvasTesting (strings and fixed ids only, so every test target reads the same: Person, Address,
  Employee and Order as the gallery draws them, `everyKind` with nine fields in each of two types, `wide(_:)`); `fieldEditor()` in TypesTests (a free function,
  also `FieldFixtures.fieldEditor()`) puts them in an editor (Employee a Person).
  The gallery's states are one array for each part (`rowStates`, `valueStates`, `panelStates`, `cardStates`, `checkStates`, `titleStates`), beside the look's.
- TypesTests' `fieldBookTests` (over `Memo`: the rows of a note that is an Employee, one resolution for 1,000 notes with one list and another for the same types
  in another order, the stamp moving for a type coming, going, written or given types and not for a rename, an instance's types,
  a move or another shape's words, broken JSON and JSON that was never JSON, `members(of:)` through a group, `#/$defs` and a type's `$ref`, `item(of:)`,
  a file put in place, the service's being there only with Types, and the index's `lineage` as the order the book reads in).
  The book answers from the committed index: a type staged in the same transaction as its instance (a draw of both) is not in it until the commit,
  so a layout in that transaction is relaid after the commit or given the staged types.
- TypesTests' `chainTests` (pure, over a `Shelf: ChainCatalog`: the reading of a level, the `#` references written out and each case that stops one,
  the `urn:uuid:` kept, Person and Employee and Speaker as the board draws them, a restated field's place, gone types, the rules,
  directives and the composed schema checked by the core's validator, and 200 random graphs against a lookup).
- TypesTests' `schemaValueTests` (order kept at every depth and part of equality, a name twice, the core's JSON both ways).
- TypesTests' `orderTests` (`TypeOrder` over values: the empty, one and repeated heads, a gone name, the level order that was not kept (`2, 4, 1, 3`),
  a diamond, a type given after the type it builds on, two lists that disagree, a cycle and the excluded shape, 200 random graphs holding the rules,
  and 300 acyclic ones where C3 often has no order, holding that a shape comes before what it builds on);
  `typeLinkTests`' lineage case is the order on the real index.
- Rows: `rowFaceTests` (clicks: a card asked for with its request, a fold's rows, the options, the plain rows that are the note's, a locked type, double-click,
  zoomed out, Retry and Settings…, Retry at the foot of a type's rows), `rowListTests` (the fold), `rowBookTests` (the extent and the template by list,
  announcements, the trap of a service ahead of Types, mid-transaction, rename, delete, broken JSON, a file put in place, the memo that says nowhere),
  `rowSpotTests` (every state of the spot through the sync, what each lays out; a failed read under a type's rows,
  a row more with no commit and gone once a read answers, `Needs an API key`, too long on a sixty-field type, nothing for a failure to write the words),
  over a second test kind, `RowSlip` (`RowSupport.swift`, `rowEditor()`, `rowFieldEditor()`), which shows rows where the memo shows none;
  `noteRowsTests` and `noteLayoutTests` (StickyNotesTests) on real notes, bitmaps through `renderBitmap`;
  `typesShippedTests` the shipped first minute and a draw reporting the laid-out frame.
- StickyNotesTests' `typeNoteTests`: a type note's highlights under its text, and under its editor pixel for pixel but anti-aliasing; words kept and typed over;
  the editor's popover over it, typing taking it down; the editor read-only and faint while the model writes, showing what lands; ⌘↩ ending it;
  editing ending asking for the schema.
- StickyNotesTests' `paperTests`: a type's note white (light) and 0.92 (dark), at 100% and zoomed out to 30%, the plain note's yellow unchanged in both,
  a type's note white whatever its color, the text's ink and the shadow as a plain note's, Remove Type and its undo switching it,
  the editing view over the white, a titled type's cover a dark ink on the paper, the skeleton's edge (light only, a view point wide at 30% and 10%,
  none on a plain note); CompositionTests' FramesShippedTests a type's note in a frame and in a colored frame at 30% keeping it,
  and `skeletonsShippedTests` holds the type note white at 30% with its title on it and no pill, and in full at 35%.
- TypesTests' `fieldSheetTests` (pure, over `fieldEditor()` and the `everyKind` fixture, the locale pinned to `en_US`): the sheet of a group (a line a member,
  each cell by its kind, `add city`), another type's fields under its chip (inherited first, a gone type the chip and no lines), a list of text,
  numbers and dates with its waiting line (read-only: none, and `None` when empty), a table (names, numbers set right, a member with more as more,
  the waiting line's paths), a list of a type's fields, several choices, pairs (name order, half-typed pairs, a name another has marked),
  an either (the branch the value fits, the other branch empty), a type's note (kinds, dots, chips, `›` only where a member opens),
  the fold (its chip when one type brought every row), the draft (stored index, a line emptied, `reconcile`, pairs),
  the marks of a check handed in (and none for the path being typed), the panel (closed, open, a problem opening it, the person's closing, depth,
  a list of groups as items), the stops of each layout.
- TypesTests' key walks of the cards (`CardWalks.swift`: readers `.form` and `.definition` over `KeyWalk`, `expectCardStops`,
  which holds the cycle to the last but one stop and a step onto the last, since Tab off the last stop leaves the card): `definitionKeysTests` (a Choice,
  its options, add field and both ends; a locked type's card; the Escape ladder; ← →; removing a line by key; ⌘↩; the elements VoiceOver reads),
  `fieldFormKeysTests` (a card of rows, a nested level with the exception recorded, ⌘↩, ← →, removing a table's line, the elements), `arrowCardKeysTests`,
  `relationCardKeysTests`' walk of a row's card, `fieldPanelFormTests`' walk of the panel's form, `fieldCardsTests`' popover.
- TypesTests' `fieldFormTests` (the form in an unshown window over an instance of a type of its own, `FormWindow`, keys by `window.press`;
  the suite is the proof of focus and Tab order): the caret in the first cell, Tab row to row, the form itself first responder on a box and a row with more,
  Return down or in, Esc back and from the top closing, Tab and ⇧Tab off the ends (asked of the host, and back a level inside one),
  typing writing each keystroke (a number kept as typed, a date stored whole), a list (the waiting line, Return, a middle line emptied and put back, Backspace,
  the list written from elsewhere), a table, pairs (a name alone not stored, a name another has marked, the lines kept while the form lives), several choices,
  an either, read-only (no caret, a box and a choice a try that shakes once, none in the panel or on a type's note), a type's note, the check told of the caret,
  the editor's substitutions and a pasted line break, the text's own undo, a value written from elsewhere, the right-click's Remove, sizes, red ink drawn,
  and a change to a type a turn later, an either of pairs and text with nothing stored typed as pairs.
- TypesTests' `fieldCardsTests` (`FieldCards.open` over `fieldEditor()` and a `CanvasView` in an unshown window, so the host's part is the real one; `CardRig`,
  a press as `canvas.pressBeganInWindow` hands it): the card shown under its row with the form holding the keyboard and `openTarget` set,
  `close()` telling the row nothing; which kinds open and which answer false; `Other` selecting the note and turning the panel's tab (Types for a note,
  Schema for a type); the step named for the top-level field at any depth and none for a fold, a type's note or a locked one; `closed` for Esc,
  Return on a blank last line, ⇧Tab off the first stop and a press elsewhere with `openTarget` already nil, `tabbedOut(true)` for Tab off the last,
  and neither for an undo, a skeleton zoom or `close()`; `open` for the open target closing it, a press on the row's rect leaving it,
  a note's two folds as two cards; a commit from elsewhere showing in the form at once and ending the card's step,
  a type's change a turn later (`ManualScheduler.advance`) and the field leaving its type closing the card,
  and the same on a type's own read-only card (a member added to the type shows, a member lost goes); `rowRectNow` and the offset following the note;
  the fold's rows written as each field's own step and a row with more opened inside holding that field's step until going back;
  a type's note and a locked note read; a note frozen under an open card.
  The seam with the rows is StickyNotesTests' `noteRowEditingTests`: Escape in the card leaves its row focused,
  Tab off the card's last stop goes to the note's next row, and the card stays under its row when the note moves (`rowRectNow`).
  The seams with the rest are CompositionTests' `typesSeamTests` (below) and `fieldCardsTests` here:
  a caret set by another surface reaching the open card a turn later, the form's own caret reloading nothing,
  and a gone type's chip named as every chip names it (`FieldFormView.chipName`: its last title, `Deleted` when never known, `Untitled` while it has none).
- TypesTests' `fieldPanelFormTests` (`FieldForm` in an `NSHostingView` in an unshown `KeyViewWindow` with the real `TaskScheduler`,
  and a `FieldFormView(context, check:)` in a plain view where a check is handed in; `PanelRig`): closed one line and opening it growing the host,
  a problem opening a node without a click (and none of its words in the form, the person's closing kept),
  a list of groups as a line an item with the `add` line opening an empty item and filling it storing it, the JSON box (the value indented, ⌘↩ storing one step,
  `Not JSON` with nothing written and the line under it, empty clearing, the keyboard leaving committing, 76 tall to twelve lines,
  a member's box under its name's row), Tab and ⇧Tab off the ends reaching the next and previous form, a read-only note (no caret, triangles open,
  nothing refused), what is open outliving the view, one hosting view handed another note's field (a new form: `FieldForm` keys its host by shape,
  path and mode), and the steps (two cells of one field one step, a seal between two, the box's commit one).
  The gallery's `panel-fields-*` states draw the form alone at 260 wide.
- CompositionTests' `typesSeamTests` (`TypesSeamTests.swift`, the shipped list: `Seam`, an editor in a canvas view in an unshown window with the fixtures' types
  as notes, and `SeamBoard`, a `BoardDocument` in its `BoardWindow`) are where the rows, the card, the writer and the checks meet:
  a click on `2 items ›` of a note not selected begins its editing and the card opens a turn later, under the row,
  Escape leaves the row focused and a second ends editing, Return opens it again and Tab off its last cell goes to the note's next row;
  a type's note and a locked note open read-only cards from their real rows, writing and shaking nothing;
  a card's edits across cells with a Remove and a seal are one step named for the field in a board window,
  and a commit from elsewhere in the middle makes it two; a type changed under a note is read by the rows (the new row,
  the room for it) and the check (the new needed field) the moment the commit ends, Find open or not (the order observers hear it in);
  a gone type's chip is one word on the chips above a note, in a row and in a card.
- TypesTests' `fieldDefinitionTests` hold the pure edits (the five kinds as the app reads them, keys, Add, Rename, Change Kind, Remove, options,
  `pretty`) and `fieldDefinerTests` the door (a step named for each and exact Undo, the no-op, a broken schema, a locked type, the layout written,
  the rows and the check following).
  TypesTests' `fieldWriterTests` hold the door, the steps and runs, pruning, the no-op, the refusals (frozen, another board, no values, no key),
  `setTyped`'s forms, `rename`, the title's name and a field taken out of its type; `Budget.fieldKeystroke` ([benchmarks](benchmarks.md)) holds a keystroke to
  one commit on one shape.
- TypesTests' `formulaPanelTests` hold the panel's formulas (the answer in the box and the formula under it, typing over as one step and going back,
  an `=` that begins one, the draft and Return, a slip said, own values as rows with their minus, emptied while typed in,
  the line that adds a value in each of its readings and its refusals), `formulaTypingTests` what happens round a box that is typed in (an answer landing,
  the caret and the slip, the steps, a row emptied, a type changed under it, the selection, the shape and the lock changing, the tab loop),
  `valueNameTests` the names, `formulaEntryTests` what a text typed as a formula writes, and `formulaCardTests` the card of a shape's values (its lines,
  Tab from a value to its formula and on, `=`, Return, adding, the struck-out answer and going back, an answer landing, the keyboard in its cell,
  what VoiceOver hears), `relationCardTests` a formula in a table's cell; `definitionCardTests` the formula among what a field can be.
  The gallery: `PanelFormulas-*` (`GalleryPanelFormulas.swift`) and `Rel3-card-formula*`.
- TypesTests' `fieldsPanelTests` hold the dot (a plain field, a form, and wrong or filled taking it away), the form's full width and a problem said once,
  the section's shapes, the rows' controls over `everyKind`, the boxes' sizes and the menu's items, typing (one step, the draft, `typing`), no smart quotes,
  the take from outside, a pick, the checkbox, a shape's own values, read-only, a type changing under a selected instance, and the redraws;
  CompositionTests' `typesShippedTests` an arrow's and a note's Fields.
- TypesTests' check tests (`fieldCheckerTests`: the classes, the formats stored as `FieldText` writes them (a typed date and date-time fit,
  a part of a date breaks; time, link and UUID), `fieldChecksTests`: the service, a rename of an empty note's rule, a board switch while typing;
  `fieldChecksReadingTests`: the check of a run over a transaction (the kept checker for new values, a type and its instance inserted together,
  a schema or a `$ref`'d type changed, one checker over the reading for a hundred notes and let go by the commit, a move reading the kept answer,
  a deleted type, the rule's path without an editor); `fieldRuleTests`: the rules, what a type edit reaches and what it leaves); copy,
  paste and duplicate are CompositionTests' `typesShippedTests` (TypesTests may not use Clipboard): a copy of a wrong note says what the original does.
- TypesTests' `fieldSchemaTests` (the five rewrites on values, the validator saying what each means, an untouched schema returned equal,
  random schemas holding that the output breaks wherever the input did), `fieldCheckerTests` (the check through `fullCheck(of:)` over the shared fixtures and
  `CheckFixtures`: one case for each class and each state of needed and wrong, the wording, sorting,
  the cap) and `fieldChecksTests` (one checker for each list and one check for each shape that has values, the rule edit and the edit that changes nothing,
  a rename, `$ref` closure, `typing`, boards not shown, a move checking nothing).
- TypesTests' `notePickingTests` hold the keys of a list of notes (Tab never picks) over a list of fixed lines;
  `rowValueTests` hold the pills of `RowBook.pills(of:among:width:)` (a gap apart, in name order, each state of a far end, cut with `+N`); `fieldKindTests`,
  `fieldSheetTests` and `titleSourceTests` read a schema that was a pointer as text, and `addFieldPeople()` in RowSupport puts Ann Lee and Bo Park in as slips
  that are Persons.
  CompositionTests' `typesShippedTests` open a board written when a field named a note: the token is text, no pill is drawn,
  nothing is wrong and no edge comes of it.
- TypesTests' `titleSourceTests` and `fieldTitlingTests` (`TitleSourceTests.swift`, pure over a `Shelf: ChainCatalog`,
  and over `typeEditor()` and `FieldFixtures.namedPerson` and `namedEmployee` for the book: Person's `$title` reaching Employee, the more specific winning,
  each kind titling or not, each problem, the `titleSource(of:)` guard, one resolution; the four rules of `retitle`, 80 against 81 code points,
  a line break folded, a date `Mar 3, 2026` under a pinned locale), and `schemaDirectiveTests` (in the same file: `$title` skipped by the document's fields,
  the sync's never-answered case, the `required` warning, the dropped highlight, an instance clean, no row;
  the `required` completions are in `completionTests`).
- TypesTests' `titleWriteTests` and `isATitleTests` (`TitleWriteTests.swift`, over `typeEditor()` with `FieldFixtures.namedPerson` and `namedEmployee`,
  the writer and `addTypeLink` directly, and `IsALine` for `/is-a Person`): the title following typed writes in one step,
  taken off at a cleared value and at 81, a hand title untouched, another field's write titling nothing, Employee through Person's, a bad `$title`,
  a kind with no title (`Bare`), a type's own note, a read-only shape, a card's held step; `/is-a` once, in `Add Type`, on another board (a pocket),
  Remove Type keeping the title.
  Two Persons of one name both warned is CompositionTests' `titleDuplicateShippedTests` (`TitleDuplicateShippedTests.swift`), over the shipped list:
  the warning is Boards' `PathValidationPlugin` now, and TypesTests may not import Boards.
- TypesTests' `fieldTitlePillTests` and `titleFindTests` (`TitlePillTests.swift`, over `typePlugins()` with `FindPlugin`, `RowSlipsPlugin` (slips draw rows,
  memos none), `FieldFindPlugin`, `TitleFindPlugin` and a look that counts its asks): the chip alone on a note titled from its field,
  the pill back after a title by hand and gone when the name is typed to match, a plain note's, a type's (Employee's too) and a memo's kept,
  an Employee and a twelve-field type with the name folded into `from Person` showing none, a type passing eight rows leaving the pills hidden,
  a type's `$title` changed remaking pills with one commit on the type and undone, the cover saying the name and the label kept across draws; Find:
  the name once, from the row (the fold's on a folded one), the title's text back after a rename by hand and after the type drops `$title`.
- TypesTests' `completionTests` also hold the three places of `$title` (the root's `properties` offering it once, and not in a group; its one member;
  the fields that can title with their types, a reference read through) and the engine's `keys` hook (the client's keys after the schema's, none held twice,
  written with their value, alone where the colon is there).
- TypesTests' `titleWarningTests` (`TitleWarningTests.swift`): each problem's words on the type that wrote it,
  a gone reference and a bad `$title` both on one type, none on an instance or a child that inherits it,
  Employee's own `$title` warning once Person renames the field it names and clearing when it is put back.
- The gallery's `arrowCardStates` (`GalleryArrows.swift`, appended to `relationStates`): frames 3.4 to 3.7 at arrow lengths of 349, 229 and 123 (edge to edge),
  at 100% and 50%: the arrow's card (`Rel3-p4-card-L…-z…`) and the chip saying how many fields, with nothing else of the values on the board (`Rel3-p5-chip-…`,
  now the pill in the line's cut, the name and the first value, a dot on the shortest); the pill's other states (`Rel3-p7-dashed`,
  the dashed pill on a selected plain arrow, and `-gone`; `Rel3-p8-zoomed-out`, the capsule at 30%; `Rel3-p9-short`, the name and value, the name alone, a dot;
  `Rel3-p9-long-name`, cut at 240); `Rel3-p6-slant` is the pill on slanted arrows; frame 4.3 (`Rel4-p3-row-card`, a click on the `›` of Ann's `friends` row:
  three friends and the blank line, Dana's empty needed `since` amber); and the check's states an earlier slice left undrawn:
  `Rel5-p1-misfit` (the ring and the red pill) with its Issues sentence as text, `Rel5-p2-unread-end`, `Rel5-p2-free-end` and `Rel5-p2-loose-end` (orange).
  Each throws if its premise fails.
- TypesTests' `issueRowValuesTests` (`IssueRowValuesTests.swift`, over `typePlugins()` with slips, bonds and `IssueRowValuesPlugin`):
  a note's first value in its fields' order (the email when the name is empty), a Vote arrow of a relationship type reading `Nay` and then its next value,
  none for a note or an arrow of a type with nothing filled in, an arrow with empty values, a note of a type with no values, a plain note and a type's own note,
  a type whose `$title` is its first field skipping the name for the next field, a number first, a typed note on a subboard's board (not shown),
  a Vote arrow's first value, the value following an edit and its undo, and the report line naming the point and its scope.
  CompositionTests' `languageRulesShippedTests` hold it in the shipped window's list ([language rules](language-rules.md)).
- The gallery's `titleStates` (`GalleryTitles.swift`, appended to `galleryStates` last): `Flow3-p1-named` and `Flow3-p2-employee-named` (a Person and an
  Employee named in their rows: the chip alone), `title-by-hand` (its pill beside the chip), `title-cover` (zoomed out, the name over the bars),
  `title-folded` (a Staff of twelve fields, the name in `from Person`, still no pill) and `title-warning` (a type's Issues tab with the `$title` warning;
  `GalleryStage.issuesPicture`).
  Each throws if its premise fails (the title followed, the pill there or not).
  CompositionTests' `typesShippedTests` also hold a name typed into a Person's row in the app's canvas view (the title follows, the chip and no pill,
  the table of contents and a mention read the name, Find counts it once in its row, one undo takes both) and `/is-a Person` typed on a note that holds a name
  (titled in `Add Type`, a titled note keeps its title); BenchmarkTests' keystroke in the row that titles ([benchmarks](benchmarks.md)).
- TypeNamesTests (a test of Types, over memos that are types and instances and slabs that are neither): `is:` by title, one step, several in order,
  the refusals and guesses, a type drawn in the same script (before or after), ambiguity, a shape given `schema:` a type in one step, a type not its own,
  `canvas kinds`; TypeQueriesTests (a test of Types, over the same memos in a file): `:is-a` transitive and cycle-safe, `:edge-to(…, is-a)` direct, `[is~=…]`,
  rows reading titles and a rename, the index feeding it, `readsOnlyTheFile`, `.Name`; AutomationTests' `drawListTests` (the quoted list item);
  CompositionTests' `drawTypesTests` (a type drawn public and an instance by `canvas` over its own socket, one undo step each,
  a type drawn with `private: true` private, the queries).
- TypeNamesTests' `fieldValuesDrawTests` (the merge alone and run again, a join that comes to nothing, a dry run's report,
  a row carrying what its note still needs and what is wrong, a member no field names kept and warned of,
  `@[Title]` its characters where no plugin writes mentions,
  and a restated type giving a restated note its new problem in the same run) and TypeQueriesTests' `incompleteTests` (`:incomplete`, Validation's word,
  over Types' rule: the rows, a row's `problems`, both words on one shape, a board not shown, an edit,
  the vocabulary naming Validation as its owner and Types registering none), `fieldPathQueryTests` (the `unknown_field` warning for a path into `fieldValues` no
  type has) and `askFieldsTests` (`<fields>`: a line for each type, the types the question names first, none with no types);
  CompositionTests' MeasureTests hold `canvas measure` over a board's types and `QueryFieldsBoard` is the `--ask` evaluation's fields board
  ([queries](queries.md)).
- TypeNamesTests' `formulaDrawTests` (`FormulaDrawTests.swift`: what the writer makes of a schema, refusals, warnings, names bound to what the script draws,
  rows) and CompositionTests' `formulasShippedTests` (`FormulasShippedTests.swift`: the Customer board through `canvas` from nothing in one run, its rows,
  queries, a document applied twice, a rehearsal, a place that accepts by an answer, and the skill's page on formulas held to what the app says: its functions,
  and each message of its tables).
- TypesTests' `schemaReadingsTests` (`SchemaReadingsTests.swift`, over `typePlugins()` and files of notes that are types,
  with the debug counters `TypesPlugin.schemasRead`, `schemaReadingsKept`, `schemaReadingsCapacity` and `schemaReadingsMinimum`, which a test may lower):
  a file of more types than the minimum read once as it opens and a second editor over it reading none,
  the capacity at least a quarter more than the open files' types; closing a file cutting what is kept to the capacity,
  the readings used last (the second file's) found when it is opened again and the others read again; and a type typed into keeping its last four texts,
  the one used longest ago going when the fifth comes.
  Editors that other tests leave open count as long as they live, so the second test's sizes are relative.
- BenchmarkTests' `typeBenchmarks` ([benchmarks](benchmarks.md)): the index made as 10,000 shapes open, a type with a thousand instances renamed,
  a drag of them reading no record, the field book asked for 1,000 distinct lists cold, again after a schema edit and kept,
  `/is-a`'s list opened and a New type picked on 10,000 shapes, and its list opened for 1,000 notes selected in twenty lists over fifty types
  (`Budget.isAListOpenSelection`).
  The keystroke in a field and in a row that titles, the frame of rows with values, the check's budgets (`FieldCheckBenchmarks.swift`) and the card's
  (`CardBenchmarks.swift`) are [benchmarks](benchmarks.md)'.
- CompositionTests' `typesShippedTests`: `/is-a type` typed in a note's editor in the app's canvas view (one step, editing going on,
  the model asked once it ends, the note named), a mention of a type a `$ref`, copy and paste remapping both (a private pasteboard),
  a type made private by hand (`/private`, `/public`, Remove Type leaving it private), `canvas draw` with `schema:` over a socket of its own and a query finding
  it; the story's W, S and V are type notes (`sticky-note[schema]`), the eval board's records and boxes too; `PersistenceTests` its fixture;
  `FramesShippedTests` the frames file's card kept aside.
- The gallery's `releaseStates` (`GalleryRelations.swift`, appended to `relationStates`): board 1's steps 1 to 5 and 9 (`Rel1-p1-dots`, `Rel1-p2-dragging`,
  `Rel1-p3-landed`, `Rel1-p4-rows-after`, `Rel1-p5-named`, `Rel1-p6-fields`, `Rel1-p12-zoomed-out`, `Rel1-p19-long`, `Rel1-p9-took`),
  each made by real pointer events on the shipped stage (`GalleryStage.dragPort`) and throwing if its premise fails, and frame 3.3, `Rel3-p3-list`,
  the list at the arrow as its outline in a `.txt`, as menus are.
  CompositionTests' `relationshipReleaseShippedTests` are board 1's steps 0 to 5 and 9 as one story on the shipped list with real notes and arrows (the pill on
  the line, edited in place, every Feature with a `layer` row and every Layer a `feature` row, the name typed, one Undo back to step 0,
  then a drag between the notes that takes the type in `Add Arrow` with no list); CompositionTests' `notePillTests` hold the pill's layout.
- The gallery's `panelStates` (`GalleryPanel.swift`) are the panel's: `GalleryStage.panelPicture(of:size:)` hosts the registry's inspector
  (`registry.hostInspector`, the detail panel: [host slots](host-slots.md)) in an `NSHostingView` in an unshown window on the shape's Types tab and draws it (it
  does draw offscreen) over the window's background filled first, since the panel draws no ground of its own and a dark picture would be light text on nothing,
  over the shared fixtures: `Flow3-p4-arrow-fields`, `Flow5-p2-order-panel`, `fields-panel-every-kind`, `-empty`, `-unnamed`, `-read-only` and `-many`.
  A state is not a test.
