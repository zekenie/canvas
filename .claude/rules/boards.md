---
paths:
  - "Sources/Boards/**"
  - "Tests/BoardsTests/**"
  - "Sources/CanvasUI/BoardWindowController.swift"
  - "Tests/CompositionTests/BoardWindowTests.swift"
  - "Tests/CompositionTests/BoardsTests.swift"
  - "Tests/CompositionTests/SteppingShippedTests.swift"
  - "Tests/CompositionTests/TitleDuplicateShippedTests.swift"
---

# Boards

Getting around a file's boards: opening a board, Enclosing Board, a board's name (the root's, the file's, which the editor holds) and where it heads other plugins' lists, the path's crumbs and their menus; and a shape's path (`ShapePath`, `ShapePaths`), what tells it apart from the others, and the warning of a path two shapes share (`PathValidationPlugin`, `PathIndex`).

Related: [boards in a file](boards-in-a-file.md), [subboards](subboards.md), [selection](selection.md), [table of contents](table-of-contents.md), [find](find.md), [editor](editor.md), [titles](titles.md), [keyboard](keyboard.md), [queries](queries.md), [validation](validation.md), [topology](topology.md), [jump to](jump-to.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Boards](../../docs/plugin-system.md#boards), [The path](../../docs/plugin-system.md#the-path), [A crumb's menu](../../docs/plugin-system.md#a-crumbs-menu), [Paths two shapes share](../../docs/plugin-system.md#paths-two-shapes-share).

Details: [docs/topics/boards.md](../../docs/topics/boards.md), 35k characters. Search it for the names you're changing (`grep -n CrumbMenuLayer docs/topics/boards.md`); don't read it whole.

## Don't break

- A menu showing or closing redraws only `CrumbMenuLayer`, never the pill.
- A shape the commit only moved (`ChangeSet.moved`) is passed over: a frame dragged with its contents changes no path; a shape dropped into a frame is changed.
- The path's keys are read through `KeyMeaning` (`PathKey.init`), so Caps Lock changes none.
- Run the command with `editor.perform(.boardPath)`: BoardsTests has no menu bar; CompositionTests' `boardWindowTests` press ⌥⌘P through the real menus.

## Sections

[Architecture](../../docs/topics/boards.md#architecture) · [A shape's path, and the warning of one two shapes share](../../docs/topics/boards.md#a-shapes-path-and-the-warning-of-one-two-shapes-share) · [Testing the path](../../docs/topics/boards.md#testing-the-path) · [Stepping out, then up](../../docs/topics/boards.md#stepping-out-then-up) · [The path by keys](../../docs/topics/boards.md#the-path-by-keys) · [Testing](../../docs/topics/boards.md#testing)
