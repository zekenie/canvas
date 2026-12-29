---
paths:
  - "Sources/Locking/**"
  - "Tests/LockingTests/**"
  - "Tests/CompositionTests/LockedShapeTests.swift"
  - "Tests/CanvasTesting/ReadOnly.swift"
---

# Locking

Locking: the locked property, read-only shapes, the chip and the row's lock, and `/lock` and `/unlock` (the shake is Selection's, the fade Adornments').

Related: [editor](editor.md), [publishing](publishing.md), [adornments](adornments.md), [selection](selection.md), [slash commands](slash-commands.md), [context menus](context-menus.md), [table of contents](table-of-contents.md), [containers](containers.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Locking](../../docs/plugin-system.md#locking).

Details: [docs/topics/locking.md](../../docs/topics/locking.md), 12k characters. Search it for the names you're changing (`grep -n Frozen docs/topics/locking.md`); don't read it whole.

## Don't break

- A locked board (`editor.isBoardReadOnly`) refuses every change on it, its own lock included, each try shaking the shape tried; a subboard on it opens, and its board is read-only too.
- A locked shape is held whole: it closes its board, and nothing from outside the file writes it.
- `/unlock` is never reached from a shape's text, since a locked shape's text can't be edited.
- A plugin list with Locking needs `SlashCommandsPlugin()` (the registry refuses a contribution whose owner isn't installed).
- Core and horizontal tests use CanvasTesting's `FreezingPlugin` and `Frozen` for read-only shapes, never Locking.

## Sections

[Architecture](../../docs/topics/locking.md#architecture) · [Testing](../../docs/topics/locking.md#testing)
