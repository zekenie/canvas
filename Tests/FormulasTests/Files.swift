import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import TestKit

// Files whose answers are tested, and what holds the answers to them.

/// Customers (a region, what their orders average, how many are unpaid) and orders (a total, whether they are paid, what share of
/// their customer's they are), placed by arrows of a relationship: two by Acme, one by Bolt.
@MainActor func shop(today: @escaping @MainActor () -> FormulaDay = { decemberDay }) throws -> EditorHarness {
    let customer = id(1), order = id(2), placed = id(3)
    return try EditorHarness(plugins: goods(today: today), file: CanvasFile(root: CanvasDocument(shapes: [
        type(customer, "Customer", [field("region", .choice), field("averageOrder", .number, "average order", formula: "avg(orders.total)"),
                                    field("unpaid", .number, formula: "count(orders[not paid])"),
                                    field("big", .yesNo, formula: "average order > 50")], tint: "blue", tintFormula: "if(average order > 50, 'red')"),
        type(order, "Order", [field("total"), field("paid", .yesNo), field("share", .number, formula: "total / sum(placed by.orders.total) * 100")]),
        type(placed, "Placed by", [field("rush", .yesNo)], relates: true),
        record(id(4), Link(from: order, to: placed), "placed by"),
        record(id(5), Link(from: placed, to: customer)),
        record(id(10), Chore(unit), "Acme", of: [customer], ["region": "East"]),
        record(id(11), Chore(unit), "Bolt", of: [customer]),
        record(id(20), Chore(unit), "One", of: [order], ["total": 32, "paid": true]),
        record(id(21), Chore(unit), "Two", of: [order], ["total": 64]),
        record(id(22), Chore(unit), "Three", of: [order], ["total": 90]),
        record(id(30), Link(from: id(20), to: id(10)), of: [placed]),
        record(id(31), Link(from: id(21), to: id(10)), of: [placed]),
        record(id(32), Link(from: id(22), to: id(11)), of: [placed]),
    ])))
}

/// Four steps in a row, each ending its days after the last of those before it does: Design 3, Build 8, Test 10, Launch 11.
@MainActor func plan() throws -> EditorHarness {
    let step = id(1)
    return try EditorHarness(plugins: goods(), file: CanvasFile(root: CanvasDocument(shapes: [
        type(step, "Step", [field("days"), field("ends", .number, formula: "max(incoming.ends, 0) + days")]),
        record(id(10), Chore(unit), "Design", of: [step], ["days": 3]),
        record(id(11), Chore(unit), "Build", of: [step], ["days": 5]),
        record(id(12), Chore(unit), "Test", of: [step], ["days": 2]),
        record(id(13), Chore(unit), "Launch", of: [step], ["days": 1]),
        record(id(20), Link(from: id(10), to: id(11))),
        record(id(21), Link(from: id(11), to: id(12))),
        record(id(22), Link(from: id(12), to: id(13))),
    ])))
}

/// The same file in an editor where nothing lands later, as a picture's and a rehearsal's.
@MainActor func still(_ h: EditorHarness, today: @escaping @MainActor () -> FormulaDay = { decemberDay }) throws -> CanvasEditor {
    CanvasEditor(registry: try Registry(plugins: goods(today: today)), file: h.editor.file, scheduler: StoppedScheduler())
}

/// A day that a test turns.
@MainActor final class Clock { var day = decemberDay }

extension EditorHarness {
    var formulas: FormulaIndex { editor.formulas! }

    /// Runs what formulas have to do to its end.
    func settleFormulas(file: StaticString = #fileID, line: UInt = #line) {
        wait(0)
        guard formulas.isBusy else { return }
        spinRunLoop(until: {
            // A run that waits for a rest in the changes has one.
            self.wait(200)
            return !self.formulas.isBusy
        }, timeout: 10, file: file, line: line)
    }

    /// Has the next run do nothing here, so that all of it is done off the main actor, and waits for that to end while the main actor
    /// hears nothing: what came of it is on its way home.
    func sendAway(_ change: () throws -> Void) rethrows {
        var isFirst = true
        formulas.cutsRuns = {
            defer { isFirst = false }
            return isFirst ? 0 : nil
        }
        try change()
        formulas.cutsRuns = nil
        Thread.sleep(forTimeInterval: 0.3)
    }

    /// What shows in a slot of a shape, in words: the answer, or what is wrong.
    func shows(_ shape: ShapeID, _ slot: String) -> String { editor.shows(shape, slot) }

    func type(_ value: JSONValue?, in slot: String, of shape: ShapeID) {
        editor.transact { transaction in
            transaction.update(inFile: shape) { record in
                var values = record[Typed.self] ?? TypedValues()
                values.values[slot] = value
                record[Typed.self] = values
            }
        }
    }

    /// Gives a shape a formula of its own, or takes it.
    func give(_ formula: String?, names: [String: ShapeID] = [:], in slot: String, of shape: ShapeID) {
        editor.transact { transaction in
            transaction.update(inFile: shape) { record in
                var formulas = record[FormulasProperty.self] ?? ShapeFormulas()
                formulas[slot] = formula.map { KeptFormula(FormulaText($0, names: names)) }
                record[FormulasProperty.self] = formulas
            }
        }
    }

