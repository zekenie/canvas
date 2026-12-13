import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Colors
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Selection
import TestKit
import Titles
import Types

// A color written as a formula where a person writes one, in the shipped app: on a shape's line for its next value, on a type's, over the dot
// that says which formula gave a shape its color, and from `Formula…` where a color is picked.

extension Story {
    /// The color a shape is drawn in, by name.
    fileprivate func color(_ title: String) throws -> String {
        let record = try require(editor.document[try id(title)])
        return try require(editor.colors).color(of: record)?.text ?? "none"
    }

    fileprivate func colors(_ titles: String...) throws -> [String] { try titles.map(color) }

    /// What the field holds.
    fileprivate func written() throws -> String { try field().text.string }
}

@MainActor let colorWritingTests = Suite("A color written as a formula, shipped", [
    test("on a note's line, color = and a formula turn it that color in one step, and the color it was given by hand gives way until ⌘Z; color with no = is a value like any other") {
        let s = try Story.trip()
        defer { s.close() }
        s.editor.setColor(.named("purple"), of: [try s.id("Flights")])
        s.begin()
        try s.clickAdd("Flights")
        s.type("cost 1480")
        s.press(.return)
        s.type("color = if(cost > 1000, 'red')")
        spinRunLoop(until: { s.editor.inPlaceWriting?.answer == "red" })
        expectEqual(s.editor.inPlaceWriting?.answer, "red", "what it comes to is said at its right")
        s.press(.return, .escape)
        expectEqual(try s.color("Flights"), "red")
        expectEqual(try s.says("Flights"), ["cost 1480"], "a color is no row of its own")
        s.steps(back: 1)
        expectEqual(try s.color("Flights"), "purple", "the formula was one step, and the color given by hand is back")
        try s.clickAdd("Hotel")
        s.type("color: blue")
        s.press(.return, .escape)
        expectEqual(try s.says("Hotel"), ["color blue"], "what the hotel's color is, and no color of the note")
        expect(try s.color("Hotel") != "blue")
    },
    test("on a type's line, color = and a formula color its shapes, in a row under the fields; a second one is refused by name") {
        let s = try Story.sprints()
        defer { s.close() }
        let plain = try s.color("CSV export"), task = try s.id("Task")
        try s.clickAdd("Task")
        s.type("color = if(points > 4 and not done, 'red')")
        s.press(.return)
        expectEqual(try s.colors("Fix login", "CSV export", "Search", "Crash on save"), ["red", plain, "red", plain])
        s.type("color =")
        expectEqual(s.editor.inPlaceWriting?.listed, ["It has a color already."])
        s.out()
        expectEqual(s.editor.fieldDefiner?.fields(of: task).map(\.key), ["points", "done"], "no field is added")
        expect(s.editor.formulaPlace(for: FormulaCell(task, "$color", .formula)) != nil, "the type says it in a row")
        try s.click("Task", "$color", .formula)
        expectEqual(try s.written(), "if(points > 4 and not done, 'red')")
        try s.selectAll()
        s.type("if(done, 'green')")
        expectEqual(try s.colors("Fix login", "Invites"), [plain, "green"], "its shapes follow as it is typed")
        s.press(.return)
        s.steps(back: 1)
        expectEqual(try s.colors("Fix login", "Invites"), ["red", plain])
    },
    test("the dot of a color is rested on wherever it stands, the middle of its note's top edge too, where an arrow is drawn from: no port is over it") {
        let s = try Story.sprints()
        defer { s.close() }
        let task = try s.id("Task"), login = try s.id("Fix login")
        s.editor.fieldDefiner?.setFormula(KeptFormula(FormulaText("if(points > 4, 'red')")), ofField: "$color", in: task)
        s.begin()
        let place = try require(s.editor.formulaPlace(of: FormulaCell(login, "$color"))), note = try require(s.editor.shapeContext.frame(of: login))
        expect(place.insetBy(dx: -8, dy: -20).contains(CGPoint(x: note.midX, y: note.minY)), "it is over the middle of the edge: \(place) over \(note)")
        try s.rest("Fix login", "$color")
        expectEqual(s.editor.formulaLight?.marks[FormulaCell(login, "points")]?.part, .read, "what the formula read is lit")
        expectEqual(s.editor.hoveredButton, nil)
    },
    test("a press on the dot of a color opens the formula that gave it, and the field stays where the dot was as the color goes; the same with keys alone") {
        let s = try Story.sprints()
        defer { s.close() }
        let plain = try s.color("CSV export"), task = try s.id("Task")
        s.editor.fieldDefiner?.setFormula(KeptFormula(FormulaText("if(points > 4, 'red')")), ofField: "$color", in: task)
        s.begin()
        try s.click("Search", "$color")
        expectEqual(try s.written(), "if(points > 4, 'red')", "the type's, which every task has")
        let box = try s.field().box
        try s.selectAll()
        s.type("if(points > 80, 'red')")
        expectEqual(try s.colors("Search", "Fix login"), [plain, plain])
        let now = try s.field().box
        expect(abs(now.minX - box.minX) < 2 && abs(now.minY - box.minY) < 2, "the field stays where the dot was: \(box) and \(now)")
        s.press(.escape)
        s.steps(back: 1)
        expectEqual(try s.color("Search"), "red")
        // By keys: to the note, to its dot, and Return.
        s.window.makeFirstResponder(s.canvas)
        try s.walk(to: "Search")
        s.walk(to: FormulaCell(try s.id("Search"), "$color"))
        s.press(.return)
        expectEqual(try s.written(), "if(points > 4, 'red')")
        s.out()
    },
    test("Formula… opens the line with color = on it; with one there already, on a shape or a type, it opens that") {
        let s = try Story.sprints()
        defer { s.close() }
        let login = try s.id("Fix login"), task = try s.id("Task")
        expect(s.editor.writeColorFormula(of: login))
        s.settle()
        s.type("if(done, 'green', 'teal')")
        s.press(.return, .escape)
        expectEqual(try s.color("Fix login"), "teal")
        expect(s.editor.writeColorFormula(of: login))
        s.settle()
        expectEqual(try s.written(), "if(done, 'green', 'teal')", "its own, to be changed")
        s.out()
        expect(s.editor.writeColorFormula(of: task))
        s.settle()
        s.type("'indigo'")
        s.press(.return, .escape)
        expectEqual(try s.colors("Search", "Fix login"), ["indigo", "teal"], "a shape's own goes before its type's")
        expect(s.editor.writeColorFormula(of: task))
        s.settle()
        expectEqual(try s.written(), "'indigo'")
        s.out()
    },
])
