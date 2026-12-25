import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Neighbors
import Selection
import TestKit

// The pointer on what is drawn for several shapes (`MergedShapes`, a line for the wires between two frames seen from afar): they are the
// subject together, so what any of them is connected to is lit, none of them is, and once the pointer rests each is drawn as itself.

@MainActor let mergedHoverTests = Suite("Neighbors of shapes drawn as one", [
    test("each one's ends are lit, as they are with the pointer on it alone, and none of the wires; rested, the wires are kept by the dim") {
        let a = ShapeID(), b = ShapeID(), x = ShapeID(), y = ShapeID(), other = ShapeID(), one = ShapeID(), two = ShapeID(), three = ShapeID()
        let merges = Merges()
        let h = try neighborHarness(CanvasFile(root: board(box(a, at: CGPoint(x: 100, y: 100)), box(b, at: CGPoint(x: 100, y: 300)), box(x, at: CGPoint(x: 600, y: 100)),
                                                           box(y, at: CGPoint(x: 600, y: 300)), box(other, at: CGPoint(x: 600, y: 500)),
                                                           link(one, a, x), link(two, b, y), link(three, a, other))), more: [MergesPlugin(merges)])
        let from = CGPoint(x: 220, y: 230), to = CGPoint(x: 580, y: 230)
        merges.merge([Merges.Line([one, two], from: from, to: to)])
        h.move(to: CGPoint(x: 400, y: 230))
        h.settle()
        expectEqual(h.editor.hoveredShapes, [one, two])
        expectEqual(h.reach.subject?.shape, one, "named by the first")
        expectEqual(h.lit, [Lit(.out, 0, [x, y]), Lit(.into, 0, [a, b])])
        expect(!h.editor.isMarked(one) && !h.editor.isMarked(two), "still one line")
        h.wait(1000)
        h.settle()
        let focus = try require(h.editor.outlines.dim?.focus, "rested, the board dims")
        expectEqual([focus[one], focus[two]], [1, 1])
        expect(h.editor.isMarked(one) && h.editor.isMarked(two), "drawn as themselves")
        expectEqual(focus[three], nil)
        h.move(to: CGPoint(x: 400, y: 600))
        h.wait(300)
        expectEqual(h.lit, [], "off the line")
        expect(!h.editor.isMarked(one) && !h.editor.isMarked(two))
    },
    test("from one line to another whose first shape is the same, the answer is the new one's") {
        let a = ShapeID(), x = ShapeID(), b = ShapeID(), y = ShapeID(), one = ShapeID(), two = ShapeID()
        let merges = Merges()
        let h = try neighborHarness(CanvasFile(root: board(box(a, at: CGPoint(x: 100, y: 100)), box(x, at: CGPoint(x: 600, y: 100)), box(b, at: CGPoint(x: 100, y: 300)),
                                                           box(y, at: CGPoint(x: 600, y: 300)), link(one, a, x), link(two, b, y))), more: [MergesPlugin(merges)])
        merges.merge([Merges.Line([one], from: CGPoint(x: 220, y: 230), to: CGPoint(x: 580, y: 230))])
        h.move(to: CGPoint(x: 400, y: 230))
        h.settle()
        expectEqual(h.lit, [Lit(.out, 0, [x]), Lit(.into, 0, [a])])
        merges.merge([Merges.Line([one, two], from: CGPoint(x: 220, y: 230), to: CGPoint(x: 580, y: 230))])
        h.move(to: CGPoint(x: 410, y: 230))
        h.settle()
        expectEqual(h.lit, [Lit(.out, 0, [x, y]), Lit(.into, 0, [a, b])])
    },
    test("a container seen as what it holds: the pointer on it lights what each of those joins, and none of them; close up, what it joins itself") {
        let frame = ShapeID(), a = ShapeID(), b = ShapeID(), x = ShapeID(), y = ShapeID(), z = ShapeID(), from = ShapeID()
        let one = ShapeID(), two = ShapeID(), whole = ShapeID(), into = ShapeID(), within = ShapeID()
        let merges = Merges()
        let h = try neighborHarness(CanvasFile(root: board(corral(frame), held(box(a, at: CGPoint(x: 40, y: 40)), in: frame), held(box(b, at: CGPoint(x: 40, y: 200)), in: frame),
                                                           box(x, at: CGPoint(x: 600, y: 0)), box(y, at: CGPoint(x: 600, y: 200)), box(z, at: CGPoint(x: 600, y: 400)),
                                                           box(from, at: CGPoint(x: -400, y: 0)), link(one, a, x), link(two, b, y), link(whole, frame, z), link(into, from, a),
                                                           link(within, a, b))), more: [MergesPlugin(merges)])
        h.editor.hovered = frame
        h.settle()
        expectEqual(h.lit, [Lit(.out, 0, [z, whole])])
        h.editor.hovered = nil
        h.wait(1000)
        merges.seenAs = [frame: [a, b]]
        h.editor.hovered = frame
        h.settle()
        expectEqual(h.reach.subject?.shape, frame)
        expectEqual(h.lit, [Lit(.out, 0, [x, y, z, one, two, whole, within]), Lit(.into, 0, [from, into]), Lit(.into, 1, [within])])
        h.wait(1000)
        h.settle()
        let focus = try require(h.editor.outlines.dim?.focus, "rested, the board dims")
        expectEqual([focus[frame], focus[a], focus[b]], [1, 1, 1])
        // On one of them, it alone.
        h.editor.hovered = b
        h.settle()
        expectEqual(h.lit, [Lit(.out, 0, [y, two]), Lit(.into, 0, [a, within])])
    },
])
