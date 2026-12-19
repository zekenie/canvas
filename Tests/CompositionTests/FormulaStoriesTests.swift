import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Frames
import Geometry
import LanguageModels
import Mentions
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles
import Types

// Two boards a person puts numbers on, on the shipped app in a window: a trip, whose notes have no type and get a cost each, and two
// sprints, whose type says what their points come to. Each is gone through with the mouse, then with keys alone, and both ways end in
// the same file.

/// The app over a board, driven by what a person has: the pointer, on what the board shows, and the keyboard.
@MainActor
final class Story {
    private let pasteboard = NSPasteboard.withUniqueName()
    let scheduler = ManualScheduler()
    let editor: CanvasEditor
    let window: NSWindow
    let canvas: CanvasView
    var ids: [String: ShapeID] = [:]
    private var time: TimeInterval = 100

    init() {
        editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, pasteboard: pasteboard, model: ScriptedLanguageModel())
        (window, canvas) = windowed(editor)
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 1_240, height: 760))
        editor.viewportDidResize(to: CGSize(width: 1_240, height: 760))
        window.makeFirstResponder(canvas)
    }

    func close() {
        window.close()
        pasteboard.releaseGlobally()
    }

    // MARK: What is on the board

    func id(_ title: String) throws -> ShapeID { try require(ids[title], "a shape \(title)") }

    func add<P: ShapeProps>(_ title: String, _ props: P, change: (inout ShapeRecord<P>) -> Void = { _ in }) {
        var record = ShapeRecord(id: Self.id(ids.count), props)
        change(&record)
        ids[title] = record.id
        editor.transact { $0.insert(record) }
    }

    /// A note that says only what it is called, as tall as somebody made it.
    func note(_ title: String, _ frame: CGRect) { add(title, StickyNote(frame: frame, text: MentionText(plain: title), givenHeight: frame.height)) }

    func note(_ title: String, of type: String, _ frame: CGRect, _ values: JSONObject, in container: String) throws {
        let type = try id(type)
        add(title, StickyNote(frame: frame, givenHeight: frame.height)) {
            $0[TitleProperty.self] = title
            $0[IsAProperty.self] = [TypeLink(type)]
            $0[FieldValuesProperty.self] = FieldValues(values)
        }
        let (note, holder) = (try id(title), try id(container))
        editor.transact { $0.setContainer(note, to: holder) }
    }

    func type(named title: String, _ schema: String, _ frame: CGRect) {
        ids[title] = Self.id(ids.count)
        editor.addTypeNote(schema, text: "", title: title, frame: frame, id: ids[title]!)
    }

    func frame(_ title: String, of type: String, _ rect: CGRect, _ values: JSONObject) throws {
        var record = ShapeRecord(id: Self.id(ids.count), Frame(frame: rect))
        record[TitleProperty.self] = title
        record[IsAProperty.self] = [TypeLink(try id(type))]
        record[FieldValuesProperty.self] = FieldValues(values)
        ids[title] = record.id
        editor.transact { $0.insert(record) }
    }

    func arrow(_ from: String, _ to: String) throws {
        func end(_ id: ShapeID) -> ArrowTerminal { .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)) }
        let record = ShapeRecord(id: Self.id(ids.count), Arrow(start: end(try id(from)), end: end(try id(to)), startArrowhead: false, endArrowhead: true))
        ids["\(from) → \(to)"] = record.id
        editor.transact { $0.insert(record) }
    }

    /// Ids of its own, so that the same board made twice is the same file.
    private static func id(_ n: Int) -> ShapeID { ShapeID(UUID(uuidString: String(format: "57024E00-0000-4000-8000-%012X", n + 1))!) }

    /// The board as it stands is the one it starts as: nothing is there to undo.
    func begin() {
        editor.replaceDocument(with: editor.document)
        editor.selection = nil
        settle()
    }

    // MARK: The pointer

    func mouse(_ type: NSEvent.EventType, at point: CGPoint) {
        time += 0.02
        scheduler.advance(by: .milliseconds(20))
        // As the window hands it: to the view the point is in (a note being edited, the field), else to the canvas.
        let view = canvas.hitTest(canvas.convert(point, to: canvas.superview)) ?? canvas
        let event = window.mouse(type, at: point, time: time)
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseUp: view.mouseUp(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        default: view.mouseMoved(with: event)
        }
    }

    func point(_ cell: FormulaCell) throws -> CGPoint {
        let place = try require(editor.formulaPlace(of: cell), "\(cell.content) of \(cell.slot) stands nowhere")
        return editor.camera.toView(CGPoint(x: place.midX, y: place.midY))
    }

    func click(at point: CGPoint) {
        mouse(.mouseMoved, at: point)
        // A click alone, after the last: no double-click of two that happen to be near.
        time += 1
        scheduler.advance(by: .seconds(1))
        mouse(.leftMouseDown, at: point)
        mouse(.leftMouseUp, at: point)
        settle()
    }

    /// The pointer on what stands somewhere, until what it was worked out from is lit and its formula said.
    func rest(_ title: String, _ slot: String) throws {
        mouse(.mouseMoved, at: try point(FormulaCell(try id(title), slot)))
        for _ in 0..<4 {
            scheduler.advance(by: .milliseconds(200))
            spinRunLoop(until: { self.editor.formulaFaces?.isWorking != true })
        }
    }

    /// A click on what stands somewhere: a value, its name, the line that adds one.
    func click(_ title: String, _ slot: String = "", _ content: FormulaCell.Content = .value) throws {
        click(at: try point(FormulaCell(try id(title), slot, content)))
    }

    /// The line the next value of a shape is written on, opened by the mouse: a click on it, after the values the shape has, or Add Value in
    /// the menu of one that has none, which shows no line.
    func clickAdd(_ title: String) throws {
        let shape = try id(title), record = try require(editor.document[shape])
        guard editor.fieldBook?.offersNewValue(on: record) == true else { return try choose("Add Value", on: title) }
        let place = try require(editor.formulaPlace(of: FormulaCell(shape, "", .new)), "\(title) has no place for another value")
        // On its words, at its start: its middle is where the bottom handle of a note selected already is.
        click(at: editor.camera.toView(CGPoint(x: place.minX + 30, y: place.midY)))
    }

    /// An item of a shape's menu, chosen: the menu a secondary click on the shape's words opens.
    func choose(_ item: String, on title: String) throws {
        let frame = try require(editor.shapeContext.frame(of: try id(title)))
        let point = editor.camera.toView(CGPoint(x: frame.minX + 24, y: frame.minY + 24))
        mouse(.mouseMoved, at: point)
        time += 1
        try require(canvas.menu(for: window.mouse(.rightMouseDown, at: point, time: time)), "\(title) has a menu").choose(item)
        settle()
    }

    /// The board with nothing on it under the pointer, clicked.
    func clickAway() { click(at: CGPoint(x: 1_225, y: 745)) }

    func drag(_ title: String, by offset: CGVector) throws {
        let frame = try require(editor.shapeContext.frame(of: try id(title)))
        // By its foot, which says nothing.
        let from = editor.camera.toView(CGPoint(x: frame.midX, y: frame.maxY - 5))
        mouse(.mouseMoved, at: from)
        mouse(.leftMouseDown, at: from)
        for step in 1...10 { mouse(.leftMouseDragged, at: CGPoint(x: from.x + offset.dx * CGFloat(step) / 10, y: from.y + offset.dy * CGFloat(step) / 10)) }
        mouse(.leftMouseUp, at: CGPoint(x: from.x + offset.dx, y: from.y + offset.dy))
        settle()
    }

    // MARK: The keyboard

    func press(_ chords: Chord...) {
        for chord in chords {
            time += 0.05
            scheduler.advance(by: .milliseconds(50))
            window.press(chord)
            settle()
        }
    }

    func type(_ text: String) {
        window.type(text)
        settle()
    }

    /// Edit ▸ Select All, for whatever has the keyboard.
    func selectAll() throws {
        try require(window.firstResponder as? NSTextView, "a text has the keyboard").selectAll(nil)
        settle()
    }

    /// Tab, from shape to shape, until this one is selected.
    func walk(to title: String) throws {
        let goal = try id(title)
        for _ in 0..<(ids.count + 1) where editor.selection != goal { press(.tab) }
        expectEqual(editor.selection, goal, "Tab comes to \(title)")
    }

    /// ⌥Tab, from part to part of the shape selected, until the keyboard is on this one.
    func walk(to cell: FormulaCell) {
        for _ in 0..<24 where editor.focusedPart?.id != AnyHashable(cell) { press(.optionTab) }
        expectEqual(editor.focusedPart?.id, AnyHashable(cell), "⌥Tab comes to \(cell.content) of \(cell.slot)")
    }

    /// Escape until nothing is written or edited.
    func out() {
        for _ in 0..<6 where editor.formulaLight?.writing != nil || editor.editingShapeID != nil { press(.escape) }
        expect(editor.formulaLight?.writing == nil && editor.editingShapeID == nil, "Escape comes out")
    }

    // MARK: What it says

    /// The scheduler's next turn, the window's, and every answer.
    func settle() {
        for _ in 0..<200 {
            scheduler.advance(by: .milliseconds(10))
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
            if editor.formulas?.isBusy != true { break }
        }
        canvas.layoutSubtreeIfNeeded()
        scheduler.advance(by: .zero)
    }

    /// A shape's values as a line of them reads.
    func says(_ title: String) throws -> [String] {
        let book = try require(editor.fieldBook), record = try require(editor.document[try id(title)])
        return SaidValue.inALine(book.said(of: record)).map { value in
            let words = switch value.words {
            case .typed(let text): " \(text)"
            case .box(let on): on ? " yes" : " no"
            case .worked(let worked): " = \(Self.said(worked))"
            case .draft(let text): " \(text) (draft)"
            case .nothing: ""
            }
            return (value.name.isEmpty ? "?" : value.name) + words + (value.covered.map { " (\($0))" } ?? "")
        }
    }

    private static func said(_ worked: Worked) -> String {
        switch worked {
        case .value(let text): text
        case .box(let on): on ? "yes" : "no"
        case .nothing(let text): text
        case .trouble(let short, _, _): short
        case .coming: "…"
        }
    }

    func costs(_ titles: String...) throws -> [String] { try titles.map { try says($0).joined(separator: ", ") } }

    func steps(back count: Int) {
        for _ in 0..<count { editor.undo() }
        settle()
    }
}

