---
paths:
  - "Sources/Canvas/Editor/Accessibility.swift"
  - "Sources/CanvasUI/ShapeElements.swift"
  - "Sources/CanvasUI/CanvasUIStyle.swift"
  - "Tests/CanvasUITests/CanvasAccessibilityTests.swift"
  - "Tests/CompositionTests/CanvasAccessibilityShippedTests.swift"
  - "Tests/BenchmarkTests/AccessibilityBenchmarks.swift"
  - "Sources/Selection/Accessibility.swift"
  - "Sources/StickyNotes/NoteAccessibility.swift"
---

# Accessibility

What VoiceOver hears of the canvas: the core's description of a shape (`ShapeAccessibility`, `editor.accessibleDescription(of:)`), the order and parts one plugin may claim, announcements, the selection as the focus, and CanvasUI's elements (`ShapeElement`), the only NSAccessibility code for the canvas.

Related: [keyboard navigation](keyboard-navigation.md) (P9, named for VoiceOver), [selection](selection.md), [titles](titles.md), [editing](editing.md), [drawing](drawing.md), [host slots](host-slots.md), [benchmarks](benchmarks.md), [testing](testing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Describing a shape for VoiceOver](../../docs/plugin-system.md#describing-a-shape-for-voiceover).

Details: [docs/topics/accessibility.md](../../docs/topics/accessibility.md), 18k characters. Search it for the names you're changing (`grep -n ShapeElement docs/topics/accessibility.md`); don't read it whole.

## Don't break

- `ShapeElements.swift` holds the only NSAccessibility code for the canvas.
- With no contribution a shape is its kind's label alone (`registry.label(of:)`), and so is a shape kept aside (`isOpaque`).
- A `ShapeElement` is kept by shape id (`ShapeElements.elements`) until a commit removes the shape or another board is shown, so it is the same element across pans and commits.
- The children are worked out again only when the board, `revision`, `layoutRevision`, the camera, the view's size or the selection changed (`ShapeElements.Key`).
- `SelectionTests/RefusalShakeTests.swift` holds the announcement's counts and its quiet.

## Sections

[What a shape says](../../docs/topics/accessibility.md#what-a-shape-says) · [The selection, the order and the parts](../../docs/topics/accessibility.md#the-selection-the-order-and-the-parts) · [Announcements](../../docs/topics/accessibility.md#announcements) · [CanvasUI's elements](../../docs/topics/accessibility.md#canvasuis-elements) · [Testing](../../docs/topics/accessibility.md#testing)
