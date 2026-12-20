---
paths:
  - "Sources/Connections/**"
  - "Sources/StickyNotes/NoteLinks.swift"
  - "Sources/Subboards/SubboardLinks.swift"
  - "Sources/Frames/FrameLinks.swift"
  - "Tests/PortsTests/**"
  - "Sources/Arrows/ArrowPorts.swift"
  - "Sources/Arrows/ArrowTargeting.swift"
  - "Tests/ArrowPortsTests/**"
  - "Tests/CompositionTests/ReferencePortsTests.swift"
  - "Tests/PortEdgesTests/**"
  - "Tests/CompositionTests/PortsShippedTests.swift"
  - "Tests/CompositionTests/ConnectShippedTests.swift"
  - "Tests/CompositionTests/ConnectPickerShippedTests.swift"
  - "Tests/BenchmarkTests/ConnectPickerBenchmarks.swift"
  - "Tests/ArrowPortsTests/ReleaseListTests.swift"
---

# Connections: ports, channels and the connector

Connections: ports and their dots, channels, the one connector, connections made by name, and the port table every question about ports reads.

Related: [relationships](relationships.md), [arrows](arrows.md), [mentions](mentions.md), [topology](topology.md), [references](references.md), [selection](selection.md), [neighbors](neighbors.md), [command line](command-line.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Ports](../../docs/plugin-system.md#ports).

Details: [docs/topics/connections.md](../../docs/topics/connections.md), 80k characters. Search it for the names you're changing (`grep -n PortEdgesPlugin docs/topics/connections.md`); don't read it whole.

## Don't break

- `ChannelID` is what a connection keeps, so it never changes once shipped, and the id audit holds its literal to the module that declares it.
- `ShapePorts.check` refuses ports on a channel no installed plugin declares, or on the connector's own kind.
- An arrow keeps its channel: a `note-link` is re-aimed onto notes and subboards only, a `subboard-link` onto subboards only.
- A far shape that must be made public first (`FarVerdict.fulfils`) is connected only with `fulfil: true`, which a person's pick passes and nothing a script runs does.
- The pair rule is `PortState.joinsPlainly`; `PortEdgesPlugin` picks a channel for a row end from the row's dots, so a channel on rows is never a whole shape's.
- A stand-in takes a drop at a row only while its geometry lists rows (`PortState.dropEntry`): ask it each time, never keep it with its ports.
- Dots draw only while `editor.pointerOverCanvas` is set: a test moves onto a dot (`h.hoverDot`) before pressing.

## Sections

[Architecture](../../docs/topics/connections.md#architecture) · [Testing](../../docs/topics/connections.md#testing)
