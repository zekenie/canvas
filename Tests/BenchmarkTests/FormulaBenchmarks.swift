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
import Mentions
import StickyNotes
import TestKit
import Titles
import Types

// What keeping the answers of formulas costs: a commit that changes one of ten thousand orders, one at a customer with a thousand,
// a value ten thousand formulas read, a file of them opened, a shape dragged past formulas that go by a query. Each is what the same
// commit costs more than on the same board with no formula on its types, the main actor's part and the part off it apart (`cpu`).

extension Budget {
    /// What a commit that writes one order's total, or draws an order's arrow, costs the main actor more, where its customer's
    /// average and total are worked out again in it: 0.06 to 0.14 ms at 1,000 customers, up to the millisecond the service gives
    /// itself there (`FormulaBudget.here`).
    static let formulaOneOrder = 0.3
    /// The same at a customer with 1,000 orders (0.24 ms): what is past a millisecond is done off the main actor.
    static let formulaAtHub = 1.3
    /// An arrow drawn to that customer, on the main actor (0.35 ms) and off it (some 8, the machine busy).
    static let formulaArrowAtHub = 1.3
    static let formulaArrowAtHubOffMain = 12.0
    /// A key typed in a value that 10,000 formulas read: what the commit itself costs the main actor more (1.4 to 1.9 ms at 1,000,
    /// where it works out what it can; 0.2 at 10,000, where it leaves them all). Their answers land after it, some four milliseconds
    /// of them a turn.
    static let formulaReadByAll = 3.0
    /// One order's total, of 1,000 that are each a share of what one customer's come to: that sum is worked out once for them all.
    /// Off the main actor (11 ms, 22 with the machine busy; worked out for each of them it is over a second).
    static let formulaSharedOffMain = 60.0
    /// A file with 10,000 formulas opened: what it costs the main actor more, nearly all of it answers landing, some four milliseconds
    /// a turn with frames between (50 to 85 ms in all, with everyone who hears of an answer: rows, tabs, numbers, colors, rules), and
    /// what it costs off it (190 to 350, the machine busy).
    static let formulaOpening = 130.0
    static let formulaOpeningOffMain = 400.0
    /// A drag event of one shape on a board with a formula that goes by a query of a type: on the main actor.
    static let formulaDrag = 0.5
    /// The list by a formula being written made once, as its field opens or a letter is typed: names, whole formulas in words, titles and
    /// other shapes' values.
    static let formulaList = 2.0
}

/// What the two types of a shop say: a formula on each, or on neither.
private struct Recipe {
    var customer: [String: String] = [:]
    var order: [String: String] = [:]
}

/// Customers and the orders each placed, joined by arrows of a relationship whose two ends are drawn between the types: order `k` is
/// of customer `k % customers`.
@MainActor private final class Shop {
    let editor: CanvasEditor
    let scheduler = ManualScheduler()
    private(set) var customers: [ShapeID] = []
    private(set) var orders: [ShapeID] = []
    let placed: ShapeID
    let rates: ShapeID
    /// What opening it took until every answer stood.
    let opening: (main: Double, offMain: Double)
    private let wait = Wait()

    private final class Wait { var waiting: CheckedContinuation<Void, Never>? }

