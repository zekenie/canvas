import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import Formulas
import Foundation
import Geometry
import LanguageModels
import Locking
import Mentions
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles
import Types

// A value a formula works out, on the shipped list with real notes and arrows: in a note being edited its row is a stop that takes
// the focus in its turn, does nothing on Return or on typing, and says which value has the keyboard (`formulaLight.focused`); in a
// note that cannot be edited, and on a type's own note, it is a part ⌥Tab reaches; VoiceOver says it with what it is.

@MainActor
private final class Shop {
    let pasteboard = NSPasteboard.withUniqueName()
    let model = ScriptedLanguageModel()
    let h: EditorHarness
    let editor: CanvasEditor
    let window: NSWindow
    let canvas: CanvasView
    let customer = ShapeID(), order = ShapeID(), placed = ShapeID(), acme = ShapeID(), initech = ShapeID()

    init() throws {
        let pasteboard = self.pasteboard, model = self.model
        h = EditorHarness { scheduler in ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, pasteboard: pasteboard, model: model) }
        editor = h.editor
        (window, canvas) = windowed(editor)
        window.isReleasedWhenClosed = false
        editor.viewportDidResize(to: CGSize(width: 1600, height: 900))
        editor.addTypeNote(#"{"type": "object", "properties": {"name": {"type": "string"}, "averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}}}"#,
                           text: "A customer has a name and the average total of its orders.", title: "Customer",
                           frame: CGRect(x: 40, y: 40, width: 260, height: 200), id: customer)
        editor.addTypeNote(#"{"type": "object", "properties": {"total": {"type": "number"}}}"#, text: "An order has a total.", title: "Order",
                           frame: CGRect(x: 40, y: 500, width: 260, height: 200), id: order)
        editor.addTypeNote(TypeSchemaProperty.starter, text: "", title: "Placed by", frame: CGRect(x: 40, y: 300, width: 200, height: 200), id: placed)
        editor.transact("Mark") { $0.update(placed) { $0[RelationshipProperty.self] = true } }
        func bound(_ id: ShapeID) -> ArrowTerminal { .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)) }
        func arrow(_ from: ShapeID, _ to: ShapeID, text: String = "", of type: ShapeID? = nil) {
            var record = ShapeRecord(Arrow(start: bound(from), end: bound(to), startArrowhead: false, endArrowhead: true))
            record.props.text = MentionText(plain: text)
            if let type { record[IsAProperty.self] = [TypeLink(type)] }
            let made = AnyShapeRecord(record)
            editor.transact { $0.insert(made) }
        }
        arrow(order, placed, text: "placed by")
        arrow(placed, customer, text: "orders")
        func note(_ id: ShapeID, of type: ShapeID, at origin: CGPoint, _ values: JSONObject) {
            var record = ShapeRecord(id: id, StickyNote(frame: CGRect(origin: origin, size: CGSize(width: 260, height: 200)), text: ""))
            record[IsAProperty.self] = [TypeLink(type)]
            record[FieldValuesProperty.self] = FieldValues(values)
            let made = AnyShapeRecord(record)
            editor.transact { $0.insert(made) }
        }
        note(acme, of: customer, at: CGPoint(x: 400, y: 40), ["name": "Acme"])
        note(initech, of: customer, at: CGPoint(x: 400, y: 400), ["name": "Initech"])
        for (total, at) in [(32.0, 700.0), (65, 960)] {
            let id = ShapeID()
            note(id, of: order, at: CGPoint(x: 800, y: at), ["total": .number(total)])
            arrow(id, acme, of: placed)
        }
        editor.selectedShapeIDs = []
        settle()
    }

    func settle() {
        for _ in 0..<100 {
            h.scheduler.advance(by: .zero)
            if editor.formulas?.isBusy != true { break }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    func close() {
        window.close()
        pasteboard.releaseGlobally()
    }

    var rowsView: RowsView? { canvas.descendants(RowsView.self).first }

    func row(_ name: String, of note: ShapeID) throws -> ShownRow {
        try require(editor.rowBook?.rows(of: note).first { $0.name == name }, "a row \(name)")
    }

    /// The note edited, with the caret in the row's value.
    func edit(_ note: ShapeID, row name: String) throws {
        let row = try row(name, of: note)
        editor.selection = note
        expect(editor.beginEditing(note, at: CGPoint(x: row.valueRect.minX + 6, y: row.rect.midY)))
        h.scheduler.advance(by: .zero)
    }
}

@MainActor let formulaRowsShippedTests = Suite("The rows of formulas, shipped", [
    test("in a note being edited the answer is a stop: Tab reaches it, Return is the light's, a value typed on it goes over it, and it says which value has the keyboard") {
        let s = try Shop()
        defer { s.close() }
        try s.edit(s.acme, row: "name")
        let driver = KeyDriver(s.window)
        expectEqual(s.rowsView?.focusedRow, "name")
        expect(s.editor.formulaLight?.focused == nil)
        driver.send(.tab)
        expectEqual(s.rowsView?.focusedRow, "average order")
        expectEqual(s.editor.formulaLight?.focused, FormulaCell(s.acme, "averageOrder"))
        let before = s.editor.document[s.acme]?[FieldValuesProperty.self]
        var pressed: [FormulaCell] = []
        s.editor.formulaLight?.presses = { cell in pressed.append(cell); return true }
        driver.send(.return)
        expectEqual(pressed, [FormulaCell(s.acme, "averageOrder")], "Return is the light's to answer")
        expectEqual(s.editor.editingShapeID, s.acme, "Return does nothing to a value worked out: editing goes on")
        s.window.type("7")
        s.h.scheduler.advance(by: .zero)
        expectEqual(s.editor.document[s.acme]?[FieldValuesProperty.self]?["averageOrder"], 7, "a digit typed on it starts a value over it")
        driver.send(.tab)
        expectEqual(s.rowsView?.focusedRow, "average order", "the answer struck out beside it is the stop after it")
        driver.send(.return)
        expectEqual(s.editor.document[s.acme]?[FieldValuesProperty.self], before, "Return on that goes back to the type's")
        driver.send(.tab)
        expectEqual(s.rowsView?.focusedRow, "average order", "the pill that says its formula is the stop after the answer")
        driver.send(.tab)
        expectEqual(s.rowsView?.focusedRow, "orders")
        expect(s.editor.formulaLight?.focused == nil, "the keyboard left it")
        driver.send(.backTab)
        expectEqual(s.rowsView?.focusedRow, "average order", "⇧Tab comes back to the pill")
        driver.send(.backTab)
        expectEqual(s.editor.formulaLight?.focused, FormulaCell(s.acme, "averageOrder"))
        driver.send(.escape)
        expect(s.editor.formulaLight?.focused == nil, "editing ended")
    },
    test("an answer that lands while its note is edited is the row's new answer, and the stop keeps the keyboard") {
        let s = try Shop()
        defer { s.close() }
        try s.edit(s.acme, row: "name")
        KeyDriver(s.window).send(.tab)
        let cell = FormulaCell(s.acme, "averageOrder")
        expectEqual(s.editor.formulaLight?.focused, cell)
        let order = try require(s.editor.document.shapes.first { $0[FieldValuesProperty.self]?["total"] == .number(32) }?.id)
        s.editor.transact("Type") { $0.update(order) { $0[FieldValuesProperty.self] = FieldValues(["total": 100]) } }
        s.settle()
        expectEqual(try s.row("average order", of: s.acme).content, .worked(.value("82.5")))
        expectEqual(s.rowsView?.focusedRow, "average order")
        expectEqual(s.editor.formulaLight?.focused, cell)
        expectEqual(s.editor.editingShapeID, s.acme)
    },
    test("← and → on the answer with the keyboard go to the names its formula reads, and stop there where the light has none") {
        let s = try Shop()
        defer { s.close() }
        try s.edit(s.acme, row: "name")
        let driver = KeyDriver(s.window)
        driver.send(.tab)
        var steps: [Int] = []
        s.editor.formulaLight?.steps = { offset in steps.append(offset); return true }
        driver.send(.right)
        driver.send(.left)
        expectEqual(steps, [1, -1])
        expectEqual(s.rowsView?.focusedRow, "average order", "the keys did not move the focus")
    },
    test("in a note that cannot be edited the answer is a part ⌥Tab reaches, named for VoiceOver, that changes nothing when pressed; ← and → are the light's") {
        let s = try Shop()
        defer { s.close() }
        s.editor.lock([s.acme])
        s.settle()
        let part = try require(s.editor.shapeParts(of: s.acme).first { $0.id == AnyHashable(FormulaCell(s.acme, "averageOrder")) }, "a part for the answer")
        expectEqual(part.title, "average order, 48.5, worked out")
        let before = s.editor.document
        var pressed: [FormulaCell] = []
        s.editor.formulaLight?.presses = { cell in pressed.append(cell); return false }
        part.press(s.editor)
        expectEqual(s.editor.document, before)
        expectEqual(pressed, [FormulaCell(s.acme, "averageOrder")], "a press is the light's to answer")
        var steps: [Int] = []
        s.editor.formulaLight?.steps = { offset in steps.append(offset); return offset > 0 }
        expect(part.adjust?(s.editor, PartStep(direction: CGPoint(x: 1, y: 0))) == true)
        expect(part.adjust?(s.editor, PartStep(direction: CGPoint(x: -1, y: 0))) == false, "no name that way: the key goes on")
        expect(part.adjust?(s.editor, PartStep(direction: CGPoint(x: 0, y: 1))) == false)
        expectEqual(steps, [1, -1])
    },
    test("a type's note has its formula as a part, named with the formula, and its place is the formula's") {
        let s = try Shop()
        defer { s.close() }
        let part = try require(s.editor.shapeParts(of: s.customer).first { $0.id == AnyHashable(FormulaCell(s.customer, "averageOrder", .formula)) }, "a part for the formula")
        expectEqual(part.title, "average order, worked out: avg(orders.total)")
        expectEqual(part.rect, s.editor.formulaPlace(of: FormulaCell(s.customer, "averageOrder", .formula)))
    },
    test("VoiceOver: the row is named for its field and says the answer and that it is worked out; a note with nothing to average says so") {
        let s = try Shop()
        defer { s.close() }
        try s.edit(s.acme, row: "name")
        let children = (s.rowsView?.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityProtocol }
        let row = try require(children.first { AccessibilityProbe.label(of: $0) == "average order" })
        expectEqual(AccessibilityProbe.value(of: row), "48.5, worked out")
        KeyDriver(s.window).send(.tab)
        let focused = try require(s.rowsView?.accessibilityFocusedUIElement as? NSAccessibilityProtocol)
        expectEqual(AccessibilityProbe.label(of: focused), "average order")
        s.window.pressEscape()
        try s.edit(s.initech, row: "name")
        let other = (s.rowsView?.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityProtocol }
        expectEqual(AccessibilityProbe.value(of: try require(other.first { AccessibilityProbe.label(of: $0) == "average order" })), "no orders, worked out")
    },
    test("the pointer on the answer in a note being edited says so (hoveredSpot), and off it the spot goes") {
        let s = try Shop()
        defer { s.close() }
        try s.edit(s.acme, row: "name")
        let rows = try require(s.rowsView)
        rows.updateTrackingAreas()
        expect(rows.trackingAreas.contains { $0.owner === rows && $0.options.contains(.mouseMoved) && $0.options.contains(.mouseEnteredAndExited) }, "the window tells the view where the pointer is")
        let row = try s.row("average order", of: s.acme)
        @MainActor func move(to world: CGPoint) {
            let point = s.canvas.convert(s.editor.camera.toView(world), to: nil)
            rows.mouseMoved(with: s.window.mouse(.mouseMoved, at: CGPoint(x: point.x, y: s.window.contentView!.frame.height - point.y), time: 1))
        }
        move(to: CGPoint(x: row.valueRect.minX + 12, y: row.rect.midY))
        expectEqual(s.editor.hoveredSpot?.id.base as? FormulaCell, FormulaCell(s.acme, "averageOrder"))
        move(to: CGPoint(x: row.nameRect.minX + 3, y: row.rect.midY))
        expect(s.editor.hoveredSpot?.id.base is FormulaCell == false, "off the answer the spot is no answer's")
        expectEqual(s.editor.hoveredSpot?.shape, s.acme, "but it is still the note's rows, which keep what is lit for the answer while the pointer goes to its pill")
        rows.mouseExited(with: s.window.mouse(.mouseMoved, at: .zero, time: 2))
        expect(s.editor.hoveredSpot == nil, "and off the rows it goes")
    },
    test("in a note being edited the pill that says the answer's formula is the stop after it: Return opens the formula over the pill, Escape and ⇧Tab come back, and VoiceOver says it") {
        let s = try Shop()
        defer { s.close() }
        try s.edit(s.acme, row: "name")
        let driver = KeyDriver(s.window)
        let answer = FormulaCell(s.acme, "averageOrder")
        driver.send(.tab)
        expect(s.editor.formulaLight?.pillFocused == false, "on the answer, not the pill")
        driver.send(.tab)
        expectEqual(s.rowsView?.focusedRow, "average order")
        expect(s.editor.formulaLight?.pillFocused == true, "the pill shows it has the keyboard")
        expectEqual(s.editor.formulaLight?.focused, answer, "the answer stays lit")
        let said = try require(s.rowsView?.accessibilityFocusedUIElement as? NSAccessibilityProtocol)
        expectEqual(AccessibilityProbe.label(of: said), "Formula of average order, avg(orders.total)")
        driver.send(.return)
        s.h.scheduler.advance(by: .zero)
        expect(s.editor.card != nil || s.editor.formulaLight?.writing != nil, "Return opens the formula")
        expectEqual(s.editor.document[s.customer]?[TypeSchemaProperty.self]?.text.contains("avg(orders.total)"), true)
        s.window.pressEscape()
        s.h.scheduler.advance(by: .zero)
        expect(s.editor.card == nil)
        expectEqual(s.editor.editingShapeID, s.acme, "Escape out of the field is one level")
        expect(s.editor.formulaLight?.pillFocused == true, "the keyboard is back on the pill")
        driver.send(.escape)
        expect(s.editor.formulaLight?.pillFocused == false, "Escape goes back to the answer")
        expectEqual(s.editor.formulaLight?.focused, answer)
        expectEqual(s.editor.editingShapeID, s.acme)
        driver.send(.tab)
        driver.send(.space)
        s.h.scheduler.advance(by: .zero)
        expect(s.editor.card != nil, "Space opens it too")
        driver.send(.tab)
        s.h.scheduler.advance(by: .zero)
        expect(s.editor.card == nil)
        expectEqual(s.rowsView?.focusedRow, "orders", "Tab out of the field goes on to what came after the answer")
        driver.send(.backTab)
        expect(s.editor.formulaLight?.pillFocused == true, "and ⇧Tab to the pill again")
    },
    test("a formula that cannot be changed keeps its Return's shake in the rows, and an answer with no formula has no stop after it") {
        let s = try Shop()
        defer { s.close() }
        s.editor.lock([s.customer])
        s.settle()
        try s.edit(s.acme, row: "name")
        let driver = KeyDriver(s.window)
        driver.send(.tab)
        driver.send(.tab)
        expect(s.editor.formulaLight?.pillFocused == true)
        driver.send(.return)
        s.h.scheduler.advance(by: .zero)
        expect(s.editor.card == nil && s.editor.formulaLight?.writing == nil, "a locked type's formula does not open")
        s.h.scheduler.advance(by: .milliseconds(16))
        expect(s.editor.drawingOffset(of: s.customer) != .zero, "the type shakes")
        expect(s.editor.formulaLight?.pillFocused == true, "the keyboard stays on the pill")
        s.window.pressEscape()
        s.window.pressEscape()
        try s.edit(s.initech, row: "name")
        driver.send(.tab)
        expect(s.editor.formulaLight?.pillWords(of: FormulaCell(s.initech, "name")) == nil, "a typed value has no formula")
        driver.send(.tab)
        driver.send(.tab)
        expect(s.editor.formulaLight?.pillFocused == false)
    },
    test("in a note that cannot be edited the pill is the part right after the answer: ⌥Tab goes on to it, ⌥⇧Tab and Escape come back, and VoiceOver says it") {
        let s = try Shop()
        defer { s.close() }
        s.editor.lock([s.acme])
        s.settle()
        s.editor.selection = s.acme
        let answer = AnyHashable(FormulaCell(s.acme, "averageOrder")), pill = AnyHashable(FormulaPillStop(FormulaCell(s.acme, "averageOrder")))
        @MainActor func land() {
            s.h.scheduler.advance(by: .zero)
            for _ in 0..<10 {
                s.h.scheduler.advance(by: .milliseconds(50))
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            }
        }
        for _ in 0..<10 where s.editor.focusedPart?.id != answer {
            s.editor.focusAdjacentPart(.next)
            land()
        }
        expectEqual(s.editor.focusedPart?.id, answer)
        let parts = s.editor.shapeParts(of: s.acme).map(\.id)
        expectEqual(parts[(parts.firstIndex(of: answer) ?? 0) + 1], pill, "the pill follows the answer")
        s.editor.focusAdjacentPart(.next)
        land()
        expectEqual(s.editor.focusedPart?.id, pill)
        expectEqual(s.editor.focusedPart?.title, "Formula of average order, avg(orders.total)")
        s.editor.focusAdjacentPart(.previous)
        expectEqual(s.editor.focusedPart?.id, answer, "⌥⇧Tab undoes ⌥Tab")
        land()
        s.editor.focusAdjacentPart(.next)
        land()
        KeyDriver(s.window).send(.escape)
        expectEqual(s.editor.focusedPart?.id, answer, "Escape is one level out")
        expectEqual(s.editor.selection, s.acme)
    },
])
