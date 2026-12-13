@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Keyboard
import Selection
import TestKit
import Validation

// Resting on an answer: what the pointer and the keys light, when, and how it lets go.

private let acme = FormulaCell(id(11), "averageOrder")
private let globex = FormulaCell(id(12), "averageOrder")

/// The strengths the dim keeps, by the two digits of the shape's id.
@MainActor private func kept(_ stage: Stage) -> [String: CGFloat] {
    Dictionary(uniqueKeysWithValues: (stage.dimmed()?.focus ?? [:]).map { (two($0.key), $0.value) })
}

@MainActor let lookTests = Suite("Resting on an answer", [
    test("an answer that has the keyboard lights what it read at once, and lets go as the focus moves off") {
        let stage = try Stage(customers())
        expect(stage.dimmed() == nil && stage.light.marks.isEmpty, "nothing is lit until somebody looks")
        stage.light.focused = acme
        stage.h.wait(0)
        try stage.settle()
        expectEqual(stage.faces.look, FormulaLook(acme, by: .keys))
        expectEqual(stage.marks(.answer), ["11.averageOrder"])
        expectEqual(stage.marks(.read), ["21.total", "22.total"])
        try stage.wait(160)
        expectEqual(Set(kept(stage).keys), ["11", "21", "22", "30", "31"], "the answer's shape, its two orders and the two arrows; the rest sinks")
        expectEqual(kept(stage)["11"], 1)
        expectEqual(stage.editor.outlines.dim?.dimsAdornments, true, "the chips of what sinks go with it")
        stage.light.focused = nil
        stage.h.wait(0)
        try stage.settle()
        expectEqual(stage.faces.look, nil)
        expect(stage.light.marks.isEmpty)
        try stage.wait(200)
        expect(stage.dimmed() == nil, "and the board is as it was")
    },
    test("the pointer's rest lights it after 150 ms, the first still lit while the next waits its own, and holds on the shape") {
        let stage = try Stage(customers())
        stage.h.move(to: try stage.pointer(on: acme))
        stage.h.wait(0)
        expectEqual(stage.faces.look, nil)
        stage.h.wait(149)
        try stage.settle()
        expect(stage.light.marks.isEmpty, "not yet")
        stage.h.wait(2)
        try stage.settle()
        expectEqual(stage.faces.look, FormulaLook(acme, by: .pointer))
        expectEqual(stage.marks(.read), ["21.total", "22.total"])
        expect(stage.editor.heldSpot?.id.base as? FormulaCell == acme, "the answer has the hover of its shape: no outline and no ports round it")
        // Another answer: the first stays until the second has rested.
        stage.h.move(to: try stage.pointer(on: globex))
        try stage.wait(100)
        expectEqual(stage.faces.look?.cell, acme)
        try stage.wait(60)
        expectEqual(stage.faces.look?.cell, globex)
        expectEqual(stage.marks(.read), ["23.total", "24.total", "25.total"])
        // Off the answer and on the shape it is about: it holds. Off the shape: it lets go 150 ms later.
        let onShape = stage.editor.camera.toView(CGPoint(x: 430, y: 530))
        stage.h.move(to: onShape)
        try stage.wait(300)
        expectEqual(stage.faces.look?.cell, globex, "the pointer is on the shape")
        stage.h.move(to: stage.editor.camera.toView(CGPoint(x: 780, y: 480)))
        try stage.wait(140)
        expectEqual(stage.faces.look?.cell, globex)
        try stage.wait(20)
        expectEqual(stage.faces.look, nil)
        expect(stage.light.marks.isEmpty)
        expect(stage.editor.heldSpot == nil, "and the hover is the shape's again")
    },
    test("only a value a formula gives is rested on: a typed one is nothing to light, and a type's own formula is") {
        let stage = try Stage(customers())
        stage.h.move(to: try stage.pointer(on: FormulaCell(id(21), "total")))
        try stage.wait(300)
        expectEqual(stage.faces.look, nil, "a typed total")
        expect(stage.editor.hoveredSpot == nil)
        stage.h.move(to: try stage.pointer(on: acme))
        expect(stage.editor.hoveredSpot != nil, "an answer is a spot")
        stage.h.move(to: try stage.pointer(on: FormulaCell(id(1), "averageOrder", .formula)))
        expect(stage.editor.hoveredSpot?.id.base as? FormulaCell == FormulaCell(id(1), "averageOrder", .formula), "and so is the formula a type shows")
    },
    test("Escape, a press and editing begun let the pointer's light go, and Escape is used up by it") {
        let stage = try Stage(customers())
        try stage.rest(on: acme)
        expectEqual(stage.faces.look?.cell, acme)
        expect(stage.h.key("\u{1b}"), "the key is taken")
        expectEqual(stage.faces.look, nil)
        expectEqual(stage.editor.selection, nil, "and does nothing else")
        try stage.rest(on: acme)
        stage.h.press(at: stage.editor.camera.toView(CGPoint(x: 430, y: 530)))
        try stage.wait(0)
        expectEqual(stage.faces.look, nil, "a press is a session")
        stage.h.release()
        stage.light.focused = acme
        try stage.settle()
        expectEqual(stage.faces.look?.origin, .keys)
        expect(stage.editor.heldSpot == nil, "the keys take nothing from the pointer's hover")
        stage.h.key("\u{1b}")
        expectEqual(stage.faces.look?.origin, .keys, "what the keys have goes with the focus, not with Escape")
    },
    test("a value changed while it is lit works it out again in place, and the light is never off in between") {
        let stage = try Stage(customers())
        stage.light.focused = acme
        stage.h.wait(0)
        try stage.settle()
        try stage.wait(200)
        stage.editor.transact("Type") { transaction in
            transaction.update(inFile: id(21)) { record in
                var values = record[Typed.self] ?? TypedValues()
                values.values["total"] = 96
                record[Typed.self] = values
            }
        }
        for _ in 0..<60 {
            stage.h.wait(4)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
            expect(!stage.light.marks.isEmpty, "a moment with nothing lit")
            expectEqual(stage.dimmed()?.rest, 0)
        }
        try stage.settle()
        expectEqual(stage.index.answer(of: id(11), "averageOrder")?.value, .number(80.5))
        expectEqual(stage.marks(.read), ["21.total", "22.total"])
    },
])
