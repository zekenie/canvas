import AppKit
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
import Neighbors
import Selection
import ShippedTesting
import TestKit
import Titles
import Types

// Three boards with formulas, on real notes, frames and arrows, for what rests on an answer: the orders of three customers (each
// customer's average of what its orders come to), two sprints (a frame's points, the sum of what its tasks and bugs have) and a plan
// (a step ends as many days after the last of those before it as it takes). Their types have no words, so no model is asked for any.
// And the app over one of them, on a manual clock (`FormulaTable`).

/// What a board's shapes are called here, to its ids.
typealias ShapesByName = [String: ShapeID]

private func typeID(_ n: Int) -> ShapeID { ShapeID(UUID(uuidString: String(format: "0E5B1F%02X-0000-4000-8000-0000000000%02X", n, n))!) }

extension CanvasEditor {
    /// A relationship type from one type to another: `from` is the row its start gets, `to` the row its end gets.
    private func formulaRelation(_ id: ShapeID, _ title: String, _ start: ShapeID, _ end: ShapeID, from: String, to: String, at origin: CGPoint) {
        formulaType(id, title, "", TypeSchemaProperty.starter, at: origin, width: 200)
        transact("Mark") { $0.update(id) { $0[RelationshipProperty.self] = true } }
        formulaArrow(start, id, text: from)
        formulaArrow(id, end, text: to)
    }

    func addOrdersBoard() -> ShapesByName {
        let customer = typeID(7), order = typeID(5), placed = typeID(1)
        var names: ShapesByName = ["Customer": customer, "Order": order, "Placed by": placed]
        formulaType(customer, "Customer", "", """
            {"type": "object", "properties": {"name": {"type": "string"}, "region": {"enum": ["East", "West"]},
              "averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}}}
            """, at: CGPoint(x: 40, y: 92), width: 250)
        formulaType(order, "Order", "", """
            {"type": "object", "properties": {"total": {"type": "number"}, "placed": {"type": "string", "format": "date"}, "paid": {"type": "boolean"}}}
            """, at: CGPoint(x: 40, y: 588), width: 250)
        formulaRelation(placed, "Placed by", order, customer, from: "placed by", to: "orders", at: CGPoint(x: 64, y: 370))
        for (name, region, y) in [("Acme", "West", 160.0), ("Globex", "East", 516), ("Initech", "West", 732)] {
            names[name] = formulaNote(of: [customer], title: name, ["name": .string(name), "region": .string(region)], at: CGPoint(x: 420, y: y), width: 250)
        }
        for (title, total, day, paid, who, y) in [("#1041", 32.0, "2026-11-03", true, "Acme", 44.0), ("#1042", 65, "2026-11-20", true, "Acme", 222),
                                                  ("#1043", 110, "2026-10-12", true, "Globex", 400), ("#1044", 70, "2026-11-28", false, "Globex", 578),
                                                  ("#1045", 60, "2026-12-09", false, "Globex", 756)] {
            let id = formulaNote(of: [order], title: title, ["total": .number(total), "placed": .string(day), "paid": .bool(paid)], at: CGPoint(x: 900, y: y), width: 220)
            names[title] = id
            names["\(title) →"] = formulaArrow(id, names[who]!, of: placed)
        }
        selectedShapeIDs = []
        return names
    }

    func addPlanBoard() -> ShapesByName {
        let step = typeID(3), after = typeID(2)
        var names: ShapesByName = ["Step": step, "After": after]
        formulaType(step, "Step", "", """
            {"type": "object", "properties": {"days": {"type": "number"}, "ends": {"type": "number", "x-canvas-formula": "max(after.ends, 0) + days"}}}
            """, at: CGPoint(x: 40, y: 56), width: 250)
        formulaRelation(after, "After", step, step, from: "after", to: "before", at: CGPoint(x: 420, y: 56))
        for (name, days, x, y) in [("Design", 3.0, 40.0, 410.0), ("Build", 5, 360, 300), ("Copy", 2, 360, 520), ("Test", 2, 660, 410), ("Launch", 1, 960, 410)] {
            names[name] = formulaNote(of: [step], title: name, ["days": .number(days)], at: CGPoint(x: x, y: y), width: 180)
        }
        for (from, to) in [("Build", "Design"), ("Copy", "Design"), ("Test", "Build"), ("Test", "Copy"), ("Launch", "Test")] {
            names["\(from) → \(to)"] = formulaArrow(names[from]!, names[to]!, of: after)
        }
        selectedShapeIDs = []
        return names
    }