    private static func schema(_ fields: [(name: String, type: String)], _ formulas: [String: String]) -> SchemaText {
        let fields = fields.map { name, type in
            "\"\(name)\": {\"type\": \"\(type)\"\(formulas[name].map { ", \"x-canvas-formula\": \"\($0)\"" } ?? "")}"
        }
        return SchemaText("{\"type\": \"object\", \"properties\": {\(fields.joined(separator: ", "))}}")
    }

    /// Notes that are of no type and hold a number, and the types beside the shop's own that give nothing here.
    private(set) var prices: [ShapeID] = []
    let customer: ShapeID

    init(_ registry: Registry, customers customerCount: Int, orders orderCount: Int, prices priceCount: Int = 0, types typeCount: Int = 0, _ recipe: Recipe) throws {
        func bound(_ id: ShapeID) -> ArrowTerminal {
            .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))
        }
        var shapes: [AnyShapeRecord] = []
        func type(_ title: String, _ x: Int, _ schema: SchemaText, relationship: Bool = false) -> ShapeID {
            var made = queryNote(title, x: x, y: -10)
            made[TypeSchemaProperty.self] = schema
            made[TitleProperty.self] = title
            if relationship { made[RelationshipProperty.self] = true }
            shapes.append(made)
            return made.id
        }
        let customer = type("Customer", 0, Self.schema([("region", "string"), ("average", "number"), ("total", "number")], recipe.customer))
        let order = type("Order", 2, Self.schema([("total", "number"), ("paid", "boolean"), ("share", "number"), ("taxed", "number")], recipe.order))
        placed = type("Placed by", 4, Self.schema([], [:]), relationship: true)
        for (start, end, name) in [(order, placed, "placed by"), (placed, customer, "orders")] {
            var arrow = ShapeRecord(Arrow(start: bound(start), end: bound(end)))
            arrow.props.text = MentionText(plain: name)
            shapes.append(AnyShapeRecord(arrow))
        }
        var note = queryNote("What is taken", x: 6, y: -10)
        note[TitleProperty.self] = "Rates"
        note[FieldValuesProperty.self] = FieldValues(["tax": 20])
        rates = note.id
        shapes.append(note)
        self.customer = customer
        for index in 0 ..< priceCount {
            var made = queryNote("price \(index)", x: index % 100, y: 400 + index / 100)
            made[FieldValuesProperty.self] = FieldValues(["cost": .number(Double(index % 90 + 10))])
            prices.append(made.id)
            shapes.append(made)
        }
        for index in 0 ..< typeCount { _ = type("Kind \(index)", 8 + index, Self.schema([("size", "number"), ("field \(index)", "number")], [:])) }
        for index in 0 ..< customerCount {
            var made = queryNote("customer \(index)", x: index % 100, y: index / 100)
            made[IsAProperty.self] = [TypeLink(customer)]
            customers.append(made.id)
            shapes.append(made)
        }
        for index in 0 ..< orderCount {
            var made = queryNote("order \(index)", x: index % 100, y: 200 + index / 100)
            made[IsAProperty.self] = [TypeLink(order)]
            made[FieldValuesProperty.self] = FieldValues(["total": .number(Double(index % 90 + 10)), "paid": .bool(index % 3 == 0)])
            orders.append(made.id)
            shapes.append(made)
        }
        for index in 0 ..< orderCount {
            var arrow = AnyShapeRecord(ShapeRecord(id: ShapeID(), Arrow(start: bound(orders[index]), end: bound(customers[index % customerCount]))))
            arrow[IsAProperty.self] = [TypeLink(placed)]
            shapes.append(arrow)
        }
        let document = CanvasDocument(shapes: shapes), scheduler = scheduler, wait = wait
        let opened = try cpu { () async -> CanvasEditor in
            let editor = CanvasEditor(registry: registry, document: document, scheduler: scheduler)
            // The order shapes are painted in is the first frame's work, which comes before any answer does.
            _ = editor.paintOrder(in: CGRect(x: 0, y: 0, width: 1400, height: 900))
            editor.formulas?.onChange { change in
                guard change.isSettled, let waiting = wait.waiting else { return }
                wait.waiting = nil
                waiting.resume()
            }
            scheduler.advance(by: .zero)
            await Self.settled(editor, scheduler, wait)
            return editor
        }
        editor = opened.value
        opening = (opened.main, opened.offMain)
    }

    private static func settled(_ editor: CanvasEditor, _ scheduler: ManualScheduler, _ wait: Wait) async {
        // A run that waits for a rest in the changes has one, and what others do once the file rests (the numbers of every field, read a
        // few at a time) is paid with no formula too.
        scheduler.advance(by: .milliseconds(200))
        guard let formulas = editor.formulas, formulas.isBusy else { return }
        await withCheckedContinuation { wait.waiting = $0 }
    }

    /// What a commit took of the main actor by itself and until every answer stood, and what it took off it.
    func cost(of edit: @escaping @MainActor () -> Void) throws -> (commit: Double, main: Double, offMain: Double) {
        let editor = editor, scheduler = scheduler, wait = wait
        let measured = try cpu { () async -> Double in
            let commit = threadCPUTime { edit() }.milliseconds
            await Self.settled(editor, scheduler, wait)
            return commit
        }
        return (measured.value, measured.main, measured.offMain)
    }

    func set(_ key: String, _ value: JSONValue, of shape: ShapeID) {
        editor.transact("Change Value") { transaction in
            transaction.update(shape) { record in
                var values = record[FieldValuesProperty.self] ?? FieldValues([:])
                values[key] = value
                record[FieldValuesProperty.self] = values
            }
        }
    }

    func place(_ order: ShapeID, by customer: ShapeID) {
        func bound(_ id: ShapeID) -> ArrowTerminal {
            .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))
        }
        var arrow = AnyShapeRecord(ShapeRecord(id: ShapeID(), Arrow(start: bound(order), end: bound(customer))))
        arrow[IsAProperty.self] = [TypeLink(placed)]
        editor.transact("Draw Arrow") { $0.insert(arrow) }
    }

    func shows(_ shape: ShapeID, _ slot: String) -> String {
        guard let answer = editor.formulas?.answer(of: shape, slot) else { return "nothing" }
        switch answer.outcome {
        case .value(let value): return value.shown()
        case .problem(let problem): return problem.line
        }
    }
}

