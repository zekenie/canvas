---
paths:
  - "Sources/Transform/**"
  - "Tests/TransformTests/**"
  - "Tests/FramesTests/TurnTests.swift"
  - "Tests/SubboardsTests/TurnTests.swift"
  - "Tests/CompositionTests/TransformShippedTests.swift"
---

# Transform

Transform: turning a shape into another kind under its own id: channels, the kinds that offer them and the kinds that take them, the menu item and the command, and a frame into a subboard.

Related: [frames](frames.md), [subboards](subboards.md), [containers](containers.md), [boards in a file](boards-in-a-file.md), [context menus](context-menus.md), [slash commands](slash-commands.md), [locking](locking.md), [titles](titles.md), [mentions](mentions.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Transform](../../docs/plugin-system.md#transform).

Details: [docs/topics/transform.md](../../docs/topics/transform.md), 15k characters. Search it for the names you're changing (`grep -n canTurn docs/topics/transform.md`); don't read it whole.

## Don't break

- The core knows no transform graph, and lends only `transaction.turn(_:into:)` and `transaction.move(_:toBoardOwnedBy:)`; a target's closure changes the document only through the transaction it's given.
- A read-only shape can be turned by `canTurn(_:into:)` but turning it is refused, and it shakes.
- A frame has no text, so `/turn-into-subboard` is typed in the command bar `/` opens under the selection.
- Not built: the reverse (subboard → frame), a transform in `canvas draw`.

## Sections

[Architecture](../../docs/topics/transform.md#architecture) · [Testing](../../docs/topics/transform.md#testing)
