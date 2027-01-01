---
paths:
  - "Sources/Canvas/Model/Containment.swift"
  - "Sources/Canvas/Model/Settling.swift"
  - "Sources/Canvas/Model/MakingRoom.swift"
  - "Sources/Canvas/Model/GivingRoom.swift"
  - "Sources/Canvas/Model/ContentLine.swift"
  - "Sources/Canvas/Model/LiningUp.swift"
  - "Sources/Canvas/Model/Admission.swift"
  - "Sources/Canvas/Tools/DropTargets.swift"
  - "Tests/CanvasTests/AdmissionTests.swift"
  - "Sources/Canvas/Model/Enclosing.swift"
  - "Sources/Canvas/Model/Gathering.swift"
  - "Sources/Canvas/Model/StackReplay.swift"
  - "Tests/CanvasTests/ContainerTests.swift"
  - "Tests/CanvasTests/SettlingTests.swift"
  - "Tests/CanvasTests/MakingRoomTests.swift"
  - "Tests/CanvasTests/GivingRoomTests.swift"
  - "Tests/CanvasTests/LiningUpTests.swift"
  - "Tests/CompositionTests/MakingRoomShippedTests.swift"
  - "Tests/CanvasTesting/Piles.swift"
  - "Tests/CanvasTests/EnclosingTests.swift"
  - "Tests/CanvasTests/GatheringTests.swift"
  - "Tests/CanvasTests/RestackingTests.swift"
  - "Tests/CanvasTesting/Corrals.swift"
  - "Tests/CanvasTests/MovingAcrossBoardsTests.swift"
---

# Containers

Shapes holding shapes on one board (`ShapeContaining`: a frame, the engineering kit's database): membership, paint order, moving and deleting a container, settling what's put down (the in-or-out rule), making room below a shape that grows (the push), what a place takes in (admission), a part that takes what's dropped on it (drop targets), putting a container down around shapes, and containers that keep what they hold in a line.

Related: [frames](frames.md), [topology](topology.md), [clipboard](clipboard.md), [locking](locking.md), [command line](command-line.md), [boards in a file](boards-in-a-file.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Containers](../../docs/plugin-system.md#containers).

Details: [docs/topics/containers.md](../../docs/topics/containers.md), 33k characters. Search it for the names you're changing (`grep -n ShapeContaining docs/topics/containers.md`); don't read it whole.

## Don't break

- A container's own edge is always its stored box: the registry refuses a kind that holds shapes and is a `LaidOutBox`.
- Without a `ShapeContaining` kind none of it runs; on a board without containers a drop commits nothing more.
- The pushed are translated (`translate`): a container carries what it holds and arrows bound to them follow.
- Making room returns what it moved and by how far, and adds it to `madeRoom` (public; what `canvas draw`'s report reads).
- What opens in place says so (`MakesRoomAsItGrows.opened(_:)`, `turnedInPlace`): closed, it gives back what it pushed, by the file's record (`RoomTaken`); shrinking otherwise pulls nothing up.
- A kind that keeps its contents in a line (`contentLine`: an inbox) is lined up by `makeRoom()` as each step finishes: write its order (`stand(_:at:)`, or restack), never the places in it. It is no ground to land on: what looks for room asks `registry.isRegion(_:)`.
- A kind with another size in a line adopts `FitsLines`, asked once as a shape comes in; a step that gives a shape its size says so (`givesSize(_:)`).
- Tests use CanvasTesting's `Corral` (`CorralsPlugin`), which names no kind.

## Sections

[Architecture](../../docs/topics/containers.md#architecture)