    /// Writes another formula in a type's field.
    func recast(_ type: ShapeID, _ slot: String, _ formula: String?, names: [String: ShapeID] = [:]) {
        editor.transact { transaction in
            transaction.update(inFile: type) { record in
                guard var recipe = record[Recipes.self], let place = recipe.fields.firstIndex(where: { $0.key == slot }) else { return }
                recipe.fields[place].formula = formula
                recipe.fields[place].names = names
                record[Recipes.self] = recipe
            }
        }
    }

    /// Calls a type's field something else, under the key it has.
    func relabel(_ type: ShapeID, _ key: String, _ label: String) {
        change(type) { recipe in if let place = recipe.fields.firstIndex(where: { $0.key == key }) { recipe.fields[place].label = label } }
    }

    /// Changes what a type gives.
    func change(_ type: ShapeID, _ body: (inout Recipe) -> Void) {
        editor.transact { transaction in
            transaction.update(inFile: type) { record in
                var recipe = record[Recipes.self] ?? Recipe()
                body(&recipe)
                record[Recipes.self] = recipe
            }
        }
    }

    /// The working of the formula that shows in a slot of a shape, or of the one of `source`'s that stands under it; nil for none.
    func working(of shape: ShapeID, _ slot: String, from source: FormulaSource? = nil) throws -> FormulaEvaluation? {
        guard let formula = formulas.formula(of: shape, slot, from: source) else { return nil }
        return try awaitResult(timeout: 20) { await self.formulas.working(formula, filling: slot, on: shape) }
    }

    func rename(_ shape: ShapeID, _ caption: String?) { editor.transact { $0.update(inFile: shape) { $0[Caption.self] = caption } } }

    /// Makes a shape of these types, and of no other.
    func make(_ shape: ShapeID, of sorts: [ShapeID]) { editor.transact { $0.update(inFile: shape) { $0[Sorts.self] = sorts.isEmpty ? nil : sorts } } }

    /// Draws a link between two shapes of the board shown.
    func link(_ link: ShapeID, from: ShapeID, to: ShapeID, of sorts: [ShapeID] = []) {
        editor.transact { $0.insert(record(link, Link(from: from, to: to), of: sorts)) }
    }
}

extension CanvasEditor {
    func shows(_ shape: ShapeID, _ slot: String) -> String {
        guard let answer = formulas?.answer(of: shape, slot) else { return "nothing" }
        switch answer.outcome {
        case .value(let value): return value.shown()
        case .problem(let problem): return "! \(problem.short) | \(problem.line)"
        }
    }
}

/// Holds every answer of the file to what the file says (`PlainAnswers`).
@MainActor func expectRight(_ h: EditorHarness, _ what: String = "", today: FormulaDay = decemberDay, file: StaticString = #fileID, line: UInt = #line) {
    let wrong = PlainAnswers(h.editor, today: today).check()
    expect(wrong.isEmpty, "\(what)\n    \(wrong.prefix(6).joined(separator: "\n    "))", file: file, line: line)
}

/// Keeps what the service tells, to hold that nothing moves untold: what it has of a shape it lets go of as the shape goes.
@MainActor final class Mirror {
    private(set) var answers: [ShapeID: [String: FormulaAnswer]] = [:]
    private(set) var told: [FormulaAnswersChange] = []

    init(_ h: EditorHarness) {
        h.editor.service(GoodsNames.self)?.onLeaving { [weak self] in self?.answers[$0] = nil }
        h.formulas.onChange { [weak self, unowned editor = h.editor] change in
            guard let self, let formulas = editor.formulas else { return }
            told.append(change)
            for (shape, slots) in change.slots {
                for slot in slots { answers[shape, default: [:]][slot] = formulas.answer(of: shape, slot) }
            }
        }
    }

    func forget() { told = [] }

    /// Every slot told of since it last forgot.
    var slots: [ShapeID: Set<String>] { told.reduce(into: [:]) { $0.merge($1.slots) { $0.union($1) } } }

    /// What has moved and was not told, of every shape there is and every one it was told of.
    func missed(_ h: EditorHarness) -> [String] {
        func words(_ answer: FormulaAnswer?) -> String {
            switch answer?.outcome {
            case nil: "nothing"
            case .value(let value)?: "\(value)"
            case .problem(let problem)?: "! \(problem.short) | \(problem.line)"
            }
        }
        return Set(Goods.records(in: h.editor).map(\.id)).union(answers.keys).flatMap { shape in
            let now = h.formulas.answers(of: shape), kept = answers[shape] ?? [:]
            return Set(now.keys).union(kept.keys).filter { now[$0] != kept[$0] }.map {
                "#\(shape.rawValue.uuidString.suffix(3)) \($0) is \(words(now[$0])), and the last told of it was \(words(kept[$0]))"
            }
        }.sorted()
    }
}

/// A shop with many customers (from #1000) and orders (from #10000), each order placed by one of them, round and round.
@MainActor func bigShop(customers: Int, orders: Int) throws -> EditorHarness {
    let small = try shop().editor.file[.root].shapes.filter { [id(1), id(2), id(3), id(4), id(5)].contains($0.id) }
    var shapes = Array(small)
    for n in 0 ..< customers { shapes.append(record(id(1_000 + n), Chore(unit), "Customer \(n)", of: [id(1)])) }
    for n in 0 ..< orders { shapes.append(record(id(10_000 + n), Chore(unit), of: [id(2)], ["total": .number(Double(n % 97))])) }
    for n in 0 ..< orders { shapes.append(record(id(100_000 + n), Link(from: id(10_000 + n), to: id(1_000 + n % customers)), of: [id(3)])) }
    return try EditorHarness(plugins: goods(), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
}
