---
paths:
  - "Sources/Canvas/Editor/**"
  - "Sources/Canvas/Tools/**"
  - "Sources/Canvas/Model/ChangeSet.swift"
  - "Sources/Canvas/Model/ReverseIndex.swift"
  - "Sources/Canvas/Shapes/LayoutInputs.swift"
  - "Tests/CanvasTests/ShapeIndexTests.swift"
  - "Tests/CanvasTests/LaidOutTests.swift"
  - "Tests/CanvasTests/ViewValueTests.swift"
  - "Tests/CanvasTesting/Stretches.swift"
  - "Sources/Canvas/Model/Transaction.swift"
  - "Sources/Canvas/Model/CanvasDocument.swift"
  - "Sources/Canvas/Model/ShapeStack.swift"
  - "Sources/Canvas/Model/ShapeMap.swift"
  - "Tests/CanvasTests/ShapeStackTests.swift"
  - "Sources/Canvas/Rendering/OutlineStandoff.swift"
  - "Sources/Canvas/Style.swift"
  - "Sources/Geometry/**"
  - "Sources/CanvasUI/CanvasView.swift"
  - "Sources/CanvasUI/SwiftUIBridge.swift"
  - "Sources/CanvasUI/PopoverView.swift"
  - "Sources/Canvas/Editor/Cards.swift"
  - "Sources/CanvasUI/CardView.swift"
  - "Tests/CanvasUITests/CardViewTests.swift"
  - "Tests/CanvasTests/CardTests.swift"
  - "Tests/CanvasTesting/CardProbe.swift"
  - "Tests/CanvasTests/EditorTests.swift"
  - "Tests/CanvasTests/DeliveryTests.swift"
  - "Tests/CanvasTests/InputTests.swift"
  - "Tests/CanvasTests/EdgeScrollTests.swift"
  - "Tests/CanvasTests/HandTests.swift"
  - "Tests/CanvasTests/ZoomTests.swift"
  - "Tests/CanvasTests/ToolLockTests.swift"
  - "Tests/CanvasTests/ReadOnlyTests.swift"
  - "Tests/CanvasTests/ReadOnlyBoardTests.swift"
  - "Tests/CanvasTests/TurningTests.swift"
  - "Tests/CanvasTests/ChangeSetTests.swift"
  - "Tests/CanvasTests/DocumentTests.swift"
  - "Tests/CanvasTests/PopoverTests.swift"
  - "Tests/CanvasTests/PopUpMenuTests.swift"
  - "Tests/CanvasTests/WholeTests.swift"
  - "Tests/CanvasUITests/MenuPopUpTests.swift"
  - "Tests/CanvasTests/GeometryTests.swift"
  - "Tests/CanvasTests/TranslationAdjusterTests.swift"
  - "Tests/CanvasTests/TranslationTakerTests.swift"
  - "Tests/CanvasTesting/EditorHarness.swift"
  - "Tests/CanvasUITests/ToolPickerTests.swift"
  - "Sources/Canvas/Plugins/Commands.swift"
  - "Tests/CanvasTests/CommandTests.swift"
  - "Tests/CanvasTests/PlacingLaterTests.swift"
  - "Tests/CanvasTests/InsertTests.swift"
  - "Tests/CanvasTests/PlacementFitTests.swift"
---

# The editor

What `CanvasEditor`, the headless core, lends every plugin: how a board holds its shapes (a value that costs what a change reaches), labels and symbols, the default tool, outlines and their standoff, read-only shapes, drawing offsets, the glide, skeleton levels, cards, commands (each declared once by its plugin, what it acts on and when) and zoom, shapes placed later, keys, the hand and the middle button, the translation adjuster and taker, files dragged in from the Finder, where the editor's file is, service and session hooks and the order services hear a change in, edge scrolling.

Related: [plugins and kinds](plugins-and-kinds.md), [undo](undo.md), [editing](editing.md), [drawing](drawing.md), [keyboard](keyboard.md), [selection](selection.md), [snapping](snapping.md), [locking](locking.md), [boards in a file](boards-in-a-file.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The editor, the document, and drawing](../../docs/plugin-system.md#the-editor-the-document-and-drawing), [Outlines](../../docs/plugin-system.md#outlines), [Skeletons](../../docs/plugin-system.md#skeletons).

Details: [docs/topics/editor.md](../../docs/topics/editor.md), 94k characters. Search it for the names you're changing (`grep -n CanvasView docs/topics/editor.md`); don't read it whole.

## Don't break

- A plugin that decorates along an outline reads `editor.outlineGap` and `editor.outlinePath(of:)`, never the number.
- The core names no shape and no plugin in it (CanvasTests' `layoutReadingTests`).
- `CanvasView` (CanvasUI) only turns NSEvents into editor calls and hosts the editing view, the minimap and the zoom above it.
- A `readOnlyShapes(leavingBoardsOpen:)` rule holds a shape, not its board: what closes a board or guards a subtree asks `isReadOnlyWhole`.
- What fits a board in view goes by `editor.boardBounds` (shapes and `registrar.boardArea`), not `shapeBounds`.
- `editor.layoutRevision` is what a plugin that keeps something worked out from geometry keys it by, beside `revision`.
- `registry.referencingKinds` are the kinds whose props bind shapes, the only ones to walk for bindings.
- `editor.frame(inFile:)` is the laid-out frame of a shape on any board the editor can show.
- View values (`Sources/Canvas/Editor/ViewValues.swift`) are what a plugin keeps of how a file is viewed on this Mac, never in the file.

## Sections

[Architecture](../../docs/topics/editor.md#architecture)
