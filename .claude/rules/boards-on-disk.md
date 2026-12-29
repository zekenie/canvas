---
paths:
  - "Sources/Canvas/Persistence/**"
  - "Sources/Canvas/Model/ShapeMeta.swift"
  - "Sources/Canvas/Model/StackingKey.swift"
  - "Sources/CanvasUI/BoardDocument.swift"
  - "Sources/InfiniteCanvas/**"
  - "Tests/CanvasTesting/Stored*.swift"
  - "Tests/CanvasTests/BoardCodec*.swift"
  - "Tests/CanvasTests/FileValueCodecTests.swift"
  - "Tests/CanvasTests/MetaTests.swift"
  - "Tests/CanvasTests/MigrationTests.swift"
  - "Tests/CanvasTests/StoredCheckTests.swift"
  - "Tests/CanvasTests/StackingKeyTests.swift"
  - "Tests/CanvasUITests/ViewMemoryTests.swift"
  - "Tests/CompositionTests/Fixtures/**"
  - "Tests/CompositionTests/BoardDocumentTests.swift"
  - "Tests/CompositionTests/PersistenceTests.swift"
  - "Tests/CompositionTests/SubboardFileTests.swift"
---

# Boards on disk

`BoardDocument` and `BoardCodec`: the file formats, changing what boards store, what's kept aside, the view memory, saving and autosave.

Related: [boards in a file](boards-in-a-file.md), [properties and schemas](properties-and-schemas.md), [undo](undo.md), [subboards](subboards.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Boards on disk](../../docs/plugin-system.md#boards-on-disk), [Changing what a board stores](../../docs/plugin-system.md#changing-what-a-board-stores).

Details: [docs/topics/boards-on-disk.md](../../docs/topics/boards-on-disk.md), 19k characters. Search it for the names you're changing (`grep -n Fixtures docs/topics/boards-on-disk.md`); don't read it whole.

## Don't break

- `BoardDocument` (an `NSDocument`, autosaved in place) saves `editor.file` and opens and reverts with `replaceFile`.
- What starts a board with something in it (`start(_: NewFile)`) or writes from outside (`fromOutside`) marks no edit; `worthSaving: true` autosaves a file that is on disk for it.
- A shape's stored box is the shape with no layout input: a kind laid out larger or smaller than it stores (`LaidOutBox`) never writes the laid-out size.
- Add freely (a kind, a property, a member with a default, an enum case): no step. Rename, remove, or change the type or default of a member boards hold: one step, last in `migrations`, which `./test.sh CompositionTests` prints. It can't see a new meaning under the same name and type: write the step, and rename the member too.
- A step that landed never changes or goes away. It sees one saved value, and uses no type of the app's own. A kind, or a property's `key`, called something else says what it was beside it, for good (`formerly`, no step); the test prints that too.
- That test writes the records in `Fixtures/schemas`: commit them, never edit one (a conflict: take either side, run it again), nor a fixture.
- A type coded by hand notes what it doesn't know (`decoder.noteUnknownMembers(besides:)`): reading never drops a member.
- File values are saved in the envelope's `values`, by key, each `{ "v" : its version, "value" : … }` (`BoardCodec`).

## Sections

[Architecture](../../docs/topics/boards-on-disk.md#architecture) · [Changing what is stored](../../docs/topics/boards-on-disk.md#changing-what-is-stored)
