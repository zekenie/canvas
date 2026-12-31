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
import Topology

// What happens around what is lit: what lets it go and whether it comes back, and what moves while it is being worked out.

private let acme = FormulaCell(id(11), "averageOrder")
private let globex = FormulaCell(id(12), "averageOrder")
private let launch = FormulaCell(id(14), "ends")

@MainActor private func type(_ stage: Stage, _ shape: Int, _ slot: String, _ value: JSONValue) {
    stage.editor.transact("Type") { transaction in
        transaction.update(inFile: id(shape)) { record in
            var typed = record[Typed.self] ?? TypedValues()
            typed.values[slot] = value
            record[Typed.self] = typed
        }
    }
}

/// Gives a type's field another formula, or none.
@MainActor private func give(_ stage: Stage, _ type: Int, _ slot: String, _ formula: String?) {
    stage.editor.transact("Formula") { transaction in
        transaction.update(inFile: id(type)) { record in
            var recipe = record[Recipes.self] ?? Recipe()
            for index in recipe.fields.indices where recipe.fields[index].key == slot { recipe.fields[index].formula = formula }
            record[Recipes.self] = recipe
        }
    }
    stage.index.namesDidChange()
}

/// Off every shape.
private let nowhere = CGPoint(x: 780, y: 480)

@MainActor let lettingGoTests = Suite("Letting go", [
    test("after Escape the value the pointer still lies on is not lit again, whatever else happens, until the pointer has been off it") {
        let stage = try Stage(customers())
        try stage.rest(on: acme)
        expect(stage.h.key("\u{1b}"))
        try stage.wait(500)
        expectEqual(stage.faces.look, nil)
        type(stage, 21, "total", 96)
        try stage.wait(500)
        expectEqual(stage.faces.look, nil, "an answer landed under it")
        let at = try stage.pointer(on: acme)
        stage.h.move(to: CGPoint(x: at.x + 2, y: at.y))
        try stage.wait(500)
        expectEqual(stage.faces.look, nil, "moved on it")
        stage.h.move(to: nowhere)
        try stage.wait(20)
        try stage.rest(on: acme)
        expectEqual(stage.faces.look?.cell, acme, "come back to")
    },
    test("a click on the value lets go, and it is not lit again until the pointer has been off it") {
        let stage = try Stage(customers())
        try stage.rest(on: acme)
        stage.h.click(at: try stage.pointer(on: acme))
        try stage.wait(500)
        expectEqual(stage.faces.look, nil)
        stage.h.move(to: try stage.pointer(on: acme))
        try stage.wait(500)
        expectEqual(stage.faces.look, nil)
        stage.h.move(to: nowhere)
        try stage.wait(20)
        try stage.rest(on: acme)
        expectEqual(stage.faces.look?.cell, acme)
    },
    test("Escape with the pointer on a value that is not lit yet is not used up") {
        let stage = try Stage(customers())
        stage.editor.selection = id(13)
        stage.h.move(to: try stage.pointer(on: acme))
        try stage.wait(80)
        stage.h.key("\u{1b}")
        expectEqual(stage.editor.selection, nil, "it did what it does")
    },
    test("the pointer off the canvas, as when the window stops having the keyboard, lets go after 150 ms; what the keys have stays") {
        let stage = try Stage(customers())
        try stage.rest(on: acme)
        stage.editor.pointerExited()
        try stage.wait(140)
        expectEqual(stage.faces.look?.cell, acme)
        try stage.wait(20)
        expectEqual(stage.faces.look, nil)
        stage.light.focused = acme
        try stage.settle()
        stage.editor.pointerExited()
        try stage.wait(300)
        expectEqual(stage.faces.look?.cell, acme)
    },
    test("the pointer that only passes over a value lights nothing") {
        let stage = try Stage(customers())
        for cell in [acme, globex, acme, globex] {
            stage.h.move(to: try stage.pointer(on: cell))
            try stage.wait(100)
            expectEqual(stage.faces.look, nil)
        }
        stage.h.move(to: nowhere)
        try stage.wait(300)
        expectEqual(stage.faces.look, nil)
    },
    test("the keys on a value take over from the pointer's light at once, and the pointer that lies still lights nothing as they leave") {
        let stage = try Stage(customers())
        try stage.rest(on: acme)
        stage.light.focused = globex
        try stage.settle()
        expectEqual(stage.faces.look, FormulaLook(globex, by: .keys))
        stage.light.focused = nil
        try stage.wait(500)
        expectEqual(stage.faces.look, nil)
    },
    test("the shape deleted while it is lit: it is let go at once, its marks with it, and not lit as the deletion is undone") {
        let stage = try Stage(customers())
        stage.light.focused = acme
        try stage.settle()
        stage.light.focused = nil
        try stage.rest(on: acme)
        stage.editor.transact("Delete") { $0.delete([acme.shape]) }
        expect(stage.light.marks.isEmpty && stage.faces.look == nil)
        expectEqual(stage.faces.pillInfo, nil)
        try stage.wait(500)
        stage.editor.undo()
        stage.h.move(to: nowhere)
        try stage.wait(500)
        expectEqual(stage.faces.look, nil)
    },
    test("a shape that was read deleted while the answer is lit: what is lit follows the answer") {
        let stage = try Stage(customers())
        stage.light.focused = acme
        try stage.settle()
        stage.editor.transact("Delete") { $0.delete([id(21)]) }
        try stage.wait(100)
        expectEqual(stage.marks(.read), ["22.total"])
        try stage.wait(200)
        expectEqual(two((stage.dimmed()?.focus ?? [:]).keys), ["11", "22", "31"])
        stage.editor.undo()
        try stage.wait(300)
        expectEqual(stage.marks(.read), ["21.total", "22.total"])
    },
    test("another board shown: the dim is gone with the board it was on, with no fade on the next") {
        var records = customers()
        records.append(AnyShapeRecord(ShapeRecord(id: id(50), Pocket(CGRect(x: 700, y: 700, width: 120, height: 80)))))
        let stage = try Stage(records, extra: [PocketsPlugin()])
        stage.light.focused = acme
        try stage.settle()
        try stage.wait(200)
        expect(stage.dimmed() != nil)
        stage.light.focused = nil
        expect(stage.h.enter(id(50)))
        expect(stage.dimmed() == nil && stage.light.marks.isEmpty && stage.faces.look == nil)
        try stage.wait(300)
        expect(stage.dimmed() == nil)
    },
    test("editing begun lets the pointer's light go, and a light by the keys inside it is that of the row they are on") {
        let stage = try Stage(customers())
        try stage.rest(on: acme)
        expect(stage.editor.beginEditing(acme.shape))
        try stage.wait(0)
        expectEqual(stage.faces.look, nil)
        stage.light.focused = acme
        try stage.settle()
        expectEqual(stage.faces.look, FormulaLook(acme, by: .keys))
        stage.light.focused = nil
        stage.editor.endEditing()
        try stage.wait(500)
        expectEqual(stage.faces.look, nil, "the pointer lies where it did")
    },
    test("zoomed out until shapes are skeletons the pointer's light goes, and the keys' stays with no pill") {
        let stage = try Stage(customers())
        try stage.rest(on: acme)
        stage.editor.camera = Camera(origin: .zero, zoom: 0.1)
        expect(stage.editor.drawsSkeletons)
        try stage.wait(160)
        expectEqual(stage.faces.look, nil)
        stage.light.focused = acme
        try stage.settle()
        expectEqual(stage.faces.look?.cell, acme)
        expectEqual(stage.faces.pillInfo, nil)
        stage.editor.camera = Camera(origin: .zero, zoom: 1)
        try stage.settle()
        expect(stage.faces.pillInfo != nil)
    },
    test("scrolled and zoomed with the pointer still: the light holds, and the pill stays at its shape") {
        let stage = try Stage(customers())
        try stage.rest(on: acme)
        for step in 1...6 {
            stage.editor.camera = Camera(origin: CGPoint(x: CGFloat(step) * 12, y: CGFloat(step) * -9), zoom: 1 + CGFloat(step) * 0.05)
            try stage.wait(16)
            let pill = try require(stage.faces.pillInfo), chips = stage.editor.adornmentFrames(of: acme.shape).map(\.rect)
            let last = try require(chips.max { $0.maxX < $1.maxX })
            expectClose(pill.rect.minX, last.maxX + 4 * last.height / 18, within: 0.01)
            expectEqual(stage.faces.look?.cell, acme)
        }
    },
])

