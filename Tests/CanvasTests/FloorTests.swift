import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import TestKit

// What a plugin draws on what shapes lie on (`OverlaySpace.floor`): the board's own ground, and the surface of each shape that holds
// shapes, under everything painted over that.

/// Fills all it is drawn on in one color for the board and another for a container, and notes which floors it was asked for.
@MainActor private final class Paint {
    var asked: [ShapeID?] = []
    /// The only floor it draws on; nil: every one.
    var only: ShapeID??
}

private struct FloorPaint {
    let paint: Paint
}

extension FloorPaint: CanvasOverlay {
    var space: OverlaySpace { .floor }

    func draw(in context: OverlayContext) {
        paint.asked.append(context.floor)
        if let only = paint.only, only != context.floor { return }
        context.cg.setFillColor(context.floor == nil ? CGColor(red: 1, green: 0, blue: 0, alpha: 1) : CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.cg.fill(context.visibleRect)
    }
}

/// An overlay over the shapes, which is told no floor.
private struct OverShapes {
    let paint: Paint
}

extension OverShapes: CanvasOverlay {
    var space: OverlaySpace { .world }
    func draw(in context: OverlayContext) { paint.asked.append(context.floor) }
}

private let canvas = CGSize(width: 320, height: 240)

private func isRed(_ pixel: [Int]) -> Bool { pixel[0] > 230 && pixel[1] < 40 && pixel[2] < 40 }
/// Pure blue, which the bitmap's own colors make a little green.
private func isBlue(_ pixel: [Int]) -> Bool { pixel[2] > 230 && pixel[1] < 80 && pixel[0] < 40 }

@MainActor private func floorHarness(_ paint: Paint, outlines: @escaping @MainActor (CanvasEditor) -> Outlines = { _ in Outlines() },
                                     more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), Contributor(id: "paint") { r in
        r.overlay(FloorPaint(paint: paint))
        r.outlines(outlines)
    }] + more)
    h.editor.viewportDidResize(to: canvas)
    return h
}

@MainActor let floorTests = Suite("What plugins draw on the floor", [
    test("it lies on the board under every shape, and on a container over its surface and under what it holds and what is over it") {
        let paint = Paint(), h = try floorHarness(paint)
        let back = h.add(Corral(CGRect(x: 20, y: 20, width: 200, height: 200)))
        let held = h.add(Box(CGRect(x: 60, y: 60, width: 60, height: 60)))
        let front = h.add(Corral(CGRect(x: 160, y: 60, width: 120, height: 60)))
        h.editor.put([held], in: back)
        paint.only = .some(ShapeID())
        let bare = renderBitmap(h.editor, size: canvas)
        paint.asked = []
        paint.only = .some(nil)
        var drawn = renderBitmap(h.editor, size: canvas)
        expectEqual(paint.asked, [nil, back, front], "the board first, then each container as it has been painted")
        expect(isRed(pixel(drawn, at: CGPoint(x: 300, y: 200))), "on the board")
        expectEqual(pixel(drawn, at: CGPoint(x: 40, y: 100)), pixel(bare, at: CGPoint(x: 40, y: 100)), "under a container's surface")
        paint.only = .some(back)
        drawn = renderBitmap(h.editor, size: canvas)
        expect(isBlue(pixel(drawn, at: CGPoint(x: 40, y: 100))), "on the container")
        expectEqual(pixel(drawn, at: CGPoint(x: 90, y: 90)), pixel(bare, at: CGPoint(x: 90, y: 90)), "under what it holds")
        expectEqual(pixel(drawn, at: CGPoint(x: 200, y: 90)), pixel(bare, at: CGPoint(x: 200, y: 90)), "and under the container in front of it")
    },
    test("over a dimmed board it is as strong as ever, on every container and under every card") {
        let paint = Paint(), focus = ShapeID()
        let h = try floorHarness(paint, outlines: { _ in Outlines(dim: Dimming(focus: [focus: 1])) })
        let corral = h.add(Corral(CGRect(x: 20, y: 20, width: 200, height: 200)))
        let held = h.add(Box(CGRect(x: 60, y: 60, width: 60, height: 60)))
        h.editor.put([held], in: corral)
        let drawn = renderBitmap(h.editor, size: canvas)
        expectEqual(paint.asked, [nil, corral])
        expect(isBlue(pixel(drawn, at: CGPoint(x: 40, y: 100))))
        expect(!isBlue(pixel(drawn, at: CGPoint(x: 90, y: 90))), "the card is over it, dimmed as it is")
    },
    test("what is drawn for several shapes is over it, and an overlay over the shapes is told no floor") {
        let paint = Paint(), over = Paint(), merges = Merges()
        let h = try floorHarness(paint, more: [MergesPlugin(merges), Contributor(id: "over") { $0.overlay(OverShapes(paint: over)) }])
        merges.lines = [Merges.Line([ShapeID()], from: CGPoint(x: 0, y: 200), to: CGPoint(x: 320, y: 200))]
        _ = h.add(Corral(CGRect(x: 20, y: 20, width: 100, height: 100)))
        paint.only = .some(ShapeID())
        let line = pixel(renderBitmap(h.editor, size: canvas), at: CGPoint(x: 300, y: 200))
        paint.only = .some(nil)
        over.asked = []
        let drawn = renderBitmap(h.editor, size: canvas)
        expectEqual(pixel(drawn, at: CGPoint(x: 300, y: 200)), line)
        expect(pixel(drawn, at: CGPoint(x: 300, y: 180)) != line, "beside the line")
        expectEqual(over.asked, [nil])
    },
])
