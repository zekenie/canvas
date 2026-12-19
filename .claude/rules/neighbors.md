---
paths:
  - "Sources/Neighbors/**"
  - "Tests/NeighborsTests/**"
  - "Tests/CompositionTests/NeighborsShippedTests.swift"
  - "Tests/CompositionTests/RequestPathShippedTests.swift"
  - "Tests/ShippedTesting/ShippedPlugins.swift"
  - "Tests/CompositionTests/ConnectionsShippedTests.swift"
  - "Tests/CompositionTests/GalleryConnections.swift"
  - "Tests/CompositionTests/GalleryReach.swift"
  - "Tests/BenchmarkTests/NeighborBenchmarks.swift"
  - "Tests/BenchmarkTests/NeighborListBenchmarks.swift"
  - "Sources/Arrows/ArrowLights.swift"
  - "Sources/Mentions/MentionLights.swift"
  - "Sources/Types/Engines/TypeLights.swift"
  - "Sources/Engineering/RowPanels.swift"
  - "Tests/CompositionTests/RowPanelShippedTests.swift"
  - "Tests/ArrowPortsTests/LightTests.swift"
  - "Tests/MentionsTests/LightTests.swift"
  - "Tests/TypesTests/TypeLightTests.swift"
---

# Neighbors

Neighbors: hover a shape, on the canvas or by its row in the table of contents, and everything a light's step leads to from it is outlined in a color that says how: downstream on a plain hover, upstream with ⌥ (what points to it), its mentions both ways with ⌃⌥, each shape fading with its hop and its share, and the rest of the board dimmed once the pointer rests, the reach coming in a hop at a time (the hover is the whole reach, [The hover](../../docs/topics/neighbors.md#the-hover) below); hover one row of a shape whose rows stand alone (an API's endpoint) and only its own chain lights, row to row. Select one, and its panel's Connections tab lists what's one step away by the same ways, then what it's inside and what it holds; the lights (a title, a color, the keys that show it and a query), the keys held, the subject, asking and asking again.

Related: [detail panel](detail-panel.md), [table of contents](table-of-contents.md), [fuzzy matching](fuzzy-matching.md), [publishing](publishing.md), [queries](queries.md), [topology](topology.md), [selection](selection.md), [table of contents](table-of-contents.md), [drawing](drawing.md), [editor](editor.md), [mentions](mentions.md), [connections](connections.md), [references](references.md), [jump to](jump-to.md), [moving](moving.md), [benchmarks](benchmarks.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Neighbors](../../docs/plugin-system.md#neighbors), [Outlines](../../docs/plugin-system.md#outlines), [The table of contents](../../docs/plugin-system.md#the-table-of-contents).

Details: [docs/topics/neighbors.md](../../docs/topics/neighbors.md), 65k characters. Search it for the names you're changing (`grep -n NeighborsPlugin docs/topics/neighbors.md`); don't read it whole.

## Don't break

- Neighbors never outlines a shape faintly itself: `faintShapes` are Selection's alone.
- `between`, optional, finds what runs between the shape and those (the arrows): outlined with them, never listed.
- A request the engine refuses (a note asked what it holds: `cannot_contain`) is an empty list.
- `boardDidChange` lets go of everything (`subject = nil`, `stop()`), keeping nothing per board.
- `isAsking` is whether an answer is on its way or a look is due; `landed()` waits until none is (a benchmark's wait, never polling).
- `ReachSettings.app` is the app's and `NeighborsPlugin()` reads it; `NeighborsPlugin(reach:)` takes a caller's.
