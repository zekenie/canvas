import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import Colors
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Neighbors
import Selection
import TestKit
import Types

// What a person who has read nothing meets as a formula is written, on the shipped app in a window: a plain note's total, a type's new field
// started with `=`, and a slip mended, each by the mouse and then by keys alone, each ending in the same file. A picture at every step is
// written where `SUGGEST_PICTURES` says.

private let picturesFolder: URL? = ProcessInfo.processInfo.environment["SUGGEST_PICTURES"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }

extension Story {
    /// The rows listed by the field.
    var listed: [String] { editor.inPlaceWriting?.listed ?? [] }
    var fieldText: String { (window.firstResponder as? NSTextView)?.string ?? "" }

    /// Waits for what the list and the light work out.
    func land() {
        settle()
        for _ in 0..<3 {
            _ = spinRunLoop(until: {
                self.scheduler.advance(by: .milliseconds(100))
                return self.editor.inPlaceWriting?.isWorking != true && self.editor.formulaFaces?.isWorking != true && self.editor.formulas?.isBusy != true
            }, timeout: 8)
        }
        settle()
    }

    /// What is typed in the field, taken away.
    func clear() {
        try? selectAll()
        press(.delete)
        land()
    }

    func write(_ text: String) {
        type(text)
        land()
    }

    /// The point a row of the list under the field stands at: its centre.
    func row(_ index: Int) throws -> CGPoint {
        let card = try require(editor.card?.view), list = try require(card.descendants.first { $0.accessibilityRole() == .list })
        let element = try require((list.accessibilityChildren() as? [NSAccessibilityElement])?[index], "row \(index) of the list")
        let frame = element.accessibilityFrameInParentSpace()
        return list.convert(CGPoint(x: frame.midX, y: frame.midY), to: canvas)
    }

    /// The pointer on a row of the list, lighting it; a click on it.
    func rest(onRow index: Int) throws {
        mouse(.mouseMoved, at: try row(index))
        land()
    }

    func click(row index: Int) throws {
        click(at: try row(index))
        land()
    }

