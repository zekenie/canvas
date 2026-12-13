import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Selection
import TestKit
import Types

// The pill that says an answer's formula, by keys: the stop after the answer in a shape's parts (⌥Tab), Return opening the formula over it,
// and the way back.

@MainActor private func focused(_ rig: WritingRig) -> AnyHashable? { rig.editor.focusedPart?.id }

/// ⌥Tab until the part with this id has the keyboard.
@MainActor private func walk(_ rig: WritingRig, to part: AnyHashable) throws {
    for _ in 0..<12 {
        rig.window.press(.optionTab)
        rig.window.settle()
        rig.land()
        if focused(rig) == part { return }
    }
    expect(false, "⌥Tab never came to \(part); parts \(rig.editor.focusedPart?.id as Any) \(rig.editor.selection.map { rig.editor.shapeParts(of: $0).map { "\($0.id) \($0.title)" } } ?? [])")
    throw RequireFailed()
}

/// A slab's worked-out values as parts, as a kind that draws values hands them (Types' parts are of frames, cards and notes).
@MainActor private func answerParts() -> Contributor {
    Contributor(id: "answer-parts") { registrar in
        registrar.forShapes(holding: FieldValuesProperty.self) { scope in
            scope.shapeParts { editor, record in
                guard let index = editor.formulas else { return [] }
                let sources = index.sources(of: record.id)
                return SlabLayout.places(editor, record).filter { $0.content == .value && sources[$0.slot] != nil }.map { place in
                    let cell = FormulaCell(record.id, place.slot)
                    return ShapePart(id: cell, title: place.slot, role: .button, rect: place.rect, press: { _ = $0.formulaLight?.press(cell) },
                                     adjust: { editor, step in step.direction.y == 0 ? editor.formulaLight?.step(by: Int(step.direction.x)) ?? false : false })
                }
            }
        }
    }
}

@MainActor let pillKeysTests = Suite("The pill's formula by keys", [
    test("⌥Tab goes from an answer to the pill that says its formula, ⌥⇧Tab and Escape come back, the answer stays lit") {
        let rig = try WritingRig(more: [answerParts()])
        defer { rig.close() }
        rig.editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
        let trip = rig.trip()
        let answer = FormulaCell(trip.total, "cost"), pill = FormulaPillStop(answer)
        rig.editor.selection = trip.total
        try walk(rig, to: answer)
        rig.land()
        let after = rig.editor.shapeParts(of: trip.total).map(\.id)
        let at = try require(after.firstIndex(of: AnyHashable(answer)))
        expectEqual(after[at + 1], AnyHashable(pill), "the pill is right after the answer")
        rig.window.press(.optionTab)
        rig.window.settle()
        rig.land()
        expectEqual(focused(rig), AnyHashable(pill))
        expectEqual(rig.editor.focusedPart?.title, "Formula of cost, sum(incoming.cost)")
        expectEqual(rig.editor.formulaFaces?.look?.cell, answer, "the answer stays lit")
        expect(rig.editor.formulaLight?.marks[answer] != nil)
        rig.window.press(.optionBackTab)
        rig.window.settle()
        expectEqual(focused(rig), AnyHashable(answer), "⌥⇧Tab undoes ⌥Tab")
        rig.land()
        rig.window.press(.optionTab)
        rig.window.settle()
        expectEqual(focused(rig), AnyHashable(pill))
        rig.window.press(.escape)
        rig.window.settle()
        expectEqual(focused(rig), AnyHashable(answer), "Escape goes one level out, to the answer")
        expectEqual(rig.editor.selection, trip.total)
    },
    test("Return on the pill opens the formula over it, and Tab out of the field goes on to what came after the answer") {
        let rig = try WritingRig(more: [answerParts()])
        defer { rig.close() }
        rig.editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
        let trip = rig.trip()
        let answer = FormulaCell(trip.total, "cost")
        rig.editor.selection = trip.total
        try walk(rig, to: answer)
        rig.window.press(.optionTab)
        rig.window.settle()
        rig.land()
        let next = try require(rig.editor.shapeParts(of: trip.total).map(\.id).drop { $0 != AnyHashable(FormulaPillStop(answer)) }.dropFirst().first)
        rig.window.press(.return)
        rig.window.settle()
        expect(rig.isOpen, "Return opens the formula")
        expectEqual(rig.text, "sum(incoming.cost)")
        rig.press(.escape)
        rig.land()
        expect(!rig.isOpen)
        expectEqual(focused(rig), AnyHashable(FormulaPillStop(answer)), "Escape out of the field leaves the keyboard on the pill")
        rig.window.press(.return)
        rig.window.settle()
        expect(rig.isOpen, "Return opens it again")
        rig.press(.tab)
        expect(!rig.isOpen)
        expectEqual(focused(rig), next, "Tab goes on to what came after the answer")
    },
    test("the pill's stop is gone from a shape's parts once Tab out of its field has taken the keys on") {
        let rig = try WritingRig(more: [answerParts()])
        defer { rig.close() }
        rig.editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
        let trip = rig.trip()
        let answer = FormulaCell(trip.total, "cost")
        rig.editor.selection = trip.total
        try walk(rig, to: answer)
        rig.window.press(.optionTab)
        rig.window.settle()
        rig.land()
        rig.window.press(.return)
        rig.window.settle()
        expect(rig.isOpen)
        rig.press(.tab)
        rig.land()
        rig.window.settle()
        rig.land()
        let parts = rig.editor.shapeParts(of: trip.total).map(\.id)
        expect(!parts.contains(AnyHashable(FormulaPillStop(answer))), "the pill was held while its formula was written, and is no stop once the keys have gone on")
    },
    test("an answer with no formula has no pill stop") {
        let rig = try WritingRig(more: [answerParts()])
        defer { rig.close() }
        rig.editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
        let trip = rig.trip()
        rig.editor.selection = trip.flights
        for _ in 0..<4 {
            rig.window.press(.optionTab)
            rig.window.settle()
            rig.land()
            expect(!(focused(rig)?.base is FormulaPillStop), "a typed value says no formula")
        }
    },
])
