import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import FormulaWords
import Formulas
import LanguageModels
import TestKit
import Types

// A window closed with the field still open: whatever the field was waiting for comes back to an editor that has gone. One test for each
// thing it waits for, closing while that wait is on. The close is queued behind the tasks just started, which the main actor runs in order:
// each has run as far as its wait, and nothing it waits for has come back.

@MainActor
private final class Held {
    var rig: WritingRig?
    init(_ rig: WritingRig) { self.rig = rig }

    /// Opens the field, turning no run loop.
    func open(_ cell: FormulaCell, part: FormulaOpening.Part = .value, typed: String? = nil) {
        expect(rig?.editor.formulaLight?.open(FormulaOpening(cell, part: part, typed: typed, closed: { _ in })) == true, "the field opens")
    }

    /// Types in one go, turning no run loop.
    func type(_ words: String, replacingAll: Bool = false) {
        guard let field = rig?.field else { return expect(false, "a field has the keyboard") }
        if replacingAll { field.selectAll(nil) }
        field.insertText(words, replacementRange: field.selectedRange())
    }

    /// From here until the window goes, the engine works nothing out: whatever asks it anything waits.
    func stall() { rig?.editor.formulas?.cutsRuns = { 0 } }

    func pointNext() { expect(rig?.editor.inPlaceWriting?.pointNext() == true, "a value to point at") }
}

/// `write` sets a field up and asks for what it then waits for, turning no run loop after that; then the window goes, the card still open. The
/// editor goes, the field with it, and what was waited for comes back to nobody.
@MainActor
private func closes(_ write: () throws -> Held, while pending: @escaping @MainActor (InPlaceWriting) -> Bool = { $0.isWorking }, then release: () -> Void = {},
                    file: StaticString = #fileID, line: UInt = #line) throws {
    // In a pool of its own: what AppKit autoreleases of the window as it's set up would hold the editor to the end of the test.
    let held = try autoreleasepool { try write() }
    weak let editor = held.rig?.editor
    weak let field = held.rig?.editor.inPlaceWriting
    var isClosed = false
    Task { @MainActor in
        autoreleasepool {
            if let field { expect(pending(field), "still waited for", file: file, line: line) }
            held.rig?.editor.formulas?.cutsRuns = nil
            held.rig?.window.close()
            held.rig = nil
        }
        expect(editor != nil || field == nil, "nothing keeps the field past its editor", file: file, line: line)
        isClosed = true
    }
    spinRunLoop(until: { isClosed }, file: file, line: line)
    release()
    spinRunLoop(until: { editor == nil && field == nil }, timeout: 8, file: file, line: line)
    // Turns for whatever is still on its way back.
    let end = Date(timeIntervalSinceNow: 0.2)
    spinRunLoop(until: { Date() > end }, file: file, line: line)
}

/// The trip with a field open for Total's next value, `=` typed in it and its list made.
@MainActor
private func writingATotal(model: ScriptedLanguageModel = ScriptedLanguageModel(), more: [any CanvasPlugin] = []) throws -> Held {
    let held = Held(try WritingRig(more: more, model: model))
    let trip = held.rig!.trip()
    held.open(FormulaCell(trip.total, "", .new), typed: "=")
    held.rig?.land()
    return held
}

@MainActor let writingClosingTests = Suite("The window closed while the field waits", [
    test("for what the shape answers to") {
        try closes {
            let held = Held(try WritingRig())
            let trip = held.rig!.trip()
            held.stall()
            held.open(FormulaCell(trip.total, "", .new), typed: "=")
            return held
        }
    },
    test("for what the shapes of a type answer to") {
        try closes {
            let held = Held(try WritingRig())
            let sprints = held.rig!.sprints()
            held.stall()
            held.open(FormulaCell(sprints.sprint, "points", .formula), part: .formula)
            return held
        }
    },
    test("for the titles of the file") {
        try closes {
            let held = try writingATotal()
            held.type("{\"Fl")
            return held
        }
    },
    test("for what of the file is near a word") {
        try closes {
            let held = try writingATotal()
            held.type("{\"Fl")
            held.rig?.land()
            held.type("ihgts")
            return held
        }
    },
    test("for what the formula comes to, where that may be several values") {
        try closes {
            let held = Held(try WritingRig())
            let trip = held.rig!.trip()
            held.open(FormulaCell(trip.each, "cost"), part: .formula)
            held.rig?.land()
            held.stall()
            held.type("incoming.cost", replacingAll: true)
            return held
        }
    },
    test("for what the rows of the list come to") {
        try closes {
            let held = try writingATotal()
            held.stall()
            held.type("incoming.")
            return held
        }
    },
    test("for what a query in braces finds") {
        try closes {
            let held = try writingATotal()
            held.stall()
            held.type("sum({:edge-to(:scope)}.")
            return held
        }
    },
    test("for what a new line comes to") {
        try closes({
            let held = try writingATotal()
            held.stall()
            held.type("3 * 140")
            return held
        }, while: { $0.answer == "" })
    },
    test("for the model's formula") {
        let model = ScriptedLanguageModel(answers: ["sum(incoming.cost) / 4"])
        model.holdsAnswers = true
        try closes({
            let held = try writingATotal(model: model, more: [FormulaWordsPlugin(prompt: "WRITE A FORMULA")])
            held.type("a quarter of what points at it")
            held.rig?.land()
            held.rig?.press(.return)
            spinRunLoop(until: { model.waiting == 1 })
            return held
        }, while: { $0.isAsking }, then: { model.release() })
    },
    test("for the name of a value pointed at") {
        try closes {
            let held = try writingATotal()
            held.stall()
            held.pointNext()
            return held
        }
    },
    test("for the name of a value pointed at, with what the shape answers to still on its way") {
        try closes {
            let held = Held(try WritingRig())
            let trip = held.rig!.trip()
            held.stall()
            held.open(FormulaCell(trip.total, "", .new), typed: "=")
            held.pointNext()
            return held
        }
    },
    test("for the name of a value pointed at for a type's formula") {
        try closes {
            let held = Held(try WritingRig())
            let sprints = held.rig!.sprints()
            held.open(FormulaCell(sprints.sprint, "points", .formula), part: .formula)
            held.rig?.land()
            held.type("sum(", replacingAll: true)
            held.rig?.land()
            // Past the sprints' own values, to one of a task in them.
            for _ in 0..<6 {
                held.pointNext()
                held.rig?.land()
            }
            held.stall()
            held.pointNext()
            return held
        }
    },
])
