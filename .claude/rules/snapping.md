---
paths:
  - "Sources/Snapping/**"
  - "Tests/SnappingTests/**"
  - "Tests/CompositionTests/SnappingShippedTests.swift"
  - "Tests/CanvasTests/TranslationAdjusterTests.swift"
---

# Snapping

Snapping what a drag moves, and the sides a resize moves, to the frames of the shapes in view: targets, ties, modifiers, guides and cost.

Related: [editor](editor.md), [selection](selection.md), [plugins and kinds](plugins-and-kinds.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Snapping](../../docs/plugin-system.md#snapping).

Details: [docs/topics/snapping.md](../../docs/topics/snapping.md), 6k characters. Search it for the names you're changing (`grep -n SnapTargets docs/topics/snapping.md`); don't read it whole.

## Don't break

- Snapping (`SnapTargets`) is always on, unlike tldraw's (on only while ⌘ is held), once the pointer is past the drag threshold from the press, so a click's lone box moves no more than the pointer.
- Spaces snap only between neighbors, each frame's nearest past either edge that overlaps it across the axis, within 64 frames along it (`SnapTargets`, pure, world units).
- ⇧ keeps the drag to one axis and snaps and guides along that axis alone (`SnapTargets.snap(_:movedBy:within:only:)`).
- A snap lands exactly on the line: the core's translation adjuster moves each box by exactly what it says on a changed axis, and ties go to edges and middles (`SnapTargets`), then the near edge.

## Sections

[Architecture](../../docs/topics/snapping.md#architecture) · [Testing](../../docs/topics/snapping.md#testing)