/// What a file says, for two ways of coming to it to be the same: every shape as it is kept, in order, but for the index that keeps it there,
/// which is made up anew each time, and the versions of what the file holds, which come with the first value.
@MainActor private func kept(_ story: Story) throws -> [String] {
    let text = String(decoding: try BoardCodec(registry: story.editor.registry).encode(story.editor.file), as: UTF8.self)
    let file = try require(try JSON(text: text).objectValue, text)
    return try require(file["shapes"]?.arrayValue).map { shape in
        guard case .object(var members) = shape else { return shape.compactText }
        members["index"] = nil
        return JSON.object(members).compactText
    }
}

// MARK: The trip

private let things = ["Flights", "Hotel", "Food", "Insurance"]

extension Story {
    static func trip() throws -> Story {
        let s = Story()
        for (n, title) in things.enumerated() { s.note(title, CGRect(x: 60, y: 40 + 155 * CGFloat(n), width: 210, height: 117)) }
        s.note("Total", CGRect(x: 500, y: 272, width: 210, height: 117))
        s.note("Each of us", CGRect(x: 900, y: 272, width: 210, height: 117))
        for title in things { try s.arrow(title, "Total") }
        try s.arrow("Total", "Each of us")
        s.begin()
        return s
    }
}

@MainActor private func tripStandsComplete(_ s: Story) throws {
    expectEqual(try s.costs("Flights", "Hotel", "Food", "Insurance", "Total", "Each of us"),
                ["cost 1480", "cost = 420", "cost = 360", "", "cost = 2260", "cost = 565"])
}

