---
paths:
  - "Sources/Selection/**"
  - "Tests/SelectionTests/**"
  - "Tests/CompositionTests/CanvasViewTests.swift"
  - "Tests/CompositionTests/SteppingShippedTests.swift"
  - "Tests/CompositionTests/GoingBackShippedTests.swift"
  - "Tests/CompositionTests/PartsShippedTests.swift"
---

# Selection

The selection and the select tool, the marquee, handles and resizing, opening, Back, canvas buttons, decorations, going to shapes, faces, the refusal shake, groups selected as one, items selected inside a shape.

Related: [locking](locking.md), [grouping](grouping.md), [containers](containers.md), [keyboard](keyboard.md), [editor](editor.md), [editing](editing.md), [adornments](adornments.md), [connections](connections.md), [mentions](mentions.md), [table of contents](table-of-contents.md), [boards](boards.md), [jump to](jump-to.md), [neighbors](neighbors.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Selection](../../docs/plugin-system.md#selection), [Resizing](../../docs/plugin-system.md#resizing), [Canvas buttons](../../docs/plugin-system.md#canvas-buttons), [Drawn for a shape: DecorationHits](../../docs/plugin-system.md#drawn-for-a-shape-decorationhits), [Faces: clickable parts of a shape](../../docs/plugin-system.md#faces-clickable-parts-of-a-shape), [Spots: the part of a shape the pointer is on](../../docs/plugin-system.md#spots-the-part-of-a-shape-the-pointer-is-on), [Refusing a change: the shake](../../docs/plugin-system.md#refusing-a-change-the-shake), [Groups selected as one](../../docs/plugin-system.md#groups-selected-as-one), [Moving between shapes](../../docs/plugin-system.md#moving-between-shapes), [Walking shapes](../../docs/plugin-system.md#walking-shapes), [Parts of a shape](../../docs/plugin-system.md#parts-of-a-shape).

Details: [docs/topics/selection.md](../../docs/topics/selection.md), 91k characters. Search it for the names you're changing (`grep -n revealIfOffscreen docs/topics/selection.md`); don't read it whole.

## Don't break

- Every kind is selectable unless it opts out (`x.unselectable()`, or `x.selectable { ... }` per shape); the select tool sees through such shapes, nothing else does.
- `editor.isHovered(id)` is observed per shape, so a view of one shape hears only that shape's hover change.
- A plugin whose rule makes shapes read-only (Locking) installs nothing for the shake: `SelectionPlugin` has it.
- A double-click is `editor.doubleClick`, not `open`: it may go elsewhere (`GoingByDoubleClick`).
- A part's rect (`revealIfOffscreen(rect:)`) counts no row above; a hit is never on a skeleton (`SelectableHit.part`).
- `editor.isHoverHeld` (observed) says what is shown is the only light on the board, as while a formula is written; Neighbors shows no light while it is set.
