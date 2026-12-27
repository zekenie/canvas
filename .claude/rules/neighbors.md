---
paths:
  - "Sources/Neighbors/**"
  - "Tests/NeighborsTests/**"
  - "Tests/CompositionTests/NeighborsShippedTests.swift"
  - "Tests/CompositionTests/HopShippedTests.swift"
  - "Tests/CompositionTests/PinShippedTests.swift"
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

Hover a shape, or its row in the table of contents, and all a light leads to from it is outlined in a color that says how ([The hover](../../docs/topics/neighbors.md#the-hover)): downstream on a plain hover, upstream with ⌥, its mentions both ways with ⌃⌥; a row that stands alone (an API's endpoint) lights only its own chain. X keeps it lit, and a pill at the view's edge leads back ([The pin](../../docs/topics/neighbors.md#the-pin)). ⌘ held numbers what's beside the selection, and the digit goes there ([The numbers](../../docs/topics/neighbors.md#the-numbers)). A selected shape's Connections tab lists what's one step away, then what it's inside and what it holds.

Related: [detail panel](detail-panel.md), [table of contents](table-of-contents.md), [fuzzy matching](fuzzy-matching.md), [publishing](publishing.md), [queries](queries.md), [topology](topology.md), [selection](selection.md), [drawing](drawing.md), [editor](editor.md), [mentions](mentions.md), [connections](connections.md), [references](references.md), [jump to](jump-to.md), [moving](moving.md), [benchmarks](benchmarks.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Neighbors](../../docs/plugin-system.md#neighbors), [Outlines](../../docs/plugin-system.md#outlines), [The table of contents](../../docs/plugin-system.md#the-table-of-contents).

Details: [docs/topics/neighbors.md](../../docs/topics/neighbors.md), 80k characters. Search it for the names you're changing (`grep -n NeighborsPlugin docs/topics/neighbors.md`); don't read it whole.

## Don't break

- Neighbors never outlines a shape faintly itself: `faintShapes` are Selection's alone.
- Only a light with `hops` numbers anything (Arrows' two); their outlines replace the hover's, never a pin's.
- While ⌘ is up `HopState` observes the keys held alone: the selection moving asks nothing.
- What `between` finds (the arrows) is outlined, never listed.
- A request the engine refuses is an empty list.
- `boardDidChange` lets go of everything (`stop()`) but `ReachState.held`, the only record of a pin, asked again there.
- A pin that lights nothing in the file is let go of: nothing hovered lights while there is one.
- Pills of what's lit light for a pin alone, never on its own board.
- `landed()` waits until no answer is on its way nor look due (`isAsking`): never poll.
- `NeighborsPlugin()` reads the app's settings (`ReachSettings.app`); `NeighborsPlugin(reach:)` takes a caller's.
