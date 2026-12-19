---
paths:
  - "Sources/Canvas/Schema/**"
  - "Sources/Canvas/Model/AddedProperty.swift"
  - "Sources/Canvas/Model/FileProperty.swift"
  - "Sources/Canvas/Plugins/PropertyTable.swift"
  - "Sources/Canvas/Plugins/FileProperties.swift"
  - "Tests/CanvasTests/Schema*.swift"
  - "Tests/CanvasTests/KindSchemaTests.swift"
  - "Tests/CanvasTests/AddedPropertyTests.swift"
  - "Tests/CanvasTests/AddedValueCodecTests.swift"
  - "Tests/CanvasTests/ShapePropertiesTests.swift"
  - "Tests/CanvasTests/FileValue*.swift"
  - "Tests/CanvasTesting/Letterheads.swift"
---

# Properties and schemas

A kind's props as a list of properties (`SchemaDefined`), the JSON Schemas made from them, `KindSchema`, added properties, which a plugin adds to the kinds that opt in, and file values, which a plugin keeps on the file as a whole.

Related: [plugins and kinds](plugins-and-kinds.md), [boards on disk](boards-on-disk.md), [shape references](shape-references.md), [validation](validation.md), [titles](titles.md), [command line](command-line.md), [queries](queries.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Properties](../../docs/plugin-system.md#properties), [File values](../../docs/plugin-system.md#file-values).

Details: [docs/topics/properties-and-schemas.md](../../docs/topics/properties-and-schemas.md), 16k characters. Search it for the names you're changing (`grep -n readsAs docs/topics/properties-and-schemas.md`); don't read it whole.

## Don't break

- `namedBy: "shape"` (with `readsAs`; `x-canvas-named-by`) names the member holding a shape's id: the value then reads as that shape's name while it has one.
- A plugin that has only a key reads an added value as JSON with `record.addedJSON(for: key)` (nil for a kind that doesn't opt in, an unset value, or one kept aside).
- `SchemaResolverTests` (CanvasTests) resolve against a dictionary of schema objects, with no registry.
- `SchemaFormatTests` (CanvasTests) hold that every keyword's message is its name and its detail.

## Sections

[A kind's properties and its schema](../../docs/topics/properties-and-schemas.md#a-kinds-properties-and-its-schema) · [Added properties](../../docs/topics/properties-and-schemas.md#added-properties) · [File values](../../docs/topics/properties-and-schemas.md#file-values)
