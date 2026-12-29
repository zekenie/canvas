---
paths:
  - "Sources/TableOfContents/**"
  - "Tests/TableOfContentsTests/**"
  - "Tests/CompositionTests/ContentsPanelTests.swift"
  - "Tests/CompositionTests/ContentsDragShippedTests.swift"
  - "Sources/Boards/BoardHeadings.swift"
---

# The table of contents

The table of contents: rows and marks, nesting, sections (a kind's rows gathered under one row at each level: References), held rows (an open row's row kept at the list's top while its rows scroll under it), what's listed (every shape of the board shown, front to back, the selection on its rows), hover, rows read from more than their shape, another board's outline, the window's sidebar it is in, the keyboard (Focus Sidebar, walking the list, what VoiceOver hears, the outline's keys), and dragging rows.

Related: [host slots](host-slots.md), [detail panel](detail-panel.md), [keyboard navigation](keyboard-navigation.md), [selection](selection.md), [neighbors](neighbors.md), [validation](validation.md), [locking](locking.md), [titles](titles.md), [mentions](mentions.md), [boards](boards.md), [containers](containers.md), [moving](moving.md), [boards in a file](boards-in-a-file.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The table of contents](../../docs/plugin-system.md#the-table-of-contents), [Dragging rows](../../docs/plugin-system.md#dragging-rows), [Another board's outline](../../docs/plugin-system.md#another-boards-outline).

Details: [docs/topics/table-of-contents.md](../../docs/topics/table-of-contents.md), 55k characters. Search it for the names you're changing (`grep -n ContentsMoves docs/topics/table-of-contents.md`); don't read it whole.

## Don't break

- A row's view reads only its `ShapeRow`, never the document: the list makes it again whenever the row comes into view.
- `affected` runs on every commit, listed or not, so it must cost O(changed): a service keeps who reads what, per shape (AffectedRowTests' `RefIndex`).
- A dragged selection takes only the rows that show, none in a closed section (`showsRow(of:)`).
- A row that goes lets go only of a hover the pointer on it set (`hover(_:)`), never one the canvas set.
- A host slot's contributor needs no owner installed, so the shipped list names `TableOfContentsPlugin` alone.
- What a `contentsLine` reads beyond its shape says it changed with `contentsLinesDidChange(for:)`.
- `ContentsMoves` (`registrar.contentsMoves(admits:move:)`, one contribution) is Moving's; without one, a drop only restacks.
