---
paths:
  - "Sources/Frames/**"
  - "Tests/FramesTests/**"
  - "Tests/CompositionTests/FramesShippedTests.swift"
  - "Tests/CompositionTests/TypedContainersShippedTests.swift"
---

# Frames

Frames, the `frame` kind: a region of its board that holds shapes; its look, its hollow hit test, the Frame tool, Create Frame, its opt-ins and fixtures.

Related: [containers](containers.md), [connections](connections.md), [selection](selection.md), [context menus](context-menus.md), [titles](titles.md), [mentions](mentions.md), [drawing](drawing.md), [locking](locking.md), [transform](transform.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Frames](../../docs/plugin-system.md#frames).

Details: [docs/topics/frames.md](../../docs/topics/frames.md), 16k characters. Search it for the names you're changing (`grep -n minimumSize docs/topics/frames.md`); don't read it whole.

## Don't break

- A frame's hit test is hollow (`hitTest`): while it holds shapes, only its border, 6 view points either side of its edge (`FrameStyle.borderReach`, its `hitMargin`).
- The marquee selects a frame only when it reaches its edge or holds it whole, never drawn wholly inside it (`BrushHitTesting`).
- A frame is never under its placement's `minimumSize` (`Frame.minimumSize`, 96 × 64).
- A frame can be of types, never one, and has no words (`typeable(fillsFromWords: false)`).
- What a frame holds is in front of it, found first, as in tldraw's `hitFrameInside`.

## Sections

[Architecture](../../docs/topics/frames.md#architecture)
