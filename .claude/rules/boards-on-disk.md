---
paths:
  - "Sources/Canvas/Persistence/**"
  - "Sources/Canvas/Model/ShapeMeta.swift"
  - "Sources/Canvas/Model/StackingKey.swift"
  - "Sources/CanvasUI/BoardDocument.swift"
  - "Sources/InfiniteCanvas/**"
  - "Tests/CanvasTests/BoardCodec*.swift"
  - "Tests/CanvasTests/FileValueCodecTests.swift"
  - "Tests/CanvasTests/MetaTests.swift"
  - "Tests/CanvasTests/StackingKeyTests.swift"
  - "Tests/CanvasUITests/ViewMemoryTests.swift"
  - "Tests/CompositionTests/Fixtures/**"
  - "Tests/CompositionTests/BoardDocumentTests.swift"
  - "Tests/CompositionTests/PersistenceTests.swift"
  - "Tests/CompositionTests/SubboardFileTests.swift"
---

# Boards on disk

`BoardDocument` and `BoardCodec`: the file formats, migrations and fixtures, what's kept aside, the view memory, saving and autosave.

Related: [boards in a file](boards-in-a-file.md), [properties and schemas](properties-and-schemas.md), [undo](undo.md), [subboards](subboards.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Boards on disk](../../docs/plugin-system.md#boards-on-disk).

Details: [docs/topics/boards-on-disk.md](../../docs/topics/boards-on-disk.md), 15k characters. Search it for the names you're changing (`grep -n Fixtures docs/topics/boards-on-disk.md`); don't read it whole.

## Don't break

- `BoardDocument` (an `NSDocument`, autosaved in place) saves `editor.file` and opens and reverts with `replaceFile`.
- A shape's stored box is the shape with no layout input: a kind laid out larger or smaller than it stores (`LaidOutBox`) never writes the laid-out size.
- Changing how a kind's props encode needs a migration and a new fixture in `Fixtures/kinds`; an added property's value has fixtures in `Fixtures/added`; never edit a fixture.
- File values are saved in the envelope's `values`, by key, each `{ "v" : its version, "value" : … }` (`BoardCodec`).

## Sections

[Architecture](../../docs/topics/boards-on-disk.md#architecture)
