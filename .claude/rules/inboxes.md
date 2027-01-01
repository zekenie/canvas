---
paths:
  - "Sources/Inboxes/**"
  - "Tests/InboxesTests/**"
  - "Tests/CompositionTests/InboxShippedTests.swift"
  - "Tests/CompositionTests/GalleryInboxes.swift"
---

# Inboxes

The `inbox` kind: a place things are put down in before anybody knows where they go, one column, the newest on top; its look and its opt-ins.

Related: [containers](containers.md) (the line it keeps), [frames](frames.md), [titles](titles.md), [adornments](adornments.md), [constraints](constraints.md), [command line](command-line.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Containers that keep a line](../../docs/plugin-system.md#containers-that-keep-a-line).

Details: [docs/topics/inboxes.md](../../docs/topics/inboxes.md).

## Don't break

- The module says how far apart things stand (`Inbox.column`) and draws; the column's behavior is the core's, for any container with a `contentLine`: fix it there, never here.
- An inbox is exactly as big as its column, never resized by hand: no `resizable()`.
- Its order is the stack's, the front-most on top. Nothing about order is stored.
- It's pressed anywhere, unlike a frame: no `hitTest` of its own.
- The lip and its notch are one size whatever stands in it (`InboxLip`).

## Sections

[Architecture](../../docs/topics/inboxes.md#architecture)
