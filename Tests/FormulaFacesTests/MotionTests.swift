import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Keyboard
import Selection
import TestKit

// How it comes and goes: the pointer on a name of the pill, the fade, Reduce Motion, and a board that is never undimmed between another
// light's release and this one.

private let launch = FormulaCell(id(14), "ends")

@MainActor let motionTests = Suite("Coming and going", [
    test("the pointer on a name in the pill asks about what it read alone, off it the whole again, and the light holds while the pointer is on the pill") {
        let stage = try Stage(steps())
        try stage.rest(on: launch)
        let pill = try require(stage.faces.pillInfo)
        expectEqual(pill.names.count, 2)
        var found: [Range<Int>?] = []
        let y = stage.editor.camera.toView(CGPoint(x: 0, y: pill.rect.midY)).y
        for x in stride(from: stage.editor.camera.toView(CGPoint(x: pill.rect.minX, y: 0)).x + 2, to: stage.editor.camera.toView(CGPoint(x: pill.rect.maxX, y: 0)).x, by: 4) {
            stage.h.move(to: CGPoint(x: x, y: y))
            try stage.wait(0)
            if found.last != .some(stage.faces.look?.only) { found.append(stage.faces.look?.only) }
        }
        expectEqual(found.compactMap { $0 }, pill.names, "each name in turn, in the order they are written")
        expect(found.contains { $0 == nil }, "and the whole between and before them")
        try stage.wait(300)
        expectEqual(stage.faces.look?.cell, launch, "held while the pointer is on the pill")
        stage.h.move(to: CGPoint(x: 5, y: 5))
        try stage.wait(160)
        expectEqual(stage.faces.look, nil)
    },
    test("what is lit fades in over 160 ms, and out, a frame at a time, with the rest of the board at the strengths between") {
        let stage = try Stage(customers())
        stage.light.focused = FormulaCell(id(11), "averageOrder")
        try stage.settle()
        expectEqual(stage.editor.outlines.dim?.rest, 1, "at the start nothing has sunk")
        try stage.wait(80)
        let half = try require(stage.editor.outlines.dim?.rest)
        expect(half > 0.3 && half < 0.7, "halfway: \(half)")
        try stage.wait(80)
        expectEqual(stage.editor.outlines.dim?.rest, 0, "arrived")
        stage.light.focused = nil
        try stage.settle()
        try stage.wait(80)
        let leaving = try require(stage.editor.outlines.dim?.rest)
        expect(leaving > 0.3 && leaving < 0.7, "and it comes back: \(leaving)")
        try stage.wait(80)
        expect(stage.editor.outlines.dim == nil, "and the board is whole")
    },
    test("with Reduce Motion it is there at once and gone at once") {
        let stage = try Stage(customers(), reducesMotion: true)
        stage.light.focused = FormulaCell(id(11), "averageOrder")
        try stage.settle()
        expectEqual(stage.editor.outlines.dim?.focus.keys.map(two).sorted(), ["11", "21", "22", "30", "31"])
        stage.light.focused = nil
        try stage.settle()
        expect(stage.editor.outlines.dim == nil)
    },
    test("a fade that is interrupted goes on from where it was") {
        let stage = try Stage(customers())
        stage.light.focused = FormulaCell(id(11), "averageOrder")
        try stage.settle()
        try stage.wait(80)
        let before = try require(stage.dimmed()), purple = stage.editor.outlines.tinted.first?.color.alphaComponent
        stage.light.focused = nil
        try stage.settle()
        let after = try require(stage.dimmed())
        expectClose(after.rest, before.rest, within: 0.01)
        expectClose(stage.editor.outlines.tinted.first?.color.alphaComponent ?? 0, purple ?? 1, within: 0.01)
        try stage.wait(40)
        stage.light.focused = FormulaCell(id(12), "averageOrder")
        let turned = try require(stage.dimmed()).rest
        try stage.settle()
        expectClose(try require(stage.dimmed()).rest, turned, within: 0.01)
        try stage.wait(160)
        expectEqual(stage.dimmed()?.rest, 0)
    },
    test("from one answer to another the board stays as dim as it is, and what both read does not move") {
        let stage = try Stage(steps())
        stage.light.focused = FormulaCell(id(13), "ends")
        try stage.settle()
        try stage.wait(200)
        stage.light.focused = launch
        try stage.settle()
        for _ in 0..<12 {
            stage.h.wait(16)
            let dim = try require(stage.dimmed())
            expectEqual(dim.rest, 0)
            expectEqual(dim.focus[id(13)], 1, "Test is lit in both")
        }
    },
    test("a light that dims the board and goes a moment after this one comes gives way to it, and the board is never whole between them") {
        let neighbor = Neighbor()
        let stage = try Stage(customers(), extra: [Contributor(id: "neighbor") { $0.outlines { _ in Outlines(dim: neighbor.dim) } }])
        neighbor.dim = Dimming(focus: [id(11): 1, id(21): 0.35])
        stage.h.move(to: try stage.pointer(on: FormulaCell(id(11), "averageOrder")))
        neighbor.release = stage.h.scheduler.schedule(after: .milliseconds(200)) { neighbor.dim = nil }
        var strengths: [CGFloat] = []
        for _ in 0..<100 {
            stage.h.wait(4)
            spinRunLoop(until: { !stage.faces.isWorking }, timeout: 2)
            let dim = try require(stage.dimmed(), "the board is whole")
            expectEqual(dim.rest, 0)
            strengths.append(dim.focus[id(21)] ?? 0)
        }
        expectEqual(strengths.first, 0.35)
        expectEqual(strengths.last, 1, "what both light goes from the one's strength to the other's")
        expect(zip(strengths, strengths.dropFirst()).allSatisfy { $1 - $0 < 0.2 && $1 >= $0 - 1e-9 }, "with no jump: \(strengths)")
        expectEqual(stage.faces.look?.cell, FormulaCell(id(11), "averageOrder"))
    },
    test("while the pointer's light holds, the rest of the shape it is about is a part of it, so nothing that lights a shape lights that one") {
        let stage = try Stage(customers())
        let onCard = stage.editor.camera.toView(CGPoint(x: 440, y: 275))
        stage.h.move(to: onCard)
        try stage.wait(20)
        expectEqual(stage.editor.hovered, id(11))
        expect(stage.editor.hoveredSpot == nil, "with nothing lit it is the shape's")
        try stage.rest(on: FormulaCell(id(11), "averageOrder"))
        stage.h.move(to: onCard)
        try stage.wait(400)
        expect(stage.editor.hoveredSpot != nil)
        expectEqual(stage.faces.look?.cell, FormulaCell(id(11), "averageOrder"))
        expect(stage.h.key("\u{1b}"))
        try stage.wait(0)
        stage.h.move(to: CGPoint(x: onCard.x + 1, y: onCard.y))
        expect(stage.editor.hoveredSpot == nil, "and as the light goes it is the shape's again")
    },
])

/// A light of another plugin, which the test lets go of.
@MainActor private final class Neighbor {
    var dim: Dimming?
    var release: ScheduledTask?
}
