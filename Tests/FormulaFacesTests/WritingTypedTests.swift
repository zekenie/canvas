import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Geometry
import TestKit
import TextEditing
import Types

// What a person types in it: numbers and days in every form, names of every kind, a formula with characters of more than one unit, and what is
// pasted.

@MainActor private func pasted(_ text: String, in rig: WritingRig) {
    guard let field = rig.field else { return expect(false, "nothing has the keyboard") }
    field.insertText(text, replacementRange: field.selectedRange())
    rig.window.settle()
}

@MainActor let writingTypedTests = Suite("What is typed in the field", [
    test("a number in every form is the number; what is not one as it is written stays words") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Plan", values: ["cost": 1])
        let forms: [(String, JSONValue)] = [("1480", 1480), ("1,480", 1480), ("$1,480", 1480), ("€1,480.50", 1480.5), ("8%", 0.08), ("-3", -3), ("0.5", 0.5),
                                            // As a field of the panel reads them (`FieldText`).
                                            (".5", ".5"), ("1e3", "1e3"), ("1,5", "1,5"), ("12 nights", "12 nights")]
        for (typed, value) in forms {
            expect(rig.open(FormulaCell(shape, "cost")))
            rig.type(typed)
            rig.press(.return)
            expectEqual(try rig.typed(shape)["cost"], value, typed)
        }
    },
    test("a day in every form is the day, and a number after = is the number, with the formula there was still under it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        for typed in ["Nov 3, 2026", "November 3, 2026", "3 Nov 2026", "2026-11-03"] {
            expect(rig.open(FormulaCell(trip.flights, "cost")))
            rig.type(typed)
            rig.press(.return)
            expectEqual(try rig.typed(trip.flights)["cost"], "2026-11-03", typed)
        }
        expect(rig.open(FormulaCell(trip.total, "cost"), typed: "="))
        rig.type("-3.5")
        rig.press(.return)
        expectEqual(try rig.typed(trip.total)["cost"], .number(-3.5))
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)")
    },
    test("names with spaces, an emoji, another script, quotes and 300 characters are names; a word of formulas and one with no letter are said why not") {
        for (name, key) in [("Cost per night", "costPerNight"), ("prix 🏨", "prix"), ("費用", "費用"), ("Dana’s share", "danasShare"), (String(repeating: "long ", count: 60), nil),
                            ("color", "color")] as [(String, String?)] {
            let rig = try WritingRig()
            defer { rig.close() }
            let shape = rig.slab("Plan")
            expect(rig.open(FormulaCell(shape, "", .new)))
            pasted(name, in: rig)
            rig.press(.return)
            rig.type("5")
            rig.press(.return)
            let held = try rig.typed(shape)
            expectEqual(held.count, 1, name)
            if let key { expectEqual(held.keys.first, SchemaFields.key(forName: name), "\(name) is \(key)") }
            expectEqual(held.values.first, .number(5), name)
            expect(rig.rows.isEmpty, name)
            // And the name can be read back in a formula.
            let words = FieldName.words(ofKey: try require(held.keys.first))
            expect(rig.open(FormulaCell(shape, "", .new), typed: "="))
            pasted(words + " * 2", in: rig)
            expectEqual(rig.editor.inPlaceWriting?.answer, "10", words)
        }
        for (name, why) in [("today", "“today” is a word formulas use."), ("🏨", "A name needs a letter or a digit."), ("title", "“title” is a word formulas use.")] {
            let rig = try WritingRig()
            defer { rig.close() }
            let shape = rig.slab("Plan")
            expect(rig.open(FormulaCell(shape, "", .new)))
            pasted(name, in: rig)
            expectEqual(rig.rows, [why])
            expect(rig.editor.announcements.contains(why), "and told")
        }
    },
    test("a slip after characters of more than one unit is marked where it is, and its hint goes in its place") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Plan", of: [rig.type("Trip", [("cost", WritingRig.number, nil)])], values: ["cost": 5])
        rig.settle()
        expect(rig.open(FormulaCell(shape, "", .new), typed: "="))
        pasted("\"🏨👨‍👩‍👧é\" & cosst & \"!\"", in: rig)
        let field = try require(rig.field), word = (field.string as NSString).range(of: "cosst")
        rig.settle()
        expectEqual(field.textStorage?.attribute(.foregroundColor, at: word.location, effectiveRange: nil) as? NSColor,
                    field.textStorage?.attribute(.foregroundColor, at: word.location + 4, effectiveRange: nil) as? NSColor)
        rig.press(.return)
        expectEqual(rig.rows.count, 1)
        expect(rig.rows[0].hasSuffix("cost"), rig.rows[0])
        rig.press(.down)
        rig.press(.return)
        expectEqual(rig.text, "\"🏨👨‍👩‍👧é\" & cost & \"!\"")
        expect(rig.isOpen, "mending is no Return")
        expectEqual(rig.rows, [])
        expectEqual(rig.texts[0], "", "it reads cost, which the shape has: no name is offered that it can't have")
    },
    test("a slip is said as soon as the caret is past it with more after it, and not while its word is written") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Plan", values: ["cost": 5])
        expect(rig.open(FormulaCell(shape, "", .new), typed: "="))
        rig.type("cosst")
        expectEqual(rig.rows, ["cost | 5"], "the name it is near is offered, and nothing is said to be wrong")
        rig.type(" ")
        expectEqual(rig.rows, ["cost | 5"], "nothing stands after it yet")
        rig.type("* 2")
        expectEqual(rig.rows.count, 1)
        rig.field?.setSelectedRange(NSRange(location: 2, length: 0))
        rig.window.settle()
        expect(!rig.rows.contains { $0.hasPrefix("Nothing is called") }, "the caret is back in it: the slip is not said, the names that begin the word are")
    },
    test("a formula pasted with its = is the formula, its line breaks spaces; in a field of text it is words") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost")))
        pasted("= 3\n* 2", in: rig)
        expectEqual(rig.text, "3 * 2")
        rig.press(.return)
        expectEqual(try rig.formula(trip.flights, "cost"), "3 * 2")
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.field?.selectAll(nil)
        pasted("=min(incoming.cost)", in: rig)
        expectEqual(rig.text, "min(incoming.cost)", "one = is enough")
        let kinds = rig.type("Order", [("note", WritingRig.text, nil)]), order = rig.slab("#1", of: [kinds], values: ["note": "a"])
        expect(rig.open(FormulaCell(order, "note")))
        rig.type("sum(this)")
        rig.press(.return)
        expectEqual(try rig.typed(order)["note"], "sum(this)")
    },
    test("a field of a kind reads as its kind: text as it is typed, a number in text too") {
        let rig = try WritingRig()
        defer { rig.close() }
        let kinds = rig.type("Order", [("code", WritingRig.text, nil), ("size", WritingRig.number, nil), ("status", "{\"enum\": [\"new\", \"paid\"]}", nil), ("paid", WritingRig.yesNo, nil)])
        let order = rig.slab("#1", of: [kinds], values: ["code": "a", "size": 1, "status": "new", "paid": true])
        expect(rig.open(FormulaCell(order, "code")))
        rig.type("007")
        rig.press(.return)
        expectEqual(try rig.typed(order)["code"], "007")
        expect(rig.open(FormulaCell(order, "status"), typed: "p"))
        expectEqual(rig.lit, 1, "a letter goes to the option that starts with it")
        rig.press(.down)
        expectEqual(rig.rows.last, "None")
        rig.press(.return)
        expectEqual(try rig.typed(order)["status"], nil)
        expect(!rig.open(FormulaCell(order, "paid"), typed: "x"), "a letter typed on a box ticks nothing")
        expectEqual(try rig.typed(order)["paid"], .bool(true))
    },
    test("a formula typed back to what it was, and Return with nothing typed, leave what there was and no step") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        let before = rig.editor.file, name = rig.editor.undoHistory.undoName
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.type("1")
        rig.press(.delete)
        rig.press(.return)
        expect(rig.editor.file == before)
        expect(rig.open(FormulaCell(trip.total, "cost"), typed: "="))
        rig.press(.return)
        expect(rig.editor.file == before, "nothing typed takes no formula away")
        expectEqual(rig.editor.undoHistory.undoName, name)
    },
    test("a type's first formula typed on a Text field, letter by letter, with the kind it comes to, is one step: one Undo puts the field back") {
        let rig = try WritingRig()
        defer { rig.close() }
        let type = rig.type("Order", [("total", WritingRig.text, nil)]), definer = try require(rig.editor.fieldDefiner)
        rig.editor.replaceDocument(with: rig.editor.document)
        let before = rig.editor.file
        let opening = FormulaOpening(FormulaCell(type, "total", .formula), over: CGRect(x: 60, y: 340, width: 120, height: 19), typed: "=")
        expect(rig.editor.formulaLight?.open(opening) ?? false)
        rig.type("2 * 3")
        expectEqual(definer.fields(of: type).first?.kind, .number)
        rig.press(.return)
        rig.settle()
        expectEqual(rig.giverFormula(type, "total"), "2 * 3")
        rig.editor.undo()
        rig.settle()
        expect(rig.editor.file == before, "the kind and the formula are one step with the letters before them")
        expectEqual(definer.fields(of: type).first?.kind, .text)
        expect(!rig.editor.canUndo)
    },
    test("a type's first formula emptied gives its field its kind back; a number where a new field's kind goes is its formula") {
        let rig = try WritingRig()
        defer { rig.close() }
        let type = rig.type("Order", [("total", WritingRig.text, nil)]), definer = try require(rig.editor.fieldDefiner)
        let opening = FormulaOpening(FormulaCell(type, "total", .formula), over: CGRect(x: 60, y: 340, width: 120, height: 19), typed: "=")
        expect(rig.editor.formulaLight?.open(opening) ?? false)
        rig.type("2 * 3")
        expectEqual(definer.fields(of: type).first?.kind, .number)
        rig.field?.selectAll(nil)
        rig.press(.delete)
        expectEqual(definer.fields(of: type).first?.kind, .text)
        rig.press(.escape)
        expect(rig.open(FormulaCell(type, "", .new)))
        rig.type("rate")
        rig.press(.return)
        rig.type("12")
        rig.press(.return)
        rig.settle()
        expectEqual(rig.giverFormula(type, "rate"), "12")
    },
])
