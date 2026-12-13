import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import TestKit

// A title the row would cut at its shape's right edge runs on past it, over the board's free space, as far as its words need: cut
// only a spacing short of the next closed shape or that shape's own row. A pill starts at its shape's left edge, so what comes after
// it never depends on what was placed before. Toy kinds only (CanvasTesting's boxes and corrals, a strand for an open shape).

let name = "A caption much longer than the box is wide"

@MainActor private func board(_ boxes: [CGRect], zoom: CGFloat = 1, more: [any CanvasPlugin] = []) throws -> (h: EditorHarness, ids: [ShapeID]) {
    let h = try adornedHarness([StrandsPlugin(), CorralsPlugin(), everyShape(Caption.self, where: { $0.kind == Box.kind }) { _ in AdornmentLabel(name) }] + more)
    h.editor.viewportDidResize(to: wholeView.size)
    h.editor.camera = Camera(origin: .zero, zoom: zoom)
    return (h, boxes.map { h.add(Box($0)) })
}

@MainActor private func caption(_ h: EditorHarness, _ id: ShapeID) throws -> CGRect {
    _ = render(h)
    return try require(h.editor.adornmentFrames(of: id).first { $0.adornment == .of(Caption.self) }?.rect, "a caption")
}

@MainActor let runPastTests = Suite("A title running past its shape", [
    test("with the board free beside it a title is whole, as it is on a shape wide enough; it never starts anywhere but its shape's left edge") {
        let (h, ids) = try board([CGRect(x: 100, y: 100, width: 80, height: 60), CGRect(x: 100, y: 200, width: 800, height: 60)])
        let run = try caption(h, ids[0]), whole = try caption(h, ids[1])
        expectEqual(run.minX, 100)
        expectEqual(run.width, whole.width, "whole")
        expect(run.maxX > 180, "past the shape's edge: \(run)")
    },
    test("a title of a letter on a shape narrower than the least room for text is shown, wherever the shape is and at any zoom") {
        let boxes = (0..<12).map { CGRect(x: 100.3 + CGFloat($0) * 97.7, y: 100, width: 31, height: 40) }
        let h = try adornedHarness([everyShape(Caption.self) { _ in AdornmentLabel("r") }])
        h.editor.viewportDidResize(to: wholeView.size)
        let ids = boxes.map { h.add(Box($0)) }
        for zoom in [0.9, 0.7, 0.45, 0.36] as [CGFloat] {
            h.editor.camera = Camera(origin: .zero, zoom: zoom)
            for id in ids { expect(!h.editor.adornmentFrames(of: id).isEmpty, "at \(zoom)") }
        }
    },
    test("it stops a spacing short of the next shape, whatever its height beside it, and a shape starting at its edge leaves it cut there") {
        let (h, ids) = try board([CGRect(x: 100, y: 100, width: 80, height: 60), CGRect(x: 230, y: 100, width: 60, height: 60),
                                  CGRect(x: 100, y: 300, width: 80, height: 60), CGRect(x: 180, y: 300, width: 60, height: 60)])
        expectEqual(try caption(h, ids[0]).maxX, 230 - AdornmentLayout.spacing, "four short of the next shape")
        expectEqual(try caption(h, ids[2]).maxX, 180, "a shape at its edge: cut there, as it was")
    },
    test("the row of a shape just below and beside is in its way, a shape farther below is not") {
        let (h, ids) = try board([CGRect(x: 100, y: 100, width: 80, height: 60), CGRect(x: 230, y: 120, width: 60, height: 60),
                                  CGRect(x: 100, y: 300, width: 80, height: 60), CGRect(x: 230, y: 380, width: 60, height: 60)])
        expectEqual(try caption(h, ids[0]).maxX, 230 - AdornmentLayout.spacing, "that shape's own row reaches up to it")
        expect(try caption(h, ids[2]).maxX > 230, "clear of one far below")
    },
    test("an arrow, a container and a shape under it are not in its way") {
        let (h, ids) = try board([CGRect(x: 100, y: 100, width: 80, height: 60)])
        let strand = h.add(Strand(from: CGPoint(x: 200, y: 60), to: CGPoint(x: 400, y: 90)))
        let before = try caption(h, ids[0])
        expect(h.editor.document[strand] != nil)
        let under = h.add(Box(CGRect(x: 60, y: 60, width: 400, height: 300)))
        let corral = h.add(Corral(CGRect(x: 40, y: 40, width: 500, height: 400)))
        h.editor.put([ids[0]], in: corral)
        expect(h.editor.document[under] != nil)
        let after = try caption(h, ids[0])
        expectEqual(after.maxX, before.maxX, "as with none of them")
        expect(after.maxX > 180 + 100, "whole: \(after)")
    },
    test("a shape starting over this one leaves no run") {
        let (h, ids) = try board([CGRect(x: 100, y: 100, width: 80, height: 60), CGRect(x: 150, y: 100, width: 200, height: 60)])
        expectEqual(try caption(h, ids[0]).maxX, 180)
    },
    test("a shape beside it moved in shortens the title as it arrives, and out again restores it") {
        let (h, ids) = try board([CGRect(x: 100, y: 100, width: 80, height: 60), CGRect(x: 600, y: 100, width: 60, height: 60)])
        let free = try caption(h, ids[0])
        h.editor.transact("Move") { $0.update(ids[1]) { $0.box = CGRect(x: 230, y: 100, width: 60, height: 60) } }
        expectEqual(try caption(h, ids[0]).maxX, 230 - AdornmentLayout.spacing)
        h.editor.transact("Move") { $0.update(ids[1]) { $0.box = CGRect(x: 600, y: 100, width: 60, height: 60) } }
        expectEqual(try caption(h, ids[0]), free)
    },
    test("what is drawn is what answers the pointer and the view: the part past the edge is drawn with its shape out of the view") {
        let h = try adornedHarness([everyShape(Caption.self) { _ in AdornmentLabel(name) }])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 80, height: 60)))
        let bare = try adornedHarness()
        bare.add(Box(CGRect(x: 100, y: 100, width: 80, height: 60)))
        for each in [h, bare] {
            each.editor.viewportDidResize(to: wholeView.size)
            each.editor.camera = Camera(origin: CGPoint(x: 200, y: 0), zoom: 1)
        }
        let rect = h.editor.camera.toView(try require(h.editor.adornmentFrames(of: box).first?.rect))
        expect(rect.minX < 0 && rect.maxX > 40, "the title half out of the view, its shape wholly out: \(rect)")
        let row = CGRect(x: 0, y: rect.minY, width: rect.maxX, height: rect.height)
        expect(changedPixels(render(bare), render(h), in: row) > 100, "drawn")
    },
])