    func addSprintBoard() -> ShapesByName {
        let sprint = typeID(6), task = typeID(0), bug = typeID(13)
        var names: ShapesByName = ["Sprint": sprint, "Task": task, "Bug": bug]
        formulaType(sprint, "Sprint", "", """
            {"type": "object", "properties": {"capacity": {"type": "number"}, "points": {"type": "number", "x-canvas-formula": "sum(inside.points)"}}}
            """, at: CGPoint(x: 40, y: 56), width: 240)
        formulaType(task, "Task", "", """
            {"type": "object", "properties": {"points": {"type": "number"}, "due": {"type": "string", "format": "date"}, "done": {"type": "boolean"}}}
            """, at: CGPoint(x: 40, y: 256), width: 240)
        formulaType(bug, "Bug", "", """
            {"type": "object", "properties": {"severity": {"type": "number"}, "points": {"type": "number", "x-canvas-formula": "severity * 2"}, "done": {"type": "boolean"}}}
            """, at: CGPoint(x: 40, y: 486), width: 240)
        for (title, x, width) in [("Sprint 12", 330.0, 480.0), ("Sprint 13", 850, 290)] {
            var frame = ShapeRecord(Frame(frame: CGRect(x: x, y: 56, width: width, height: 570)))
            frame[TitleProperty.self] = title
            frame[IsAProperty.self] = [TypeLink(sprint)]
            frame[FieldValuesProperty.self] = FieldValues(["capacity": 22])
            let record = AnyShapeRecord(frame)
            transact { $0.insert(record) }
            names[title] = record.id
        }
        func put(_ title: String, _ type: ShapeID, _ values: JSONObject, in frame: String, at origin: CGPoint) {
            let note = formulaNote(of: [type], title: title, values, at: origin, width: 196)
            transact { $0.setContainer(note, to: names[frame]!) }
            names[title] = note
        }
        for (title, points, due, done, frame, x, y) in [
            ("Fix login", 5.0, "2026-12-09", false, "Sprint 12", 362.0, 112.0), ("CSV export", 3, "2026-12-18", false, "Sprint 12", 586, 112),
            ("Search", 8, "2026-12-21", false, "Sprint 12", 362, 288), ("Invites", 2, "2026-12-08", true, "Sprint 12", 586, 288),
            ("Billing page", 8, "2027-01-08", false, "Sprint 13", 897, 112),
        ] {
            put(title, task, ["points": .number(points), "due": .string(due), "done": .bool(done)], in: frame, at: CGPoint(x: x, y: y))
        }
        put("Crash on save", bug, ["severity": 3, "done": false], in: "Sprint 12", at: CGPoint(x: 362, y: 464))
        put("Flicker", bug, ["severity": 1, "done": false], in: "Sprint 13", at: CGPoint(x: 897, y: 288))
        selectedShapeIDs = []
        return names
    }
}

/// The shipped app over one of these boards in an unshown window, on a manual clock: what a test of answers on it goes by.
@MainActor
final class FormulaTable {
    let h: EditorHarness
    let window: NSWindow
    let canvas: CanvasView
    let names: ShapesByName
    var editor: CanvasEditor { h.editor }

    init(faces: Bool = true, _ board: (CanvasEditor) -> ShapesByName) throws {
        let plugins = ShippedPlugins.plugins(model: ScriptedLanguageModel()).filter { faces || $0.id != .formulaFaces && $0.id != .formulaIssues }
        h = try EditorHarness(plugins: plugins)
        (window, canvas) = windowed(h.editor)
        window.isReleasedWhenClosed = false
        h.editor.viewportDidResize(to: CGSize(width: 1_180, height: 912))
        names = board(h.editor)
        h.wait(1_000)
        h.editor.camera = Camera(origin: .zero, zoom: 1)
        wait(0)
    }

    /// Time passes a frame or so at a time, and what is asked of the engines is waited for at each.
    func wait(_ ms: Int) {
        for step in stride(from: 0, through: ms, by: 20) {
            h.wait(min(20, ms - step))
            spinRunLoop(until: {
                self.h.scheduler.advance(by: .zero)
                return self.editor.formulas?.isBusy != true && self.editor.formulaFaces?.isWorking != true && self.editor.reach?.isAsking != true
            }, timeout: 10)
        }
    }

    /// The pointer on a value, in view points.
    func point(on cell: FormulaCell) throws -> CGPoint {
        let place = try require(editor.formulaPlace(of: cell), "a place for \(cell.slot)")
        return editor.camera.toView(CGPoint(x: place.midX, y: place.midY))
    }

    /// The pointer on a note by its name, clear of its values.
    func point(beside name: String) throws -> CGPoint {
        let frame = try require(editor.frame(inFile: try require(names[name])))
        return editor.camera.toView(CGPoint(x: frame.maxX - 8, y: frame.maxY - 6))
    }

    func cell(_ name: String, _ slot: String, _ content: FormulaCell.Content = .value) throws -> FormulaCell { FormulaCell(try require(names[name]), slot, content) }
}
