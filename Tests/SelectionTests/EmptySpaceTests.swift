@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Keyboard
import Selection
import TestKit

// Empty space (`editor.isEmptySpace(at:)`): where a new shape can go, which a right-click offers to make. Paddocks are hollow
// as frames are: hit anywhere inside while they hold nothing, and only on their edge once they hold something. The camera is
// at the origin at 100%, so view points are world units.

@MainActor private func harness(_ more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), PaddocksPlugin(), FreezingPlugin()] + more)
    h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    return h
}

/// A tag's pill 20 points tall, right above every shape with a box, as a title's is.
@MainActor private let pills = Contributor(id: "pills") { r in
    r.decorationHits { editor, point, include in
        editor.document.shapes.last { shape in
            guard let box = shape.box, include(shape) else { return false }
            return CGRect(x: box.minX, y: box.minY - 20, width: box.width, height: 20).contains(point)
        }?.id
    }
}

private let inside = CGPoint(x: 200, y: 150)

@MainActor let emptySpaceTests = Suite("Empty space", [
    test("is where no shape is; a shape isn't, nor what's drawn for it outside it") {
        let h = try harness([pills])
        expect(h.editor.isEmptySpace(at: inside), "an empty board")
        h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100)))
        expect(!h.editor.isEmptySpace(at: inside), "a box")
        expect(!h.editor.isEmptySpace(at: CGPoint(x: 150, y: 90)), "the box's pill")
        expect(h.editor.isEmptySpace(at: CGPoint(x: 400, y: 150)), "beside it")
    },
    test("is anywhere in a container that holds nothing, but not its pill; once it holds something, its hollow inside and not its edge") {
        let h = try harness([pills])
        let paddock = h.add(Paddock(CGRect(x: 100, y: 100, width: 400, height: 300)))
        expect(h.editor.isEmptySpace(at: inside))
        expect(!h.editor.isEmptySpace(at: CGPoint(x: 150, y: 90)), "its pill is the paddock")
        let box = h.add(Box(CGRect(x: 300, y: 200, width: 100, height: 100)))
        h.editor.put([box], in: paddock)
        expect(h.editor.isEmptySpace(at: inside), "hollow now")
        expect(!h.editor.isEmptySpace(at: CGPoint(x: 350, y: 250)), "what it holds")
        expect(!h.editor.isEmptySpace(at: CGPoint(x: 100, y: 150)), "its edge is the paddock")
    },
    test("is the space in the box of what's selected too, where a right-click is the selection's") {
        let h = try harness()
        let a = h.add(Box(CGRect(x: 0, y: 0, width: 100, height: 100))), b = h.add(Box(CGRect(x: 300, y: 0, width: 100, height: 100)))
        h.editor.selectedShapeIDs = [a, b]
        expect(h.editor.isInSelectionBounds(CGPoint(x: 200, y: 50)))
        expect(h.editor.isEmptySpace(at: CGPoint(x: 200, y: 50)))
    },
    test("isn't a read-only container that holds nothing: it takes nothing") {
        let h = try harness()
        let paddock = h.add(Paddock(CGRect(x: 100, y: 100, width: 400, height: 300)))
        h.editor.transact { $0.update(paddock) { $0[Frozen.self] = true } }
        expect(!h.editor.isEmptySpace(at: inside))
    },
    test("sees through a shape the select tool sees through") {
        let h = try harness([Contributor(id: "ghost-boxes") { r in r.contribute({ _ in false }, to: ShapeSelectability.self, for: .kind(Box.kind)) }])
        h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 100)))
        expect(h.editor.isEmptySpace(at: inside))
    },
])
