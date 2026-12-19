---
paths:
  - "Sources/Canvas/Plugins/**"
  - "Sources/Canvas/Shapes/**"
  - "Sources/Canvas/Tools/**"
  - "Sources/Canvas/Model/ShapeRecord.swift"
  - "Sources/Canvas/Model/Identity.swift"
  - "Sources/StickyNotes/StickyNotes.swift"
  - "Sources/Subboards/SubboardDefinition.swift"
  - "Sources/Frames/FrameDefinition.swift"
  - "Sources/Arrows/ArrowDefinition.swift"
  - "Examples/**"
  - "Tests/CanvasTests/RegistryTests.swift"
  - "Tests/CanvasTests/ScopeTests.swift"
  - "Tests/CanvasTests/PlacementHelperTests.swift"
  - "Tests/CanvasTesting/Fixtures.swift"
  - "Tests/CanvasTesting/KindFixtures.swift"
  - "Tests/ExamplesTests/**"
  - "Tests/CanvasTests/TakingTests.swift"
  - "Tests/CanvasTesting/Ledgers.swift"
  - "Sources/Canvas/Model/Parts.swift"
  - "Tests/CanvasTests/PartTests.swift"
  - "Tests/CanvasTesting/Rosters.swift"
---

# Plugins, the registry, kinds and capabilities

Plugin values and the frozen registry; a kind, its stateless definition and its capability protocols; what a translating or placing session does with what it moves.

Related: [properties and schemas](properties-and-schemas.md), [editor](editor.md), [editing](editing.md), [selection](selection.md), [drawing](drawing.md), [boards in a file](boards-in-a-file.md), [containers](containers.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Four nouns](../../docs/plugin-system.md#four-nouns), [Your first plugin](../../docs/plugin-system.md#your-first-plugin), [A vertical plugin](../../docs/plugin-system.md#a-vertical-plugin), [Tools and sessions](../../docs/plugin-system.md#tools-and-sessions), [Capabilities](../../docs/plugin-system.md#capabilities), [The registry](../../docs/plugin-system.md#the-registry).

Details: [docs/topics/plugins-and-kinds.md](../../docs/topics/plugins-and-kinds.md), 30k characters. Search it for the names you're changing (`grep -n Session docs/topics/plugins-and-kinds.md`); don't read it whole.

## Don't break

- The registry refuses a plugin list with a duplicate plugin, a contribution whose owner isn't installed or whose kind nobody registers, or two claims to one key (the registry's `check`).
- Conform to `ShapeDefinition` (and capabilities), `Tool`, `Session`, `EditorService`, `MentionScope` and `TransformChannel` in an extension: only there does the compiler flag a near miss on a defaulted requirement.
- A skeleton reads the shape, its kept geometry, `context.zoom` and what its plugin already keeps of the shape, never parsing or laying out text (`SkeletonTextBars`).
- A point that adds a new kind of way in conforms to `KitSwitched` and is read through the editor.
- A read-only container refuses what settles on the release (`PlacingSession`): it's taken away and the container hears it.

## Sections

[Architecture](../../docs/topics/plugins-and-kinds.md#architecture)
