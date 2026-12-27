---
paths:
  - "Sources/Canvas/Rendering/**"
  - "Sources/Canvas/Editor/ShapeIndex.swift"
  - "Sources/Canvas/Editor/SpatialGrid.swift"
  - "Sources/CanvasUI/CanvasView.swift"
  - "Sources/CanvasUI/MinimapView.swift"
  - "Sources/CanvasUI/MinimapPicture.swift"
  - "Sources/CanvasUI/ZoomIndicator.swift"
  - "Sources/**/*Skeleton.swift"
  - "Sources/**/*Overlay.swift"
  - "Tests/CanvasTests/DrawingTests.swift"
  - "Tests/CanvasTests/GridTests.swift"
  - "Tests/CanvasTests/PreviewTests.swift"
  - "Tests/CanvasTests/Skeleton*.swift"
  - "Tests/CanvasTests/OutlineTests.swift"
  - "Tests/CanvasTests/PictureTests.swift"
  - "Tests/CanvasTests/ShapeIndexTests.swift"
  - "Tests/CanvasTests/SpatialIndexTests.swift"
  - "Tests/CanvasTests/ShadowTests.swift"
  - "Tests/CanvasTests/DimTests.swift"
  - "Tests/CanvasTests/OutlineStrokeTests.swift"
  - "Tests/CanvasTests/ShownShapesTests.swift"
  - "Tests/CanvasTests/MergingTests.swift"
  - "Tests/CanvasTests/RaisedShapeTests.swift"
  - "Tests/CanvasTesting/Lenses.swift"
  - "Tests/CanvasTesting/Merging.swift"
  - "Tests/CanvasUITests/**"
  - "Tests/CanvasTesting/Rendering.swift"
  - "Tests/CanvasTesting/Grid.swift"
  - "Tests/CanvasTesting/Cables.swift"
  - "Tests/CompositionTests/SkeletonsShippedTests.swift"
  - "Tests/CompositionTests/OutlinesShippedTests.swift"
---

# Drawing

Board previews; shapes drawn in another shape's place, for the distance, and up off the board; what a frame may cost (the dot grid, culling, skeletons, batches, what the editor keeps); the minimap and the zoom above it; the pointer over the views the canvas hosts; and how to test each.

Related: [editor](editor.md), [benchmarks](benchmarks.md), [testing](testing.md), [plugins and kinds](plugins-and-kinds.md), [subboards](subboards.md), [titles](titles.md), [adornments](adornments.md), [validation](validation.md), [Quick Look](quick-look.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Skeletons](../../docs/plugin-system.md#skeletons), [The core's part: board previews](../../docs/plugin-system.md#the-cores-part-board-previews), [Outlines](../../docs/plugin-system.md#outlines).

Details: [docs/topics/drawing.md](../../docs/topics/drawing.md), 62k characters. Search it for the names you're changing (`grep -n renderBitmap docs/topics/drawing.md`); don't read it whole.

## Don't break

- At a scale other than 1, read `renderBitmap` with `pixel(_:at:scale:)`: `changedPixels` holds only at 1×.
- A skeleton asks no provider: its paper is the kept frame (`context.shapes.frame(of:)`).
- A plugin that draws something on shapes says which (`registrar.marksShapes`), or one merged from afar (`ShapeMerging`) isn't drawn under it.
- An overlay that draws on shapes lists them with `context.paintOrder(in:)`, not the editor's, and says `followsRaisedShapes`: else it stays under a raised shape.
- A pan works the selection's box out again only while some kind's geometry reads the camera (`editor.geometriesReadCamera`).
- The stand-in edited through is drawn in full itself (`context.isEditedThrough`).
- `./build.sh bench` holds ten 10,000-shape subboards in view to a frame while they fill.
- A test of a canvas's subviews with nothing open expects `[canvas.zoomIndicator]` (ParityTests hide it).

## Sections

[Board previews](../../docs/topics/drawing.md#board-previews) · [Shapes drawn in another shape's place](../../docs/topics/drawing.md#shapes-drawn-in-another-shapes-place) · [Shapes drawn for the distance](../../docs/topics/drawing.md#shapes-drawn-for-the-distance) · [What a frame costs](../../docs/topics/drawing.md#what-a-frame-costs) · [The minimap](../../docs/topics/drawing.md#the-minimap) · [The views the canvas hosts](../../docs/topics/drawing.md#the-views-the-canvas-hosts) · [Testing](../../docs/topics/drawing.md#testing)
