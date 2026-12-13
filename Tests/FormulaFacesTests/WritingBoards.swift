import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import FormulaFaces
import Formulas
import Foundation
import TestKit
import Types

// The design's two examples as boards: a trip, with no types, and a sprint with the types its tasks and bugs are of.

struct Trip {
    let flights: ShapeID, hotel: ShapeID, food: ShapeID, insurance: ShapeID, total: ShapeID, each: ShapeID
}

extension WritingRig {
    /// Flights, a hotel, food and insurance point at Total, which adds up what they cost; Each of us is a quarter of it.
    func trip() -> Trip {
        let flights = slab("Flights", at: CGPoint(x: 60, y: 60), values: ["cost": 1480])
        let hotel = slab("Hotel, three nights", at: CGPoint(x: 60, y: 230), formulas: ["cost": "3 * 140"])
        let food = slab("Food", at: CGPoint(x: 60, y: 400), values: ["cost": 420])
        let insurance = slab("Insurance", at: CGPoint(x: 60, y: 570))
        let total = slab("Total", at: CGPoint(x: 420, y: 300), formulas: ["cost": "sum(incoming.cost)"])
        let each = slab("Each of us", at: CGPoint(x: 780, y: 300), formulas: ["cost": "incoming.cost / 4"])
        for from in [flights, hotel, food, insurance] { wire(from, total) }
        wire(total, each)
        settle()
        return Trip(flights: flights, hotel: hotel, food: food, insurance: insurance, total: total, each: each)
    }
}

/// Two sprints that hold their tasks; a sprint adds up the points inside it, a bug's are twice its severity.
struct Sprints {
    let sprint: ShapeID, task: ShapeID, bug: ShapeID
    let twelve: ShapeID, thirteen: ShapeID
    let login: ShapeID, csv: ShapeID, crash: ShapeID, billing: ShapeID
}

extension WritingRig {
    func sprints() -> Sprints {
        let sprint = type("Sprint", at: CGPoint(x: 40, y: 40), [("capacity", WritingRig.number, nil), ("points", WritingRig.number, "sum(inside.points)")])
        let task = type("Task", at: CGPoint(x: 40, y: 300), [("points", WritingRig.number, nil), ("due", WritingRig.text, nil)])
        let bug = type("Bug", at: CGPoint(x: 40, y: 560), [("severity", WritingRig.number, nil), ("points", WritingRig.number, "severity * 2")])
        let twelve = pen("Sprint 12", frame: CGRect(x: 340, y: 90, width: 420, height: 560), of: [sprint], values: ["capacity": 22])
        let thirteen = pen("Sprint 13", frame: CGRect(x: 860, y: 90, width: 280, height: 560), of: [sprint], values: ["capacity": 22])
        let login = slab("Fix login", at: CGPoint(x: 360, y: 120), size: CGSize(width: 180, height: 100), of: [task], values: ["points": 5, "due": "2026-12-09"], in: twelve)
        let csv = slab("CSV export", at: CGPoint(x: 560, y: 120), size: CGSize(width: 180, height: 100), of: [task], values: ["points": 3, "due": "2026-12-18"], in: twelve)
        let crash = slab("Crash on save", at: CGPoint(x: 360, y: 300), size: CGSize(width: 180, height: 100), of: [bug], values: ["severity": 3], in: twelve)
        let billing = slab("Billing page", at: CGPoint(x: 880, y: 120), size: CGSize(width: 180, height: 100), of: [task], values: ["points": 8, "due": "2027-01-08"], in: thirteen)
        settle()
        return Sprints(sprint: sprint, task: task, bug: bug, twelve: twelve, thirteen: thirteen, login: login, csv: csv, crash: crash, billing: billing)
    }
}
