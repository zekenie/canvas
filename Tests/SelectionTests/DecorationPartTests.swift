@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Keyboard
import Selection
import TestKit

// The parts of what a plugin draws for a shape outside it (`DecorationHit.part`): here a strip above a shape's top-left corner, 120 by 20
// world units and 10 above it, in two halves, `name` and `value`. A part is a spot of its shape by its id, a press on one the shape's (it
// selects it, a drag moves it), and released within the drag threshold it clicks the face its plugin says it is (`shapeFaces(atPart:)`):
// `value` is one, `name` is none.

/// The strip drawn above a shape with this frame, and its halves.
private func strip(of frame: CGRect) -> CGRect { CGRect(x: frame.minX, y: frame.minY - 30, width: 120, height: 20) }
private func half(_ name: String, of frame: CGRect) -> CGRect {
    CGRect(x: frame.minX + (name == "name" ? 0 : 60), y: frame.minY - 30, width: 60, height: 20)
}

@MainActor private final class Clicks {
    var parts: [String] = []
    var shapes: [ShapeID] = []
    var selection: [[ShapeID]] = []
}

@MainActor private func stripsPlugin(_ clicks: Clicks) -> Contributor {
    Contributor(id: "strips") { r in
        r.decorationHits(withParts: { editor, point, include in
            for record in editor.paintOrder().reversed() {
                guard let frame = record.box, include(record), strip(of: frame).contains(point) else { continue }
                return DecorationHit(shape: record.id, part: half("name", of: frame).contains(point) ? "name" : "value")
            }
            return nil
        })
        r.shapeFaces(atPart: { (_: CanvasEditor, shape: AnyShapeRecord, part: String) -> String? in part == "value" ? part : nil },
                     click: { part, editor in
                         clicks.parts.append(part)
                         clicks.selection.append(editor.selectedShapeIDs)
                     })
    }
}

@MainActor private func partName(_ h: EditorHarness) -> String? { h.editor.hoveredPart?.id.base as? String }

/// What answers to the pointer on a strip's `value`, and not on its `name`.
@MainActor private func answersPlugin() -> Contributor {
    Contributor(id: "answers") { r in
        r.shapeSpots(at: { (_: CanvasEditor, shape: AnyShapeRecord, point: CGPoint) -> String? in shape.box.flatMap { half("value", of: $0).contains(point) ? "answer" : nil } })
    }
}

@MainActor let decorationPartTests = Suite("Parts of what is drawn for a shape", [
    test("the part the pointer is on is known by its own id, and the shape is hovered as for any drawing of its") {
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), stripsPlugin(Clicks())])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100)))       // its halves: 100 to 160 and 160 to 220, 70 to 90
        h.move(to: CGPoint(x: 120, y: 80))
        expectEqual(partName(h), "name")
        expectEqual(h.editor.hoveredPart?.shape, box)
        expectEqual(h.editor.hovered, box)
        h.move(to: CGPoint(x: 180, y: 80))
        expectEqual(partName(h), "value", "the other half, another part")
        h.move(to: CGPoint(x: 240, y: 80))
        expectEqual(partName(h), nil, "beside the strip")
        expectEqual(h.editor.hovered, nil)
    },
    test("a part is a spot of its shape only where something answers to the pointer there: a part that lights nothing is in no light's way") {
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), stripsPlugin(Clicks()), answersPlugin()])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100)))
        h.move(to: CGPoint(x: 120, y: 80))
        expectEqual(partName(h), "name")
        expectEqual(h.editor.hoveredSpot, nil)
        h.move(to: CGPoint(x: 180, y: 80))
        expectEqual(partName(h), "value")
        expectEqual(h.editor.hoveredSpot, ShapeSpot("answer", on: box))
        h.move(to: CGPoint(x: 240, y: 80))
        expectEqual(h.editor.hoveredSpot, nil)
        expectEqual(partName(h), nil)
    },
    test("a press on a part is the shape's: it selects it, and released within the drag threshold clicks the face the part is, once the shape is selected") {
        let clicks = Clicks()
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), stripsPlugin(clicks)])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100)))
        h.click(at: CGPoint(x: 180, y: 80))
        expectEqual(clicks.parts, ["value"])
        expectEqual(clicks.selection, [[box]], "selected first, as any press selects")
        h.click(at: CGPoint(x: 120, y: 80))
        expectEqual(clicks.parts, ["value"], "a part that is no face: the shape's press, no click")
        expectEqual(h.editor.selection, box)
    },
    test("a drag from a part past the drag threshold moves the shape and clicks nothing") {
        let clicks = Clicks()
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), stripsPlugin(clicks)])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100)))
        h.press(at: CGPoint(x: 180, y: 80))
        h.drag(to: CGPoint(x: 200, y: 100))
        h.release()
        expectEqual(clicks.parts, [])
        expectEqual(h.editor.document[box]?.box?.origin, CGPoint(x: 120, y: 120))
    },
    test("only on a plain press, and none on a shape drawn as a skeleton, which shows none of what is drawn in full") {
        let clicks = Clicks()
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), stripsPlugin(clicks)])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100)))
        h.hold(.shift)
        h.wait(200)
        h.click(at: CGPoint(x: 180, y: 80))
        h.hold([])
        expectEqual(clicks.parts, [], "with ⇧ the press is the shape's")
        expectEqual(h.editor.selectedShapeIDs, [box])
        h.editor.selection = nil
        h.move(to: CGPoint(x: 180, y: 80))
        expectEqual(partName(h), "value")
        h.editor.skeletonZoom = 2
        expectEqual(partName(h), nil, "a skeleton")
        h.click(at: CGPoint(x: 180, y: 80))
        expectEqual(clicks.parts, [])
        h.editor.skeletonZoom = 0.35
        expectEqual(partName(h), "value", "drawn in full again")
    },
    test("a part that reaches into the room a handle of the only selected shape is pressed in comes before it: a click there is the part's; on the handle itself, the handle's") {
        let clicks = Clicks()
        let (h, box) = try resizeHarness([stripsPlugin(clicks)])
        // The middle of the top side is (200, 100), its handle pressed within 12 of it; the strip's value is 160 to 220, down to 90.
        let reached = CGPoint(x: 200, y: 89)
        expectEqual(h.editor.handle(atViewPoint: reached), nil)
        expectEqual(h.editor.handle(atViewPoint: CGPoint(x: 200, y: 92)), AnyHashable(ResizeHandle.top), "just off the part")
        h.move(to: reached)
        expectEqual(partName(h), "value")
        h.click(at: reached)
        expectEqual(clicks.parts, ["value"])
        h.wait(1_000)
        h.press(at: reached)
        h.drag(to: CGPoint(x: 200, y: 109))
        h.release()
        expectEqual(h.frame(of: box), resizeFrame.offsetBy(dx: 0, dy: 20), "a drag from it moves the shape, and resizes nothing")
        h.wait(1_000)
        h.resize(box, .top, by: CGPoint(x: 0, y: -20))
        expectEqual(h.frame(of: box), CGRect(x: 100, y: 100, width: 200, height: 120))
    },
])
