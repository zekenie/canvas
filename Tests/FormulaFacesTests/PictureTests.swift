@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import TestKit

// Pictures of the boards with an answer rested on, in both appearances: written where `FACES_PICTURES` says (the approved ones are the
// ones to lay them beside), and drawn in memory otherwise, so the drawing is held to run.

@MainActor private func scene(_ name: String, _ records: [AnyShapeRecord], size: CGSize, holding: [Int: ClosedRange<Int>] = [:], resting cell: FormulaCell? = nil,
                              steps: Int = 0, then more: ((Stage) throws -> Void)? = nil) throws {
    let stage = try Stage(records, size: size, holding: holding)
    if let cell {
        stage.light.focused = cell
        try stage.settle()
        try stage.wait(200)
        for _ in 0..<steps { try stage.wait(0); _ = stage.light.step(by: 1); try stage.settle(); try stage.wait(200) }
    }
    try more?(stage)
    if picturesDirectory != nil {
        try write(name, stage.editor, size: size)
    } else {
        for dark in [false, true] { _ = try picture(stage.editor, size: size, dark: dark, scale: 1) }
    }
}

@MainActor let pictureTests = Suite("Pictures of resting on an answer", [
    test("the customers: Acme's average order") {
        try scene("o-rest", customers(), size: CGSize(width: 1_180, height: 912), resting: FormulaCell(id(11), "averageOrder"))
    },
    test("the steps: Launch's day") {
        try scene("d-launch", steps(), size: CGSize(width: 1_180, height: 672), resting: FormulaCell(id(14), "ends"))
    },
    test("the trip: Total, with Insurance adding nothing") {
        try scene("d-total", trip(), size: CGSize(width: 1_180, height: 668), resting: FormulaCell(id(15), "cost"))
    },
    test("the customers: the type's own formula") {
        try scene("s-type", customers(), size: CGSize(width: 1_180, height: 912), resting: FormulaCell(id(1), "averageOrder", .formula))
    },
    test("the customers: a blank answer, and Globex's") {
        try scene("blank", customers(), size: CGSize(width: 1_180, height: 912), resting: FormulaCell(id(13), "averageOrder"))
        try scene("globex", customers(), size: CGSize(width: 1_180, height: 912), resting: FormulaCell(id(12), "averageOrder"))
    },
    test("the steps, with a loop") {
        var records = steps()
        records.append(wire(35, 10, 13, of: 2))
        try scene("loop", records, size: CGSize(width: 1_180, height: 672), resting: FormulaCell(id(10), "ends"))
    },
    test("one name of the formula alone, by the keys, and what was read past the edge") {
        try scene("name", steps(), size: CGSize(width: 1_180, height: 672), resting: FormulaCell(id(14), "ends"), steps: 1)
        try scene("edge", customers(), size: CGSize(width: 700, height: 500), resting: FormulaCell(id(12), "averageOrder"))
    },
    test("a sprint: what it adds up of what is in it, and the type's own formula") {
        for (name, cell) in [("sprint", FormulaCell(id(40), "points")), ("sprint-type", FormulaCell(id(3), "points", .formula))] {
            try scene(name, sprint(), size: CGSize(width: 1_180, height: 668), holding: Stage.sprints, resting: cell)
        }
    },
    test("zoomed out") {
        let stage = try Stage(customers(), size: CGSize(width: 1_180, height: 912))
        stage.light.focused = FormulaCell(id(11), "averageOrder")
        try stage.settle()
        stage.editor.camera = Camera(origin: CGPoint(x: 0, y: 0), zoom: 0.3)
        try stage.wait(200)
        try write("zoomed", stage.editor, size: CGSize(width: 1_180, height: 912))
    },
])
