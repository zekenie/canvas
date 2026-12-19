---
paths:
  - "Sources/Types/**"
  - "Tests/TypesTests/**"
  - "Tests/CompositionTests/TypesShippedTests.swift"
  - "Tests/CompositionTests/TypesSeamTests.swift"
  - "Tests/CompositionTests/TypesKeysShippedTests.swift"
  - "Tests/CompositionTests/FormulaRowsShippedTests.swift"
  - "Tests/CompositionTests/GalleryElsewhere.swift"
  - "Tests/CompositionTests/TypedContainersShippedTests.swift"
  - "Tests/CompositionTests/TypeNotes.swift"
  - "Tests/CompositionTests/Fixtures/added/schema.v0.json"
  - "Tests/CompositionTests/Fixtures/added/is.v0.json"
  - "Tests/CompositionTests/Fixtures/added/fieldValues.v0.json"
  - "Tests/CompositionTests/Fixtures/added/relationship.v0.json"
  - "Tests/CompositionTests/Fixtures/added/endRule.v0.json"
  - "Tests/StickyNotesTests/TypeNoteTests.swift"
  - "Tests/StickyNotesTests/PaperTests.swift"
  - "Tests/StickyNotesTests/NoteRowsTests.swift"
  - "Tests/StickyNotesTests/NoteRowEditingTests.swift"
  - "Tests/StickyNotesTests/NoteLayoutTests.swift"
  - "Tests/CompositionTests/NoteRelationRowsTests.swift"
  - "Tests/CompositionTests/NoteRelationFreshTests.swift"
  - "Tests/CompositionTests/NoteCompactTests.swift"
  - "Tests/CompositionTests/NotePlugins.swift"
  - "Tests/BenchmarkTests/LayoutBenchmarks.swift"
  - "Tests/CanvasTesting/FieldFixtures.swift"
  - "Tests/CompositionTests/Gallery*.swift"
  - "Tests/TypeNamesTests/**"
  - "Tests/TypeQueriesTests/**"
  - "Tests/CompositionTests/DrawTypesTests.swift"
  - "Tests/CompositionTests/QueryFieldsBoard.swift"
  - "Tests/BenchmarkTests/TypeBenchmarks.swift"
  - "Tests/BenchmarkTests/FieldBenchmarks.swift"
  - "Tests/BenchmarkTests/FieldCheckBenchmarks.swift"
  - "Tests/BenchmarkTests/CardBenchmarks.swift"
  - "scripts/schema-prompts/**"
---

# Types

Types: a shape that holds a JSON Schema is a type, named by its title (making one with `/is-a type` and taking it back with Remove Type, the file's types in `TypeIndex`, the Schema tab's JSON, its completions and issues); what a shape is (`is`, the `is-a` edge, `/is-a`, the chips and the Types tab); a note that is one: its values (`fieldValues`).

Related: [relationships](relationships.md), [formulas](formulas.md), [build](build.md), [adornments](adornments.md), [topology](topology.md), [language models](language-models.md), [prose maps](prose-maps.md), [mentions](mentions.md), [constraints](constraints.md), [titles](titles.md), [publishing](publishing.md), [detail panel](detail-panel.md), [validation](validation.md), [slash commands](slash-commands.md), [editing](editing.md), [shape references](shape-references.md), [find](find.md), [queries](queries.md), [command line](command-line.md), [neighbors](neighbors.md), [editor](editor.md), [benchmarks](benchmarks.md), [testing](testing.md), [clipboard](clipboard.md), [text editing](text-editing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Types](../../docs/plugin-system.md#types-shapes-that-hold-a-schema), with [rows on a type's note](../../docs/plugin-system.md#rows-on-a-types-note), [the card and the form](../../docs/plugin-system.md#the-card-and-the-form), [the values a type's fields hold, checked](../../docs/plugin-system.md#the-values-a-types-fields-hold-checked) and [`TypeSync`](../../docs/plugin-system.md#keeping-the-words-and-the-schema-in-step-typesync); what agents read of it is in [draw](../../docs/plugin-system.md#what-draw-takes-from-other-plugins) and [measure](../../docs/plugin-system.md#measure).

Details: [docs/topics/types.md](../../docs/topics/types.md), 334k characters. Search it for the names you're changing (`grep -n fieldValues docs/topics/types.md`); don't read it whole.

## Don't break

- Every list that installs `StickyNotesPlugin` installs `TypesPlugin`, and one that installs `TypesPlugin` installs `ContextMenusPlugin` too (the registry refuses an owner not installed).
- `ShapeID` itself must not be `ShapeNaming` (an arrow's bindings are ids).
- A string in `fieldValues` is only text: no lookup and no warning.
- The field's path and below are left out of `check(of:)`, so a half-typed value is never red and never rings.
- A `$title` inside a group's `properties` is a member of that group, never a directive.
