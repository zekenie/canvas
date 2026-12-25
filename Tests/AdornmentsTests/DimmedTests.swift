import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import TestKit

// The board's dim (`Outlines.dim`) and what a shape shows outside it: its chips go with it where the dim asks (`Dimming.dimsAdornments`),
// at the opacity the shape is drawn at, and are as they were where it doesn't. They go with a shape a plugin fades at this camera too.

@MainActor private final class Dim {
    var dim: Dimming?
}

@MainActor let dimmedAdornmentTests = Suite("Adornments of a dimmed shape", [
    test("a chip is drawn at its shape's opacity under a dim that asks, as it was under one that doesn't, and as it was with no dim") {
        let dim = Dim()
        let h = try adornedHarness([everyShape(Caption.self) { _ in AdornmentLabel("Lobby") },
                                    Contributor(id: "dimmer") { $0.outlines { _ in Outlines(dim: dim.dim) } }])
        let box = h.add(Box(boxFrame)), kept = h.add(Box(CGRect(x: 100, y: 270, width: 60, height: 28)))
        let chip = try require(viewRects(h, box).first)
        let plain = render(h)
        dim.dim = Dimming(focus: [kept: 1])
        let quiet = render(h)
        expectEqual(changedPixels(plain, quiet, in: chip.insetBy(dx: 3, dy: 3)), 0, "a dim that doesn't ask: the chip as it was")
        dim.dim = Dimming(focus: [kept: 1], dimsAdornments: true)
        let dimmed = render(h)
        let canvas = pixel(plain, at: CGPoint(x: 20, y: 20)), here = CGPoint(x: chip.minX + 5, y: chip.midY - 4)
        let full = pixel(plain, at: here), now = pixel(dimmed, at: here)
        let floor: CGFloat = 0.45
        for channel in 0..<3 {
            let expected = CGFloat(canvas[channel]) + (CGFloat(full[channel]) - CGFloat(canvas[channel])) * floor
            expect(abs(CGFloat(now[channel]) - expected) <= 8, "the chip at 45% over the canvas, channel \(channel): \(now) from \(full) over \(canvas)")
        }
        // The chip of a kept shape is as it was.
        let keptChip = try require(viewRects(h, kept).first)
        expectEqual(changedPixels(plain, dimmed, in: keptChip.insetBy(dx: 3, dy: 3)), 0, "a shape the dim keeps keeps its chip")
    },
    test("a chip goes with a shape that fades (`ShapeMerging.opacity`), as faint as it is where the chip is, and is whole again once the shape is marked") {
        let dim = Dim(), merges = Merges()
        let h = try adornedHarness([everyShape(Caption.self) { _ in AdornmentLabel("Lobby") }, MergesPlugin(merges),
                                    Contributor(id: "dimmer") { $0.outlines { _ in Outlines(dim: dim.dim) } }])
        let box = h.add(Box(boxFrame)), chip = try require(viewRects(h, box).first), here = CGPoint(x: chip.minX + 5, y: chip.midY - 4)
        let plain = render(h), canvas = pixel(plain, at: CGPoint(x: 20, y: 20)), full = pixel(plain, at: here)
        merges.opacities = [box: 0.5]
        let faded = pixel(render(h), at: here)
        for channel in 0..<3 {
            let expected = (canvas[channel] + full[channel]) / 2
            expect(abs(faded[channel] - expected) <= 8, "half as strong, channel \(channel): \(faded) from \(full) over \(canvas)")
        }
        // Kept by a dim, it is marked: as strong as the dim has it.
        dim.dim = Dimming(focus: [box: 1], dimsAdornments: true)
        expectEqual(pixel(render(h), at: here), full)
    },
    test("a faint tab lies on a ground of its own: its shape's top edge, which it lies across, doesn't run through its words") {
        let dim = Dim()
        let h = try adornedHarness([everyShape(Banner.self) { _ in AdornmentLabel("Lobby") },
                                    Contributor(id: "dimmer") { $0.outlines { _ in Outlines(dim: dim.dim) } }])
        let box = h.add(Box(boxFrame)), tab = try require(viewRects(h, box).first)
        expect(tab.minY < boxFrame.minY && tab.maxY > boxFrame.minY, "the tab lies across the edge: \(tab)")
        dim.dim = Dimming(focus: [:], dimsAdornments: true)
        let dimmed = render(h)
        // Clear of the words, above the edge and below it, where the faint box shows beside the tab.
        let above = CGPoint(x: tab.minX + 4, y: boxFrame.minY - 4), below = CGPoint(x: tab.minX + 4, y: boxFrame.minY + 4)
        expectEqual(pixel(dimmed, at: above), pixel(dimmed, at: below), "one ground from its top to its foot")
        let beside = { (y: CGFloat) in pixel(dimmed, at: CGPoint(x: tab.maxX + 20, y: y)) }
        expect(beside(above.y) != beside(below.y), "the box's edge, beside it")
    },
])
