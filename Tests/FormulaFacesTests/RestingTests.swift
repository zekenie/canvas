import Adornments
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
import Titles
import Topology

// What resting on one of the other kinds of thing lights: a type's own formula, what was worked out from something worked out, a loop and
// what it waits for, and what was read out of view.

private let acme = FormulaCell(id(11), "averageOrder")
private let globex = FormulaCell(id(12), "averageOrder")

@MainActor private func look(_ stage: Stage, at cell: FormulaCell) throws {
    stage.light.focused = cell
    try stage.settle()
}

@MainActor let restingTests = Suite("Resting on other things", [
    test("a type's own formula lights the type's note and every shape it fills, each with what it read itself, and says no more") {
        let stage = try Stage(customers())
        let formula = FormulaCell(id(1), "averageOrder", .formula)
        try stage.rest(on: formula)
        expectEqual(stage.faces.look?.cell, formula)
        try stage.wait(160)
        expectEqual(Set((stage.dimmed()?.focus ?? [:]).keys.map(two)), ["01", "11", "12", "13", "21", "22", "23", "24", "25", "30", "31", "32", "33", "34"])
        expectEqual(stage.marks(.read), ["21.total", "22.total", "23.total", "24.total", "25.total"])
        expectEqual(stage.marks(.answer), [], "no filled box")
        expectEqual(stage.faces.pillInfo, nil, "no pill")
        expectEqual(stage.faces.reach?.shapes[id(13)]?.strength, 1, "Initech reads nothing and is lit all the same")
    },
    test("what was read that was itself worked out from something is lit a level fainter, and what that read behind it") {
        let stage = try Stage(trip())
        try look(stage, at: FormulaCell(id(16), "cost"))
        let marks = stage.light.marks
        expectEqual(marks[FormulaCell(id(15), "cost")]?.strength, 1, "Total, which Each of us read")
        for flight in [11, 12, 13] { expectEqual(marks[FormulaCell(id(flight), "cost")]?.strength, 0.85, "what Total was worked out from") }
        expect((marks[FormulaCell(id(15), "cost")]?.strength ?? 0) > (marks[FormulaCell(id(11), "cost")]?.strength ?? 1), "the first stands out")
        expectEqual(stage.faces.reach?.shapes[id(14)]?.isLeftOut, true, "Insurance, which had nothing to give")
        expectEqual(stage.faces.reach?.arrows[id(33)]?.isLeftOut, true)
    },
    test("a loop is its shapes and the arrows between them, red; resting on what only reads it says what it waits for") {
        var records = steps()
        records.append(wire(35, 10, 13, of: 2))
        let stage = try Stage(records)
        try look(stage, at: FormulaCell(id(10), "ends"))
        let reach = try require(stage.faces.reach)
        expect(reach.arrows.values.allSatisfy(\.isLoop))
        expectEqual(two(reach.shapes.keys), ["10", "11", "12", "13"])
        expectEqual(two(reach.arrows.keys), ["30", "31", "32", "33", "35"], "not the arrow of Launch, which is not in it")
        expectEqual(stage.marks(.trouble), ["10.ends", "11.ends", "12.ends", "13.ends"])
        try look(stage, at: FormulaCell(id(14), "ends"))
        let waits = try require(stage.faces.reach)
        expect(!waits.arrows.values.contains(where: \.isLoop))
        expectEqual(two(waits.shapes.keys), ["13", "14"], "the one with the trouble, and Launch")
        expectEqual(two(waits.arrows.keys), ["34"])
        expectEqual(stage.marks(.trouble), ["13.ends"])
    },
    test("a loop's pill pressed selects the arrow that closes it, and by keys Return on the answer does") {
        var records = steps()
        records.append(wire(35, 10, 13, of: 2))
        let stage = try Stage(records)
        let design = FormulaCell(id(10), "ends")
        try look(stage, at: design)
        let pill = try require(stage.faces.pillInfo)
        expect(pill.isMessage)
        let middle = stage.editor.camera.toView(CGPoint(x: pill.rect.midX, y: pill.rect.midY))
        stage.h.move(to: middle)
        stage.h.click(at: middle)
        expectEqual(stage.editor.selection, id(35), "the arrow drawn last")
        stage.editor.selection = nil
        stage.light.focused = nil
        try stage.settle()
        try look(stage, at: design)
        expectEqual(stage.light.press(design), true)
        expectEqual(stage.editor.selection, id(35))
        let launch = FormulaCell(id(14), "ends")
        try look(stage, at: launch)
        expectEqual(stage.light.press(launch), false, "an answer that is only waiting is a still stop")
        expectEqual(stage.light.press(design), false, "only the answer that is lit")
    },
    test("a loop over several arrows: an arrow its formulas don't read by is none of it, and Return selects the last drawn of those they do") {
        var records = steps()
        // Three that wait for each other, an arrow of no relationship drawn over them last, and one to a shape that is not in it.
        records.append(contentsOf: [wire(35, 10, 13, of: 2), wire(36, 12, 11), wire(37, 14, 10)])
        let stage = try Stage(records)
        let build = FormulaCell(id(11), "ends")
        try look(stage, at: build)
        let reach = try require(stage.faces.reach)
        expectEqual(two(reach.arrows.keys), ["30", "31", "32", "33", "35"])
        expect(stage.light.press(build))
        expectEqual(stage.editor.selection, id(35))
        stage.editor.transact("Delete") { $0.delete([id(35)]) }
        try stage.wait(300)
        expectEqual(stage.faces.reach?.arrows.values.contains(where: \.isLoop), false, "mended")
        expectEqual(stage.faces.pillInfo?.isMessage, false)
    },
    test("a loop with no arrow in it, values of one shape that read each other: the pill says it, and a press selects nothing") {
        var records = trip()
        records[records.firstIndex { $0.id == id(11) } ?? 0][FormulasProperty.self] = ShapeFormulas(["a": KeptFormula(FormulaText("b + 1")), "b": KeptFormula(FormulaText("a + 1"))])
        let stage = try Stage(records)
        try stage.rest(on: FormulaCell(id(11), "a"))
        let pill = try require(stage.faces.pillInfo)
        expect(pill.isMessage, pill.text)
        expectEqual(stage.marks(.trouble), ["11.a", "11.b"])
        expectEqual(stage.faces.reach?.arrows.count, 0)
        stage.h.move(to: stage.editor.camera.toView(CGPoint(x: pill.rect.midX, y: pill.rect.midY)))
        expectEqual(stage.editor.cursor, .pointingHand, "the pill opens its formula")
        let a = FormulaCell(id(11), "a")
        stage.light.focused = a
        try stage.settle()
        expectEqual(stage.light.press(a), false)
        expectEqual(stage.editor.selection, nil)
    },
    test("a shape that waits for one that waits lights the one with the trouble, and says who it is") {
        var records = steps()
        records.append(contentsOf: [wire(35, 10, 13, of: 2), card(15, "Party", 960, 200, 180, 124, of: [1], ["days": 1]), wire(36, 15, 14, of: 2)])
        let stage = try Stage(records)
        try look(stage, at: FormulaCell(id(15), "ends"))
        let reach = try require(stage.faces.reach), pill = try require(stage.faces.pillInfo)
        expect(pill.isMessage)
        let lit = two(reach.shapes.keys)
        expect(lit.contains("15"))
        for shape in lit.subtracting(["15"]) {
            let title = try require(["10": "Design", "11": "Build", "12": "Copy", "13": "Test", "14": "Launch"][shape])
            expect(pill.text.contains(title), "\(title) is lit and the pill says \(pill.text)")
        }
        expectEqual(reach.shapes.count, 2)
    },
    test("what was read on a board inside a shape is that shape, lit and counted as one") {
        func record(_ n: Int, _ x: CGFloat, own: [String: String] = [:]) -> AnyShapeRecord {
            var record = AnyShapeRecord(ShapeRecord(id: id(n), Pocket(CGRect(x: x, y: 200, width: 120, height: 80))))
            record[FormulasProperty.self] = own.isEmpty ? nil : ShapeFormulas(own.mapValues { KeptFormula(FormulaText($0)) })
            return record
        }
        let stage = try Stage([card(11, "Both", 60, 160, 210, 117, own: ["points": "sum({pocket card}.points)"]), record(50, 500), record(51, 1_400)], extra: [PocketsPlugin()])
        for (pocket, shapes) in [50: 60...62, 51: 63...64] {
            stage.editor.transact(on: BoardID(owner: id(pocket))) { transaction in
                for n in shapes { transaction.insert(card(n, "Task \(n)", CGFloat(n - 60) * 220, 0, 196, 110, ["points": 2])) }
            }
        }
        try stage.wait(300)
        try look(stage, at: FormulaCell(id(11), "points"))
        expectEqual(stage.index.answer(of: id(11), "points")?.value, .number(10))
        expectEqual(two((stage.faces.reach?.shapes ?? [:]).keys), ["11", "60", "61", "62", "63", "64"])
        try stage.wait(200)
        expectEqual(stage.dimmed()?.focus, [id(11): 1, id(50): 1, id(51): 1], "the cards on this board that hold them")
        expectEqual(stage.faces.farCounts, [.right: 1], "two of them, behind one card past the edge")
        stage.editor.perform(.showWhatWasRead)
        try stage.wait(600)
        expectEqual(stage.faces.farCounts, [:])
        // On the board they are on, the answer is nowhere to be seen and they are.
        stage.light.focused = nil
        expect(stage.h.enter(id(50)))
        try stage.wait(0)
        try look(stage, at: FormulaCell(id(11), "points"))
        try stage.wait(200)
        expectEqual(two((stage.dimmed()?.focus ?? [:]).keys), ["60", "61", "62"])
        expectEqual(stage.faces.pillInfo, nil)
    },
    test("a count clicked by the pointer holds the light though the view goes from under it, until the pointer moves") {
        let stage = try Stage(customers(), size: CGSize(width: 900, height: 500))
        try stage.rest(on: acme)
        expectEqual(stage.faces.farCounts, [.right: 2])
        let count = CGPoint(x: 900 - 10 - 20, y: 500 - 10 - 14)
        expect(stage.editor.button(atViewPoint: count) != nil)
        stage.h.move(to: count)
        try stage.wait(100)
        stage.h.click(at: count)
        try stage.wait(1_000)
        expectEqual(stage.faces.look?.cell, acme)
        expectEqual(stage.faces.farCounts, [:], "they are in view")
        stage.h.move(to: CGPoint(x: 5, y: 495))
        try stage.wait(160)
        expectEqual(stage.faces.look, nil)
    },
    test("what was read past the window's edge is counted there, a click brings it into view without zooming in, and Back returns") {
        let stage = try Stage(customers(), size: CGSize(width: 600, height: 400))
        try look(stage, at: globex)
        expectEqual(stage.faces.farCounts, [.right: 3, .below: 1], "Globex's three orders, and Globex itself")
        expectEqual(stage.faces.farCounts[.right].map { FarSide.right.words($0) }, "3 more ›")
        expect(stage.editor.canPerform(.showWhatWasRead))
        let before = stage.editor.camera
        expect(stage.editor.button(atViewPoint: CGPoint(x: 596 - 40, y: 400 - 10 - 14)) != nil, "the count is a button")
        stage.h.move(to: CGPoint(x: 596 - 40, y: 400 - 10 - 14))
        stage.h.click(at: CGPoint(x: 596 - 40, y: 400 - 10 - 14))
        try stage.wait(400)
        expect(stage.editor.camera.zoom <= before.zoom + 1e-9, "never closer")
        expect(stage.editor.camera.origin != before.origin, "the view moved")
        let view = stage.editor.camera.toWorld(CGRect(x: 0, y: 0, width: 600, height: 400))
        for shape in [12, 23, 24, 25] {
            let bounds = try require(stage.editor.shapeContext.bounds(of: [id(shape)]))
            expect(view.intersects(bounds), "\(shape) is in view")
        }
        stage.editor.goBack()
        try stage.wait(400)
        expectEqual(stage.editor.camera, before, "one Back step")
    },
    test("Go's item is enabled while an answer is looked at and something read is out of view, and not otherwise") {
        let stage = try Stage(customers(), size: CGSize(width: 600, height: 400))
        expect(!stage.editor.canPerform(.showWhatWasRead))
        try look(stage, at: globex)
        expect(stage.editor.canPerform(.showWhatWasRead))
        try look(stage, at: FormulaCell(id(21), "total"))
        expect(!stage.editor.canPerform(.showWhatWasRead), "a typed value is nothing to look at")
        try look(stage, at: acme)
        expect(stage.editor.canPerform(.showWhatWasRead), "Acme's orders are past the right edge")
        stage.light.focused = nil
        try stage.settle()
        expect(!stage.editor.canPerform(.showWhatWasRead))
    },
    test("a title that was read is a ring on the title's pill, and an answer lit by keys is said") {
        let stage = try Stage(customers())
        let said = stage.editor.announcements.count
        try look(stage, at: acme)
        let announced = try require(stage.editor.announcements.dropFirst(said).first)
        expectEqual(announced, "avg(orders.total), read 2 values", "the part says its name and its value itself")
        stage.light.focused = nil
        try stage.settle()
        // A formula that counts reads the shapes, and their titles are what is lit.
        var records = customers()
        let index = try require(records.firstIndex { $0.id == id(1) })
        records[index] = type(1, "Customer", 40, 92, 250, 150, tint: 0x2FA7A7, [("name", nil), ("region", nil), ("average order", "count(orders)")])
        let counting = try Stage(records)
        try look(counting, at: acme)
        expectEqual(counting.faces.reach?.cells[FormulaCell(id(21), "$title")]?.part, .read)
        expect(counting.editor.titlePillRect(of: id(21)) != nil, "the title has a pill to ring")
        expectEqual(counting.faces.readTitles, [id(21): 1, id(22): 1])
    },
])
