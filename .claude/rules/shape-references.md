---
paths:
  - "Sources/Canvas/Model/ShapeNaming.swift"
  - "Sources/Canvas/Model/Parts.swift"
  - "Tests/CanvasTests/PartLifecycleTests.swift"
  - "Tests/CanvasTests/PartsThroughPillsTests.swift"
  - "Tests/CanvasTesting/Rosters.swift"
  - "Tests/CanvasTests/NamingTests.swift"
  - "Tests/CanvasTests/NamedPartsTests.swift"
  - "Tests/CanvasTesting/Naming.swift"
---

# References between shapes

Values that bind other shapes (`ShapeReferencing`) or name them (`ShapeNaming`), and what deleting, copying, cutting and drawing do to each.

Related: [clipboard](clipboard.md), [mentions](mentions.md), [arrows](arrows.md), [topology](topology.md), [command line](command-line.md), [properties and schemas](properties-and-schemas.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Values that name shapes](../../docs/plugin-system.md#values-that-name-shapes).

Details: [docs/topics/shape-references.md](../../docs/topics/shape-references.md), 11k characters. Search it for the names you're changing (`grep -n ShapeNaming docs/topics/shape-references.md`); don't read it whole.

## Don't break

- Bindings (`ShapeReferencing`, a kind's definition: an arrow's ends) must be on the board: a delete lets them go, and `canvas draw` refuses one that isn't there (`record.boundShapes(in:)`).
- `registry.referencingKinds` are the kinds that have bindings, the only ones a plugin walks.
- A delete never looks for what only names the shape (`ShapeNaming`): it asks only `referencingKinds`, so deleting a mentioned shape writes nothing.
- A copy takes along what is bound only to shapes copied when one of those takes bound shapes (`TakesBoundShapes`), renames those copied along and lets the rest go.

## Sections

[Architecture](../../docs/topics/shape-references.md#architecture)