// MARK: The sprints

extension Story {
    static func sprints() throws -> Story {
        let s = Story()
        s.type(named: "Sprint", #"{"type": "object", "properties": {"capacity": {"type": "number"}, "points": {"type": "number", "x-canvas-formula": "sum(inside.points)"}}}"#,
               CGRect(x: 40, y: 56, width: 250, height: 120))
        s.type(named: "Task", #"{"type": "object", "properties": {"points": {"type": "number"}, "done": {"type": "boolean"}}}"#, CGRect(x: 40, y: 256, width: 240, height: 120))
        s.type(named: "Bug", #"{"type": "object", "properties": {"severity": {"type": "number"}, "points": {"type": "number", "x-canvas-formula": "severity * 2"}, "done": {"type": "boolean"}}}"#,
               CGRect(x: 40, y: 466, width: 240, height: 120))
        try s.frame("Sprint 12", of: "Sprint", CGRect(x: 330, y: 56, width: 480, height: 570), ["capacity": 22])
        try s.frame("Sprint 13", of: "Sprint", CGRect(x: 850, y: 56, width: 290, height: 570), ["capacity": 22])
        for (title, points, done, frame, x, y) in [("Fix login", 5.0, false, "Sprint 12", 362.0, 112.0), ("CSV export", 3, false, "Sprint 12", 586, 112),
                                                   ("Search", 8, false, "Sprint 12", 362, 288), ("Invites", 2, true, "Sprint 12", 586, 288),
                                                   ("Billing page", 8, false, "Sprint 13", 897, 112)] {
            try s.note(title, of: "Task", CGRect(x: x, y: y, width: 196, height: 110), ["points": .number(points), "done": .bool(done)], in: frame)
        }
        for (title, severity, frame, x, y) in [("Crash on save", 3.0, "Sprint 12", 362.0, 464.0), ("Flicker", 1, "Sprint 13", 897, 288)] {
            try s.note(title, of: "Bug", CGRect(x: x, y: y, width: 196, height: 110), ["severity": .number(severity), "done": false], in: frame)
        }
        s.begin()
        return s
    }
}

@MainActor let formulaStoriesTests = Suite("Formulas on a board somebody puts together, shipped", [
    test("a trip, by the mouse: a cost on each note where it stands, its name offered after the first, the total and each share following, each value one step of ⌘Z") {
        let s = try Story.trip()
        defer { s.close() }
        let empty = try kept(s)
        // A name and what it is, typed as they read.
        try s.clickAdd("Flights")
        s.type("cost 1480")
        s.press(.return, .escape)
        expectEqual(try s.says("Flights"), ["cost 1480"])
        // The name the board used last is there already.
        try s.clickAdd("Hotel")
        s.type("=3 * 140")
        s.press(.return, .escape)
        expectEqual(try s.says("Hotel"), ["cost = 420"])
        try s.clickAdd("Food")
        s.type("=4 * 3 * 30")
        s.clickAway()
        expectEqual(try s.says("Food"), ["cost = 360"], "a click elsewhere keeps it")
        // Total, which four arrows point at; Insurance has no cost, and adds nothing.
        try s.clickAdd("Total")
        s.type("=sum(incoming.cost)")
        s.press(.return, .escape)
        expectEqual(try s.says("Total"), ["cost = 2260"])
        try s.clickAdd("Each of us")
        s.type("=incoming.cost / 4")
        s.press(.return, .escape)
        try tripStandsComplete(s)
        // A cheaper flight, typed over the one there: a value typed on a note is edited in its row, the caret where it was clicked.
        try s.click("Flights", "cost")
        try s.selectAll()
        s.type("940")
        s.press(.return, .escape)
        expectEqual(try s.costs("Flights", "Total", "Each of us"), ["cost 940", "cost = 1720", "cost = 430"])
        s.editor.undo()
        s.settle()
        try tripStandsComplete(s)
        s.steps(back: 5)
        expectEqual(try kept(s), empty, "five values, five steps")
        expect(!s.editor.canUndo)
        for _ in 0..<5 { s.editor.redo() }
        s.settle()
        try tripStandsComplete(s)
    },
    test("the same trip, by keys alone, ends in the same file") {
        let byMouse = try Story.trip(), s = try Story.trip()
        defer { byMouse.close(); s.close() }
        for (title, line) in [("Flights", "cost 1480"), ("Hotel", "=3 * 140"), ("Food", "=4 * 3 * 30"), ("Total", "=sum(incoming.cost)"), ("Each of us", "=incoming.cost / 4")] {
            try byMouse.clickAdd(title)
            byMouse.type(line)
            byMouse.press(.return, .escape)
        }
        try tripStandsComplete(byMouse)
        // A value, said in the command bar; a formula, from = on the note itself.
        try s.walk(to: "Flights")
        s.press(Chord("/"))
        s.type("value cost 1480")
        s.press(.return)
        s.out()
        expectEqual(try s.says("Flights"), ["cost 1480"])
        expectEqual(s.editor.selection, try s.id("Flights"), "the note is still the one selected")
        for (title, formula) in [("Hotel", "3 * 140"), ("Food", "4 * 3 * 30"), ("Total", "sum(incoming.cost)"), ("Each of us", "incoming.cost / 4")] {
            try s.walk(to: title)
            s.press(Chord("="))
            s.type(formula)
            s.press(.return)
            s.out()
            expectEqual(s.editor.selection, try s.id(title), "the note it was begun on is still the one selected")
        }
        try tripStandsComplete(s)
        expectEqual(try kept(s), try kept(byMouse))
    },
    test("a name typed over follows everywhere: on that note alone, or on the others that go by it, formulas and all, one step") {
        let s = try Story.trip()
        defer { s.close() }
        for (title, line) in [("Flights", "cost 1480"), ("Hotel", "=3 * 140"), ("Total", "=sum(incoming.cost)"), ("Each of us", "=incoming.cost / 4")] {
            try s.clickAdd(title)
            s.type(line)
            s.press(.return, .escape)
        }
        let before = try kept(s)
        try s.click("Flights", "cost", .name)
        s.type("price")
        s.press(.return)
        // The list is open: on all of them, or here alone.
        s.press(.return)
        expectEqual(try s.costs("Flights", "Hotel", "Total", "Each of us"), ["price 1480", "price = 420", "price = 1900", "price = 475"])
        expectEqual(s.editor.document[try s.id("Total")]?[FormulasProperty.self]?["price"]?.formula?.text, "sum(incoming.price)")
        while s.editor.canUndo, try kept(s) != before { s.editor.undo() }
        expectEqual(try kept(s), before)
        try s.click("Flights", "cost", .name)
        s.type("price")
        s.press(.return, .down, .return)
        expectEqual(try s.costs("Flights", "Hotel", "Total"), ["price 1480", "cost = 420", "cost = 420"], "Total adds up what is called cost")
    },
    test("two sprints, by the mouse: a task dragged across, points typed over and given back, the formula changed for both where it stands") {
        let s = try Story.sprints()
        defer { s.close() }
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 24, capacity 22", "points = 10, capacity 22"])
        try s.drag("Search", by: CGVector(dx: 535, dy: 164))
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 16, capacity 22", "points = 18, capacity 22"])
        // Typed over in the frame's tab: for that sprint alone.
        try s.click("Sprint 13", "points")
        s.type("20")
        s.press(.return)
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 16, capacity 22", "points 20 (18), capacity 22"])
        let sprint = try s.id("Sprint")
        expectEqual(s.editor.formulas?.shapes(over: sprint, "points"), [try s.id("Sprint 13")])
        // What it stands over, struck out beside it: a click goes back.
        try s.click("Sprint 13", "points", .covered)
        expectEqual(try s.says("Sprint 13"), ["points = 18", "capacity 22"])
        // The formula on the type, for both; the answers follow as it is typed.
        try s.click("Sprint", "points", .formula)
        try s.selectAll()
        s.type("sum(inside[not done].points)")
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 14, capacity 22", "points = 18, capacity 22"], "Invites is done")
        s.press(.return)
        expectEqual(s.editor.formulaLight?.writing, nil)
        // Over both, then both given back at once from the type's count.
        for title in ["Sprint 12", "Sprint 13"] {
            try s.click(title, "points")
            s.type("5")
            s.press(.return)
        }
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points 5 (14), capacity 22", "points 5 (18), capacity 22"])
        try s.click("Sprint", "points", .overs)
        s.press(.return)
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 14, capacity 22", "points = 18, capacity 22"])
    },
    test("the same sprints, by keys alone") {
        let s = try Story.sprints()
        defer { s.close() }
        let sprint = try s.id("Sprint"), twelve = try s.id("Sprint 12")
        try s.walk(to: "Sprint 12")
        s.walk(to: FormulaCell(twelve, "points"))
        s.press(.return)
        s.type("20")
        s.press(.return)
        expectEqual(try s.says("Sprint 12"), ["points 20 (24)", "capacity 22"])
        s.out()
        // Emptied, it gives way to the answer it stood over.
        s.walk(to: FormulaCell(twelve, "points"))
        s.press(.return, .delete, .return)
        expectEqual(try s.says("Sprint 12"), ["points = 24", "capacity 22"])
        s.out()
        try s.walk(to: "Sprint")
        s.walk(to: FormulaCell(sprint, "points", .formula))
        s.press(.return)
        try s.selectAll()
        s.type("sum(inside[not done].points)")
        s.press(.return)
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 22, capacity 22", "points = 10, capacity 22"])
        s.out()
    },
    test("a value typed on the answer the keys came to (Return opens the field, Return ends it): one step of ⌘Z brings the answer back") {
        let s = try Story.sprints()
        defer { s.close() }
        let twelve = try s.id("Sprint 12")
        try s.walk(to: "Sprint 12")
        s.walk(to: FormulaCell(twelve, "points"))
        s.press(.return)
        s.type("50")
        s.press(.return)
        expectEqual(try s.says("Sprint 12"), ["points 50 (24)", "capacity 22"])
        s.out()
        s.editor.undo()
        s.settle()
        expectEqual(try s.says("Sprint 12"), ["points = 24", "capacity 22"])
        expect(!s.editor.canUndo)
    },
    test("half a formula stays as it was left, and the board goes on with the one before") {
        let s = try Story.sprints()
        defer { s.close() }
        try s.click("Sprint", "points", .formula)
        try s.selectAll()
        s.type("sum(inside.poi")
        expectEqual(try s.says("Sprint 12"), ["points = 24", "capacity 22"], "the last one that read goes on")
        s.clickAway()
        expectEqual(try s.says("Sprint 12"), ["points = 24", "capacity 22"])
        @MainActor func schema() throws -> String { try require(s.editor.document[try s.id("Sprint")]?[TypeSchemaProperty.self]?.text) }
        let left = try schema()
        expect(left.contains("sum(inside.points)") && left.contains("x-canvas-draft") && left.contains(#"sum(inside.poi""#), left)
        // Opened again it is where it was left; finished, it is the formula.
        try s.click("Sprint", "points", .formula)
        s.type("nts) * 2")
        s.press(.return)
        expectEqual(try s.says("Sprint 12"), ["points = 48", "capacity 22"])
        expect(!(try schema()).contains("x-canvas-draft"))
        s.out()
    },
    test("a name the note has already: the line says so and stays open, and what was typed is kept under no name until it has one") {
        let s = try Story.trip()
        defer { s.close() }
        try s.clickAdd("Flights")
        s.type("cost 1480")
        s.press(.return)
        s.type("cost 3")
        s.press(.return)
        expect(s.editor.formulaLight?.writing != nil, "the field is open")
        expectEqual(s.editor.inPlaceWriting?.listed, ["It has a cost already."])
        s.out()
        expectEqual(try s.says("Flights").sorted(), ["? 3 (draft)", "cost 1480"], "what it has is as it was")
        // The line opens with what was left, the keyboard where its name goes.
        try s.clickAdd("Flights")
        s.type("seats")
        s.press(.return)
        s.out()
        expectEqual(try s.says("Flights"), ["cost 1480", "seats 3"])
    },
])