/// The middle of what some runs of a commit cost, with formulas and without: each run given its place.
@MainActor private func costs(_ shop: Shop, runs: Int, _ edit: @escaping @MainActor (Shop, Int) -> Void) throws -> (commit: Double, main: Double, offMain: Double) {
    var all: [(commit: Double, main: Double, offMain: Double)] = []
    // The first reads what nothing has asked for yet.
    for run in 0 ... runs {
        let cost = try shop.cost { edit(shop, run) }
        if run > 0 { all.append(cost) }
    }
    return (middle(all.map(\.commit)), middle(all.map(\.main)), middle(all.map(\.offMain)))
}

@MainActor let formulaBenchmarks = Suite("Formula benchmarks", [
    test("a commit costs what it changes: one order's total, whose customer averages and sums its orders") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard))
        for size in sizes {
            let recipe = Recipe(customer: ["average": "avg(orders.total)", "total": "sum(orders.total)"])
            let with = try Shop(registry, customers: size / 10, orders: size, recipe), without = try Shop(registry, customers: size / 10, orders: size, Recipe())
            let write: @MainActor (Shop, Int) -> Void = { shop, run in shop.set("total", .number(Double(1_000 + run)), of: shop.orders[run * 7]) }
            let runs = measuredRuns(21), more = try costs(with, runs: runs, write), plain = try costs(without, runs: runs, write)
            expect(with.shows(with.customers[7], "total") != "nothing")
            report(String(format: "%6d orders of %d customers, one's total typed, main: %6.3f ms more than with no formula (budget %.1f; %.3f in all), off the main actor %6.3f",
                          size, size / 10, more.main - plain.main, Budget.formulaOneOrder, more.main, more.offMain))
            let draw: @MainActor (Shop, Int) -> Void = { shop, run in shop.place(shop.orders[run], by: shop.customers[run + 1]) }
            let drawn = try costs(with, runs: runs, draw), drawnPlain = try costs(without, runs: runs, draw)
            report(String(format: "%6d orders of %d customers, an arrow drawn, main: %6.3f ms more than with no formula (budget %.1f; %.3f in all), off the main actor %6.3f",
                          size, size / 10, drawn.main - drawnPlain.main, Budget.formulaOneOrder, drawn.main, drawn.offMain))
            if holdsToBudgets {
                expect(more.main - plain.main < Budget.formulaOneOrder, "one order's total took the main actor \(more.main - plain.main) ms more")
                expect(drawn.main - drawnPlain.main < Budget.formulaOneOrder, "an arrow took the main actor \(drawn.main - drawnPlain.main) ms more")
            }
        }
    },
    test("so does one at a customer with a thousand orders, and an arrow drawn there") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard))
        #if DEBUG
        let count = 100
        #else
        let count = 1_000
        #endif
        let recipe = Recipe(customer: ["average": "avg(orders.total)", "total": "sum(orders[not paid].total)"])
        let with = try Shop(registry, customers: 1, orders: count, recipe), without = try Shop(registry, customers: 1, orders: count, Recipe())
        let runs = measuredRuns(21)
        let write: @MainActor (Shop, Int) -> Void = { shop, run in shop.set("total", .number(Double(1_000 + run)), of: shop.orders[run * 4 + 1]) }
        let typed = try costs(with, runs: runs, write), typedPlain = try costs(without, runs: runs, write)
        report(String(format: "%6d orders of one customer, one's total typed, main: %6.3f ms more than with no formula (budget %.1f; the commit alone %.3f more), off the main actor %6.3f",
                      count, typed.main - typedPlain.main, Budget.formulaAtHub, typed.commit - typedPlain.commit, typed.offMain))
        let draw: @MainActor (Shop, Int) -> Void = { shop, run in shop.place(shop.orders[run], by: shop.customers[0]) }
        let drawn = try costs(with, runs: runs, draw), drawnPlain = try costs(without, runs: runs, draw)
        report(String(format: "%6d orders of one customer, an arrow drawn to it, main: %6.3f ms more than with no formula (budget %.1f; the commit alone %.3f more), off the main actor %6.3f (budget %.0f; %.3f with no formula)",
                      count, drawn.main - drawnPlain.main, Budget.formulaArrowAtHub, drawn.commit - drawnPlain.commit, drawn.offMain, Budget.formulaArrowAtHubOffMain, drawnPlain.offMain))
        if holdsToBudgets {
            expect(typed.main - typedPlain.main < Budget.formulaAtHub, "a total at a customer with \(count) orders took the main actor \(typed.main - typedPlain.main) ms more")
            expect(drawn.main - drawnPlain.main < Budget.formulaArrowAtHub, "an arrow there took the main actor \(drawn.main - drawnPlain.main) ms more")
            expect(drawn.offMain - drawnPlain.offMain < Budget.formulaArrowAtHubOffMain, "an arrow there took \(drawn.offMain - drawnPlain.offMain) ms more off the main actor")
        }
    },
    test("a value every formula reads is a key's work on the main actor, and the answers land after it") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard))
        for size in sizes {
            let recipe = Recipe(order: ["taxed": "total * (1 + {\\\"Rates\\\"}.tax / 100)"])
            let with = try Shop(registry, customers: size / 10, orders: size, recipe), without = try Shop(registry, customers: size / 10, orders: size, Recipe())
            let write: @MainActor (Shop, Int) -> Void = { shop, run in shop.set("tax", .number(Double(10 + run)), of: shop.rates) }
            let runs = measuredRuns(11), more = try costs(with, runs: runs, write), plain = try costs(without, runs: runs, write)
            expectEqual(with.shows(with.orders[0], "taxed"), FormulaValue.number(10 * (1 + Double(10 + runs) / 100)).shown())
            report(String(format: "%6d formulas read a value, a key typed in it, main: the commit %6.3f ms more than with no formula (budget %.1f), %6.2f in all until every answer stood, off the main actor %6.2f",
                          size, more.commit - plain.commit, Budget.formulaReadByAll, more.main - plain.main, more.offMain))
            if holdsToBudgets { expect(more.commit - plain.commit < Budget.formulaReadByAll, "a key \(size) formulas read took the main actor \(more.commit - plain.commit) ms more") }
        }
    },
    test("a thousand answers that each sum the same thousand values") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard))
        #if DEBUG
        let count = 50
        #else
        let count = 1_000
        #endif
        let recipe = Recipe(order: ["share": "total / sum(placed by.orders.total) * 100"])
        let with = try Shop(registry, customers: 1, orders: count, recipe), without = try Shop(registry, customers: 1, orders: count, Recipe())
        let write: @MainActor (Shop, Int) -> Void = { shop, run in shop.set("total", .number(Double(1_000 + run)), of: shop.orders[run * 4 + 1]) }
        let runs = measuredRuns(7), more = try costs(with, runs: runs, write), plain = try costs(without, runs: runs, write)
        report(String(format: "%6d orders' shares of one customer's total, one's total typed, main: the commit %6.3f ms more than with no formula, %6.2f in all, off the main actor %6.1f (budget %.0f); opened in %.1f on the main actor more and %.1f off it",
                      count, more.commit - plain.commit, more.main - plain.main, more.offMain, Budget.formulaSharedOffMain, with.opening.main - without.opening.main, with.opening.offMain - without.opening.offMain))
        if holdsToBudgets { expect(more.offMain < Budget.formulaSharedOffMain, "\(count) shares of one total took \(more.offMain) ms off the main actor") }
    },
    test("a file of formulas is open before its answers are, and they come soon after") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard))
        for size in sizes {
            let recipe = Recipe(customer: ["average": "avg(orders.total)"], order: ["taxed": "if(paid, total * 1.2, total)"])
            var main: [Double] = [], off: [Double] = []
            for _ in 0 ..< measuredRuns(5) {
                let with = try Shop(registry, customers: size / 10, orders: size, recipe).opening, without = try Shop(registry, customers: size / 10, orders: size, Recipe()).opening
                main.append(with.main - without.main)
                off.append(with.offMain - without.offMain)
            }
            report(String(format: "%6d formulas in a file as it opens: %6.1f ms more of the main actor than with none (budget %.0f), %6.1f off it (budget %.0f)",
                          size + size / 10, middle(main), Budget.formulaOpening, middle(off), Budget.formulaOpeningOffMain))
            if holdsToBudgets {
                expect(middle(main) < Budget.formulaOpening, "opening \(size) formulas took the main actor \(middle(main)) ms")
                expect(middle(off) < Budget.formulaOpeningOffMain, "opening \(size) formulas took \(middle(off)) ms off the main actor")
            }
        }
    },
    test("a shape dragged past a formula that goes by every order costs an event little") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard))
        for size in sizes {
            let recipe = Recipe(order: ["share": "total / sum({:is-a(\\\"Order\\\")}.total)"])
            let with = try Shop(registry, customers: size / 10, orders: size, recipe), without = try Shop(registry, customers: size / 10, orders: size, Recipe())
            let drag: @MainActor (Shop, Int) -> Void = { shop, run in shop.editor.transact("Move") { $0.moveBox(shop.orders[5], to: CGPoint(x: run * 3, y: run * 2)) } }
            let runs = measuredRuns(21), more = try costs(with, runs: runs, drag), plain = try costs(without, runs: runs, drag)
            let write: @MainActor (Shop, Int) -> Void = { shop, run in shop.set("total", .number(Double(1_000 + run)), of: shop.orders[run * 7]) }
            let typed = try costs(with, runs: measuredRuns(5), write), typedPlain = try costs(without, runs: measuredRuns(5), write)
            report(String(format: "%6d orders each of a share of all, one dragged, main: %6.3f ms an event more than with no formula (budget %.1f), off the main actor %6.3f; one's total typed, the commit %6.3f more, %6.2f in all, off %6.2f",
                          size, more.main - plain.main, Budget.formulaDrag, more.offMain, typed.commit - typedPlain.commit, typed.main - typedPlain.main, typed.offMain))
            if holdsToBudgets { expect(more.main - plain.main < Budget.formulaDrag, "a drag event took the main actor \(more.main - plain.main) ms more") }
        }
    },
    test("a letter of a formula: the list by the field is made in two milliseconds, whatever the file holds") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard))
        for size in sizes {
            let shop = try Shop(registry, customers: size / 10, orders: size, prices: size, types: 200, Recipe(customer: ["average": "avg(orders.total)"]))
            let desk = Desk(shop)
            defer { desk.close() }
            for (words, cell, typed, text) in [
                ("a price's formula", FormulaCell(shop.prices[7], "", .new), "=", "pri * {\"pri"), ("an order's", FormulaCell(shop.orders[7], "", .new), "=", "tot + pri"),
                ("the type's", FormulaCell(shop.customer, "average", .formula), " ", "avg(orders.to") ] {
                let cost = try desk.write(text, in: cell, typed: typed)
                report(String(format: "%6d orders and as many prices, %@ formula: opened in %6.2f ms, a letter %6.2f at the most (%@), its list %5.2f (budget %.1f)",
                              size, words, cost.opened, cost.letter, cost.at, cost.list, Budget.formulaList))
                if holdsToBudgets { expect(cost.list < Budget.formulaList, "a list by \(words) took the main actor \(cost.list) ms") }
            }
        }
    },
])

