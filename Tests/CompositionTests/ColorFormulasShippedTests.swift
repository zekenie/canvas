import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Colors
import FormulaFaces
import Foundation
import Formulas
import ShippedTesting
import TestKit
import Titles
import Selection
import Types

// A color that is a formula, through `canvas` as shipped: a type's, a shape's own, and what a query finds.

private func rows(_ result: JSON) -> [JSON] { (result["changes"] ?? result["rows"])?.arrayValue ?? [] }
private func titles(_ result: JSON) -> [String] { rows(result).compactMap { $0["title"]?.stringValue }.sorted() }
private func messages(_ result: JSON) -> [String] { (result["warnings"]?.arrayValue ?? []).compactMap { $0["message"]?.stringValue } }

private let sprint = #"""
sticky-note "Task" schema: "{\"type\": \"object\", \"properties\": {\"due\": {\"type\": \"string\", \"format\": \"date\"}, \"done\": {\"type\": \"boolean\"}}}" color: blue formulas: {"$color": "if(due < today and not done, 'red')"}
sticky-note "Fix login" below "Task" is: "Task" fieldValues: {"due": "2026-12-09", "done": false}
sticky-note "CSV export" right of "Fix login" is: "Task" fieldValues: {"due": "2026-12-18", "done": false}
sticky-note "Invites" below "Fix login" is: "Task" fieldValues: {"due": "2026-12-08", "done": true}
sticky-note "Total" right of "Invites" formulas: {"$color": "'green'"}
"""#

@MainActor private func color(_ desk: CustomerDesk, _ title: String) throws -> ShapeColor? {
    let record = try require(desk.editor.document.shapes.first { $0[TitleProperty.self] == title })
    return try require(desk.editor.colors).color(of: record)
}

private extension CustomerDesk {
    /// Waits for what formulas come to.
    func settle() { _ = spinRunLoop(until: { self.editor.formulas?.isBusy != true }, timeout: 10) }
}

private extension FormulaTable {
    /// The text the keyboard is in.
    var fieldText: NSTextView? { window.firstResponder as? NSTextView }
}

@MainActor let colorFormulasShippedTests = Suite("Color formulas through canvas, shipped", [
    test("a type's color formula and a shape's own are drawn, color the shapes, are found by [color], and drawn again are unchanged") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let drawn = try desk.draw(sprint)
        expectEqual(messages(drawn), [])
        expectEqual(try color(desk, "Fix login"), .named("red"))
        expectEqual(try color(desk, "CSV export"), .named("blue"), "the type's color, where the formula gives none")
        expectEqual(try color(desk, "Invites"), .named("blue"))
        expectEqual(try color(desk, "Total"), .named("green"))
        expectEqual(titles(try desk.query(#"[color="red"]"#)), ["Fix login"], "a query finds what is seen")
        expectEqual(titles(try desk.query(#"[color="green"]"#)), ["Total"])
        expectEqual(titles(try desk.query(#"[color="blue"]"#)), ["Task"], "what a type gives every shape is held by none")
        let again = try desk.draw(sprint)
        expectEqual(Set(rows(again).compactMap { $0["did"]?.stringValue }), ["unchanged"])
    },
    test("a color set by hand beside a formula wins over it, and a formula drawn on a shape that holds a color takes its place") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(sprint)
        let typed = try desk.draw(#"sticky-note "Fix login" color: orange"#)
        expect(messages(typed).contains { $0.contains("a formula gives its color") }, messages(typed).joined())
        expectEqual(try color(desk, "Fix login"), .named("orange"))
        _ = try desk.draw(#"sticky-note "Fix login" formulas: {"$color": "'purple'"}"#)
        expectEqual(try color(desk, "Fix login"), .named("purple"), "a color set by hand gives way to the formula")
        _ = try desk.draw(#"sticky-note "Fix login" formulas: {"$color": null}"#)
        expectEqual(try color(desk, "Fix login"), .named("red"), "the type's formula is back")
    },
    test("`Formula…` opens the field on the shape's line with `color = ` typed, and Return keeps what is written as the shape's own formula, in one step that takes a color set by hand away") {
        let t = try FormulaTable { $0.addSprintBoard() }
        defer { t.window.close() }
        let fix = try require(t.names["Fix login"]), search = try require(t.names["Search"])
        t.editor.setColor(.named("green"), of: [search])
        t.editor.selection = search
        t.wait(200)
        expect(t.editor.canWriteColorFormula(of: search), "a formula may give it")
        expect(t.editor.writeColorFormula(of: search), "the field opens")
        t.wait(200)
        expectEqual(t.editor.inPlaceWriting?.cell, FormulaCell(search, "", .new))
        t.window.type("if(points > 4, 'purple')")
        t.wait(300)
        t.window.press(Chord(.return))
        t.wait(500)
        let record = try require(t.editor.shape(inFile: search))
        expectEqual(record[FormulasProperty.self]?["$color"]?.formula?.text, "if(points > 4, 'purple')")
        expectEqual(record.ownColor, nil, "a color set by hand gives way to the formula")
        expectEqual(try require(t.editor.colors).color(of: record), .named("purple"))
        t.editor.undo()
        t.wait(300)
        expectEqual(t.editor.shape(inFile: search)?.ownColor, .named("green"), "one step takes it back, color and all")
        _ = fix
    },
    test("`color = ` on a type's line for the next field is the formula that colors every shape of it, not a field") {
        let t = try FormulaTable { $0.addSprintBoard() }
        defer { t.window.close() }
        let bug = try require(t.names["Bug"]), crash = try require(t.names["Crash on save"])
        t.editor.selection = bug
        t.wait(200)
        expect(t.editor.writeColorFormula(of: bug), "the field opens")
        t.wait(200)
        t.window.type("if(severity > 2, 'teal')")
        t.wait(300)
        t.window.press(Chord(.return))
        t.wait(500)
        let schema = try require(t.editor.shape(inFile: bug)?[TypeSchemaProperty.self]?.text)
        expect(schema.contains(#""$color": {"x-canvas-formula": "if(severity > 2, 'teal')"}"#) || schema.contains("if(severity > 2, 'teal')"), schema)
        expect(!schema.contains(#""color""#), "no field was added")
        expectEqual(try require(t.editor.colors).color(of: try require(t.editor.shape(inFile: crash))), .named("teal"))
    },
    test("a $ name that is no property is refused as a value is, saying which are") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let refused = try desk.refused(#"sticky-note "A" formulas: {"$nothing": "1"}"#)
        expect(refused.compactText.contains("$color"), refused.compactText)
    },
    test("`color = ` goes on with the formula there is, of the shape's own or the type's; Return on an emptied line takes it away") {
        let t = try FormulaTable { $0.addSprintBoard() }
        defer { t.window.close() }
        let search = try require(t.names["Search"]), bug = try require(t.names["Bug"])
        @MainActor func write(_ id: ShapeID, _ text: String?) throws {
            t.editor.selection = id
            t.wait(200)
            expect(t.editor.writeColorFormula(of: id), "the field opens")
            t.wait(200)
            if let text { t.window.type(text) } else { t.fieldText?.selectAll(nil); t.window.press(Chord(.delete)) }
            t.wait(300)
            t.window.press(Chord(.return))
            t.wait(400)
        }
        try write(search, "if(points > 4, 'purple')")
        t.editor.selection = search
        expect(t.editor.writeColorFormula(of: search))
        t.wait(200)
        expectEqual(t.fieldText?.string, "if(points > 4, 'purple')", "what there is, to go on with")
        t.window.press(Chord(.return))
        t.wait(300)
        expectEqual(t.editor.shape(inFile: search)?[FormulasProperty.self]?["$color"]?.formula?.text, "if(points > 4, 'purple')", "left as it was")
        try write(search, nil)
        expectEqual(t.editor.shape(inFile: search)?[FormulasProperty.self]?["$color"]?.formula?.text, nil, "taken away")
        try write(bug, "'teal'")
        expect(try require(t.editor.shape(inFile: bug)?[TypeSchemaProperty.self]?.text).contains("'teal'"))
        try write(bug, nil)
        expect(!(try require(t.editor.shape(inFile: bug)?[TypeSchemaProperty.self]?.text).contains("$color")), "the type's is taken away too")
    },
    test("a formula for the color that doesn't read is kept beside the one before it, and a color set by hand stays") {
        let t = try FormulaTable { $0.addSprintBoard() }
        defer { t.window.close() }
        let search = try require(t.names["Search"])
        t.editor.setColor(.named("green"), of: [search])
        t.editor.selection = search
        t.wait(200)
        expect(t.editor.writeColorFormula(of: search))
        t.wait(200)
        t.window.type("if(points >")
        t.wait(300)
        t.editor.closeCard(.pressedElsewhere)
        t.wait(300)
        let record = try require(t.editor.shape(inFile: search))
        expectEqual(record[FormulasProperty.self]?["$color"]?.draft, "if(points >")
        expectEqual(record.ownColor, .named("green"), "half a formula takes the place of nothing")
        expectEqual(record[FormulasProperty.self]?[""], nil, "it is no value without a name")
    },
    test("a formula is offered where it can be written: not on a relationship type, whose pill has no line for another value") {
        let t = try FormulaTable { $0.addSprintBoard() }
        defer { t.window.close() }
        let bug = try require(t.names["Bug"])
        t.editor.selection = bug
        t.wait(200)
        expect(t.editor.canWriteColorFormula(of: bug))
        t.editor.makeRelationshipType(bug)
        t.wait(200)
        expect(!t.editor.canWriteColorFormula(of: bug), "nothing would open")
        expect(!t.editor.writeColorFormula(of: bug))
        let locked = try require(t.names["Search"])
        expect(t.editor.canWriteColorFormula(of: locked))
    },
    test("a type's row says how many of its shapes hold a color over its formula, the list says each, and Use Formula puts the answer back; `:typed-over` finds the same") {
        let t = try FormulaTable { $0.addSprintBoard() }
        defer { t.window.close() }
        let task = try require(t.names["Task"]), search = try require(t.names["Search"]), fix = try require(t.names["Fix login"])
        expect(try require(t.editor.fieldDefiner).setFormula(KeptFormula(FormulaText("'teal'")), ofField: "$color", in: task))
        t.editor.setColor(.named("green"), of: [search])
        expect(try require(t.editor.fieldWriter).setFormula(FormulaText("'pink'"), of: fix, "$color"))
        t.wait(400)
        let cell = FormulaCell(task, "$color", .overs)
        expect(t.editor.formulaPlace(of: cell) != nil, "the row says it: 2 typed over")
        expect(try require(t.editor.formulaLight).open(FormulaOpening(cell)), "its list opens")
        t.wait(200)
        expectEqual(t.editor.inPlaceWriting?.listed, ["Use the formula for all 2", "Fix login | = pink → teal", "Search | green → teal"])
        expect(try require(t.editor.fieldWriter).useFormula(ofTypeFor: "$color", on: [search, fix]))
        t.wait(400)
        expect(t.editor.formulaPlace(of: cell) == nil)
        expectEqual(try require(t.editor.colors).color(of: try require(t.editor.shape(inFile: search))), .named("teal"))
        expectEqual(t.editor.shape(inFile: search)?.ownColor, nil)
    },
    test("the panel says under the color the formula it is worked out by: the shape's own, else its type's, and on the type its own") {
        let t = try FormulaTable { $0.addSprintBoard() }
        defer { t.window.close() }
        let task = try require(t.names["Task"]), search = try require(t.names["Search"]), crash = try require(t.names["Crash on save"])
        @MainActor func said(_ id: ShapeID) throws -> String? { ColorRowModel(record: try require(t.editor.shape(inFile: id)), book: try require(t.editor.colors)).formula }
        expectEqual(try said(search), nil)
        expect(try require(t.editor.fieldDefiner).setFormula(KeptFormula(FormulaText("if(points > 4, 'teal')")), ofField: "$color", in: task))
        t.wait(400)
        expectEqual(try said(search), "if(points > 4, 'teal')")
        expectEqual(try said(task), "if(points > 4, 'teal')")
        expectEqual(try said(crash), nil, "another type's")
        expect(try require(t.editor.fieldWriter).setFormula(FormulaText("'pink'"), of: search, "$color"))
        t.wait(400)
        expectEqual(try said(search), "'pink'")
    },
    test("a color drawn over a formula is warned of where the statement says the color, not where it says something else") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(sprint)
        expect(messages(try desk.draw(#"sticky-note "Fix login" color: orange"#)).contains { $0.contains("a formula gives its color") })
        expectEqual(messages(try desk.draw(#"sticky-note "Fix login" fieldValues: {"due": "2026-12-10"}"#)), [])
        expectEqual(titles(try desk.query(#":typed-over("color")"#)), ["Fix login"])
        expectEqual(titles(try desk.query(":typed-over")), ["Fix login"])
        expectEqual(titles(try desk.query(#":typed-over("due")"#)), [])
    },
    test("what a formula gives is drawn, queried and read by another formula as one color, in whatever case it is written, and a hex value as it is stored") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        expectEqual(messages(try desk.draw(#"""
        sticky-note "A" formulas: {"$color": "'Red'", "tone": "if(color = 'red', 'same', color)"}
        sticky-note "B" right of "A" formulas: {"$color": "'#f00'", "tone": "color"}
        sticky-note "C" right of "B" color: red formulas: {"tone": "if(color = 'red', 'same', color)"}
        """#)), [])
        expectEqual(try color(desk, "A"), .named("red"))
        expectEqual(titles(try desk.query(#"[color="red"]"#)), ["A", "C"])
        expectEqual(titles(try desk.query(##"[color="#FF0000"]"##)), ["B"])
        expectEqual(titles(try desk.query("[color]")), ["A", "B", "C"])
        expectEqual(titles(try desk.query(#"[fieldValues.tone="same"]"#)), ["A", "C"])
    },
    test("every kind that holds a color is colored by its type's formula, then its type's color, then its kind's, and its own before them; what is drawn, queried, read and dotted agree") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let schema = #"{\"type\": \"object\", \"properties\": {\"hot\": {\"type\": \"boolean\"}}}"#
        let formula = #"formulas: {"$color": "if(hot, 'red')"}"#
        let drawn = try desk.draw(#"""
        sticky-note "Thing" schema: "\#(schema)" color: blue \#(formula)
        sticky-note "Link" right of "Thing" relationship: true schema: "\#(schema)" color: blue \#(formula)
        sticky-note "note hot" below "Thing" is: "Thing" fieldValues: {"hot": true}
        sticky-note "note cold" right of "note hot" gap: 260 is: "Thing"
        frame "frame hot" below "note hot" is: "Thing" fieldValues: {"hot": true}
        frame "frame cold" right of "frame hot" is: "Thing"
        subboard "board hot" below "frame hot" is: "Thing" fieldValues: {"hot": true}
        subboard "board cold" right of "board hot" is: "Thing"
        sticky-note "note own" below "board hot" is: "Thing" fieldValues: {"hot": true} color: green
        reference right of "note own" query: "[title=\"note hot\"]"
        edge "note hot" -> "note cold" is: "Link" fieldValues: {"hot": true}
        edge "note cold" -> "note own" is: "Link"
        """#)
        expectEqual(messages(drawn).filter { !$0.contains("outside the view") }, ["\"note own\": a formula gives its color, and this color stands in the answer's place"])
        desk.settle()
        let editor = desk.editor, book = try require(editor.colors)
        @MainActor func shape(_ title: String) throws -> AnyShapeRecord { try require(editor.document.shapes.first { $0[TitleProperty.self] == title }, title) }
        @MainActor func dots(_ record: AnyShapeRecord) -> [String] { editor.shapeParts(of: record.id).map(\.title).filter { $0.contains("by its formula") } }
        for kind in ["note", "frame", "board"] {
            let hot = try shape("\(kind) hot"), cold = try shape("\(kind) cold")
            expectEqual(book.color(of: hot), .named("red"), kind)
            expectEqual(dots(hot), ["Thing, red by its formula", "red by its formula"], kind)
            expectEqual(book.color(of: cold), .named("blue"), kind)
            expectEqual(dots(cold), [], kind)
        }
        expectEqual(book.color(of: try shape("note own")), .named("green"))
        expectEqual(dots(try shape("note own")), [])
        let arrows = editor.document.shapes.filter { $0.kind.rawValue == "arrow" }
        expectEqual(arrows.map { book.color(of: $0) }, [.named("red"), .named("blue")])
        expectEqual(arrows.map(dots), [["Link, red by its formula", "red by its formula"], []])
        expect(editor.shapeParts(of: arrows[0].id).map(\.title).contains("hot, yes"), "and the value after it")
        // Found by a query, read by a formula and said in a row, as they are drawn.
        expectEqual(titles(try desk.query(#"[color="red"]:not(arrow)"#)), ["board hot", "frame hot", "note hot"])
        expectEqual(rows(try desk.query(#"arrow[color="red"]"#)).count, 1)
        expectEqual(titles(try desk.query(#"[color="blue"]"#)), ["Link", "Thing"], "a type's own color is the type's")
        for row in rows(try desk.query(#"[color="red"]"#)) { expectEqual(row["computed"], ["$color": "red"]) }
        let counted = try desk.draw(#"sticky-note "Count" formulas: {"n": "count({:is-a('Thing')}[color = 'red'])"}"#)
        expectEqual(rows(counted).first?["computed"], ["n": 3])
    },
    test("a draw's rows say what a color's formula came to, and what is wrong with it") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let drawn = try desk.draw(sprint)
        func row(_ result: JSON, _ title: String) -> JSON? { rows(result).first { $0["title"]?.stringValue == title } }
        expectEqual(row(drawn, "Fix login")?["computed"], ["$color": "red"])
        expectEqual(row(drawn, "CSV export")?["computed"], nil, "nothing")
        expectEqual(row(drawn, "Task")?["computed"], ["$color": ["shapes": 3, "blank": 2, "first": [["title": "Fix login", "answer": "red"]]]])
        let wrong = try desk.draw(#"sticky-note "Fix login" formulas: {"$color": "due & ''"}"#)
        expect(row(wrong, "Fix login")?.compactText.contains("is no color here") == true, wrong.compactText)
    },
    test("`title = ` on a type's line titles its notes by a formula over typed fields, shown on a row of its own that goes on with it; what it can't read is said as it is typed") {
        let t = try FormulaTable { $0.addSprintBoard() }
        defer { t.window.close() }
        let bug = try require(t.names["Bug"]), crash = try require(t.names["Crash on save"])
        @MainActor func write(_ text: String, keeping chord: Chord = Chord(.return)) {
            t.editor.selection = bug
            t.wait(200)
            let cell = FormulaCell(bug, "", .new)
            expect(t.editor.formulaLight?.open(FormulaOpening(cell)) == true, "the line for the next field opens")
            t.wait(200)
            t.window.type(text)
            t.wait(300)
            t.window.press(chord)
            t.wait(400)
        }
        @MainActor func schema() throws -> String { try require(t.editor.shape(inFile: bug)?[TypeSchemaProperty.self]?.text) }
        let before = try require(t.editor.frame(inFile: bug)).height
        write("title = points")
        expect(!(try schema()).contains("$title"), "a worked-out field titles nothing")
        expect(t.editor.inPlaceWriting?.cell != nil, "and the field stays")
        t.editor.closeCard(.pressedElsewhere)
        t.wait(200)
        expect(try schema().contains("x-canvas-draft"), "left, it is kept as it is")
        expect(try require(t.editor.fieldDefiner).setFormula(KeptFormula(), ofField: "$title", in: bug))
        write("title = 'Severity ' & severity")
        expect(try schema().contains("\"$title\": {\"x-canvas-formula\": \"'Severity ' & severity\"}"))
        expect(!(try schema()).contains("\"title\""), "no field was added")
        expect(t.editor.formulaPlace(of: FormulaCell(bug, "$title", .formula)) != nil, "its row says it")
        expectEqual(try require(t.editor.frame(inFile: bug)).height > before, true, "and the note has the room")
        // The title follows the field it reads, once it says what the fields say.
        t.editor.transact("Untitled") { $0.update(crash) { $0[TitleProperty.self] = nil } }
        expect(try require(t.editor.fieldWriter).set(4, at: FieldPath(field: "severity"), of: crash))
        expectEqual(t.editor.shape(inFile: crash)?[TitleProperty.self], "Severity 4")
        // A field given another name is said by it, and is the one it was.
        expect(try require(t.editor.fieldDefiner).renameField("severity", to: "how bad", in: bug))
        t.wait(200)
        expect(t.editor.formulaLight?.open(FormulaOpening(FormulaCell(bug, "$title", .formula))) == true)
        t.wait(200)
        expectEqual(t.fieldText?.string, "'Severity ' & how bad")
        // One written with the words of now follows the next name too.
        t.fieldText?.selectAll(nil)
        t.window.type("'Level ' & how bad")
        t.wait(300)
        t.window.press(.return)
        t.wait(400)
        expect(try require(t.editor.fieldDefiner).renameField("severity", to: "grade", in: bug))
        t.wait(200)
        expect(t.editor.formulaLight?.open(FormulaOpening(FormulaCell(bug, "$title", .formula))) == true)
        t.wait(200)
        expectEqual(t.fieldText?.string, "'Level ' & grade")
        t.editor.closeCard(.pressedElsewhere)
        t.wait(200)
        t.editor.transact("Untitled") { $0.update(crash) { $0[TitleProperty.self] = nil } }
        expect(try require(t.editor.fieldWriter).set(2, at: FieldPath(field: "severity"), of: crash))
        expectEqual(t.editor.shape(inFile: crash)?[TitleProperty.self], "Level 2")
        expect(try require(t.editor.fieldDefiner).setFormula(KeptFormula(FormulaText("severity")), ofField: "$title", in: bug))
        t.wait(200)
        expect(t.editor.formulaPlace(of: FormulaCell(bug, "$title", .formula)) == nil, "a field's name alone needs no row: the field has one")
    },
    test("by keys alone: ⌥Tab comes to the dot and lights what its formula read, Return opens the formula, Escape is back on the dot, and Escape again leaves it") {
        let t = try FormulaTable { $0.addSprintBoard() }
        defer { t.window.close() }
        let task = try require(t.names["Task"]), search = try require(t.names["Search"])
        expect(try require(t.editor.fieldDefiner).setFormula(KeptFormula(FormulaText("if(points > 4, 'red')")), ofField: "$color", in: task))
        t.wait(400)
        t.editor.selection = search
        t.wait(0)
        t.window.makeFirstResponder(t.canvas)
        let driver = KeyDriver(t.window), dot = FormulaCell(search, "$color")
        for _ in 0 ..< 24 where t.editor.focusedPart?.id != AnyHashable(dot) { driver.send(.optionTab) }
        expectEqual(t.editor.focusedPart?.id, AnyHashable(dot))
        t.wait(300)
        expect(t.editor.formulaMark(of: FormulaCell(search, "points")) != nil, "what it read is lit")
        driver.send(.return)
        t.wait(300)
        expectEqual(t.editor.inPlaceWriting?.cell, dot)
        expectEqual(t.fieldText?.string, "if(points > 4, 'red')", "the formula, over the dot")
        t.window.press(Chord(.escape))
        t.wait(300)
        expectEqual(t.editor.inPlaceWriting?.cell, nil)
        expectEqual(t.editor.selection, search)
        expectEqual(t.editor.focusedPart?.id, AnyHashable(dot), "back where it was opened from")
        driver.send(.escape)
        expect(t.editor.focusedPart == nil)
        expectEqual(t.editor.selection, search)
    },
])
