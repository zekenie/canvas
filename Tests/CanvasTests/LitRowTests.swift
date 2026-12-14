import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import TestKit

// Rows lit in a tinted group's color (`TintedOutlines.parts`), by pixels: each row's rect from its shape's kept geometry, a little
// inside it, stroked and faintly filled, inside the shape and nowhere else; only a row the shape shows, of a shape drawn in full.

private let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
private let canvas = CGSize(width: 400, height: 260)
/// A roster's frame, its rows 20 tall from 10 under its top: row 1 is at y 110 to 130.
private let frame = CGRect(x: 100, y: 80, width: 200, height: 90)
private let rowOne = CGRect(x: 100, y: 110, width: 200, height: 20)

/// Rosters, boxes and a plugin that outlines what `outlined` says.
@MainActor private func harness(_ outlined: Outlined) throws -> EditorHarness {
    try EditorHarness(plugins: [FixturesPlugin(), RostersPlugin(), Contributor(id: "outliner") { r in r.outlines { _ in Outlines(tinted: outlined.tinted) } }])
}

/// How far from `plain` to `color` a pixel is, read on its green channel, which red has none of.
private func share(of pixel: [Int], over plain: [Int]) -> CGFloat { CGFloat(plain[1] - pixel[1]) / CGFloat(plain[1]) }

