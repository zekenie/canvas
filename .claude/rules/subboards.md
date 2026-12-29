---
paths:
  - "Sources/Subboards/**"
  - "Tests/SubboardsTests/**"
  - "Tests/CompositionTests/SubboardFileTests.swift"
  - "Tests/CompositionTests/SubboardSlotShippedTests.swift"
  - "Tests/CompositionTests/LockedShapeTests.swift"
  - "Tests/CompositionTests/TypedContainersShippedTests.swift"
---

# Subboards

Subboards, the `subboard` kind: a card that owns a board; its description, its opt-ins, its look and preview, its skeleton, and its fixtures.

Related: [boards](boards.md), [boards in a file](boards-in-a-file.md), [drawing](drawing.md), [titles](titles.md), [mentions](mentions.md), [detail panel](detail-panel.md), [transform](transform.md), [scheduling](scheduling.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Subboards](../../docs/plugin-system.md#subboards).

Details: [docs/topics/subboards.md](../../docs/topics/subboards.md), 17k characters. Search it for the names you're changing (`grep -n ports docs/topics/subboards.md`); don't read it whole.

## Don't break

- A subboard can be of types, never one; its description is its words (`sub.typeable()`).
- What's on a locked subboard's board refuses every change (each try shakes it) and takes nothing new (`isBoardReadOnly`).
- Ports are `sub.subboardLinks()` (SubboardLinks.swift: `ports(SubboardLink.self)`).
- Turn into Subboard is in a card's menu and `/turn-into-subboard`: the closure turns it with `transaction.turn`.
- With a time slot it's another card (`SlotCard`), as long as the slot: draw, outline and measure it by its laid-out frame (`context.frame(of:)`), never `shape.frame`.
- A subboard is a place, not a sheet of paper as a note is; its skeleton (`SubboardSkeleton.swift`) is fills alone, with no shadow, symbol or count.

## Sections

[Architecture](../../docs/topics/subboards.md#architecture)
