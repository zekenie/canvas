@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Keyboard
import Selection
import TestKit

// Places on empty canvas with a meaning of their own (`CanvasPlaces`): here everything right of 500, where a double-click puts down a knob and a
// drag begins a session of the test's.

@MainActor
private final class PlaceLog {
    var pressed: [CGPoint] = [], dragged = 0
}

@MainActor
private final class PlaceSession {
    let log: PlaceLog
    init(_ log: PlaceLog) { self.log = log }
}

extension PlaceSession: Session {
    func drag(_ pointer: Pointer, in editor: CanvasEditor) { log.dragged += 1 }
    func cancel(in editor: CanvasEditor) -> Bool { true }
}

/// Knobs, put down by a double-click right of 500, where a drag is the test's.
private struct PlacesPlugin: CanvasPlugin {
    let log: PlaceLog
    var id: PluginID { "places" }
    func register(into registrar: inout PluginRegistrar) {
        let log = log
        var knob: Placement?
        registrar.shape(KnobDefinition()) { knob = $0.placement(size: CGSize(width: 40, height: 40)) { Knob() } }
        registrar.pressesOnCanvas(doubleClick: { _, point in point.x > 500 ? knob : nil }, drag: { _, point in
            guard point.x > 500 else { return nil }
            log.pressed.append(point)
            return PlaceSession(log)
        })
    }
}

@MainActor private func desk() throws -> (h: EditorHarness, log: PlaceLog) {
    let log = PlaceLog()
    return (try EditorHarness(plugins: [FixturesPlugin(), KeyboardPlugin(), SelectionPlugin(), doubleClickCards(), PlacesPlugin(log: log)]), log)
}

@MainActor let canvasPlaceTests = Suite("Places on empty canvas", [
    test("A double-click there puts down what it says, and anywhere else the claimed kind") {
        let (h, _) = try desk()
        h.click(at: CGPoint(x: 600, y: 100))
        h.click(at: CGPoint(x: 600, y: 100), clickCount: 2)
        expectEqual(h.editor.document.shapes.map(\.kind), [Knob.kind])
        h.click(at: CGPoint(x: 200, y: 100))
        h.click(at: CGPoint(x: 200, y: 100), clickCount: 2)
        expectEqual(h.editor.document.shapes.count, 2)
        expect(h.editor.document.shapes.last?.kind == Card.kind)
    },
    test("A drag from there begins its session past the threshold; with ⇧ or ⌘, or from anywhere else, it selects") {
        let (h, log) = try desk()
        let box = h.add(Box(CGRect(x: 620, y: 120, width: 20, height: 20)))
        h.press(at: CGPoint(x: 600, y: 100))
        h.drag(to: CGPoint(x: 601, y: 100))
        expectEqual(log.pressed, [])
        h.drag(to: CGPoint(x: 700, y: 200))
        expectEqual(log.pressed, [CGPoint(x: 600, y: 100)])
        expectEqual(log.dragged, 1)
        h.release()
        expectEqual(h.editor.selectedShapeIDs, [])
        for held in [Modifiers.shift, .command] {
            h.hold(held)
            h.press(at: CGPoint(x: 600, y: 100))
            h.drag(to: CGPoint(x: 700, y: 200))
            h.release()
            h.hold([])
            expectEqual(h.editor.selectedShapeIDs, [box])
            h.editor.selection = nil
        }
        h.press(at: CGPoint(x: 490, y: 100))
        h.drag(to: CGPoint(x: 700, y: 200))
        h.release()
        expectEqual(h.editor.selectedShapeIDs, [box])
        expectEqual(log.pressed.count, 1)
    },
    test("In the bounds of what's selected a drag moves that, there too") {
        let (h, log) = try desk()
        let first = h.add(Box(CGRect(x: 600, y: 100, width: 20, height: 20))), second = h.add(Box(CGRect(x: 700, y: 200, width: 20, height: 20)))
        h.editor.selectedShapeIDs = [first, second]
        h.press(at: CGPoint(x: 660, y: 150))
        h.drag(to: CGPoint(x: 670, y: 170))
        h.release()
        expectEqual(log.pressed, [])
        expectEqual(h.editor.document[first]?.box?.origin, CGPoint(x: 610, y: 120))
    },
])
