---
paths:
  - "Sources/Canvas/Model/CanvasFile.swift"
  - "Sources/Canvas/Model/BoardID.swift"
  - "Sources/Canvas/Editor/BoardSwitching.swift"
  - "Sources/Canvas/Editor/BoardReading.swift"
  - "Tests/CanvasTests/FileTests.swift"
  - "Tests/CanvasTests/FileValueTests.swift"
  - "Tests/CanvasTests/BoardSwitchTests.swift"
  - "Tests/CanvasTests/CascadeTests.swift"
  - "Sources/Canvas/Model/Gathering.swift"
  - "Tests/CanvasTests/TurningTests.swift"
  - "Tests/CanvasTests/GatheringTests.swift"
  - "Tests/CanvasTests/MovingAcrossBoardsTests.swift"
  - "Tests/CanvasTests/MovingOffBoardsTests.swift"
  - "Tests/CanvasTests/MovingWithArrowsTests.swift"
  - "Tests/CanvasTests/HiddenBoardTests.swift"
  - "Tests/CanvasTests/ShowableTests.swift"
  - "Tests/CanvasTests/UndoAcrossBoardsTests.swift"
  - "Tests/CanvasTests/WritesAcrossBoardsTests.swift"
  - "Tests/CanvasTests/DeletingAcrossBoardsTests.swift"
  - "Tests/CanvasTesting/Pockets.swift"
  - "Tests/CompositionTests/BoardsTests.swift"
  - "Tests/CanvasTests/TakingTests.swift"
  - "Tests/CanvasTesting/Ledgers.swift"
---

# Boards in a file

A file as a tree of boards (`CanvasFile`): ids unique across it, board revisions, the delete cascade, shapes moved onto any board of it and put down there, `transact(on:)`; and showing a board, step by step, with what services hear.

Related: [boards](boards.md), [subboards](subboards.md), [boards on disk](boards-on-disk.md), [undo](undo.md), [containers](containers.md), [editor](editor.md), [drawing](drawing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Boards in a file](../../docs/plugin-system.md#boards-in-a-file), [Showing a board](../../docs/plugin-system.md#showing-a-board).

Details: [docs/topics/boards-in-a-file.md](../../docs/topics/boards-in-a-file.md), 27k characters. Search it for the names you're changing (`grep -n willDelete docs/topics/boards-in-a-file.md`); don't read it whole.

## Don't break

- One editor holds a whole file (`editor.file`) and shows one board (`editor.board`) as `document`: what's local to a board comes from `editor.document`; never list shapes from `editor.file`.
- From `transact(on:)`, a write to a third board is in that transaction's own step, and one to the board shown commits nothing.
- One step holds the boards it reached whole (`DocumentDelta.boards`, from `ChangeSet.boardsReached`), so undo and redo put every shape back.
- Damage marks are per index (`DamageMark`, `editor.isCurrent(mark)`): a picture kept for a board (the minimap's) is current only while the editor kept that board's index.
- Nothing else is asked of a moved shape: no `willDelete` handlers run.

## Sections

[Boards in a file](../../docs/topics/boards-in-a-file.md#boards-in-a-file) · [Showing a board](../../docs/topics/boards-in-a-file.md#showing-a-board)
