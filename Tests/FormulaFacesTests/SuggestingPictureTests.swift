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

// The list, the light and the pointing drawn as the app draws them, round the shape each is about, where `WRITING_PICTURES` says (the
// approved pictures are the ones to lay them beside), and in memory otherwise, so that the drawing is held to run.

@MainActor let suggestingPictureTests = Suite("Pictures of suggesting", [
    test("a note's total: the formulas in words with their answers, one lit with what it reads lit and the rest of the board stepped back") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.land()
        try rig.shoot("s-total-open", around: trip.total, margin: 150)
        rig.press(.down)
        rig.land()
        try rig.shoot("s-total-lit", around: trip.total, margin: 330)
        rig.press(.escape)
        rig.write("sum(inc")
        try rig.shoot("s-names", around: trip.total, margin: 150)
        rig.write("oming.cost)")
        try rig.shoot("s-reading", around: trip.total, margin: 330)
        rig.press(.escape)
        rig.press(.escape)
    },
    test("several where one goes, and one shape's value by its title") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("incoming.cost")
        try rig.shoot("s-several", around: trip.total, margin: 150)
        rig.press(.escape)
        rig.press(.escape)
        let other = try WritingRig()
        defer { other.close() }
        let board = other.trip()
        expect(other.open(FormulaCell(board.each, "", .new), typed: "="))
        other.write("fl")
        try other.shoot("s-title", around: board.each, margin: 150)
        other.press(.escape)
        other.press(.escape)
    },
    test("a type's new field: the shape it is tried on heads the list, and a name typed finds the ones called so") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "", .new)))
        rig.land()
        try rig.shoot("s-field-open", around: board.sprint, margin: 200)
        rig.write("left")
        try rig.shoot("s-field-named", around: board.sprint, margin: 200)
        rig.press(.escape)
        rig.press(.escape)
    },
    test("a type's formula emptied, a slip with what was meant, shapes where a number goes, braces") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.clear()
        try rig.shoot("s-faint", around: board.sprint, margin: 400)
        rig.write("sum(inside)")
        rig.press(.return)
        try rig.shoot("s-inside", around: board.sprint, margin: 250)
        rig.clear()
        rig.write("sum(inside.pionts) * 2")
        try rig.shoot("s-slip", around: board.sprint, margin: 250)
        rig.clear()
        rig.write("count({:is-a(\"")
        try rig.shoot("s-braces", around: board.sprint, margin: 250)
        rig.press(.escape)
        rig.press(.escape)
    },
    test("pointing: the value outlined with the name a click would write, and the words handed to the model") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("sum(")
        try rig.pointer(on: FormulaCell(trip.hotel, "cost"))
        try rig.shoot("s-pointing", around: trip.total, margin: 330)
        rig.press(.escape)
        rig.press(.escape)
        let model = ScriptedLanguageModel(answers: ["sum(incoming.cost) / 4"])
        model.holdsAnswers = true
        let asking = try WritingRig(more: [FormulaWordsPlugin(prompt: "WRITE A FORMULA")], model: model)
        defer { asking.close() }
        let other = asking.trip()
        expect(asking.open(FormulaCell(other.total, "", .new), typed: "="))
        asking.write("a quarter of what points at it")
        try asking.shoot("s-words", around: other.total, margin: 150)
        asking.press(.return)
        asking.land()
        try asking.shoot("s-asking", around: other.total, margin: 150)
        model.release()
        asking.press(.escape)
        asking.press(.escape)
    },
])