/// A shop's board in an unshown window, and a field open over a value of it, typed in as a person types.
@MainActor private final class Desk {
    let shop: Shop
    let window: NSWindow

    init(_ shop: Shop) {
        self.shop = shop
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let canvas = CanvasView(editor: shop.editor)
        window.contentView = canvas
        shop.editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
        window.makeFirstResponder(canvas)
    }

    /// What opening a field and typing a text in it costs the main thread: the opening, the dearest letter and which it was, and the dearest list.
    func write(_ text: String, in cell: FormulaCell, typed: String) throws -> (opened: Double, letter: Double, at: String, list: Double) {
        let writing = try require(shop.editor.inPlaceWriting), light = try require(shop.editor.formulaLight)
        let opened = threadCPUTime { expect(light.open(FormulaOpening(cell, part: cell.content == .formula ? .formula : .value, typed: typed)), "the field opens") }.milliseconds
        land()
        var most = 0.0, at = ""
        for letter in text {
            let cost = threadCPUTime { window.press(String(letter)) }.milliseconds
            if cost > most { (most, at) = (cost, String(letter)) }
            land()
        }
        let list = Double(writing.listingCost) / 1e6
        shop.editor.closeCard()
        while shop.editor.canUndo { shop.editor.undo() }
        land()
        return (opened, most, at, list)
    }

    private func land() {
        _ = spinRunLoop(until: { [shop] in
            shop.scheduler.advance(by: .milliseconds(100))
            return shop.editor.inPlaceWriting?.isWorking != true && shop.editor.formulas?.isBusy != true
        }, timeout: 60)
    }

    func close() { window.close() }
}
