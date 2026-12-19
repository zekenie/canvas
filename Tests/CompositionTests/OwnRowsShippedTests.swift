import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import Clipboard
import Find
import Formulas
import Foundation
import Geometry
import LanguageModels
import Mentions
import Selection
import ShippedTesting
import StickyNotes
import TableOfContents
import TestKit
import Titles
import Types

// A note's own values on the shipped list: the keys that walk them while the note is edited (a name, the value, the answer struck out,
// the line that adds a value last), and a type's formulas the same way, what each opens through the light, what VoiceOver hears of it, a
// value emptied and typed again, and where the next value stands.

@MainActor
private final class Notes {
    let pasteboard = NSPasteboard.withUniqueName()
    let model = ScriptedLanguageModel()
    let h: EditorHarness
    let editor: CanvasEditor
    let window: NSWindow
    let canvas: CanvasView
    /// What the light was asked to open, and how to close it.
    var opened: [FormulaOpening] = []

    init() throws {
        let pasteboard = self.pasteboard, model = self.model
        h = EditorHarness { scheduler in ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, pasteboard: pasteboard, model: model) }
        editor = h.editor
        (window, canvas) = windowed(editor)
        window.isReleasedWhenClosed = false
        editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
        editor.formulaLight?.opens = { [unowned self] opening in
            self.opened.append(opening)
            return true
        }
    }

    func close() {
        window.close()
        pasteboard.releaseGlobally()
    }

    func settle() {
        for _ in 0..<100 {
            h.scheduler.advance(by: .zero)
            if editor.formulas?.isBusy != true { break }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    var rowsView: RowsView? { canvas.descendants(RowsView.self).first }

    func note(_ words: String, at origin: CGPoint = CGPoint(x: 100, y: 100), of types: [ShapeID] = []) -> ShapeID {
        var record = ShapeRecord(StickyNote(frame: CGRect(origin: origin, size: CGSize(width: 260, height: 200)), text: MentionText(plain: words)))
        if !types.isEmpty { record[IsAProperty.self] = types.map(TypeLink.init) }
        let made = AnyShapeRecord(record)
        editor.transact { $0.insert(made) }
        return made.id
    }

    func give(_ id: ShapeID, _ values: [(String, JSONValue)], formulas: [(String, String)] = []) throws {
        let writer = try require(editor.fieldWriter)
        for (name, value) in values { writer.addValue(HeldValue(typed: value), named: name, to: id) }
        for (name, text) in formulas {
            let record = try require(editor.shape(inFile: id))
            let bound = try require(editor.formulas).bound(FormulaText(text, order: .labelsFirst), for: editor.formulas?.key(of: record))
            writer.addValue(HeldValue(formula: KeptFormula(bound)), named: name, to: id)
        }
        settle()
    }

    func edit(_ id: ShapeID) {
        editor.endEditing()
        editor.selection = id
        expect(editor.beginEditing(id))
        h.scheduler.advance(by: .zero)
    }

    /// What is typed in the field with the caret, in place of all it says; emptied with "".
    func fill(_ text: String) throws {
        try require(window.firstResponder as? NSTextView, "a field has the caret").selectAll(nil)
        if text.isEmpty { window.pressDelete() } else { window.type(text) }
    }

    func type(_ schema: String, _ title: String, words: String = "", at origin: CGPoint = CGPoint(x: 600, y: 100)) -> ShapeID {
        editor.addTypeNote(schema, text: MentionText(plain: words), title: title, frame: CGRect(origin: origin, size: CGSize(width: 300, height: 200)))
    }

    func rows(_ id: ShapeID) throws -> [ShownRow] { try require(editor.rowBook).rows(of: id) }

    /// What VoiceOver hears of the rows, in order: what each is called.
    func spoken() throws -> [String] {
        try require(rowsView).accessibilityChildren()?.map { element in
            ((element as? NSAccessibilityElement)?.accessibilityLabel() ?? (element as? NSView)?.accessibilityLabel()) ?? "?"
        } ?? []
    }

    /// What VoiceOver says the keyboard is on.
    func spokenFocus() throws -> String? {
        let element = try require(rowsView).accessibilityFocusedUIElement
        return (element as? NSAccessibilityElement)?.accessibilityLabel() ?? (element as? NSView)?.accessibilityLabel()
    }

    /// What the keyboard is on after each Tab, from the words.
    func tabs(_ count: Int) -> [String?] {
        let driver = KeyDriver(window)
        return (0..<count).map { _ in
            driver.send(.tab)
            return rowsView?.focusedRow
        }
    }
}

/// Whether any pixel passes `body`, given its place and where its bytes start.
private func anyPixel(_ a: NSBitmapImageRep, _ body: (CGPoint, Int) -> Bool) -> Bool {
    for y in 0..<a.pixelsHigh { for x in 0..<a.pixelsWide where body(CGPoint(x: x, y: y), y * a.bytesPerRow + x * 4) { return true } }
    return false
}

private func same(_ a: NSBitmapImageRep, _ i: Int, _ b: NSBitmapImageRep, _ j: Int) -> Bool {
    guard let a = a.bitmapData, let b = b.bitmapData else { return false }
    return (0..<4).allSatisfy { a[i + $0] == b[j + $0] }
}

private func differs(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, in box: CGRect) -> Bool { anyPixel(a) { box.contains($0) && !same(a, $1, b, $1) } }

private func differs(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, outside box: CGRect) -> Bool { anyPixel(a) { !box.contains($0) && !same(a, $1, b, $1) } }

private func isOneColor(_ a: NSBitmapImageRep, in box: CGRect) -> Bool {
    let paper = (Int(box.minY) + 1) * a.bytesPerRow + (Int(box.minX) + 1) * 4
    return !anyPixel(a) { box.contains($0) && !same(a, $1, a, paper) }
}

@MainActor let ownRowsShippedTests = Suite("A note's own values, shipped", [
    test("a note with no values says nothing of one while it is typed in: nothing is under its words, and Tab goes on to the next note; its first still has a place to go") {
        let n = try Notes()
        defer { n.close() }
        for words in ["Insurance", ""] {
            let note = n.note(words), next = n.note("Next", at: CGPoint(x: 500, y: 100))
            n.edit(note)
            expect(n.rowsView?.isHidden != false, "“\(words)”: no line under the words")
            expectEqual(n.editor.rowBook?.viewRect(of: note), nil)
            _ = KeyDriver(n.window).send(.tab)
            expectEqual(n.editor.editingShapeID, next, "“\(words)”: one Tab from note to note")
            _ = KeyDriver(n.window).send(.backTab)
            expectEqual(n.editor.editingShapeID, note, "and one back")
            // Where `=`, Add Value and `/value` put it.
            let places = n.editor.formulaPlaces(of: try require(n.editor.document[note]))
            expectEqual(places.map(\.content), [.new])
            let line = try require(places.first)
            expect(line.rule != nil, "after the hairline under the words")
            expectEqual(line.rect.height, TypesStyle.rowHeight)
            expectEqual(try require(line.rule).minY + TypesStyle.rowsLead, line.rect.minY)
            n.editor.endEditing()
            n.editor.transact { $0.delete([note, next]) }
        }
    },
    test("a type with no fields yet has the line that adds one under its words, as the stop after them") {
        let n = try Notes()
        defer { n.close() }
        let type = n.type(#"{"type": "object", "properties": {}}"#, "Venue", words: "Where it is.")
        n.edit(type)
        expectEqual(n.tabs(1), ["add field"])
        KeyDriver(n.window).send(.return)
        expectEqual(n.opened.last?.cell, FormulaCell(type, "", .new))
    },
    test("a note's own values are walked by their names and their values, an answer's formula after it, the line that adds a value last") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Total")
        try n.give(note, [("cost", 1480)], formulas: [("tax", "cost / 10")])
        n.edit(note)
        expectEqual(n.tabs(6), ["cost", "cost", "tax", "tax", "tax", "add value"])
        let places = n.editor.formulaPlaces(of: try require(n.editor.document[note]))
        expectEqual(places.map { "\($0.slot) \($0.content)" }, ["cost value", "cost name", "tax value", "tax name", " new"])
        expect(places.last?.rule == nil, "the hairline is the rows'")
    },
    test("Return on a name, an answer or the line, and a character typed on them, open the cell through the light and the keyboard comes back as it closes") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Total")
        try n.give(note, [("cost", 1480)], formulas: [("tax", "cost / 10")])
        n.edit(note)
        let driver = KeyDriver(n.window)
        _ = n.tabs(1)
        driver.send(.return)
        expectEqual(n.opened.last?.cell, FormulaCell(note, "cost", .name))
        n.opened.last?.closed(.escaped)
        expectEqual(n.rowsView?.focusedRow, "cost", "back on the name")
        _ = n.tabs(3)
        expectEqual(n.rowsView?.focusedRow, "tax")
        driver.send(.return)
        expectEqual(n.opened.last?.cell, FormulaCell(note, "tax"), "an answer opens to be written over")
        n.opened.last?.closed(.tabbed(back: false))
        expectEqual(n.rowsView?.focusedRow, "tax", "Tab from it goes to the pill that says its formula")
        driver.send(.tab)
        expectEqual(n.rowsView?.focusedRow, "add value", "and on to the next stop")
        n.window.type("c")
        expectEqual(n.opened.last?.cell, FormulaCell(note, "", .new))
        expectEqual(n.opened.last?.typed, "c")
        n.opened.last?.closed(.kept)
        expectEqual(n.rowsView?.focusedRow, "add value")
    },
    test("`=` typed first in a value's field, and a character on an answer, hand the row to the light with what was typed") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Total")
        try n.give(note, [("cost", 1480)], formulas: [("tax", "cost / 10")])
        n.edit(note)
        _ = n.tabs(2)
        n.window.type("=")
        n.h.scheduler.advance(by: .zero)
        expectEqual(n.opened.last?.cell, FormulaCell(note, "cost"))
        expectEqual(n.opened.last?.typed, "=")
        n.opened.last?.closed(.escaped)
        _ = n.tabs(2)
        n.window.type("4")
        expectEqual(n.opened.last?.cell, FormulaCell(note, "tax"))
        expectEqual(n.opened.last?.typed, "4")
    },
    test("an answer a typed value stands over is a stop after the value, and Return on it goes back to the formula") {
        let n = try Notes()
        defer { n.close() }
        let type = n.editor.addTypeNote(#"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "21 * 2"}}}"#, text: "", title: "Probe",
                                        frame: CGRect(x: 600, y: 100, width: 260, height: 200))
        let note = n.note("", of: [type])
        n.settle()
        try require(n.editor.fieldWriter).put([note: HeldValue(typed: 7)], as: "total")
        n.settle()
        let row = try require(n.editor.rowBook?.rows(of: note).first)
        expectEqual(row.content, .text("7"))
        expectEqual(row.covered, "42")
        let places = n.editor.formulaPlaces(of: try require(n.editor.document[note]))
        expectEqual(places.map(\.content), [.value, .covered, .new], "every note that holds values has the place of the next")
        n.edit(note)
        expectEqual(n.tabs(2), ["total", "total"])
        KeyDriver(n.window).send(.return)
        expectEqual(n.opened.last?.cell, FormulaCell(note, "total", .covered))
    },
    test("a type's formula, how many say something over it and the line that adds a field are its stops while it is edited, each opened by Return, and ↓ goes past the count") {
        let n = try Notes()
        defer { n.close() }
        let type = n.type(#"{"type": "object", "properties": {"base": {"type": "number"}, "total": {"type": "number", "x-canvas-formula": "21 * 2"}}}"#, "Probe", words: "A probe.")
        let note = n.note("", of: [type])
        n.settle()
        try require(n.editor.fieldWriter).put([note: HeldValue(typed: 7)], as: "total")
        n.settle()
        n.edit(type)
        let driver = KeyDriver(n.window), names = ["total, 1 typed over", "total, worked out: 21 * 2", "add field"]
        expectEqual(n.tabs(1), [names[0]])
        driver.send(.return)
        expectEqual(n.opened.last?.cell, FormulaCell(type, "total", .overs))
        n.window.type("4")
        expectEqual(n.opened.count, 1, "nothing is written over a count")
        n.opened.last?.closed(.escaped)
        expectEqual(n.tabs(1), [names[1]])
        expectEqual(n.editor.formulaLight?.focused, FormulaCell(type, "total", .formula), "what it reads is lit while the keyboard is on it")
        driver.send(.return)
        expectEqual(n.opened.last?.cell, FormulaCell(type, "total", .formula))
        expectEqual(n.opened.last?.part, .formula)
        n.opened.last?.closed(.tabbed(back: false))
        expectEqual(n.rowsView?.focusedRow, names[2])
        expectEqual(n.editor.formulaLight?.focused, nil)
        n.window.type("o")
        expectEqual(n.opened.last?.cell, FormulaCell(type, "", .new))
        n.opened.last?.closed(.escaped)
        expectEqual(try n.spoken(), names)
        expectEqual(try n.spokenFocus(), names[2])
        driver.send(.up)
        expectEqual(n.rowsView?.focusedRow, names[1])
        driver.send(.up)
        expectEqual(n.rowsView?.focusedRow, nil, "from the first formula back to the words")
        driver.send(.down)
        expectEqual(n.rowsView?.focusedRow, names[1], "the count is Tab's")
        driver.send(.backTab)
        expectEqual(n.rowsView?.focusedRow, names[0])
        // Nothing says anything over it any more: the count is no stop, and the keyboard is on the formula it stood by.
        try require(n.editor.fieldWriter).useFormula(ofTypeFor: "total", on: [note])
        n.settle()
        expectEqual(n.rowsView?.focusedRow, names[1])
    },
    test("at rest a type's formula and how many say something over it are parts of it, and a press on one opens it") {
        let n = try Notes()
        defer { n.close() }
        let type = n.type(#"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "21 * 2"}}}"#, "Probe")
        let note = n.note("", of: [type])
        n.settle()
        try require(n.editor.fieldWriter).put([note: HeldValue(typed: 7)], as: "total")
        n.settle()
        let parts = n.editor.shapeParts(of: type).filter { $0.id.base is FormulaCell }
        expectEqual(parts.map(\.title), ["total, 1 typed over", "total, worked out: 21 * 2", "add field"])
        for part in parts.prefix(2) { part.press(n.editor) }
        expectEqual(n.opened.map(\.cell), [FormulaCell(type, "total", .overs), FormulaCell(type, "total", .formula)])
        expectEqual(n.opened.map(\.part), [.value, .formula])
    },
    test("VoiceOver hears a value's name and the answer struck out after it as buttons of their own, and is told when the keyboard is on them") {
        let n = try Notes()
        defer { n.close() }
        let type = n.type(#"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "21 * 2"}}}"#, "Probe")
        let note = n.note("", of: [type])
        n.settle()
        try require(n.editor.fieldWriter).put([note: HeldValue(typed: 7)], as: "total")
        try n.give(note, [("cost", 1480)])
        n.edit(note)
        expectEqual(try n.spoken(), ["total", "total, Use the formula’s, 42", "Rename cost", "cost"])
        _ = n.tabs(2)
        expectEqual(try n.spokenFocus(), "total, Use the formula’s, 42")
        _ = n.tabs(1)
        expectEqual(try n.spokenFocus(), "Rename cost")
    },
    test("a value of a note's own emptied as it is typed keeps its row and its place, and goes once it is left with nothing") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Total")
        try n.give(note, [("nights", 3), ("cost", 8), ("owner", "Dana")])
        n.edit(note)
        _ = n.tabs(4)
        try n.fill("")
        expectEqual(try n.rows(note).map(\.name), ["nights", "cost", "owner"], "emptied, it is still the row being typed in")
        expect(n.editor.shape(inFile: note)?[FieldValuesProperty.self]?["cost"] == nil)
        expect(n.window.firstResponder is NSTextView, "with the caret in it")
        n.window.type("9")
        expectEqual(n.editor.shape(inFile: note)?[FieldValuesProperty.self]?["cost"], 9)
        _ = n.tabs(1)
        expectEqual(try n.rows(note).map(\.name), ["nights", "cost", "owner"], "back where it stood")
        // Left with nothing, it is no value of the note's.
        KeyDriver(n.window).send(.backTab)
        try n.fill("")
        let height = try require(n.editor.rowBook?.rowsRect(of: note)).height
        _ = n.tabs(1)
        expectEqual(n.rowsView?.focusedRow, "owner", "Tab goes on to the next")
        expectEqual(try n.rows(note).map(\.name), ["nights", "owner"])
        expectEqual(try require(n.editor.rowBook?.rowsRect(of: note)).height, height - TypesStyle.rowHeight)
        // The only one a note has, emptied and left, leaves a note with no values: Tab goes on past it.
        let other = n.note("Cost", at: CGPoint(x: 100, y: 500))
        try n.give(other, [("cost", 8)])
        n.edit(other)
        _ = n.tabs(2)
        try n.fill("")
        expectEqual(try n.rows(other).map(\.name), ["cost"])
        _ = n.tabs(1)
        expectEqual(try n.rows(other), [])
        expectEqual(n.editor.editingShapeID, note, "round to the first note")
    },
    test("the only value a note has taken away by something else while the keyboard is on its name, or on the line after it: the rows go, and the caret is back in the words, the note still edited") {
        for (stops, at) in [(1, "its name"), (3, "the line after it")] {
            let n = try Notes()
            defer { n.close() }
            let note = n.note("Flights")
            try n.give(note, [("cost", 1480)])
            n.edit(note)
            let words = try require(n.window.firstResponder as? MentionTextView<AnyMentionable>)
            _ = n.tabs(stops)
            expect(n.window.firstResponder === n.rowsView, at)
            n.editor.transact { $0.update(note) { $0[FieldValuesProperty.self] = nil } }
            n.window.settle()
            n.settle()
            expectEqual(try n.rows(note), [], at)
            expectEqual(n.rowsView?.isHidden, true, at)
            expectEqual(n.editor.editingShapeID, note, at)
            expect(n.window.firstResponder === words, "\(at): \(n.window.firstResponder.map { String(describing: type(of: $0)) } ?? "nothing") has the keyboard")
            n.window.type("!")
            expectEqual(n.editor.document[note]?.typed(as: StickyNote.self)?.props.text.plainText(), "Flights!", at)
        }
    },
    test("a value over a type's formula emptied as it is typed doesn't show the answer under the caret; left so, it does") {
        let n = try Notes()
        defer { n.close() }
        let type = n.type(#"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "21 * 2"}}}"#, "Probe")
        let note = n.note("", of: [type])
        n.settle()
        try require(n.editor.fieldWriter).put([note: HeldValue(typed: 7)], as: "total")
        n.settle()
        n.edit(note)
        _ = n.tabs(1)
        let apart = { try require(n.editor.formulaPlaces(of: try require(n.editor.document[note])).first { $0.content == .covered }).rect.minX - (try n.rows(note)[0].valueRect.minX) }
        expect(try apart() >= TypesStyle.fieldFocusMinimum - TypesStyle.fieldFocusOutset, "what is struck out stands clear of the field, which is never narrower than that")
        try n.fill("")
        n.settle()
        expectEqual(try n.rows(note).first?.worked, nil)
        try n.fill("8")
        expectEqual(n.editor.shape(inFile: note)?[FieldValuesProperty.self]?["total"], 8)
        try n.fill("")
        n.window.pressEscape()
        n.settle()
        expectEqual(try n.rows(note).first?.content, .worked(.value("42")))
    },
    test("what is typed over a value of a note's own is what it looks like, whatever it was: a number, words, a day") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("")
        try n.give(note, [("cost", 1480)])
        for (typed, stored) in [("12 nights", "12 nights"), ("7", 7), ("2026-11-03", "2026-11-03"), ("$40", 40)] as [(String, JSONValue)] {
            n.edit(note)
            _ = n.tabs(2)
            try n.fill(typed)
            n.window.pressEscape()
            expectEqual(n.editor.shape(inFile: note)?[FieldValuesProperty.self]?["cost"], stored, typed)
        }
    },
    test("↓ goes from value to value and to the line that adds one, and the arrows on a name go nowhere") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Total")
        try n.give(note, [("cost", 1480)], formulas: [("tax", "cost / 10")])
        n.edit(note)
        let driver = KeyDriver(n.window)
        var steps: [Int] = []
        n.editor.formulaLight?.steps = { steps.append($0); return true }
        driver.send(.down)
        expectEqual(try n.spokenFocus(), "cost", "the value, not its name")
        driver.send(.down)
        expectEqual(n.editor.formulaLight?.focused, FormulaCell(note, "tax"))
        driver.send(.right)
        expectEqual(steps, [1])
        driver.send(.backTab)
        expectEqual(try n.spokenFocus(), "Rename tax")
        expectEqual(n.editor.formulaLight?.focused, nil, "a name lights nothing")
        driver.send(.right)
        expectEqual(steps, [1])
        driver.send(.down)
        expectEqual(n.rowsView?.focusedRow, "add value")
        driver.send(.up)
        expectEqual(n.editor.formulaLight?.focused, FormulaCell(note, "tax"))
    },
    test("where nobody opens what is pressed, the keyboard stays where it was") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Total")
        try n.give(note, [("cost", 1480)])
        n.edit(note)
        n.editor.formulaLight?.opens = { _ in false }
        _ = n.tabs(1)
        KeyDriver(n.window).send(.return)
        expectEqual(try n.spokenFocus(), "Rename cost")
        _ = n.tabs(1)
        n.window.type("=")
        n.h.scheduler.advance(by: .zero)
        expectEqual(try n.spokenFocus(), "cost")
        try n.fill("5")
        expectEqual(n.editor.shape(inFile: note)?[FieldValuesProperty.self]?["cost"], 5, "its field is there again")
    },
    test("the line that adds a value is under the rows view, under any words, and a click on it opens it") {
        let n = try Notes()
        defer { n.close() }
        for (index, (words, values)) in [("", 1), ("Total", 1), ("Total", 2), (String(repeating: "word ", count: 200), 1), ("", 7), ("Total", 12)].enumerated() {
            let note = n.note(words, at: CGPoint(x: 100, y: 100))
            try n.give(note, (0..<values).map { ("v\($0)", .number(Double($0))) })
            n.edit(note)
            let line = try require(n.editor.formulaPlaces(of: try require(n.editor.document[note])).first { $0.content == .new }).rect.insetBy(dx: FormulaMarkLook.padding, dy: 0)
            let view = try require(n.rowsView), frame = n.editor.camera.toWorld(view.convert(view.bounds, to: n.canvas))
            expect(frame.insetBy(dx: -0.5, dy: -0.5).contains(line), "\(index): \(line) in \(frame)")
            expect(n.editor.shapeContext.frame(of: try require(n.editor.document[note]))?.contains(CGPoint(x: line.midX, y: line.midY)) == true, "\(index): on the paper")
            let count = n.opened.count
            view.mouseDown(with: n.window.mouse(.leftMouseDown, at: n.editor.camera.toView(CGPoint(x: line.minX, y: line.maxY - 4)), time: 1))
            expectEqual(n.opened.count, count + 1, "\(index)")
            expectEqual(n.opened.last?.cell, FormulaCell(note, "", .new))
            n.opened.last?.closed(.left)
            n.editor.endEditing()
            n.editor.transact { $0.delete([note]) }
        }
    },
    test("a name a type gives while the keyboard is on it is the note's own no more: the keyboard is on the value") {
        let n = try Notes()
        defer { n.close() }
        let type = n.type(#"{"type": "object", "properties": {"cost": {"type": "number"}}}"#, "Stay")
        let note = n.note("Total")
        try n.give(note, [("cost", 1480), ("owner", "Dana")])
        n.edit(note)
        _ = n.tabs(1)
        expectEqual(try n.spokenFocus(), "Rename cost")
        n.editor.addTypeLink(type, to: note)
        expectEqual(try n.spokenFocus(), "cost")
        expectEqual(try n.rows(note).map(\.name), ["cost", "owner"])
        try n.fill("5")
        expectEqual(n.editor.shape(inFile: note)?[FieldValuesProperty.self]?["cost"], 5, "typed in its field")
    },
    test("a formula written over a type's row has the room its field takes, under the name once it needs more than a line, and its own words back after") {
        let n = try Notes()
        defer { n.close() }
        let type = n.type(#"{"type": "object", "properties": {"base": {"type": "number"}, "total": {"type": "number", "x-canvas-formula": "21 * 2"}}}"#, "Probe", words: "A probe.")
        n.settle()
        let light = try require(n.editor.formulaLight), book = try require(n.editor.rowBook)
        @MainActor func height() -> CGFloat { book.rowsRect(of: type)?.height ?? 0 }
        @MainActor func place(_ slot: String) throws -> FormulaPlace? { n.editor.formulaPlaces(of: try require(n.editor.document[type])).first { $0.slot == slot && $0.content == .formula } }
        let rest = height(), size = CGSize(width: 1200, height: 800)
        let before = renderBitmap(n.editor, size: size).tiffRepresentation
        light.writing = FormulaWriting(FormulaCell(type, "total", .formula), height: 24)
        expectEqual(height(), rest, "on the name's line while it fits there")
        expect(renderBitmap(n.editor, size: size).tiffRepresentation != before, "the words under the field are not drawn")
        light.writing = FormulaWriting(FormulaCell(type, "total", .formula), height: 64)
        expectEqual(height(), rest + 64 + 3, "a line above it and what a formula's lines leave")
        expectEqual(try require(place("total")).rect.height, 64)
        light.writing = FormulaWriting(FormulaCell(type, "base", .formula), height: 44)
        expectEqual(height(), rest + 44 + 3, "a first formula for a field has its room too")
        expect(try place("base") != nil)
        light.writing = nil
        expectEqual(height(), rest)
        expect(try place("base") == nil)
        expectEqual(renderBitmap(n.editor, size: size).tiffRepresentation, before)
    },
    test("what is written over on a note is not drawn under the field: a value, a name, the line") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Total")
        try n.give(note, [("cost", 1480)], formulas: [("tax", "cost / 10")])
        let light = try require(n.editor.formulaLight), size = CGSize(width: 500, height: 400)
        let before = renderBitmap(n.editor, size: size)
        for content in [FormulaCell.Content.value, .name] {
            let place = try require(n.editor.formulaPlaces(of: try require(n.editor.document[note])).first { $0.slot == "cost" && $0.content == content })
            light.writing = FormulaWriting(FormulaCell(note, "cost", content), height: 24)
            let under = renderBitmap(n.editor, size: size), box = n.editor.camera.toView(place.rect)
            expect(differs(before, under, in: box), "\(content)")
            expect(isOneColor(under, in: box.insetBy(dx: 1, dy: 1)), "\(content): paper alone")
            expect(!differs(before, under, outside: box.insetBy(dx: -1, dy: -1)), "\(content): and nothing else goes")
        }
        light.writing = nil
        expect(!differs(before, renderBitmap(n.editor, size: size), outside: .null))
    },
    test("a note with no title and no words is called by its values wherever a shape is named: the table of contents, and a mention; a query and a draw, which name shapes by title and id alone, say what it holds and its id, and Find finds it") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try configureBoards(pasteboard: pasteboard)
        let board = windowedBoard(), editor = board.editor
        defer { board.close() }
        let server = try startCommandServer(boards: [board], frontmost: board)
        defer { server.stop() }
        @MainActor func run(_ command: String, _ input: String) throws -> JSON {
            let result = try canvas(server, [command, "-", "--board", "\(board.number)"], input: input)
            expectEqual(result.status, 0, result.error)
            return try JSON(text: result.output)
        }
        let note = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 210, height: 130), text: ""))
        @MainActor func rowName() -> String? { editor.tableOfContents?.entries.first { $0.id == note }?.label?.text }
        expectEqual(rowName(), "Empty Note")
        let writer = try require(editor.fieldWriter)
        writer.addValue(HeldValue(typed: 1480), named: "cost", to: note)
        writer.addValue(HeldValue(typed: "Dana"), named: "owner", to: note)
        let name = "cost 1480 · owner Dana"
        expectEqual(rowName(), name)
        guard case .live(let appearance)? = editor.mentions?.resolve(note) else { return expect(false, "a note that can be mentioned") }
        expectEqual(appearance.label, name)
        expectEqual(try require(editor.mentions).candidates(matching: "dana", in: AnyMentionable.self, for: nil).all.map(\.id), [note])
        // Neither has a name for a shape with no title: a query says what it holds, and a draw its id.
        let found = try require(try run("query", "sticky-note")["rows"]?.arrayValue?.first)
        expectEqual(found["title"], nil)
        expectEqual(found["properties"]?["fieldValues"]?["cost"], 1480)
        expectEqual(try run("draw", "sticky-note #\(note) color: \"blue\"")["changes"]?.arrayValue?.first?["id"]?.stringValue, "\(note)")
        let find = try require(editor.find)
        find.open()
        find.query = "1480"
        spinRunLoop(until: { find.isSettled })
        expectEqual(find.total, 1)
    },
    test("a new type made for a note leaves the note its own values: the type names none of them yet") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Lisbon")
        try n.give(note, [("cost", 1480)])
        let type = try require(n.editor.newType(named: "Stay", besides: note))
        expectEqual(n.editor.document[note]?[IsAProperty.self], [TypeLink(type)])
        expectEqual(try n.rows(note).map(\.name), ["cost"])
        expectEqual(n.editor.fieldBook?.own(of: try require(n.editor.document[note])).count, 1)
        n.editor.endEditing()
    },
    test("a list of a note's own opens its card, and is written in it a line at a time, whatever each line is; the keyboard is back on the row as it closes") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Lisbon")
        try n.give(note, [("sizes", [1, 2]), ("cost", 8)])
        @MainActor func sizes() -> JSONValue? { n.editor.shape(inFile: note)?[FieldValuesProperty.self]?["sizes"] }
        n.edit(note)
        _ = n.tabs(2)
        KeyDriver(n.window).send(.return)
        let cards = try require(n.editor.fieldCards), form = try require(cards.openForm, "the card is open")
        expectEqual(cards.openTarget?.target, .field(FieldPath(field: "sizes")))
        form.cellEditor.selectAll(nil)
        form.cellEditor.insertText("large", replacementRange: form.cellEditor.selectedRange())
        expectEqual(sizes(), ["large", 2])
        expect(cards.openForm === form, "still open, though the list is of more than one kind now")
        form.cellEditor.selectAll(nil)
        form.cellEditor.insertText("3", replacementRange: form.cellEditor.selectedRange())
        expectEqual(sizes(), [3, 2])
        n.editor.closeCard()
        n.h.scheduler.advance(by: .zero)
        expectEqual(n.rowsView?.focusedRow, "sizes")
    },
    test("the fold of a note's own values opens on those it hides, each typed in as in its row") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Many")
        try n.give(note, (1...11).map { ("v\($0)", .number(Double($0))) })
        expectEqual(try n.rows(note).last?.name, "+3 more")
        n.edit(note)
        for _ in 0..<17 { _ = n.tabs(1) }
        expectEqual(n.rowsView?.focusedRow, "+3 more")
        KeyDriver(n.window).send(.return)
        let cards = try require(n.editor.fieldCards), form = try require(cards.openForm, "the card is open")
        form.cellEditor.selectAll(nil)
        form.cellEditor.insertText("12 nights", replacementRange: form.cellEditor.selectedRange())
        expectEqual(n.editor.shape(inFile: note)?[FieldValuesProperty.self]?["v9"], "12 nights")
        form.cellEditor.selectAll(nil)
        form.cellEditor.insertText("7", replacementRange: form.cellEditor.selectedRange())
        expectEqual(n.editor.shape(inFile: note)?[FieldValuesProperty.self]?["v9"], 7)
        expect(cards.openForm === form)
    },
    test("a group of a note's own has no card: the panel shows it") {
        let n = try Notes()
        defer { n.close() }
        let note = n.note("Lisbon")
        try n.give(note, [("place", ["lat": 38.7, "long": -9.1])])
        n.edit(note)
        _ = n.tabs(2)
        expectEqual(n.rowsView?.focusedRow, "place")
        KeyDriver(n.window).send(.return)
        expect(n.editor.fieldCards?.openForm == nil)
        expectEqual(n.editor.selection, note)
    },
    test("values, a formula and a type's count come whole with a note copied to another file") {
        let n = try Notes()
        defer { n.close() }
        let type = n.type(#"{"type": "object", "properties": {"hours": {"type": "number"}, "total": {"type": "number", "x-canvas-formula": "hours * 24"}}}"#, "Stay")
        let note = n.note("", of: [type])
        n.settle()
        let writer = try require(n.editor.fieldWriter)
        writer.put([note: HeldValue(typed: 3)], as: "hours")
        writer.put([note: HeldValue(typed: 90)], as: "total")
        try n.give(note, [("owner", "Dana"), ("cost", 8)], formulas: [("tax", "cost / 4")])
        let here = try n.rows(note).map { [$0.name, "\($0.content)", $0.covered ?? ""] }
        expectEqual(here.map { $0[0] }, ["hours", "total", "owner", "cost", "tax"])
        expectEqual(here[1][2], "72")
        n.editor.selectedShapeIDs = [type, note]
        n.editor.perform(.copy)
        let other = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: n.pasteboard, model: ScriptedLanguageModel())
        other.perform(.paste)
        spinRunLoop(until: { other.formulas?.isBusy != true })
        let pasted = try require(other.document.shapes.first { $0[TypeSchemaProperty.self] == nil }), itsType = try require(other.document.shapes.first { $0[TypeSchemaProperty.self] != nil })
        expectEqual(other.rowBook?.rows(of: pasted.id).map { [$0.name, "\($0.content)", $0.covered ?? ""] }, here)
        expectEqual(other.rowBook?.extent(of: itsType)?.formulas.last?.typedOver, 1)
        // The note alone: what was typed for a type that isn't here stays in sight, after its own, and that type's answers go.
        n.editor.selectedShapeIDs = [note]
        n.editor.perform(.copy)
        let third = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: n.pasteboard, model: ScriptedLanguageModel())
        third.perform(.paste)
        spinRunLoop(until: { third.formulas?.isBusy != true })
        let alone = try require(third.document.shapes.first)
        expectEqual(third.rowBook?.rows(of: alone.id).map(\.name), ["owner", "cost", "tax", "hours", "total"])
        expectEqual(third.rowBook?.rows(of: alone.id).compactMap(\.covered), [])
        expectEqual(alone[FieldValuesProperty.self], n.editor.document[note]?[FieldValuesProperty.self], "held all the same")
    },
    test("a struck-out answer follows what the type's formula comes to while the value over it stays") {
        let n = try Notes()
        defer { n.close() }
        let type = n.type(#"{"type": "object", "properties": {"hours": {"type": "number"}, "total": {"type": "number", "x-canvas-formula": "hours * 24"}}}"#, "Stay")
        let note = n.note("", of: [type])
        let writer = try require(n.editor.fieldWriter)
        writer.put([note: HeldValue(typed: 90)], as: "total")
        for (hours, under) in [(3, "72"), (40_000, "960,000"), (1, "24")] as [(Double, String)] {
            writer.put([note: HeldValue(typed: .number(hours))], as: "hours")
            n.settle()
            let row = try require(try n.rows(note).last)
            expectEqual(row.covered, under)
            expectEqual(row.content, .text("90"))
            expectEqual(n.editor.formulaPlaces(of: try require(n.editor.document[note])).filter { $0.content == .covered }.count, 1)
        }
        writer.put([note: HeldValue()], as: "hours")
        n.settle()
        expectEqual(try n.rows(note).last?.covered, "–", "nothing to work it out from")
    },
])
