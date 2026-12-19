---
paths:
  - "Sources/Canvas/Editor/UndoHistory.swift"
  - "Sources/Canvas/Editor/CanvasEditor+Undo.swift"
  - "Sources/Canvas/Model/DocumentDelta.swift"
  - "Sources/CanvasUI/BoardWindow.swift"
  - "Sources/Canvas/Editor/TextUndo.swift"
  - "Tests/CanvasTests/Undo*.swift"
  - "Tests/CanvasTests/DocumentDeltaTests.swift"
  - "Tests/CanvasTests/WritesAcrossBoardsTests.swift"
  - "Tests/CanvasTests/FileValueTests.swift"
  - "Tests/CompositionTests/Undo*.swift"
  - "Tests/CanvasUITests/BoardWindowTests.swift"
  - "Tests/CanvasTests/TakingTests.swift"
---

# Undo

The core's undo: steps, groups and coalescing, `DocumentDelta`, one history across a file's boards, and testing it.

Related: [editor](editor.md), [boards in a file](boards-in-a-file.md), [boards on disk](boards-on-disk.md), [selection](selection.md), [editing](editing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Undo](../../docs/plugin-system.md#undo).

Details: [docs/topics/undo.md](../../docs/topics/undo.md), 15k characters. Search it for the names you're changing (`grep -n transact docs/topics/undo.md`); don't read it whole.

## Don't break

- Undo records every commit into steps, tldraw's model, not `NSUndoManager`'s (`editor.undoHistory`).
- A held arrow key's nudges are one step; `undoHistory.group("Name")` makes several one, and nested, the outermost counts.
- A step of file values alone names no shape and reaches no board; it is still made on the board shown (or `transact(on:)`'s).
- Change counts are synchronous (no run-loop spin for `isDocumentEdited`).

## Sections

[Architecture](../../docs/topics/undo.md#architecture) · [Testing](../../docs/topics/undo.md#testing)
