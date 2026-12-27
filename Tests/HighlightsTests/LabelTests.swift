import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Highlights
import Selection
import TestKit

// The label at the view's edge: what leads to something pointed at that is out of the view.

@MainActor private func dragging(_ file: CanvasFile, _ show: (EditorHarness) -> Void) throws -> EditorHarness {
    let h = try highlightHarness(file)
    h.press(at: CGPoint(x: 500, y: 350))
    h.drag(to: CGPoint(x: 540, y: 380))
    show(h)
    h.release()
    return h
}

@MainActor private func pressH(_ h: EditorHarness) -> Bool {
    h.hold(.shift)
    defer { h.hold([]) }
    return h.key("H")
}

@MainActor let labelTests = Suite("Highlights: the label at the view's edge", [
    test("the view stayed as they were busy: a label on its side names it, and a click there goes, which is no answer to it; Back comes away") {
        let b = Apart(), h = try dragging(b.file) { $0.show(b.far) }, start = h.editor.camera
        let label = try require(h.highlights.labels.first)
        expectEqual(h.highlights.labels.count, 1)
        expectEqual(label.name, "far")
        expectEqual(label.rect.maxX, 988)
        expect(abs(try require(label.angle)) < 0.1, "to the right")
        h.move(to: CGPoint(x: label.rect.midX, y: label.rect.midY))
        expectEqual(h.editor.cursor, .pointingHand)
        expectEqual(h.editor.hoveredButtonHelp, "Go to Highlight (⇧H)")
        h.click()
        h.play(900)
        expectEqual(h.shown, [b.far])
        expect(CGRect(origin: .zero, size: view).contains(try h.inView(b.far)))
        expect(h.highlights.labels.isEmpty)
        h.editor.goBack()
        h.play(900)
        expectEqual(h.editor.camera, start)
        expectEqual(h.highlights.labels.first?.name, "far", "it leads there again")
    },
    test("⇧H goes, round each of those out of the view; with none it does nothing") {
        let b = Apart(), h = try dragging(b.file) { $0.show(b.here, b.far, b.low) }
        expectEqual(h.highlights.labels.map(\.name), ["far", "low"])
        expect(pressH(h))
        h.play(900)
        expect(CGRect(origin: .zero, size: view).contains(try h.inView(b.far)))
        expect(pressH(h))
        h.play(900)
        expect(CGRect(origin: .zero, size: view).contains(try h.inView(b.low)))
        expect(pressH(h))
        h.play(900)
        expect(CGRect(origin: .zero, size: view).contains(try h.inView(b.here)), "round again")
        expectEqual(h.shown, [b.here, b.far, b.low])
        h.highlights.dismiss()
        expect(!h.highlights.canGo)
        let camera = h.editor.camera
        _ = pressH(h)
        h.play(500)
        expectEqual(h.editor.camera, camera)
    },
    test("seen, one has a label once they have scrolled away from it, and none while the view is on its way") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.show(b.far)
        h.play(100)
        expect(h.highlights.labels.isEmpty)
        h.play(900)
        expect(h.highlights.labels.isEmpty)
        h.editor.camera.pan(by: CGSize(width: 900, height: 0))
        h.play(100)
        expectEqual(h.highlights.labels.map(\.name), ["far"])
    },
    test("a row is named with its shape, an arrow by the words on it, else by its ends") {
        let a = ShapeID(), z = ShapeID(), rows = ShapeID(), plain = ShapeID(), said = ShapeID()
        let file = CanvasFile(root: CanvasDocument(shapes: [
            leaf("a", at: CGPoint(x: 4000, y: 0), id: a), leaf("z", at: CGPoint(x: 4400, y: 0), id: z), roster("orders", at: CGPoint(x: 4000, y: 300), rows: ["id", "total"], id: rows),
            leaf("here", at: CGPoint(x: 400, y: 300)), wire(a, z, id: plain), wire(z, rows, says: "adds up", id: said),
        ]))
        let h = try dragging(file) { h in
            h.highlights.show(Highlight([try! h.row("total", of: rows), HighlightTarget(plain), HighlightTarget(said), HighlightTarget(z)]))
        }
        expectEqual(h.highlights.labels.map(\.name), ["total in orders", "a → z", "adds up", "z"])
    },
    test("at most four, none over another or over the minimap, whatever they are clear of the edge by") {
        let leaves = (0..<7).map { leaf("l\($0)", at: CGPoint(x: -3000, y: 2000 + CGFloat($0) * 10)) }
        let h = try dragging(CanvasFile(root: CanvasDocument(shapes: leaves + [leaf("here", at: CGPoint(x: 400, y: 300))]))) { h in
            h.editor.coveredCorners.bottomLeft = CGSize(width: 220, height: 150)
            h.highlights.show(Highlight(leaves.map { HighlightTarget($0.id) }))
        }
        let rects = h.highlights.labels.map(\.rect), covered = try require(h.editor.clearView.covered.first)
        expectEqual(rects.count, 4)
        for (at, rect) in rects.enumerated() {
            expect(CGRect(origin: .zero, size: view).insetBy(dx: 11.9, dy: 11.9).contains(rect), "\(rect)")
            expect(!rect.intersects(covered), "\(rect)")
            for other in rects[(at + 1)...] { expect(!rect.intersects(other), "\(rect) over \(other)") }
        }
    },
    test("one on a board this one isn't over has a label with no way, and it leads there; one on a board a card here holds marks the card") {
        let b = Apart(), pocket = ShapeID(), other = ShapeID(), inside = ShapeID(), beside = ShapeID()
        let file = CanvasFile(root: CanvasDocument(shapes: [
            leaf("here", at: CGPoint(x: 400, y: 300), id: b.here),
            named(AnyShapeRecord(ShapeRecord(id: pocket, Pocket(CGRect(x: 100, y: 500, width: 100, height: 60)))), "pocket"),
            named(AnyShapeRecord(ShapeRecord(id: other, Pocket(CGRect(x: 700, y: 500, width: 100, height: 60)))), "other"),
        ]), children: [pocket: CanvasDocument(shapes: [leaf("inside", at: .zero, id: inside)]), other: CanvasDocument(shapes: [leaf("beside", at: .zero, id: beside)])])
        let h = try dragging(file) { $0.show(inside) }
        expectEqual(h.highlights.labels.map(\.name), ["inside · pocket"], "asked for as they were busy: its card is in view, and marked, and this leads to it")
        h.highlights.dismiss()
        h.enter(pocket)
        h.play(100)
        h.show(inside, beside)
        h.play(100)
        let label = try require(h.highlights.labels.first)
        expectEqual(label.name, "beside · other")
        expectEqual(label.angle, nil)
        expect(pressH(h))
        h.play(100)
        expectEqual(h.editor.board, BoardID(owner: other))
        expectEqual(h.shown, [inside, beside])
        expectEqual(h.highlights.labels.map(\.name), ["inside · pocket"])
    },
])