@MainActor let litRowTests = Suite("Rows lit", [
    test("a row is stroked and faintly filled in its group's color inside its shape, in either appearance, and nothing else is drawn") {
        for dark in [false, true] {
            let outlined = Outlined()
            let h = try harness(outlined)
            let rows = ["a", "b", "c"].map { RosterRow(name: $0) }
            let roster = h.add(Roster(frame, rows: rows))
            let plain = renderBitmap(h.editor, size: canvas, dark: dark)
            outlined.tinted = [TintedOutlines(color: red, shapes: [], parts: [PartAddress(roster, part: rows[1].id)])]
            let lit = renderBitmap(h.editor, size: canvas, dark: dark)
            let within = changedPixels(plain, lit, in: rowOne.insetBy(dx: 1, dy: 1))
            expect(within > 3_000, "the whole row: \(within) pixels")
            expectEqual(changedPixels(plain, lit, in: CGRect(origin: .zero, size: canvas)), within, "and nothing off it: no ring, no other row")
            // Its middle keeps what was there, a faint share of red over it; its edge, two points in, is mostly red.
            let middle = CGPoint(x: 200, y: 120), here = pixel(plain, at: middle)
            let fill = share(of: pixel(lit, at: middle), over: here)
            expect(abs(fill - 0.12) < 0.02, "\(dark ? "dark" : "light"): the fill is \(fill)")
            for edge in [CGPoint(x: 200, y: 112), CGPoint(x: 200, y: 127), CGPoint(x: 102, y: 120), CGPoint(x: 297, y: 120)] {
                expect(share(of: pixel(lit, at: edge), over: here) > 0.6, "\(dark ? "dark" : "light"): the stroke at \(edge) is \(pixel(lit, at: edge))")
            }
        }
    },
    test("as wide and as far inside at any zoom, where the shape is drawn when it is drawn away from where it is, and beside its ring") {
        let outlined = Outlined()
        let h = try harness(outlined)
        let rows = ["a", "b", "c"].map { RosterRow(name: $0) }
        let roster = h.add(Roster(frame, rows: rows))
        h.editor.camera = Camera(origin: CGPoint(x: 90, y: 100), zoom: 2)      // row 1 from (20, 20) to (420, 60) on screen
        let plain = renderBitmap(h.editor, size: canvas)
        outlined.tinted = [TintedOutlines(color: red, shapes: [], parts: [PartAddress(roster, part: rows[1].id)])]
        let twice = renderBitmap(h.editor, size: canvas), here = pixel(plain, at: CGPoint(x: 200, y: 40))
        expect(share(of: pixel(twice, at: CGPoint(x: 200, y: 22)), over: here) > 0.6, "the stroke two view points in, at 200%")
        expect(share(of: pixel(twice, at: CGPoint(x: 200, y: 25)), over: here) < 0.2, "and no thicker")
        h.editor.camera = Camera(origin: .zero, zoom: 1)
        h.editor.setDrawingOffset(CGPoint(x: 0, y: 30), for: roster)
        let moved = renderBitmap(h.editor, size: canvas)
        expect(share(of: pixel(moved, at: CGPoint(x: 200, y: 142)), over: here) > 0.6, "carried with its shape")
        h.editor.setDrawingOffset(.zero, for: roster)
        // With the shape in the group too, the ring and the row: each where it is alone.
        let row = renderBitmap(h.editor, size: canvas)
        outlined.tinted = [TintedOutlines(color: red, shapes: [roster])]
        let ring = renderBitmap(h.editor, size: canvas)
        outlined.tinted = [TintedOutlines(color: red, shapes: [roster], parts: [PartAddress(roster, part: rows[1].id)])]
        let both = renderBitmap(h.editor, size: canvas)
        let inside = rowOne.insetBy(dx: 1, dy: 1)
        expectEqual(changedPixels(both, row, in: inside.insetBy(dx: 3, dy: 0)), 0)
        expect(changedPixels(both, row, in: CGRect(x: 80, y: 60, width: 240, height: 20)) > 0, "the ring's")
        expectEqual(changedPixels(both, ring, in: CGRect(x: 80, y: 60, width: 240, height: 48)), 0)
    },
    test("only a row its shape shows, of a shape drawn in full: one folded away, gone, of a shape that isn't here, or zoomed out to skeletons lights nothing") {
        let outlined = Outlined()
        let h = try harness(outlined)
        let rows = ["a", "b", "c"].map { RosterRow(name: $0) }
        let roster = h.add(Roster(frame, rows: rows, folded: 1)), box = h.add(Box(CGRect(x: 10, y: 10, width: 40, height: 40)))
        let plain = renderBitmap(h.editor, size: canvas)
        for nothing in [PartAddress(roster, part: rows[2].id), PartAddress(roster, part: PartID()), PartAddress(roster), PartAddress(box, part: rows[0].id),
                        PartAddress(ShapeID(), part: rows[0].id)] {
            outlined.tinted = [TintedOutlines(color: red, shapes: [], parts: [nothing])]
            expectEqual(changedPixels(plain, renderBitmap(h.editor, size: canvas), in: CGRect(origin: .zero, size: canvas)), 0, "\(nothing)")
        }
        outlined.tinted = [TintedOutlines(color: red, shapes: [], parts: [PartAddress(roster, part: rows[1].id)])]
        expect(changedPixels(plain, renderBitmap(h.editor, size: canvas), in: rowOne) > 0)
        h.editor.camera = Camera(origin: .zero, zoom: 0.3)
        let far = renderBitmap(h.editor, size: canvas)
        outlined.tinted = []
        expectEqual(changedPixels(far, renderBitmap(h.editor, size: canvas), in: CGRect(origin: .zero, size: canvas)), 0, "a skeleton's rows aren't told apart")
    },
    test("many rows lit with few in view: those in view are drawn as a few are, and the rest are looked up once for every frame, none again") {
        let outlined = Outlined()
        let h = try harness(outlined)
        let rows = ["a", "b", "c"].map { RosterRow(name: $0) }
        let roster = h.add(Roster(frame, rows: rows)), box = h.add(Box(CGRect(x: 10, y: 10, width: 40, height: 40)))
        let far = (0..<60).map { h.add(Roster(CGRect(x: 4_000, y: CGFloat($0) * 200, width: 200, height: 90), rows: rows)) }
        let here = [PartAddress(roster, part: rows[0].id), PartAddress(roster, part: rows[2].id), PartAddress(box, part: rows[0].id), PartAddress(roster)]
        outlined.tinted = [TintedOutlines(color: red, shapes: [], parts: here)]
        let few = renderBitmap(h.editor, size: canvas)
        outlined.tinted = [TintedOutlines(color: red, shapes: [], parts: far.map { PartAddress($0, part: rows[1].id) } + here)]
        let plain = renderBitmap(h.editor, size: canvas)
        expectEqual(changedPixels(plain, few, in: CGRect(origin: .zero, size: canvas)), 0)
        #if DEBUG
        let made = h.editor.outlineSetsMade
        h.editor.camera = Camera(origin: CGPoint(x: 3, y: 2), zoom: 1)
        for _ in 0..<3 { _ = renderBitmap(h.editor, size: canvas) }
        expectEqual(h.editor.outlineSetsMade, made, "kept through a pan")
        #endif
        h.editor.camera = Camera(origin: CGPoint(x: 3_950, y: 380), zoom: 1)
        let there = renderBitmap(h.editor, size: canvas)
        outlined.tinted = []
        expect(changedPixels(there, renderBitmap(h.editor, size: canvas), in: CGRect(x: 50, y: 50, width: 200, height: 20)) > 3_000, "row 1 of the one panned to")
        h.editor.camera = Camera(origin: .zero, zoom: 0.3)
        let skeletons = renderBitmap(h.editor, size: canvas)
        outlined.tinted = [TintedOutlines(color: red, shapes: [], parts: far.map { PartAddress($0, part: rows[1].id) } + here)]
        expectEqual(changedPixels(skeletons, renderBitmap(h.editor, size: canvas), in: CGRect(origin: .zero, size: canvas)), 0)
    },
    test("groups that light other rows are other outlines, so a plugin that keeps what it hands over asks for the frame") {
        let shape = ShapeID(), row = PartAddress(shape, part: PartID())
        expect(TintedOutlines(color: red, shapes: [shape]) != TintedOutlines(color: red, shapes: [shape], parts: [row]))
        expectEqual(Outlines(tinted: [TintedOutlines(color: red, shapes: [], parts: [row])]), Outlines(tinted: [TintedOutlines(color: red, shapes: [], parts: [row])]))
    },
])
