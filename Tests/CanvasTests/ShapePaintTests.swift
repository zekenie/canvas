import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import TestKit

// What a plugin paints on shapes where each is painted (`ShapePaint`), and how a shape drawn as a line says it is drawn (`ShapeStrokes`).

/// Fills the shapes a test names in red, a little past each one's frame, and notes which it was asked for.
@MainActor private final class RedPaint {
    var shapes: Set<ShapeID> = []
    var asked: [ShapeID] = []
}

extension RedPaint: ShapePaint {
    func painted(in editor: CanvasEditor) -> Set<ShapeID> { shapes }

    func paint(_ id: ShapeID, in context: OverlayContext) {
        asked.append(id)
        guard let frame = context.shapes.geometry(of: id)?.bounds else { return }
        context.cg.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.cg.fill(frame.insetBy(dx: -10, dy: -10))
    }
}

private let canvas = CGSize(width: 320, height: 240)
private func isRed(_ pixel: [Int]) -> Bool { pixel[0] > 230 && pixel[1] < 40 && pixel[2] < 40 }

@MainActor let shapePaintTests = Suite("What plugins paint on shapes", [
    test("it lies over its shape and under what the board paints over the shape, and goes where the shape is drawn") {
        let red = RedPaint(), h = try EditorHarness(plugins: [FixturesPlugin(), CablesPlugin(), Contributor(id: "red") { $0.shapePaint(red) }])
        h.editor.viewportDidResize(to: canvas)
        let under = h.add(Box(CGRect(x: 40, y: 40, width: 100, height: 100)))
        _ = h.add(Box(CGRect(x: 100, y: 100, width: 100, height: 100)))
        _ = h.add(Cable(from: CGPoint(x: 20, y: 60), to: CGPoint(x: 200, y: 60)))
        let bare = renderBitmap(h.editor, size: canvas)
        expectEqual(red.asked, [], "nothing is painted on, so nothing is asked")
        red.shapes = [under]
        let drawn = renderBitmap(h.editor, size: canvas)
        expectEqual(red.asked, [under], "once a frame")
        expect(isRed(pixel(drawn, at: CGPoint(x: 80, y: 90))), "on the shape")
        expect(isRed(pixel(drawn, at: CGPoint(x: 34, y: 90))), "and past it")
        for point in [CGPoint(x: 120, y: 120), CGPoint(x: 80, y: 60)] {
            expectEqual(pixel(drawn, at: point), pixel(bare, at: point), "a box and a line over it cover it, at \(point)")
        }
        h.editor.setDrawingOffset(CGPoint(x: 60, y: 0), for: under)
        expect(isRed(pixel(renderBitmap(h.editor, size: canvas), at: CGPoint(x: 205, y: 90))), "drawn aside, it is painted on there")
    },
    test("a shape painted on is drawn as itself where a plugin draws one thing for several") {
        let red = RedPaint(), merges = Merges()
        let h = try EditorHarness(plugins: [FixturesPlugin(), MergesPlugin(merges), Contributor(id: "red") { $0.shapePaint(red) }])
        let id = h.add(Box(CGRect(x: 40, y: 40, width: 100, height: 100)))
        merges.leftOut = [id]
        expect(!h.editor.isMarked(id))
        _ = renderBitmap(h.editor, size: canvas)
        red.shapes = [id]
        expect(h.editor.isMarked(id))
        expect(isRed(pixel(renderBitmap(h.editor, size: canvas), at: CGPoint(x: 80, y: 90))))
    },
    test("over a dimmed board it is as strong as its shape") {
        let red = RedPaint(), dimmed = ShapeID()
        let h = try EditorHarness(plugins: [FixturesPlugin(), Contributor(id: "red") { r in
            r.shapePaint(red)
            r.outlines { _ in Outlines(dim: Dimming(focus: [dimmed: 1])) }
        }])
        let id = h.add(Box(CGRect(x: 40, y: 40, width: 100, height: 100)))
        red.shapes = [id]
        let drawn = pixel(renderBitmap(h.editor, size: canvas), at: CGPoint(x: 80, y: 90))
        expect(!isRed(drawn) && drawn[0] > drawn[2] + 40, "faint, and red: \(drawn)")
    },
    test("a shape drawn as a line says how wide, along what and with what at its ends; any other shape says nothing") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), CablesPlugin()])
        let box = h.add(Box(CGRect(x: 0, y: 0, width: 10, height: 10)))
        let cable = h.add(Cable(from: CGPoint(x: 20, y: 60), to: CGPoint(x: 200, y: 60)))
        let context = h.editor.shapeContext
        expect(h.editor.registry.strokes(of: try require(h.editor.document[box]), in: context) == nil)
        let strokes = try require(h.editor.registry.strokes(of: try require(h.editor.document[cable]), in: context))
        expectEqual(strokes.width, Cable.width)
        expectEqual(strokes.path.boundingBoxOfPath, CGRect(x: 20, y: 60, width: 180, height: 0))
        expectEqual(strokes.line, strokes.path, "one that says nothing more of it is its outline")
        expect(strokes.ends.isEmpty)
    },
])
