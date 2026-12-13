import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Neighbors
import TestKit
import Types

// The five boards a formula is written on with what the list offers: orders and their customers, two sprints of tasks and bugs, a trip with no
// types, a plan of steps that follow each other, and some cars. And a field opened over a place of one as it would be half way through
// being written (`SuggestingPlace`), on the shipped app.

enum SuggestingBoard {
    case orders, sprint, trip, plan, rule

    /// The board on the shipped app, as `canvas draw` would have left it, the whole of it in view.
    @MainActor
    func story() throws -> Story {
        let s = Story()
        switch self {
        case .orders: s.ids = s.editor.addOrdersBoard()
        case .sprint:
            s.ids = s.editor.addSprintBoard()
            let task = try s.id("Task")
            s.editor.fieldDefiner?.setFormula(KeptFormula(FormulaText("if(due < today and not done, 'red')")), ofField: FormulaNames.colorSlot, in: task)
        case .trip: try s.addTrip()
        case .plan: s.ids = s.editor.addPlanBoard()
        case .rule: s.addCars()
        }
        s.editor.viewportDidResize(to: CGSize(width: 1_240, height: 920))
        s.begin()
        return s
    }
}

extension Story {
    /// What a trip costs: three things that point at the total with a fourth that has no cost yet, and each person's share.
    fileprivate func addTrip() throws {
        func put(_ title: String, _ words: String, _ values: [String: JSONValue] = [:], _ formulas: [String: String] = [:], at origin: CGPoint) {
            note(title, CGRect(origin: origin, size: CGSize(width: 210, height: 117)))
            guard let id = ids[title] else { return }
            editor.transact { transaction in
                transaction.update(id) { record in
                    if !values.isEmpty { record[FieldValuesProperty.self] = FieldValues(values) }
                    if !formulas.isEmpty { record[FormulasProperty.self] = ShapeFormulas(formulas.mapValues { KeptFormula(FormulaText($0)) }) }
                }
            }
        }
        put("Flights", "Flights", ["cost": 1480], at: CGPoint(x: 60, y: 40))
        put("Hotel", "Hotel", [:], ["cost": "3 * 140"], at: CGPoint(x: 60, y: 195))
        put("Food", "Food", [:], ["cost": "4 * 3 * 30"], at: CGPoint(x: 60, y: 350))
        put("Insurance", "Insurance", at: CGPoint(x: 60, y: 505))
        put("Total", "Total", [:], ["cost": "sum(incoming.cost)"], at: CGPoint(x: 500, y: 272))
        put("Each of us", "Each of us", [:], ["cost": "incoming.cost / 4"], at: CGPoint(x: 900, y: 272))
        for from in ["Flights", "Hotel", "Food", "Insurance"] { try arrow(from, "Total") }
        try arrow("Total", "Each of us")
    }

    fileprivate func addCars() {
        type(named: "Vintage", #"{"type": "object", "properties": {"model": {"type": "string"}, "year": {"type": "number"}, "miles": {"type": "number"}}}"#,
             CGRect(x: 40, y: 56, width: 240, height: 176))
        guard let vintage = ids["Vintage"] else { return }
        for (title, year, miles, x, y) in [("Mercedes 300D", 1990.0, 290_000.0, 330.0, 56.0), ("Ford Bronco", 1977, 88_000, 600, 56), ("BMW Z4", 2005, 61_000, 330, 270),
                                           ("Ford Mustang", 1967, 120_500, 600, 270)] {
            ids[title] = editor.formulaNote(of: [vintage], title: title, ["model": .string(title), "year": .number(year), "miles": .number(miles)], at: CGPoint(x: x, y: y), width: 230)
        }
    }

    // MARK: A field half way

    /// Opens the field where `place` says with its text in it and its caret where it says, as typing would have come to, and waits for its list.
    func open(_ place: SuggestingPlace) throws {
        let id = try id(place.shape), light = try require(editor.formulaLight)
        if let slot = place.slot {
            let isType = editor.shape(inFile: id)?[TypeSchemaProperty.self] != nil
            expect(light.open(FormulaOpening(FormulaCell(id, slot, isType ? .formula : .value), part: .formula)), "\(place) opens")
            try selectAll()
            press(.delete)
            window.type(place.text ?? "")
        } else if let text = place.text {
            expect(light.open(FormulaOpening(FormulaCell(id, "", .new), typed: place.name.map { "\($0) = " } ?? "=")), "\(place) opens")
            window.type(text)
        } else {
            expect(light.open(FormulaOpening(FormulaCell(id, "", .new))), "\(place) opens")
            if let name = place.name { window.type(name) }
        }
        if let caret = place.caret, let entry = window.firstResponder as? NSTextView { entry.setSelectedRange(NSRange(location: caret, length: 0)) }
        land()
    }

    /// What the list says at a place, the field closed after it.
    func list(_ shape: String, slot: String? = nil, name: String? = nil, _ text: String? = nil, caret: Int? = nil) throws -> [String] {
        try open(SuggestingPlace(shape: shape, slot: slot, name: name, text: text, caret: caret))
        defer { abandon() }
        return listed
    }

    /// The same, a row of it picked: what the field then says.
    func picking(_ row: String, _ shape: String, slot: String? = nil, name: String? = nil, _ text: String, caret: Int? = nil) throws -> String {
        try open(SuggestingPlace(shape: shape, slot: slot, name: name, text: text, caret: caret))
        defer { abandon() }
        let at = try require(listed.firstIndex { $0 == row || $0.hasPrefix(row + " | ") }, "“\(row)” is one of \(listed)")
        for _ in 0...at where editor.inPlaceWriting?.litRow != at { press(.down) }
        press(.return)
        land()
        return fieldText
    }

    /// Closes the field and takes back all it wrote: the board is as it was as it opened.
    func abandon() {
        out()
        while editor.canUndo { editor.undo() }
        settle()
    }
}

/// A field open over a shape with something in it: over a value (`slot`), or the line that gives the shape its next (nil), with a name, and after
/// `=` a text, and the caret in it.
struct SuggestingPlace: CustomStringConvertible {
    var shape: String
    var slot: String?
    var name: String?
    var text: String?
    var caret: Int?

    var description: String {
        "\(shape)\(slot.map { "'s \($0)" } ?? "'s next")\(name.map { " \($0)" } ?? "")\(text.map { " = \($0)" } ?? "")\(caret.map { " at \($0)" } ?? "")"
    }
}
