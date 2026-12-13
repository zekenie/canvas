import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Keyboard
import Selection
import TestKit

// The formula's pill: what it says, where it stands, the names in it that can be asked about alone, and what it says where there is no answer.

private let acme = FormulaCell(id(11), "averageOrder")
private let launch = FormulaCell(id(14), "ends")

@MainActor private func look(_ stage: Stage, at cell: FormulaCell) throws {
    stage.light.focused = cell
    try stage.settle()
}

@MainActor let pillTests = Suite("The formula's pill", [
    test("the type's name opens out after its chips to say the formula, 4 points on, 22 high") {
        let stage = try Stage(customers())
        try look(stage, at: acme)
        let pill = try require(stage.faces.pillInfo)
        expectEqual(pill.text, "avg(orders.total)")
        expectEqual(pill.side, .after)
        let chips = stage.editor.adornmentFrames(of: id(11)).map(\.rect)
        let last = try require(chips.max { $0.maxX < $1.maxX })
        expectClose(pill.rect.minX, last.maxX + 4 * last.height / 18, within: 0.01)
        expectClose(pill.rect.height, 22 * last.height / 18, within: 0.01)
        expectClose(pill.rect.midY, last.midY, within: 0.01)
        expectEqual(pill.names, [], "one name, nothing to tell apart")
    },
    test("a slip of the shape's own formula is underlined where the pill says it, though the formula is kept in other words") {
        var records = customers()
        let (type, card) = (try require(records.firstIndex { $0.id == id(1) }), try require(records.firstIndex { $0.id == id(11) }))
        records[type][Recipes.self]?.fields.append(Recipe.Field(key: "averageOrderOfTheLastTenYears", label: "average order of the last ten years"))
        records[card][FormulasProperty.self] = ShapeFormulas(["above": KeptFormula(FormulaText("count(orders[total > averageOrderOfTheLastTenYears])"))])
        let stage = try Stage(records)
        try look(stage, at: FormulaCell(id(11), "above"))
        let pill = try require(stage.faces.pillInfo)
        expectEqual(pill.text, "count(orders[total > average order of the last ten years])")
        try stage.wait(400)
        let rep = try picture(stage.editor, size: stage.size, dark: false), rect = pill.rect
        var red: [CGFloat] = []
        for x in Int(rect.minX * 2)..<Int(rect.maxX * 2) {
            for y in Int(rect.minY * 2)..<Int(rect.maxY * 2) {
                guard let color = rep.colorAt(x: x, y: y), color.redComponent > color.greenComponent + 0.35, color.redComponent > color.blueComponent + 0.35 else { continue }
                red.append(CGFloat(x) / 2)
            }
        }
        // `= ` and the formula, 60 characters: the name is from 23 to 58 of them.
        let from = (try require(red.min()) - rect.minX) / rect.width, to = (try require(red.max()) - rect.minX) / rect.width
        expect(abs(from - 23 / 60) < 0.05 && abs(to - 58 / 60) < 0.05, "from \(from) to \(to)")
    },
    test("it says why there is no answer instead, in words, where one can't be worked out") {
        var records = steps()
        records.append(wire(35, 10, 13, of: 2))
        let stage = try Stage(records)
        try look(stage, at: FormulaCell(id(10), "ends"))
        let pill = try require(stage.faces.pillInfo)
        expect(pill.isMessage)
        expectEqual(pill.text, "Design, Build, Copy and Test wait for each other.")
        // What only reads the loop waits for it, and says who.
        try look(stage, at: launch)
        let waits = try require(stage.faces.pillInfo)
        expect(waits.isMessage)
        let who = ["Design", "Build", "Copy", "Test"].filter { waits.text.contains($0) }
        expectEqual(who.count, 1, waits.text)
    },
    test("it stands on a line of its own above the chips where there is no room after them, and under the shape where there is none above, and keeps its side") {
        let stage = try Stage(customers(), size: CGSize(width: 600, height: 912))
        // Acme is at 420: its pill after the chips would pass the window's right edge.
        try look(stage, at: acme)
        let pill = try require(stage.faces.pillInfo)
        expectEqual(pill.side, .above)
        let chips = stage.editor.adornmentFrames(of: id(11)).map(\.rect)
        expect(pill.rect.maxY <= (chips.map(\.minY).min() ?? 0) - 5, "above the row of chips")
        let view = stage.editor.camera.toWorld(stage.editor.unobscuredViewport)
        expect(pill.rect.minX >= view.minX + 8 - 1e-6 && pill.rect.maxX <= view.maxX - 8 + 1e-6, "inside the window")
        // Scrolled so that there is no room above it either.
        stage.editor.camera.origin = CGPoint(x: 0, y: 150)
        try stage.wait(0)
        try look(stage, at: acme)
        expectEqual(stage.faces.pillInfo?.side, .below)
    },
    test("it keeps the side it stood on as the view moves, and goes back after the chips only when it is looked at again") {
        let stage = try Stage(customers(), size: CGSize(width: 600, height: 912))
        try look(stage, at: acme)
        expectEqual(stage.faces.pillInfo?.side, .above)
        stage.editor.camera.origin = CGPoint(x: 200, y: 0)
        try stage.wait(0)
        expectEqual(stage.faces.pillInfo?.side, .above, "there is room after the chips now, but it stood above")
    },
    test("a formula longer than the window wraps inside it") {
        var records = steps()
        records[records.firstIndex { $0.id == id(1) } ?? 0] = type(1, "Step", 40, 56, 250, 110, tint: 0x2F6FD9, [("days", nil), ("ends", "max(after.ends, 0) + days + max(before.days, 0) + max(after.days, 0) + sum(before.days) * 2 + sum(after.days)")])
        let stage = try Stage(records, size: CGSize(width: 500, height: 800))
        try look(stage, at: launch)
        let pill = try require(stage.faces.pillInfo)
        let unit = try require(stage.editor.adornmentFrames(of: id(14)).first).rect.height / 18
        expect(pill.rect.height > 22 * unit * 1.5, "more than one line")
        expect(pill.rect.width <= (500 - 16) * unit + 1e-6, "no wider than the window")
    },
    test("a name stepped to by the keys asks about what it read alone, and ← → stop at the ends") {
        let stage = try Stage(steps())
        try look(stage, at: launch)
        let pill = try require(stage.faces.pillInfo)
        expectEqual(pill.names.count, 2, "after.ends and days")
        expectEqual(stage.light.step(by: -1), false, "the whole is the first stop")
        expectEqual(stage.light.step(by: 1), true)
        try stage.settle()
        expectEqual(stage.faces.look?.only, pill.names[0])
        expectEqual(stage.light.marks[FormulaCell(id(13), "ends")]?.strength, 1, "after.ends alone: Test, whose 10 it read")
        expectEqual(stage.light.marks[FormulaCell(id(14), "days")]?.strength, 0.3, "the other name steps back")
        expectEqual(stage.light.step(by: 1), true)
        try stage.settle()
        expectEqual(stage.faces.look?.only, pill.names[1])
        expectEqual(stage.light.marks[FormulaCell(id(14), "days")]?.strength, 1)
        expectEqual(stage.light.marks[FormulaCell(id(13), "ends")]?.strength, 0.3)
        expectEqual(stage.light.step(by: 1), false, "the last name is the last stop")
        expectEqual(stage.light.step(by: -1), true)
        try stage.settle()
        expectEqual(stage.faces.look?.only, pill.names[0])
    },
])
