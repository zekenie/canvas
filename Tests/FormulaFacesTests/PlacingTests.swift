import Adornments
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import TestKit

// Where the pill stands: at each edge of the window and with its panels open, over other shapes, in a region, with a long formula, zoomed
// in and out.

/// A formula of some 300 characters, as a type has it.
private let long = "avg(orders.total)" + String(repeating: " + sum(orders[not paid].total) * 2", count: 8) + " + max(orders.total, 100)"

private let acme = FormulaCell(id(11), "averageOrder")

/// The window's clear part in world units.
@MainActor private func clear(_ stage: Stage) -> CGRect { stage.editor.camera.toWorld(stage.editor.unobscuredViewport) }

/// What is wrong with where the pill stands, for a shape that is in view: nothing where it is right.
@MainActor private func wrong(_ stage: Stage, _ cell: FormulaCell) throws -> String? {
    let editor = stage.editor, room = clear(stage)
    let bounds = try require(editor.shapeContext.bounds(of: [cell.shape]))
    guard let pill = stage.faces.pillInfo else { return "no pill" }
    guard room.insetBy(dx: -0.01, dy: -0.01).intersects(bounds) else { return nil }
    if !room.insetBy(dx: -0.01, dy: -0.01).contains(pill.rect) { return "\(pill.rect) is out of \(room)" }
    guard let answer = editor.formulaPlace(of: cell) else { return "the answer stands nowhere" }
    if pill.rect.intersects(answer) { return "\(pill.rect) is over the answer at \(answer)" }
    return nil
}

@MainActor let placingTests = Suite("Where the pill stands", [
    test("wherever the window is over a shape, at any zoom, with a short formula and a long one: the pill is in the window and off the answer") {
        for formula in ["avg(orders.total)", long] {
            var records = customers()
            records[records.firstIndex { $0.id == id(1) } ?? 0] = type(1, "Customer", 40, 92, 250, 150, tint: 0x2FA7A7, [("name", nil), ("region", nil), ("average order", formula)])
            let stage = try Stage(records, size: CGSize(width: 900, height: 700), reducesMotion: true)
            stage.light.focused = acme
            try stage.settle()
            let bounds = try require(stage.editor.shapeContext.bounds(of: [acme.shape]))
            for covered in [CoveredEdges(), CoveredEdges(top: 52, left: 260, right: 300)] {
                stage.editor.coveredEdges = covered
                for zoom in [0.3, 0.5, 0.75, 1, 1.5, 3] as [CGFloat] {
                    stage.editor.camera = Camera(origin: .zero, zoom: zoom)
                    guard !stage.editor.drawsSkeletons else { continue }
                    let view = clear(stage)
                    // The shape's middle at each place of a grid over the window's clear part, its edges and corners too.
                    for across in stride(from: 0, through: 1, by: 0.125) {
                        for down in stride(from: 0, through: 1, by: 0.125) {
                            let origin = CGPoint(x: bounds.midX - view.width * across - view.minX, y: bounds.midY - view.height * down - view.minY)
                            stage.editor.camera = Camera(origin: origin, zoom: zoom)
                            // Each place looked at afresh, with no side to keep.
                            stage.light.focused = nil
                            stage.h.wait(0)
                            stage.light.focused = acme
                            try stage.settle()
                            let problem = try wrong(stage, acme)
                            expectEqual(problem, nil, "\(formula.count) characters at \(zoom)×, \(across) across, \(down) down, panels \(covered.left)")
                        }
                    }
                }
            }
        }
    },
    test("scrolled while it is lit: the pill is never out of the window while its shape is in it") {
        let stage = try Stage(customers(), size: CGSize(width: 900, height: 700), reducesMotion: true)
        stage.light.focused = acme
        try stage.settle()
        var sides: [FormulaPillInfo.Side] = []
        for step in 0..<120 {
            let turn = CGFloat(step) / 120 * 2 * .pi
            stage.editor.camera.origin = CGPoint(x: 95 + cos(turn) * 420, y: -125 + sin(turn) * 330)
            stage.h.wait(16)
            expectEqual(try wrong(stage, acme), nil, "at \(stage.editor.camera.origin)")
            if let side = stage.faces.pillInfo?.side, sides.last != side { sides.append(side) }
        }
        expect(sides.count <= 5, "it does not hop about: \(sides)")
    },
    test("another shape where the pill would stand: it stands where there is none") {
        var records = customers()
        records.append(card(40, "Beside", 640, 110, 200, 60))
        let stage = try Stage(records, reducesMotion: true)
        stage.light.focused = acme
        try stage.settle()
        let pill = try require(stage.faces.pillInfo)
        expectEqual(pill.side, .above)
        let beside = try require(stage.editor.shapeContext.bounds(of: [id(40)]))
        expect(!pill.rect.intersects(beside))
        // With one above as well, it goes under.
        stage.editor.transact("Put") { $0.insert(card(41, "Over", 400, 60, 230, 60)) }
        stage.light.focused = nil
        try stage.settle()
        stage.light.focused = acme
        try stage.settle()
        expectEqual(stage.faces.pillInfo?.side, .below)
    },
    test("a region's pill stands after its chips, and with no room there under its title, not under the region") {
        let stage = try Stage(sprint(), reducesMotion: true, holding: Stage.sprints)
        let points = FormulaCell(id(40), "points")
        stage.light.focused = points
        try stage.settle()
        expectEqual(stage.faces.pillInfo?.side, .after)
        stage.light.focused = nil
        stage.editor.camera.origin = CGPoint(x: 640, y: 40)
        try stage.settle()
        stage.light.focused = points
        try stage.settle()
        let pill = try require(stage.faces.pillInfo), region = try require(stage.editor.shapeContext.bounds(of: [id(40)]))
        expectEqual(pill.side, .below)
        expect(pill.rect.minY < region.minY + 40, "\(pill.rect)")
    },
    test("a long formula wraps in the window, and a word wider than a line is cut into as many as it takes") {
        var records = customers()
        records[records.firstIndex { $0.id == id(11) } ?? 0][FormulasProperty.self] = ShapeFormulas(["note": KeptFormula(FormulaText("\"\(String(repeating: "w", count: 300))\""))])
        let stage = try Stage(records, size: CGSize(width: 420, height: 700), reducesMotion: true)
        stage.editor.camera.origin = CGPoint(x: 400, y: 0)
        stage.light.focused = FormulaCell(id(11), "note")
        try stage.settle()
        let pill = try require(stage.faces.pillInfo)
        expectEqual(pill.text.count, 302)
        expect(pill.rect.width <= 420 - 16 + 0.01, "\(pill.rect)")
        expect(pill.rect.height > 22 * 5, "several lines")
    },
])
