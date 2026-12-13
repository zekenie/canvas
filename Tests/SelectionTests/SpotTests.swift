@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Keyboard
import Observation
import Selection
import TestKit

// Spots (`ShapeSpots`): a plugin's part of every shape with a box, the 20-unit square 10 in from its top-left corner (`face(of:)`),
// known by a name.

private struct Square: Hashable, Sendable { let name: String }

/// Where the spots plugin's parts are: there, or nowhere.
@MainActor private final class Squares {
    var isThere = true
    var asked = 0
}

@MainActor private func spotsPlugin(_ squares: Squares) -> Contributor {
    Contributor(id: "spots") { r in
        r.shapeSpots { _, shape, point -> Square? in
            squares.asked += 1
            return squares.isThere && shape.box.map(face(of:))?.contains(point) == true ? Square(name: "square") : nil
        }
    }
}

@MainActor private func spot(_ h: EditorHarness) -> ShapeID? {
    h.editor.hoveredSpot.flatMap { $0.id.base as? Square == Square(name: "square") ? $0.shape : nil }
}

@MainActor let spotTests = Suite("Spots", [
    test("the part of a shape the pointer is on is said as it moves, the shape hovered as ever; it goes with the pointer, a press and another tool") {
        let squares = Squares()
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), spotsPlugin(squares)])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100)))     // its square: 110 to 130, 110 to 130
        h.move(to: CGPoint(x: 200, y: 150))
        expectEqual(spot(h), nil)
        var heard = 0
        withObservationTracking { _ = h.editor.hoveredSpot } onChange: { MainActor.assumeIsolated { heard += 1 } }
        h.move(to: CGPoint(x: 120, y: 120))
        expectEqual(spot(h), box)
        expectEqual(h.editor.hovered, box)
        expectEqual(heard, 1)
        h.move(to: CGPoint(x: 200, y: 150))
        expectEqual(spot(h), nil, "off it")
        expectEqual(h.editor.hovered, box)
        h.move(to: CGPoint(x: 120, y: 120))
        h.press()
        expectEqual(spot(h), nil, "a press is the shape's")
        h.release()
        expectEqual(h.editor.selection, box)
        h.move(to: CGPoint(x: 120, y: 121))
        expectEqual(spot(h), box)
        h.editor.pointerExited()
        expectEqual(spot(h), nil, "the pointer left the canvas")
        h.move(to: CGPoint(x: 120, y: 120))
        h.editor.setTool(.hand)
        expectEqual(spot(h), nil)
        let spots = h.editor.registry.report.split(separator: "\n").first { $0.hasPrefix("spots ") }
        expectEqual(spots?.split(separator: " ").last, "ShapeSpots")
    },
    test("none on what's drawn for a shape outside it, under a handle, where a face names another shape, or on a skeleton") {
        let squares = Squares(), other = ShapeID()
        let naming = Contributor(id: "naming") { r in
            r.shapeFaces(at: { _, shape, point -> Square? in shape.box?.width == 300 ? Square(name: "pill") : nil }, click: { _, _ in }, hovering: { _, _ in other })
        }
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), KnobsPlugin(), cornersPlugin(), spotsPlugin(squares), naming])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100)))
        h.move(to: CGPoint(x: 112, y: 112))                                    // the corner drawn over the box's square
        expectEqual(h.editor.hovered, box)
        expectEqual(spot(h), nil, "on what's drawn for it")
        let knob = h.add(Knob(CGRect(x: 400, y: 100, width: 40, height: 40)))  // its square: 410 to 430; its handle at 420, 120
        h.editor.selection = knob
        h.move(to: CGPoint(x: 420, y: 120))
        expectEqual(spot(h), nil, "under a handle")
        h.add(Box(CGRect(x: 100, y: 400, width: 40, height: 40)), id: other)
        h.add(Box(CGRect(x: 100, y: 300, width: 300, height: 60)))
        h.move(to: CGPoint(x: 120, y: 320))
        expectEqual(h.editor.hovered, other)
        expectEqual(spot(h), nil, "the pointer is about another shape")
        h.move(to: CGPoint(x: 125, y: 125))
        expectEqual(spot(h), box)
        h.editor.skeletonZoom = 2                                              // skeletons at 100%
        expectEqual(spot(h), nil, "a skeleton shows none of its content")
        h.editor.skeletonZoom = 0.35
        expectEqual(spot(h), box, "and drawn in full again it is there")
    },
    test("looked for again under a still pointer after a commit, and when its plugin says its parts moved") {
        let squares = Squares()
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), spotsPlugin(squares)])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100)))
        h.move(to: CGPoint(x: 120, y: 120))
        expectEqual(spot(h), box)
        h.editor.transact("Resize") { $0.update(box, as: Box.self) { $0.frame = CGRect(x: 60, y: 60, width: 240, height: 140) } }
        expectEqual(spot(h), nil, "the shape's square is elsewhere")
        h.editor.transact("Resize") { $0.update(box, as: Box.self) { $0.frame = CGRect(x: 100, y: 100, width: 200, height: 100) } }
        expectEqual(spot(h), box)
        squares.isThere = false
        expectEqual(spot(h), box)
        h.editor.shapeSpotsDidChange()
        expectEqual(spot(h), nil)
        squares.isThere = true
        h.editor.shapeSpotsDidChange()
        expectEqual(spot(h), box)
        h.editor.transact("Delete") { $0.delete([box]) }
        expectEqual(h.editor.hoveredSpot, nil)
        let asked = squares.asked
        h.editor.pointerExited()
        h.editor.shapeSpotsDidChange()
        expectEqual(squares.asked, asked, "nothing to look for with the pointer away")
    },
    test("a view that stands over the board says which part the pointer is on, until its shape goes or the pointer is elsewhere") {
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin()])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100))), other = h.add(Box(CGRect(x: 500, y: 100, width: 50, height: 50)))
        h.editor.hoveredSpot = ShapeSpot(Square(name: "square"), on: ShapeID())
        expectEqual(h.editor.hoveredSpot, nil, "a shape that isn't here")
        h.editor.hoveredSpot = ShapeSpot(Square(name: "square"), on: box)
        expectEqual(spot(h), box)
        h.editor.transact("Delete") { $0.delete([other]) }
        expectEqual(spot(h), box, "a commit elsewhere leaves it")
        h.move(to: CGPoint(x: 120, y: 120))
        expectEqual(spot(h), nil, "the pointer is over the canvas")
        h.editor.hoveredSpot = ShapeSpot(Square(name: "square"), on: box)
        h.editor.transact("Delete") { $0.delete([box]) }
        expectEqual(h.editor.hoveredSpot, nil)
    },
    test("what is shown for a part of a shape has the hover of it: no outline round the whole, another shape's as ever, until it is let go of") {
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin()])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100))), other = h.add(Box(CGRect(x: 500, y: 100, width: 50, height: 50)))
        h.move(to: CGPoint(x: 120, y: 120))
        expectEqual(h.editor.outlines.faintShapes, [box])
        var heard = 0
        withObservationTracking { _ = h.editor.heldSpot } onChange: { MainActor.assumeIsolated { heard += 1 } }
        h.editor.heldSpot = ShapeSpot(Square(name: "square"), on: box)
        expectEqual(heard, 1)
        expectEqual(h.editor.hovered, box, "the shape is hovered as it was")
        expectEqual(h.editor.outlines.faintShapes, [])
        h.move(to: CGPoint(x: 520, y: 120))
        expectEqual(h.editor.outlines.faintShapes, [other])
        h.move(to: CGPoint(x: 120, y: 120))
        h.editor.heldSpot = nil
        expectEqual(h.editor.outlines.faintShapes, [box])
        h.editor.heldSpot = ShapeSpot(Square(name: "square"), on: ShapeID())
        expectEqual(h.editor.heldSpot, nil, "a shape that isn't here")
        h.editor.heldSpot = ShapeSpot(Square(name: "square"), on: box)
        h.editor.transact("Delete") { $0.delete([other]) }
        expectEqual(h.editor.heldSpot?.shape, box, "a commit elsewhere leaves it")
        h.editor.transact("Delete") { $0.delete([box]) }
        expectEqual(h.editor.heldSpot, nil)
    },
])