@MainActor let meantimeTests = Suite("While it is being worked out", [
    test("a change that comes while the pointer rests is in what is lit") {
        let stage = try Stage(customers())
        stage.h.move(to: try stage.pointer(on: acme))
        stage.h.wait(0)
        spinRunLoop(until: { !stage.faces.isWorking }, timeout: 5)
        stage.editor.transact("Take Away") { $0.delete([id(30)]) }
        try stage.wait(160)
        try stage.wait(200)
        expectEqual(stage.faces.look?.cell, acme)
        expectEqual(stage.marks(.read), ["22.total"])
    },
    test("a change while the pointer rests on the next value: the next is lit in the turn its rest ends, though the one before was worked out again meanwhile, and the change is in it") {
        let stage = try Stage(customers())
        try stage.rest(on: acme)
        stage.h.move(to: try stage.pointer(on: globex))
        stage.h.wait(0)
        spinRunLoop(until: { !stage.faces.isWorking }, timeout: 5)
        stage.editor.transact("Take Away") { $0.delete([id(32)]) }
        // The one that is lit is asked for again after 60 ms, and the rest ends after 150: nothing is given a turn between them.
        stage.h.wait(160)
        expectEqual(stage.marks(.answer), ["12.averageOrder"], "lit as the rest ends")
        try stage.wait(200)
        expectEqual(stage.marks(.read), ["24.total", "25.total"])
    },
    test("an answer that comes under the pointer while the one it left is being let go of is lit as well") {
        let stage = try Stage(customers()), total = FormulaCell(id(21), "total")
        try stage.rest(on: acme)
        stage.h.move(to: try stage.pointer(on: total))
        stage.h.wait(0)
        stage.editor.transact("Formula") { transaction in
            transaction.update(inFile: id(21)) { record in
                record[Typed.self]?.values["total"] = nil
                record[FormulasProperty.self] = ShapeFormulas(["total": KeptFormula(FormulaText("3 * 4"))])
            }
        }
        stage.h.wait(0)
        spinRunLoop(until: { stage.index.answer(of: id(21), "total")?.value == .number(12) }, timeout: 5)
        expectEqual(stage.faces.look?.cell, acme, "a typed value was nothing to light, so this is let go of 150 ms after it was left")
        stage.h.wait(0)
        try stage.wait(160)
        expectEqual(stage.faces.look?.cell, total)
    },
    test("a formula put in another's place that comes to the same is the one the pill says") {
        let stage = try Stage(customers())
        stage.light.focused = acme
        try stage.settle()
        give(stage, 1, "averageOrder", "sum(orders.total) / count(orders)")
        try stage.wait(300)
        expectEqual(stage.faces.pillInfo?.text, "sum(orders.total) / count(orders)")
        expectEqual(stage.faces.pillInfo?.names.count, 2)
    },
    test("a formula taken away while its answer is lit lets go of it") {
        let stage = try Stage(customers())
        stage.light.focused = acme
        try stage.settle()
        give(stage, 1, "averageOrder", nil)
        try stage.wait(100)
        expectEqual(stage.faces.look, nil)
        expect(stage.light.marks.isEmpty)
        try stage.wait(200)
        expect(stage.dimmed() == nil)
    },
    test("the keys on a value that has no answer yet light it as the answer lands") {
        let stage = try Stage(customers())
        let size = FormulaCell(id(13), "size")
        stage.light.focused = size
        try stage.settle()
        expectEqual(stage.faces.look, nil)
        stage.editor.transact("Formula") { transaction in
            transaction.update(inFile: id(13)) { $0[FormulasProperty.self] = ShapeFormulas(["size": KeptFormula(FormulaText("3 * 4"))]) }
        }
        try stage.wait(200)
        expectEqual(stage.faces.look?.cell, size)
        expectEqual(stage.marks(.answer), ["13.size"])
    },
    test("looks asked for one after another: only the last is lit, however late the others come back") {
        let stage = try Stage(customers())
        var lit: Set<ShapeID> = []
        for cell in [acme, globex, acme, globex, FormulaCell(id(13), "averageOrder"), acme, globex] {
            stage.light.focused = cell
            stage.h.wait(0)
            lit.formUnion(stage.light.marks.filter { $0.value.part == .answer }.keys.map(\.shape))
        }
        try stage.settle()
        for _ in 0..<20 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002)); expectEqual(stage.marks(.answer), ["12.averageOrder"]) }
        expectEqual(stage.faces.look?.cell, globex)
        expectEqual(lit.count, 0, "none that was passed over was shown")
    },
    test("the pill stands while a name of it is being worked out") {
        let stage = try Stage(steps())
        stage.light.focused = launch
        try stage.settle()
        expect(stage.light.step(by: 1))
        expect(stage.faces.isWorking, "being worked out")
        let pill = try require(stage.faces.pillInfo, "the pill went")
        expectEqual(pill.names.count, 2)
        expect(stage.dimmed() != nil)
        try stage.settle()
        expectEqual(stage.faces.pillInfo, pill, "and is the same after")
    },
    test("a window closed while a look is being worked out lets its editor go, and what comes back finds nothing") {
        weak var editor: CanvasEditor?
        try autoreleasepool {
            let stage = try Stage(customers())
            editor = stage.editor
            stage.light.focused = acme
            stage.h.wait(0)
            expect(stage.faces.isWorking)
        }
        spinRunLoop(until: { editor == nil }, timeout: 5)
        expect(editor == nil)
        for _ in 0..<20 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002)) }
    },
    // The call that works a look out holds what asked for it, so what that was to do next still finds it.
    test("a window closed while a look is being worked out: what was to be looked at next is let be") {
        var stage: Stage? = try autoreleasepool { try Stage(customers()) }
        weak let editor = stage?.editor
        let scheduler = try require(stage).h.scheduler
        stage?.light.focused = acme
        stage?.h.wait(0)
        expect(stage?.faces.isWorking == true)
        stage?.light.focused = globex
        var isClosed = false
        // Behind the task that works it out, which has run as far as its wait.
        Task { @MainActor in
            autoreleasepool { stage = nil }
            expect(editor == nil)
            scheduler.advance(by: .seconds(1))
            isClosed = true
        }
        spinRunLoop(until: { isClosed })
        for _ in 0..<20 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002)) }
    },
])