    /// The window drawn, where pictures are written.
    func shoot(_ name: String) throws {
        guard let folder = picturesFolder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        canvas.layoutSubtreeIfNeeded()
        let bounds = canvas.bounds, rep = try require(canvas.bitmapImageRepForCachingDisplay(in: bounds))
        canvas.cacheDisplay(in: bounds, to: rep)
        try require(rep.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
    }
}

/// A trip where Total is left for somebody to give a cost.
@MainActor private func tripWithCosts() throws -> Story {
    let s = try Story.trip()
    for (title, line) in [("Flights", "cost 1480"), ("Hotel", "=3 * 140"), ("Food", "=4 * 3 * 30")] {
        try s.clickAdd(title)
        s.type(line)
        s.press(.return, .escape)
    }
    return s
}

extension Story {
    /// The orders of three customers, each customer's average of what its orders come to, as `canvas draw` would have left them.
    static func orders() -> Story {
        let s = Story()
        s.ids = s.editor.addOrdersBoard()
        s.begin()
        return s
    }
}

@MainActor let formulaSuggestingShippedTests = Suite("Writing a formula with what the list offers, shipped", [
    test("a plain note's total, by the mouse: its line, the formulas in words with their answers, the one lit lights what it reads, a click takes it") {
        let s = try tripWithCosts()
        defer { s.close() }
        try s.clickAdd("Total")
        s.land()
        expectEqual(s.listed.prefix(4).map { $0 }, ["sum of incoming cost | 2260", "how many point here | 4", "average incoming cost | 753.33", "largest incoming cost | 1480"],
                    "the name the board used is there, and what points at it is what the list adds up")
        try s.shoot("trip-1-opened")
        try s.rest(onRow: 0)
        for title in ["Flights", "Hotel", "Food"] { expectEqual(s.editor.formulaMark(of: FormulaCell(try s.id(title), "cost"))?.part, .read, title) }
        expectEqual(s.editor.formulaMark(of: FormulaCell(try s.id("Insurance"), "cost")), nil, "it has none")
        try s.shoot("trip-2-lit")
        try s.click(row: 0)
        expectEqual(s.fieldText, "sum(incoming.cost)")
        expectEqual(s.editor.inPlaceWriting?.answer, "2260")
        try s.shoot("trip-3-taken")
        s.press(.return, .escape)
        s.land()
        expectEqual(try s.says("Total"), ["cost = 2260"])
        try s.shoot("trip-4-done")
        expectEqual(s.editor.undoHistory.undoName, "Add Cost")
    },
    test("the same total by keys alone: = on the note, ↓ lights a row, Return takes it, and the file is the same") {
        let byMouse = try tripWithCosts(), s = try tripWithCosts()
        defer { byMouse.close(); s.close() }
        try byMouse.clickAdd("Total")
        byMouse.land()
        try byMouse.click(row: 0)
        byMouse.press(.return, .escape)
        try s.walk(to: "Total")
        s.press(Chord("="))
        s.land()
        expectEqual(s.listed.first, "sum of incoming cost | 2260")
        try s.shoot("trip-keys-1-opened")
        s.press(.down)
        s.land()
        expectEqual(s.editor.inPlaceWriting?.litRow, 0)
        try s.shoot("trip-keys-2-lit")
        s.press(.return)
        s.land()
        expectEqual(s.fieldText, "sum(incoming.cost)")
        try s.shoot("trip-keys-3-taken")
        s.press(.return)
        s.out()
        try s.shoot("trip-keys-4-done")
        expectEqual(try s.says("Total"), ["cost = 2260"])
        expectEqual(try s.says("Total"), try byMouse.says("Total"))
    },
    test("a type's new field started with =, by the mouse: a name, the formulas in words under it, a click takes one, and every sprint has the field") {
        let s = try Story.sprints()
        defer { s.close() }
        try s.clickAdd("Sprint")
        s.land()
        expect(s.listed.first == "Sprint 12" && s.listed.contains { $0.hasPrefix("how many are inside") }, "\(s.listed)")
        expect(s.listed.contains { $0.hasPrefix("orange once points reach capacity") }, "a color is offered with the rest: \(s.listed)")
        try s.shoot("field-1-opened")
        s.write("left")
        expectEqual(s.listed, ["Sprint 12", "capacity minus points | -2"], "what would be called left: 22 less the 24 it holds")
        try s.shoot("field-2-named")
        try s.click(row: 1)
        expectEqual(s.fieldText, "capacity - points")
        try s.shoot("field-3-taken")
        s.press(.return)
        s.land()
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 24, left = -2, capacity 22", "points = 10, left = 12, capacity 22"].map { $0 })
        try s.shoot("field-4-done")
    },
    test("the same field by keys alone") {
        let s = try Story.sprints()
        defer { s.close() }
        try s.walk(to: "Sprint")
        s.press(Chord("="))
        s.write("left")
        try s.shoot("field-keys-1-named")
        s.press(.down)
        try s.shoot("field-keys-2-lit")
        s.press(.return)
        s.land()
        expectEqual(s.fieldText, "capacity - points")
        s.press(.return)
        s.land()
        s.out()
        try s.shoot("field-keys-3-done")
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 24, left = -2, capacity 22", "points = 10, left = 12, capacity 22"])
    },
    test("a slip mended, by the mouse: said once the caret is past it, with what was meant, and a click mends it") {
        let s = try Story.sprints()
        defer { s.close() }
        try s.click("Sprint", "points", .formula)
        try s.selectAll()
        s.write("sum(inside.pionts) * 1")
        expectEqual(s.listed.count, 1, "\(s.listed)")
        expect(s.listed[0].hasSuffix("points"), s.listed[0])
        try s.shoot("slip-1-said")
        try s.click(row: 0)
        expectEqual(s.fieldText, "sum(inside.points) * 1")
        s.press(.return)
        s.land()
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 24, capacity 22", "points = 10, capacity 22"])
        try s.shoot("slip-2-mended")
    },
    test("every row of the list is spoken with its answer, a color's with its name") {
        let s = try tripWithCosts()
        defer { s.close() }
        try s.clickAdd("Total")
        s.land()
        let list = try require(try require(s.editor.card?.view).descendants.first { $0.accessibilityRole() == .list })
        let labels = (list.accessibilityChildren() as? [NSAccessibilityElement] ?? []).map { $0.accessibilityLabel() ?? "" }
        expectEqual(labels.prefix(3).map { $0 }, ["sum of incoming cost, 2260", "how many point here, 4", "average incoming cost, 753.33"])
        s.press(.escape)
        s.press(.escape)
        let sprints = try Story.sprints()
        defer { sprints.close() }
        try sprints.clickAdd("Sprint")
        sprints.write("color")
        sprints.press(.return)
        sprints.write("=")
        let colors = try require(try require(sprints.editor.card?.view).descendants.first { $0.accessibilityRole() == .list })
        let spoken = (colors.accessibilityChildren() as? [NSAccessibilityElement] ?? []).map { $0.accessibilityLabel() ?? "" }
        expect(spoken.contains("orange once points reach capacity, orange"), "\(spoken)")
    },
    test("a color is a formula: on the type's color line the list is whole formulas in words each with the dot of its color, the file's names after a quote, and one lit colors the shapes") {
        let s = try Story.sprints()
        defer { s.close() }
        try s.clickAdd("Sprint")
        s.write("color")
        s.press(.return)
        s.write("=")
        expectEqual(s.listed.first, "Sprint 12")
        expect(s.listed.contains("orange once points reach capacity | orange"), "\(s.listed)")
        expect(s.listed.contains { $0.hasPrefix("red once points reach capacity | red") }, "\(s.listed)")
        try s.shoot("color-1-opened")
        // The words the mockup types: the formula that says them is offered with its dot, and the model after it.
        s.write("orange when over capacity")
        expectEqual(s.listed, ["Sprint 12", "orange once points reach capacity | orange", "✦ orange when over capacity"])
        try s.shoot("color-2-words")
        s.clear()
        s.write("if(points >= capacity, 'gr")
        expect(s.listed.contains("green | green"), "the file's names after a quote, each with its dot: \(s.listed)")
        try s.shoot("color-3-quoted")
        s.write("e")
        s.press(.down)
        s.press(.return)
        s.write(")")
        expectEqual(s.fieldText, "if(points >= capacity, 'green')")
        s.press(.return)
        s.land()
        let twelve = try require(s.editor.document[try s.id("Sprint 12")])
        expectEqual(s.editor.colors?.color(of: twelve), ShapeColor("green"), "a sprint over its capacity")
        try s.shoot("color-4-done")
    },
    test("a customer's field from the words of what is on the board: the shape it is tried on heads the list, then the formulas in words over its orders") {
        let s = Story.orders()
        defer { s.close() }
        try s.clickAdd("Customer")
        s.land()
        expectEqual(s.listed.first, "Globex", "the customer with the most orders to read")
        expectEqual(s.listed, ["Globex", "sum of orders’ total | 240", "largest of orders’ total | 110", "green when average order is over 60 | green", "smallest of orders’ total | 60",
                               "latest of orders’ placed | Dec 9"], "the mockup's, with a color after the first two, and no average, which the customer's average order already is")
        try s.shoot("orders-1-field")
        s.write("unpaid")
        expectEqual(s.listed.filter { !$0.hasPrefix("Globex") }.first, "how many orders aren’t paid | 2", "\(s.listed)")
        s.press(.escape)
        s.press(.escape)
    },
    test("names go on over a row, and a mistyped one is mended with the row it was meant as") {
        let s = Story.orders()
        defer { s.close() }
        try s.click("Customer", "averageOrder", .formula)
        try s.selectAll()
        s.write("sum(ordrs.total) / 2")
        expectEqual(s.listed, ["Nothing is called “ordrs”. | orders"])
        s.press(.down)
        s.press(.return)
        s.land()
        expectEqual(s.fieldText, "sum(orders.total) / 2")
        s.press(.escape)
        try s.click("Customer", "averageOrder", .formula)
        try s.selectAll()
        s.write("sum(orders.")
        expect(s.listed.contains { $0.hasPrefix("total | ") }, "\(s.listed)")
        expect(s.listed.contains { $0.hasPrefix("paid | ") }, "\(s.listed)")
        s.press(.escape)
        s.press(.escape)
    },
    test("pointing at an order's total while a customer's formula is written says what every customer has") {
        let s = Story.orders()
        defer { s.close() }
        try s.click("Customer", "averageOrder", .formula)
        try s.selectAll()
        s.write("avg(")
        s.mouse(.mouseMoved, at: try s.point(FormulaCell(try s.id("#1041"), "total")))
        s.land()
        expectEqual(s.editor.inPlaceWriting?.pointedName, "orders.total")
        try s.shoot("orders-2-pointing")
        s.click(at: try s.point(FormulaCell(try s.id("#1041"), "total")))
        s.land()
        expectEqual(s.fieldText, "avg(orders.total")
        s.press(.escape)
    },
    test("the same slip mended by keys alone") {
        let s = try Story.sprints()
        defer { s.close() }
        try s.walk(to: "Sprint")
        s.walk(to: FormulaCell(try s.id("Sprint"), "points", .formula))
        s.press(.return)
        try s.selectAll()
        s.write("sum(inside.pionts) * 1")
        try s.shoot("slip-keys-1-said")
        s.press(.down)
        s.press(.return)
        s.land()
        expectEqual(s.fieldText, "sum(inside.points) * 1")
        s.press(.return)
        s.land()
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 24, capacity 22", "points = 10, capacity 22"])
    },
    test("while a formula is written the pointer resting on a note lights nothing of its own: the formula's light is the only one on the board") {
        let s = try SuggestingBoard.trip.story()
        defer { s.close() }
        let each = try s.id("Each of us")
        s.editor.hovered = each
        for _ in 0..<12 { s.scheduler.advance(by: .milliseconds(100)); s.settle() }
        expect(s.editor.reach?.hasReach == true, "with no field open the hover reaches, which is what this holds against")
        s.editor.hovered = nil
        for _ in 0..<12 { s.scheduler.advance(by: .milliseconds(100)); s.settle() }
        expect(s.editor.reach?.hasReach != true)
        try s.open(SuggestingPlace(shape: "Total", slot: "cost", text: "sum(incoming.cost)"))
        s.editor.hovered = each
        for _ in 0..<12 { s.scheduler.advance(by: .milliseconds(100)); s.settle() }
        expect(s.editor.reach?.hasReach != true, "no light of the hover lies over the formula's")
        s.out()
        s.abandon()
        s.editor.hovered = each
        for _ in 0..<12 { s.scheduler.advance(by: .milliseconds(100)); s.settle() }
        expect(s.editor.reach?.hasReach == true, "once the field is gone the hover lights again")
    },
])
