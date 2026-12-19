---
paths:
  - "Sources/DetailPanel/**"
  - "Tests/DetailPanelTests/**"
  - "Tests/CompositionTests/InspectorTests.swift"
  - "Tests/CompositionTests/InspectorFocusShippedTests.swift"
  - "Tests/CompositionTests/InspectorMirrorTests.swift"
  - "Tests/CanvasTesting/Windows.swift"
  - "Sources/CanvasUI/SwiftUIBridge.swift"
  - "Sources/Find/FindPanel.swift"
  - "Sources/Boards/BoardHeadings.swift"
  - "Sources/Constraints/ConstraintPanel.swift"
---

# The detail panel

The detail panel: sections, tabs and status lines (one tab drawn on its own: `DetailTabView`), headers, bindings, read-only shapes, text boxes, list rows (a row, a group's header, a search field, the list with a highlight in its caller's binding, pages of its own, a share of the panel's height and a click of its own), the code editor with its completions, board headings (what a board's shapes list is headed by, from the plugin that names boards), and its takeovers and bands (what it shows in place of a shape's details or over them, from other plugins, the shipped ones' contributors, and where Escape and ⌘. go, told apart).

Related: [fuzzy matching](fuzzy-matching.md), [table of contents](table-of-contents.md), [find](find.md), [text editing](text-editing.md), [titles](titles.md), [validation](validation.md), [mentions](mentions.md), [neighbors](neighbors.md), [boards](boards.md), [types](types.md), [locking](locking.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The detail panel](../../docs/plugin-system.md#the-detail-panel).

Details: [docs/topics/detail-panel.md](../../docs/topics/detail-panel.md), 60k characters. Search it for the names you're changing (`grep -n isActive docs/topics/detail-panel.md`); don't read it whole.

## Don't break

- Keep the sugar's closure types unannotated, and never name `Transaction` in a file that imports SwiftUI.
- `isActive` is read in the body, so it reads observable state and the panel redraws only when it flips.
- The registry refuses a row's tab titled as another tab (`checkTabs` reads the three points).
- The ring is redone only while the keyboard is in the panel (`hasKeyboard`), so a selection stepping on the canvas costs no walk of the window.
- Call `canvas.mouseDown` directly in a test: `sendEvent` mouse-downs don't reach views in an unshown window.

## Sections

[Architecture](../../docs/topics/detail-panel.md#architecture) · [Testing](../../docs/topics/detail-panel.md#testing)
