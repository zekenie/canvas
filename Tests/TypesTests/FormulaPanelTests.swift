import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import DetailPanel
import Formulas
import Foundation
import Mentions
import Queries
import Selection
import TestKit
import Titles
import Types

// What the panel says of formulas: the answer a formula gave in a value's box and the formula under it, a value typed over a type's formula
// with what it stood over struck out, a formula of a shape's own typed where it stands, the values a shape has of its own as rows like the
// others, and the line that adds one. And the same in the card of a shape's values (`FieldCardRequest.Target.shape`).

let sprintID = ShapeID(UUID(uuidString: "0E5B1A08-0000-4000-8000-0000000000F1")!)
let sprint: FieldFixtures.TypeText = (sprintID, "Sprint", "A sprint has points, twice what it is, and a label.",
                                      #"{"type": "object", "properties": {"points": {"type": "number"}, "doubled": {"type": "number", "x-canvas-formula": "points * 2"}, "label": {"type": "string"}}}"#)

@MainActor let formulaPanelPlugins: [any CanvasPlugin] = [QueriesPlugin(), TitleQueriesPlugin(), TypeQueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin()]

extension TypePanelWindow {
    /// Lets what formulas have to work out land, and the panel draw it.
    func landed() {
        if let scheduler = editor.scheduler as? ManualScheduler {
            scheduler.advance(by: .zero)
            if editor.formulas?.isBusy == true {
                spinRunLoop(until: {
                    scheduler.advance(by: .milliseconds(200))
                    return self.editor.formulas?.isBusy != true
                }, timeout: 5)
            }
        }
        window.settle()
    }

    /// The boxes a formula is typed in, top to bottom.
    var formulaBoxes: [NSTextView] {
        hosting.descendants(NSTextView.self).filter { $0.accessibilityLabel()?.hasSuffix(FieldWords.formulaOf("")) == true }.sorted { frame(of: $0).minY < frame(of: $1).minY }
    }

    /// The box that adds a value.
    var addBox: NSTextView? { hosting.descendants(NSTextView.self).first { $0.accessibilityLabel() == FieldWords.addValue } }
}

extension TypePanelWindow {
    /// Text put in a box as the text system does, which is how a key that is a shortcut of the canvas's (`=`) reaches it.
    func put(_ text: String, in box: NSTextView) {
        box.insertText(text, replacementRange: box.selectedRange())
        window.settle()
    }
}

/// A Sprint, selected, with points of 4: its Types tab up.
@MainActor func sprintPanel(points: JSONValue? = 4, more: [any CanvasPlugin] = []) throws -> (panel: TypePanelWindow, id: ShapeID) {
    let panel = try TypePanelWindow(scheduler: ManualScheduler(), more: formulaPanelPlugins + more)
    panel.editor.addFieldTypes([sprint])
    let id = panel.select(instanceRecord("", of: [sprintID]))
    if let points { panel.editor.fieldWriter?.set(points, at: FieldPath(field: "points"), of: id) }
    panel.landed()
    return (panel, id)
}

/// A note of no type, selected: its Types tab up.
@MainActor func plainPanel(values: [String: JSONValue] = [:], formulas: [String: String] = [:], freezing: Bool = false) throws -> (panel: TypePanelWindow, id: ShapeID) {
    let panel = try TypePanelWindow(scheduler: ManualScheduler(), more: formulaPanelPlugins + (freezing ? [FreezingPlugin()] : []))
    var record = instanceRecord("", of: [])
    record[FieldValuesProperty.self] = values.isEmpty ? nil : FieldValues(values)
    record[FormulasProperty.self] = formulas.isEmpty ? nil : ShapeFormulas(formulas.mapValues { KeptFormula(FormulaText($0)) })
    let id = panel.select(record)
    panel.landed()
    return (panel, id)
}

@MainActor func say(_ panel: TypePanelWindow, _ id: ShapeID, _ key: String) throws -> FormulaSay? {
    let record = try require(panel.editor.document[id]), book = try require(panel.editor.fieldBook)
    let field = try require(book.all(of: record).first { $0.field.name == key })
    return book.say(of: record, field: field)
}

@MainActor func held(_ panel: TypePanelWindow, _ id: ShapeID, _ key: String) -> HeldValue {
    panel.editor.fieldWriter?.held(key, of: id) ?? HeldValue()
}

@MainActor let formulaPanelTests = Suite("Formulas in the panel", [
    test("a value a type's formula fills says its answer, and its formula quiet under it; nothing is typed in it") {
        let (panel, id) = try sprintPanel()
        let said = try require(try say(panel, id, "doubled"))
        expectEqual(said.answer, .value("8"))
        expectEqual(said.line, FormulaSay.Line(text: "points * 2", isOwn: false))
        expect(said.covered == nil)
        expect(try say(panel, id, "label") == nil, "a value no formula fills says nothing of formulas")
        let boxes = panel.boxes
        expectEqual(boxes.count, 3)
        expectEqual(boxes[1].accessibilityLabel(), "doubled, 8, worked out", "the answer stands where the value would")
        expectEqual(boxes[1].string, "")
        expect(panel.formulaBoxes.isEmpty, "a type's formula is the type's to change")
    },
    test("typing in an answer types over it for this shape alone, as one step; what the type said stays beside it, struck out, and going back is one step") {
        let (panel, id) = try sprintPanel()
        let other = panel.editor.addInstance("Other", of: [sprintID], at: CGPoint(x: 600, y: 400))
        panel.editor.fieldWriter?.set(5, at: FieldPath(field: "points"), of: other)
        panel.landed()
        panel.focus(panel.boxes[1])
        panel.window.type("50")
        expectEqual(held(panel, id, "doubled").typed, 50)
        expectEqual(panel.editor.undoHistory.undoName, "Change Doubled")
        panel.landed()
        let said = try require(try say(panel, id, "doubled"))
        expect(said.answer == nil, "a typed value shows")
        expectEqual(said.covered, "8")
        expectEqual(said.line?.text, "points * 2")
        expectEqual(try require(try say(panel, other, "doubled")).answer, .value("10"), "the others are as they were")
        let writer = try require(panel.editor.fieldWriter)
        expect(writer.useFormula(ofTypeFor: "doubled", on: [id]))
        expectEqual(panel.editor.undoHistory.undoName, "Use Formula")
        panel.landed()
        expectEqual(try require(try say(panel, id, "doubled")).answer, .value("8"))
        expect(held(panel, id, "doubled") == HeldValue())
    },
    test("an = typed first in a value's box begins a formula of its own, written as it is typed: one that reads takes a typed value's place, one that doesn't is a draft beside it, and only Return takes it away") {
        let (panel, id) = try sprintPanel()
        panel.focus(panel.boxes[1])
        panel.put("=", in: panel.boxes[1])
        expect(held(panel, id, "doubled") == HeldValue(), "nothing is written yet")

        panel.window.spin { panel.formulaBoxes.first.map { panel.window.firstResponder === $0 } == true }
        let box = try require(panel.formulaBoxes.first)
        expect(panel.window.firstResponder === box, "the keyboard is in the formula")
        panel.window.type("points * 3")
        expectEqual(held(panel, id, "doubled").formula?.formula?.text, "points * 3")
        expectEqual(panel.editor.undoHistory.undoName, "Change Formula")
        panel.landed()
        let said = try require(try say(panel, id, "doubled"))
        expectEqual(said.answer, .value("12"))
        expectEqual(said.line, FormulaSay.Line(text: "points * 3", isOwn: true))
        panel.window.type(" +")
        expectEqual(held(panel, id, "doubled").formula?.draft, "points * 3 +")
        expectEqual(held(panel, id, "doubled").formula?.formula?.text, "points * 3", "the board goes on with the one before")
        box.selectAll(nil)
        panel.window.pressDelete()
        expectEqual(held(panel, id, "doubled"), HeldValue(), "emptied, what there was before it was begun is back")
        panel.window.type("points * 3")
        panel.window.pressReturn()
        panel.window.settle()
        box.selectAll(nil)
        panel.window.pressDelete()
        expectEqual(held(panel, id, "doubled").formula?.formula?.text, "points * 3", "emptied and not done, it stays as it was")
        panel.window.pressReturn()
        expect(held(panel, id, "doubled").formula == nil, "Return takes it away")
        panel.landed()
        expectEqual(try require(try say(panel, id, "doubled")).answer, .value("8"), "the type's formula shows again")
    },
    test("a formula that doesn't read is said under the value, and a type's formula with a slip too") {
        let (panel, id) = try sprintPanel()
        let writer = try require(panel.editor.fieldWriter)
        writer.writeOwnFormula("poins * 3", ofValue: "doubled", on: id, isDone: false)
        panel.landed()
        let said = try require(try say(panel, id, "doubled"))
        expectEqual(said.line?.isDraft, true)
        expect(said.line?.problem?.contains("poins") == true, "it says which name nothing is called: \(said.line?.problem ?? "")")
        expectEqual(said.line?.wrong, 0..<5)
    },
    test("the values a shape has of its own are rows like the others, not dimmed, each with a minus; with no type they are the Fields section") {
        let (panel, id) = try plainPanel(values: ["cost": 1480, "booked by": "Dana"])
        expectEqual(try require(panel.editor.detailPanel?.layout(for: try require(panel.editor.document[id]))).sections(in: .of(TypesTab.self)).map(\.section), ["fields"])
        let book = try require(panel.editor.fieldBook)
        let rows = FieldsPanelModel.rows(of: try require(panel.editor.document[id]), book: book)
        expectEqual(rows.map(\.field.field.name), ["booked by", "cost"])
        expect(rows.allSatisfy { $0.field.isOwn })
        panel.window.spin { panel.minuses.count == 2 }
        expectEqual(panel.boxes.map(\.string), ["Dana", "1480"])
        try require(panel.minuses.last).performClick(nil)
        panel.window.spin { held(panel, id, "cost") == HeldValue() }
        expectEqual(panel.editor.undoHistory.undoName, "Remove Cost")
        panel.editor.undo()
        expectEqual(held(panel, id, "cost").typed, 1480)
    },
    test("a value of its own is read as what it looks like when it is typed over, and emptied while its box has the keyboard it stays") {
        let (panel, id) = try plainPanel(values: ["cost": 1480])
        panel.window.spin { panel.boxes.count == 1 }
        let box = panel.boxes[0]
        panel.focus(box)
        box.selectAll(nil)
        panel.window.type("$2,000")
        expectEqual(held(panel, id, "cost").typed, 2000)
        box.selectAll(nil)
        panel.window.pressDelete()
        expect(held(panel, id, "cost") == HeldValue(), "emptied, it is gone from the shape")
        panel.window.settle()
        expectEqual(panel.boxes.count, 1, "and its row stays while the keyboard is in it")
        panel.window.type("Dana")
        expectEqual(held(panel, id, "cost").typed, "Dana")
    },
    test("a formula of a shape's own fills its row: the answer in the box, the formula in a box under it to change") {
        let (panel, id) = try plainPanel(values: ["cost": 100], formulas: ["total": "cost * 2"])
        panel.window.spin { !panel.formulaBoxes.isEmpty }
        let said = try require(try say(panel, id, "total"))
        expectEqual(said.answer, .value("200"))
        expectEqual(said.line, FormulaSay.Line(text: "cost * 2", isOwn: true))
        expectEqual(panel.formulaBoxes.map(\.string), ["cost * 2"])
        let box = try require(panel.formulaBoxes.first)
        panel.focus(box)
        panel.window.type(" + 1")
        panel.landed()
        expectEqual(try require(try say(panel, id, "total")).answer, .value("201"))
        expectEqual(panel.editor.undoHistory.undoName, "Change Formula")
        panel.editor.undo()
        expectEqual(held(panel, id, "total").formula?.formula?.text, "cost * 2", "typing it was one step")
    },
    test("the line that adds a value takes it as it will read: a name and a number, a name and a colon, a formula; Return adds it as one step and the line is empty again") {
        let (panel, id) = try plainPanel(values: ["area": 3])
        panel.window.spin { panel.addBox != nil }
        let box = try require(panel.addBox)
        panel.focus(box)
        panel.window.type("cost 1480")
        panel.window.pressReturn()
        expectEqual(held(panel, id, "cost").typed, 1480)
        expectEqual(panel.editor.undoHistory.undoName, "Add Cost")
        panel.window.settle()
        expectEqual(box.string, "")
        panel.window.type("owner: Dana")
        panel.window.pressReturn()
        expectEqual(held(panel, id, "owner").typed, "Dana")
        let again = try require(panel.addBox)
        panel.focus(again)
        panel.put("total = cost * 2", in: again)
        panel.window.pressReturn()
        expectEqual(held(panel, id, "total").formula?.formula?.text, "cost * 2")
        panel.landed()
        expectEqual(try require(try say(panel, id, "total")).answer, .value("2960"))
        let record = try require(panel.editor.document[id])
        expectEqual(record[FieldOrderProperty.self], ["area", "cost", "owner", "total"], "in the order they were added")
    },
    test("@ in the line that adds a value lists what can be mentioned: Return picks it, and Return again adds the value that mentions it") {
        let (panel, id) = try plainPanel(values: ["area": 3])
        let ann = panel.editor.addInstance("Ann", of: [])
        panel.window.spin { panel.addBox != nil }
        let box = try require(panel.addBox as? MentionTextView<AnyMentionable>)
        panel.focus(box)
        panel.window.type("owner @ann")
        expectEqual(try require(box.picker, "the list is open").highlightedCandidate?.id, ann)
        panel.window.pressReturn()
        expect(held(panel, id, "owner").typed == nil, "a pick adds nothing yet")
        panel.window.pressReturn()
        let owner = try require(held(panel, id, "owner").typed?.stringValue)
        expectEqual(MentionText(stored: owner).mentioned, [ann])
        panel.window.settle()
        expectEqual(box.string, "")
    },
    test("a name another value has, or a word formulas use, is refused and the line keeps what was typed; a value with no name yet is kept as a draft") {
        let (panel, id) = try plainPanel(values: ["cost": 1])
        panel.window.spin { panel.addBox != nil }
        let box = try require(panel.addBox)
        panel.focus(box)
        panel.window.type("cost 5")
        panel.window.pressReturn()
        expectEqual(held(panel, id, "cost").typed, 1, "nothing is written")
        expectEqual(box.string, "cost 5")
        box.selectAll(nil)
        panel.window.type("today 5")
        panel.window.pressReturn()
        expect(held(panel, id, "today") == HeldValue())
        box.selectAll(nil)
        panel.window.type("1480")
        panel.window.pressReturn()
        expectEqual(held(panel, id, "").formula?.draft, "1480")
        panel.window.settle()
        expectEqual(box.string, "")
    },
    test("a shape that can't change has no line that adds a value, and its minus is off") {
        let (panel, id) = try plainPanel(values: ["cost": 1], freezing: true)
        panel.window.spin { panel.minuses.count == 1 }
        panel.editor.freeze([id])
        panel.window.spin { panel.minuses.allSatisfy { !$0.isEnabled } }
        expect(panel.addBox == nil)
    },
])

// MARK: The card of a shape's values

/// A note on a canvas in an unshown window, and the card of its values (`FieldCardRequest.Target.shape`).
@MainActor private final class ValuesCardRig {
    let scheduler = ManualScheduler()
    let editor: CanvasEditor
    let window: NSWindow
    let canvas: CanvasView
    let note: ShapeID

    init(types: [ShapeID] = [], values: [String: JSONValue] = [:], formulas: [String: String] = [:]) throws {
        editor = try fieldEditor(scheduler: scheduler, more: formulaPanelPlugins)
        editor.addFieldTypes([sprint])
        var record = instanceRecord("A note", of: types, at: CGPoint(x: 40, y: 40))
        record[FieldValuesProperty.self] = values.isEmpty ? nil : FieldValues(values)
        record[FormulasProperty.self] = formulas.isEmpty ? nil : ShapeFormulas(formulas.mapValues { KeptFormula(FormulaText($0)) })
        editor.transact { $0.insert(record) }
        note = record.id
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        canvas = CanvasView(editor: editor)
        window.contentView = canvas
        window.makeFirstResponder(canvas)
        landed()
    }

    func close() { window.close() }

    func landed() {
        scheduler.advance(by: .zero)
        guard editor.formulas?.isBusy == true else { return }
        spinRunLoop(until: {
            self.scheduler.advance(by: .milliseconds(200))
            return self.editor.formulas?.isBusy != true
        }, timeout: 5)
    }

    @discardableResult
    func open() -> Bool {
        let request = FieldCardRequest(shape: note, target: .shape, mode: .values, isReadOnly: editor.isReadOnly(note), rowRect: CGRect(x: 60, y: 60, width: 140, height: 22),
                                       closed: {}, tabbedOut: { _ in })
        return editor.fieldCards?.open(request) ?? false
    }

    var form: FieldFormView? { editor.fieldCards?.openForm }
    var names: [String?] { form?.sheet.lines.map(\.name) ?? [] }
    func held(_ key: String) -> HeldValue { editor.fieldWriter?.held(key, of: note) ?? HeldValue() }
    func tab() { window.press("\t", code: 48) }
    func backtab() { window.press("\u{19}", code: 48, modifiers: .shift) }
}

@MainActor let formulaCardTests = Suite("Formulas in the card of a shape's values", [
    test("a shape's own values are lines of its card, a formula's line is under the value it fills, and the line that adds a value is last") {
        let r = try ValuesCardRig(values: ["cost": 100], formulas: ["total": "cost * 2"])
        defer { r.close() }
        expect(r.open())
        let form = try require(r.form)
        expectEqual(r.names, ["cost", "total", nil, nil])
        let total = try require(form.sheet.lines[1].cells.first)
        expectEqual(total.say?.answer, .value("200"))
        expect(total.shown.isEmpty, "nothing is typed in it")
        expectEqual(form.sheet.lines[2].cells.first?.control, .formula(FormulaSay.Line(text: "cost * 2", isOwn: true)))
        expectEqual(form.sheet.lines[3].cells.first?.control, .newValue)
        expectEqual(form.sheet.stops.map(\.line), [0, 1, 2, 3], "each is a stop")
    },
    test("Tab goes from a value to its formula and on to the line that adds one, and ⇧Tab goes back the way it came") {
        let r = try ValuesCardRig(values: ["cost": 100], formulas: ["total": "cost * 2"])
        defer { r.close() }
        expect(r.open())
        let form = try require(r.form)
        expectEqual(form.focus, FieldStop(line: 0, column: 0))
        r.tab()
        expectEqual(form.focus, FieldStop(line: 1, column: 0))
        r.tab()
        expectEqual(form.focus, FieldStop(line: 2, column: 0), "the formula")
        r.tab()
        expectEqual(form.focus, FieldStop(line: 3, column: 0), "the line that adds a value")
        r.backtab()
        r.backtab()
        expectEqual(form.focus, FieldStop(line: 1, column: 0))
    },
    test("typing over an answer is one step for this shape; an = typed in a value begins a formula on the line under it, which the keyboard goes to") {
        let r = try ValuesCardRig(values: ["cost": 100])
        defer { r.close() }
        expect(r.open())
        let form = try require(r.form)
        r.window.type("=")
        expect(r.held("cost") == HeldValue(typed: 100), "nothing is written by the =")
        expectEqual(r.names, ["cost", nil, nil], "its formula's line is there")
        expectEqual(form.focus, FieldStop(line: 1, column: 0))
        r.window.type("5 * 2")
        expectEqual(r.held("cost").formula?.formula?.text, "5 * 2")
        expect(r.held("cost").typed == nil, "a formula takes a typed value's place")
        expectEqual(r.editor.undoHistory.undoName, "Change Formula")
        r.landed()
        expectEqual(form.sheet.lines[0].cells.first?.say?.answer, .value("10"))
        r.window.type(" +")
        expectEqual(r.held("cost").formula?.draft, "5 * 2 +", "one that doesn't read is kept beside the one before")
        r.window.pressReturn()
        expectEqual(form.focus, FieldStop(line: 1, column: 0), "Return leaves a formula that doesn't read where it is")
        guard case .problem? = form.sheet.lines[2].cells.first?.control else { return expect(false, "and what is wrong with it is said under it: \(form.sheet.lines)") }
    },
    test("Return in an emptied formula takes it away; Escape in one keeps what was typed") {
        let r = try ValuesCardRig(values: ["cost": 100], formulas: ["total": "cost * 2"])
        defer { r.close() }
        expect(r.open())
        let form = try require(r.form)
        form.focus(FieldStop(line: 2, column: 0))
        form.cellEditor.selectAll(nil)
        r.window.pressDelete()
        expectEqual(r.held("total").formula?.formula?.text, "cost * 2", "emptied and left, it stays as it was")
        r.window.pressReturn()
        expect(r.held("total").formula == nil, "Return takes it away")
        expectEqual(r.names, ["cost", "total", nil], "the value's line is there for something to be typed in it")
        expectEqual(form.focus, FieldStop(line: 1, column: 0), "and the keyboard is in it")
        r.tab()
        expectEqual(r.names, ["cost", nil], "left with nothing in it, it is gone")
        expectEqual(form.focus, FieldStop(line: 1, column: 0), "and the keyboard went on")
    },
    test("the line that adds a value takes `name value`, and says why a name can't be had") {
        let r = try ValuesCardRig(values: ["cost": 100])
        defer { r.close() }
        expect(r.open())
        let form = try require(r.form)
        form.focus(try require(form.sheet.stops.last))
        r.window.type("owner: Dana")
        r.window.pressReturn()
        expectEqual(r.held("owner").typed, "Dana")
        expectEqual(r.names, ["cost", "owner", nil], "the new value is a line, and the keyboard is on the line that adds one")
        expectEqual(form.focus, FieldStop(line: 2, column: 0))
        r.window.type("cost 5")
        r.window.pressReturn()
        expectEqual(r.held("cost").typed, 100)
        expectEqual(form.cellEditor.string, "cost 5", "it keeps what was typed")
        expectEqual(form.sheet.lines.last?.cells.first?.control, .problem("It has a cost already."), "and says why under it")
        r.window.type("0")
        expectEqual(form.sheet.lines.last?.cells.first?.control, .newValue, "until it is typed in again")
    },
    test("a value typed over a type's formula has its answer struck out after it; Return on the formula's line under it goes back, as one step") {
        let r = try ValuesCardRig(types: [sprintID], values: ["points": 4, "doubled": 50])
        defer { r.close() }
        r.landed()
        expect(r.open())
        let form = try require(r.form)
        expectEqual(r.names, ["points", "doubled", nil, "label", nil], "the type's formula is under the value typed over it")
        expectEqual(form.sheet.lines[1].cells.first?.say?.covered, "8")
        form.focus(FieldStop(line: 2, column: 0))
        r.window.pressReturn()
        expect(r.held("doubled") == HeldValue())
        expectEqual(r.editor.undoHistory.undoName, "Use Formula")
        r.landed()
        expectEqual(form.sheet.lines[1].cells.first?.say?.answer, .value("8"))
    },
    test("an answer that lands while a card is open is said in it, and the cell typed in keeps its text and the keyboard") {
        let r = try ValuesCardRig(values: ["cost": 100], formulas: ["total": "cost * 2"])
        defer { r.close() }
        expect(r.open())
        let form = try require(r.form)
        form.cellEditor.selectAll(nil)
        r.window.type("7")
        r.landed()
        expectEqual(form.sheet.lines[1].cells.first?.say?.answer, .value("14"))
        expectEqual(form.cellEditor.string, "7")
        expectEqual(form.focus, FieldStop(line: 0, column: 0))
    },
    test("a value of the shape's own emptied in its card keeps its line and the keyboard, and what is typed next is the value") {
        let r = try ValuesCardRig(values: ["area": 1, "cost": 100, "zone": 3])
        defer { r.close() }
        expect(r.open())
        let form = try require(r.form)
        form.focus(FieldStop(line: 1, column: 0))
        form.cellEditor.selectAll(nil)
        r.window.pressDelete()
        expect(r.held("cost") == HeldValue())
        expectEqual(r.names, ["area", "cost", "zone", nil])
        expectEqual(form.focus, FieldStop(line: 1, column: 0))
        r.window.type("$1,480")
        expectEqual(r.held("cost").typed, 1480, "read as what it looks like")
        expectEqual(r.names, ["area", "cost", "zone", nil])
        form.cellEditor.selectAll(nil)
        r.window.pressDelete()
        r.tab()
        expectEqual(r.names, ["area", "zone", nil])
        expectEqual(form.focus, FieldStop(line: 1, column: 0), "Tab went to the one after it")
        expectEqual(form.cellEditor.string, "3")
    },
    test("the keyboard stays in its cell as a line comes and goes above it") {
        let r = try ValuesCardRig(values: ["area": 1, "cost": 100])
        defer { r.close() }
        expect(r.open())
        let form = try require(r.form)
        form.focus(FieldStop(line: 1, column: 0))
        r.editor.fieldWriter?.writeOwnFormula("cost * 2", ofValue: "area", on: r.note, isDone: true)
        r.landed()
        expectEqual(r.names, ["area", nil, "cost", nil])
        expectEqual(form.focus, FieldStop(line: 2, column: 0))
        r.window.type("5")
        expectEqual(r.held("cost").typed, 5)
        r.editor.fieldWriter?.put([r.note: HeldValue(typed: 2)], as: "area")
        expectEqual(r.names, ["area", "cost", nil])
        expectEqual(form.focus, FieldStop(line: 1, column: 0))
    },
    test("a formula's slip in a card is marked once the caret is past it or Return is pressed; emptied and left, what was there is back, and typing each is one step") {
        let r = try ValuesCardRig(values: ["cost": 100], formulas: ["total": "cost * 2"])
        defer { r.close() }
        expect(r.open())
        let form = try require(r.form)
        @MainActor func line() -> FormulaSay.Line? { if case .formula(let line)? = form.sheet.lines[2].cells.first?.control { line } else { nil } }
        form.focus(FieldStop(line: 2, column: 0))
        form.cellEditor.selectAll(nil)
        r.window.type("csot")
        expect(line()?.isDraft == true && line()?.wrong == nil, "still writing it")
        expectEqual(r.names, ["cost", "total", nil, nil])
        r.window.type(" * 2")
        expectEqual(line()?.wrong, 0..<4)
        expectEqual(r.names, ["cost", "total", nil, nil, nil], "what is wrong with it has a line")
        form.cellEditor.selectAll(nil)
        r.window.pressDelete()
        r.backtab()
        expectEqual(r.held("total").formula, KeptFormula(FormulaText("cost * 2")))
        expectEqual(form.focus, FieldStop(line: 1, column: 0))
        r.window.type("5")
        form.focus(FieldStop(line: 2, column: 0))
        r.window.type("1")
        expectEqual(r.editor.undoHistory.undoName, "Change Formula")
        r.editor.undo()
        expectEqual(r.held("total").typed, 5)
        expectEqual(r.editor.undoHistory.undoName, "Change Total")
    },
    test("a press on an answer struck out goes back to it; on a shape that can't change it is refused") {
        let r = try ValuesCardRig(types: [sprintID], values: ["points": 4, "doubled": 50])
        defer { r.close() }
        r.landed()
        expect(r.open())
        let form = try require(r.form)
        let cell = form.rect(of: FieldStop(line: 1, column: 0))
        let gap = NSAttributedString(string: "50", attributes: [.font: try require(form.cellEditor.font)]).size().width + 10
        form.press(at: CGPoint(x: cell.minX + gap, y: cell.midY))
        expect(r.held("doubled") == HeldValue())
        expectEqual(r.editor.undoHistory.undoName, "Use Formula")
    },
    test("VoiceOver hears a value, its answer and that it is worked out, its formula by name, and what is wrong with it") {
        let r = try ValuesCardRig(values: ["cost": 100], formulas: ["total": "cost * 2", "wrong": "csot"])
        defer { r.close() }
        r.editor.fieldWriter?.writeOwnFormula("csot", ofValue: "wrong", on: r.note, isDone: true)
        r.landed()
        expect(r.open())
        let form = try require(r.form)
        let said = (form.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }.map { ($0.accessibilityLabel() ?? "", $0.accessibilityValue() as? String ?? "", $0.accessibilityHelp() ?? "") }
        expect(said.contains { $0.0 == "total" && $0.1 == "200, worked out" }, "\(said)")
        expect(said.contains { $0.0 == "total, formula" && $0.1 == "cost * 2" }, "\(said)")
        expect(said.contains { $0.0 == "wrong, formula" && $0.2.contains("csot") }, "\(said)")
    },
])
