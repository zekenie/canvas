import Canvas
import CanvasTesting
import Formulas
import Foundation
import TestKit

// What was read to come to an answer, how values are shown, what is checked before any shape is asked, the functions as a table,
// what a kept formula's names mean, and what a world may keep or not have ready.

@MainActor private func explained(_ board: TestBoard, _ shape: String, _ formula: String) throws -> (FormulaWorking, FormulaTree) {
    let evaluation = board.evaluate(shape, formula, explaining: true)
    return (try require(evaluation.working), try FormulaTree(reading: formula))
}

@MainActor let workingTests = Suite("What was read", [
    test("each part says the shapes it took a value of, with the value and the arrows that led there") {
        let board = Boards.orders()
        let (result, tree) = try explained(board, "acme", "avg(orders.total)")
        expectEqual(result.outcome, .value(.number(48.5)))
        let read = try require(result.read(at: 4..<16))
        expectEqual(read.name, "orders")
        expectEqual(read.steps, 1)
        expectEqual(read.items.map(\.value), [.number(32), .number(65)])
        expectEqual(read.items.map(\.shape), [board.id("o1"), board.id("o2")])
        expectEqual(read.arrows, [board.id("a1"), board.id("a2")])
        let pieces = result.inPlace(of: tree, today: board.today, title: { _ in nil })
        expectEqual(pieces.map(\.text).joined(), "avg(32, 65)")
        expectEqual(pieces.compactMap(\.reference), [4..<16])
    },
    test("the shapes a test turned away are told, and the arrows that led to them") {
        let board = Boards.orders()
        let (result, _) = try explained(board, "globex", "sum(orders[not paid].total)")
        let read = try require(result.reads.first)
        expectEqual(read.items.map(\.shape), [board.id("o4"), board.id("o5")])
        expectEqual(read.turnedAway.map(\.item.shape), [board.id("o3")])
        expectEqual(read.turnedAway.map(\.test), [11..<19])
        expectEqual(Set(read.arrows), [board.id("a3"), board.id("a4"), board.id("a5")])
    },
    test("a shape with nothing to give is told, and so are words left out among numbers") {
        let board = Boards.trip()
        let (result, _) = try explained(board, "total", "sum(incoming.cost)")
        let read = try require(result.reads.first)
        expectEqual(read.without.map(\.shape), [board.id("insurance")])
        expectEqual(read.without.map(\.name), ["cost"])
        expectEqual(read.items.map(\.value), [.number(1480), .number(420), .number(360)])
        board.update("insurance") { $0.own = [("cost", .text("TBD"))] }
        let words = try require(try explained(board, "total", "max(incoming.cost)").0.reads.first)
        expectEqual(words.items.map(\.value), [.number(1480), .number(420), .number(360)])
        expect(words.without.contains { $0.value == .text("TBD") && $0.shape == board.id("insurance") }, "the words are left out, and said")
    },
    test("a count reads shapes, and what a formula that reads nothing says is a dash, or nothing as an argument") {
        let board = Boards.orders()
        let (result, tree) = try explained(board, "initech", "avg(orders.total) + orders.total")
        expectEqual(result.inPlace(of: tree, today: board.today, title: { _ in nil }).map(\.text).joined(), "avg() + –")
        let (counted, countTree) = try explained(board, "acme", "count(orders) + 1")
        expectEqual(counted.inPlace(of: countTree, today: board.today, title: { board.shape(board.key($0))?.title }).map(\.text).joined(), "count(#1041, #1042) + 1")
        let (long, longTree) = try explained(board, "globex", "sum(orders.total) + 1")
        board.update("o5") { $0.own = [("total", .number(60))] }
        expectEqual(long.inPlace(of: longTree, today: board.today, limit: 2, title: { _ in nil }).map(\.text).joined(), "sum(110, 70, 60) + 1")
        expectEqual(long.inPlace(of: longTree, today: board.today, limit: 1, title: { _ in nil }).map(\.text).joined(), "sum(110, … 2 more) + 1")
    },
    test("only the part taken of an if is read") {
        let board = Boards.orders()
        let (result, _) = try explained(board, "o1", "if(paid, total, placed)")
        expectEqual(result.reads.map(\.name), ["paid", "total"])
    },
    test("working an answer out for a closed part is the world's to keep: it is asked, and not asked where the answer is explained") {
        let board = Boards.sprint()
        let world = KeepingWorld(board)
        let text = "sum({:is-a(\"Task\")}.points) + capacity"
        let kept = try FormulaEvaluator().evaluate(FormulaText(text), for: board.id("s12"), in: world)
        expectEqual(kept.value, .number(114))
        expectEqual(world.asked, ["sum({:is-a(\"Task\")}.points)"])
        world.asked = []
        let explained = try FormulaEvaluator().evaluate(FormulaText(text), for: board.id("s12"), in: world, isExplaining: true)
        expectEqual(explained.value, .number(26 + 22))
        expectEqual(world.asked, [])
        let part = try require(FormulaTree(reading: text).closedParts.first)
        expectEqual(try FormulaEvaluator().evaluate(part, in: board).value, .number(26))
    },
])

/// A world that has answered one closed part already, wrongly on purpose, so what is asked of it shows.
final class KeepingWorld: FormulaWorld {
    let board: TestBoard
    var asked: [String] = []

    init(_ board: TestBoard) { self.board = board }

    var today: FormulaDay { board.today }
    func subjects(_ shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaSubject?] { try board.subjects(shapes) }
    func names(for key: FormulaNamesKey) throws(FormulaHalt) -> FormulaNames { try board.names(for: key) }
    func values(in slot: String, of shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaValue] { try board.values(in: slot, of: shapes) }
    func items(_ list: FormulaList, of shapes: [ShapeID]) throws(FormulaHalt) -> [[FormulaItem]] { try board.items(list, of: shapes) }
    func found(by query: String, names: [String: ShapeID], for shape: ShapeID?) throws(FormulaHalt) -> [ShapeID] { try board.found(by: query, names: names, for: shape) }
    func titles(of shapes: [ShapeID]) throws(FormulaHalt) -> [String?] { try board.titles(of: shapes) }
    func isValueSomewhere(_ name: String) throws(FormulaHalt) -> Bool { try board.isValueSomewhere(name) }
    func isRowSomewhere(_ name: String) throws(FormulaHalt) -> Bool { try board.isRowSomewhere(name) }
    func shapes(called title: String) -> [ShapeID] { board.shapes(called: title) }
    func glance(at slot: String, of shape: ShapeID) -> FormulaValue { board.glance(at: slot, of: shape) }
    func numberNames() -> [String] { board.numberNames() }

    func closedAnswer(of part: FormulaClosedPart, names: [String: ShapeID]) throws(FormulaHalt) -> FormulaPartAnswer? {
        asked.append(part.text)
        return FormulaPartAnswer(.list([.number(92)]))
    }
}

@MainActor let valueShowingTests = Suite("Showing values", [
    test("a number to two decimals, three figures under a tenth, separators from five figures") {
        func shown(_ number: Double, grouped: Bool = false) -> String { FormulaValue.number(number).shown(grouped: grouped) }
        expectEqual(shown(48.5), "48.5")
        expectEqual(shown(1480), "1480")
        expectEqual(shown(2026), "2026")
        expectEqual(shown(1.0 / 3), "0.33")
        expectEqual(shown(0.001234), "0.00123")
        expectEqual(shown(0.09996), "0.1")
        expectEqual(shown(-0.04), "-0.04")
        expectEqual(shown(0), "0")
        expectEqual(shown(8055.5555), "8055.56")
        expectEqual(shown(28649), "28,649")
        expectEqual(shown(-12345.678), "-12,345.68")
        expectEqual(shown(1_234_567), "1,234,567")
        expectEqual(shown(8146, grouped: true), "8,146")
        expectEqual(shown(999, grouped: true), "999")
        expectEqual(shown(1e21), "1,000,000,000,000,000,000,000")
    },
    test("a number typed and a number worked out read alike") {
        let board = Boards.trip()
        expectEqual(board.shows("flights", "cost"), "1480")
        expectEqual(board.shows("hotel", "cost"), "420")
    },
    test("a day, words, yes and no, a blank, a list") {
        let today = FormulaDay(year: 2026, month: 12, day: 12)
        expectEqual(FormulaValue.day(today).shown(today: today), "Dec 12")
        expectEqual(FormulaValue.day(FormulaDay(year: 2025, month: 12, day: 12)).shown(today: today), "Dec 12, 2025")
        expectEqual(FormulaValue.day(today).shown(), "Dec 12, 2026")
        expectEqual(FormulaValue.text("TBD").shown(), "TBD")
        expectEqual(FormulaValue.yes(true).shown(), "yes")
        expectEqual(FormulaValue.yes(false).shown(), "no")
        expectEqual(FormulaValue.blank.shown(), "–")
        expectEqual(FormulaValue.list([.number(1), .text("a")]).shown(), "1, a")
        expectEqual(FormulaValue.shape(ShapeID()).shown(title: { _ in "Acme" }), "Acme")
    },
])

@MainActor let checkerTests = Suite("The check", [
    test("a name nothing is called, and a name the far end of a row lacks, are slips for every shape") {
        let board = Boards.orders()
        let key = board.key(of: "acme")
        func slip(_ text: String) throws -> FormulaProblem? {
            try FormulaChecker().problem(in: FormulaText(text), for: key, in: board)
        }
        expectEqual(try slip("avg(ordrs.total)")?.line, "Nothing is called “ordrs”; “orders”?")
        expectEqual(try slip("avg(orders.totl)")?.line, "An Order has no “totl”; “total”?")
        expectEqual(try slip("avg(orders.total) +")?.kind, .unfinished)
        expectEqual(try slip("avrg(orders.total)")?.line, "There is no “avrg”; “avg”?")
        expectEqual(try slip("if(1)")?.message, "if takes a test and one or two values.")
        expect(try slip("avg(orders.total)") == nil)
        expect(try slip("name & ' ' & region & today & me.name") == nil)
    },
    test("what only some shapes have is no slip, and a name nothing has anywhere is") {
        let board = Boards.orders()
        board.update("globex") { $0.own.append(("nickname", .text("G"))) }
        let key = board.key(of: "acme")
        expect(try FormulaChecker().problem(in: FormulaText("nickname"), for: key, in: board) == nil)
        expect(try FormulaChecker().problem(in: FormulaText("sum({:is-a('Order')}.total)"), for: key, in: board) == nil)
        expectEqual(try FormulaChecker().problem(in: FormulaText("nickname2"), for: key, in: board)?.message, "Nothing is called “nickname2”.")
        expectEqual(try FormulaChecker().problem(in: FormulaText("sum({:is-a('Order')}.cots)"), for: key, in: board)?.message, "None of them has a “cots”.")
    },
    test("a choice a field never is, shapes where a number goes, a test that is no yes or no") {
        let board = Boards.orders()
        let key = board.key(of: "acme")
        func slip(_ text: String) throws -> String? {
            let found = try FormulaChecker().problem(in: FormulaText(text), for: key, in: board)
            return found?.line
        }
        expectEqual(try slip("region = 'Wset'"), "region is never “Wset”; “West”?")
        expectEqual(try slip("region = West"), "“West” is a choice; “\"West\"”?")
        expect(try slip("region = 'west'") == nil)
        expectEqual(try slip("sum(orders)"), "“orders” is shapes, not numbers; “orders.total”?")
        expectEqual(try slip("orders * 2"), "“orders” is shapes, not numbers; “orders.total”?")
        expectEqual(try slip("sum(inside)"), "“inside” is shapes, not numbers; “inside.total”?")
        expectEqual(try slip("if(averageOrder, 'big')"), "“averageOrder” is a number, not yes or no; “averageOrder != blank”?")
        expectEqual(try slip("orders[total]"), "“total” is a number, not yes or no; “total != blank”?")
        expectEqual(try slip("not name"), "“name” is text, not yes or no; “name != blank”?")
        expect(try slip("if(averageOrder > 50 and not region = 'East', 'big')") == nil)
    },
])

@MainActor let functionTests = Suite("Functions", [
    test("the functions of the language are a table with what each takes, gives and is also called") {
        let names = FormulaFunctionTable.standard.functions.map(\.name)
        expectEqual(names, ["sum", "avg", "min", "max", "count", "any", "all", "first", "last", "sort", "unique", "take", "join", "contains", "if", "round", "abs", "date", "year", "month", "day"])
        for function in FormulaFunctionTable.standard.functions { expect(!function.gives.isEmpty, function.name) }
        expectEqual(FormulaFunctionTable.standard.function(named: "AVG")?.aliases.map(\.name), ["average", "mean", "averageif", "averageifs"])
    },
    test("what is said of a call that has no function, or too few things or too many") {
        let board = Boards.orders()
        expectEqual(board.says("acme", "average(orders.total)"), "! There is no “average”; “avg”?")
        expectEqual(board.says("acme", "sumif(orders.total)"), "! There is no “sumif”; put the test in brackets: sum(orders[paid].total).")
        expectEqual(board.says("acme", "len(name)"), "! There is no “len”.")
        expectEqual(board.says("acme", "NOW()"), "! There is no “NOW”; “today”?")
        expectEqual(board.says("acme", "abs(1, 2)"), "! abs takes one value.")
        expectEqual(board.says("acme", "sum()"), "! sum takes a list, or several values.")
        expectEqual(board.says("acme", "if(1)"), "! if takes a test and one or two values.")
        expectEqual(board.says("acme", "today()"), "Dec 12")
    },
    test("a plugin adds a function that takes values and gives a value") {
        let double = FormulaFunction(name: "Double", least: 1, most: 1, gives: "twice its number", aliases: [FormulaAlias("twice")]) { arguments throws(FormulaProblem) in
            guard case .number(let number)? = arguments[0].first else { throw FormulaProblem(.value, short: "no number", message: "Double wants a number.") }
            return .number(number * 2)
        }
        let registry = try Registry(plugins: [FormulasPlugin(), Contributor(id: "doubling") { $0.formulaFunction(double) }])
        let table = FormulaFunctionTable(registry: registry)
        expectEqual(table.functions.map(\.name).suffix(2), ["day", "double"])
        let board = Boards.orders()
        expectEqual(board.evaluate("o2", FormulaText("double(total) + 1"), functions: table).value, .number(131))
        expectEqual(board.evaluate("o2", FormulaText("double(paid)"), functions: table).problem?.message, "Double wants a number.")
        expectEqual(board.evaluate("acme", FormulaText("double(orders)"), functions: table).problem?.message, "“orders” is shapes, not numbers.")
        expectEqual(board.evaluate("acme", FormulaText("twice(1)"), functions: table).problem?.line, "There is no “twice”; “double”?")
        expectEqual(table.functions.count, FormulaFunctionTable.standard.functions.count + 1)
    },
    test("a function named twice is a conflict, and one that can't be written is refused") {
        let again = FormulaFunction(name: "sum", least: 1, most: nil, gives: "nothing") { _ in .blank }
        do {
            _ = try Registry(plugins: [FormulasPlugin(), Contributor(id: "again") { $0.formulaFunction(again) }])
            expect(false, "a name twice")
        } catch let error as RegistryError {
            expectEqual(error, .conflict(point: "FormulaFunctions", key: "sum", plugins: ["formulas", "again"]))
        }
        let bad = FormulaFunction(name: "two words", least: 1, most: 1, gives: "nothing") { _ in .blank }
        do {
            _ = try Registry(plugins: [FormulasPlugin(), Contributor(id: "bad") { $0.formulaFunction(bad) }])
            expect(false, "a name that can't be written")
        } catch let error as RegistryError {
            expectEqual(error, .invalid(point: "FormulaFunctions", reason: "two words can't be written as a function in a formula"))
        }
    },
])

@MainActor let namingTests = Suite("What a kept formula's names mean", [
    test("the value a name stands for on a shape is the one a formula reads by it there, in the order its names are read in") {
        // Each value says what it is kept under.
        func own(_ keys: String...) -> Values { keys.map { ($0, .text($0)) } }
        let title = String(FormulaNames.titleSlot.dropFirst())
        let board = TestBoard()
        board.type("thing", "Thing", color: "blue", fields: [
            board.field(title, .text), board.field("points", .text, label: "size"), board.field("size", .text, label: "points"),
            board.field("averageOrder", .text, label: "mean order"), board.field("today", .text),
        ], note: "thing note")
        board.type("shelf", "Shelf", color: "green", fields: [board.field("cost", .text)], note: "shelf note")
        board.relation("holds", "Holds", from: "thing", to: "shelf", toRow: "color", declaredBy: "holds end")
        board.note("it", "It", types: ["thing"], own: own(title, "points", "size", "averageOrder", "today", "unit_price", "cost"))
        board.note("shelved", "Shelved", types: ["shelf"], own: own("cost"))
        board.note("plain", "Plain", own: own("cost", "color"))
        let names = [title, title.capitalized, "points", "size", "mean order", "meanOrder", "averageOrder", "average order", "today", "unit price", "unit_price", "unitPrice", "color", "cost", "nothing"]
        for shape in ["it", "shelved", "plain"] {
            let given = try board.names(for: board.key(of: shape)), keys = try require(board.shape(shape)).own.map(\.key)
            for name in names {
                for order in [FormulaText.NameOrder.keysFirst, .labelsFirst] {
                    let slot = FormulaNames.slot(of: name, in: given, typedKeys: keys, order: order)
                    let read = board.evaluate(shape, FormulaText("me.'\(name)'", order: order), several: true).outcome
                    let stands: FormulaValue? = switch slot {
                    case "$title"?: .text(board.shape(shape)?.title ?? "")
                    case "$color"?: .text(shape == "it" ? "blue" : "green")
                    case let key?: .text(key)
                    case nil: nil
                    }
                    if let stands { expectEqual(read, .value(stands), "\(name) on \(shape), \(order)") } else {
                        if case .value(.text(let text)) = read { expect(false, "\(name) on \(shape) reads \(text) and stands for nothing") }
                    }
                }
            }
        }
        // The same name read either way, the word of the language where nothing is called so, and a row for what it is.
        expectEqual([FormulaText.NameOrder.keysFirst, .labelsFirst].map { FormulaNames.slot(of: "points", in: try? board.names(for: board.key(of: "it")), order: $0) }, ["points", "size"])
        expectEqual(FormulaNames.slot(of: title, in: try board.names(for: board.key(of: "it"))), title)
        expectEqual(FormulaNames.slot(of: title, in: try board.names(for: board.key(of: "shelved"))), FormulaNames.titleSlot)
        expectEqual(FormulaNames.slot(of: "color", in: try board.names(for: board.key(of: "it"))), "$color")
        expectEqual(FormulaNames.slot(of: "color", in: try board.names(for: board.key(of: "shelved"))), nil, "a row of things")
        expectEqual(FormulaNames.slot(of: "color", in: nil, typedKeys: ["color"]), "color")
    },
    test("a value's key renamed is written anew, bare where it can be, in quotes where it can't") {
        let formula = FormulaText("sum(incoming.cost) + cost + count(inside[cost > 1])", names: ["cost": ShapeID()].filter { _ in false })
        expectEqual(formula.renamed(.name(from: "cost", to: "price")).text, "sum(incoming.price) + price + count(inside[price > 1])")
        expectEqual(formula.renamed(.name(from: "Cost", to: "average price")).text, "sum(incoming.average price) + average price + count(inside[average price > 1])")
        expectEqual(formula.renamed(.name(from: "cost", to: "rent and tax")).text, "sum(incoming.rentAndTax) + rentAndTax + count(inside[rentAndTax > 1])")
        expectEqual(formula.renamed(.name(from: "cost", to: "2027 plan")).text, "sum(incoming.'2027 plan') + me.'2027 plan' + count(inside[cost > 1])")
        expectEqual(formula.renamed(.name(from: "other", to: "x")), formula)
        expectEqual(FormulaText("1 +").renamed(.name(from: "a", to: "b")).text, "1 +")
    },
    test("a name bound to an arrow stays as written, and a renamed title in braces is written by the engine that reads it") {
        let arrow = ShapeID(), acme = ShapeID()
        let formula = FormulaText("sum(buys.total) + {\"Acme\"}.cost", names: ["buys": arrow, "\"Acme\"": acme])
        expectEqual(formula.renamed(.name(from: "buys", to: "orders")).text, formula.text)
        let renamed = formula.renamed(.queries({ $0.replacingOccurrences(of: "Acme", with: "Acme 2") }, keys: ["\"Acme\"": "\"Acme 2\""]))
        expectEqual(renamed.text, "sum(buys.total) + {\"Acme 2\"}.cost")
        expectEqual(renamed.names, ["buys": arrow, "\"Acme 2\"": acme])
    },
    test("a value of one shape's own renamed is written anew where it is read off that shape: bare or after me in a formula of its own, by its title in any") {
        let budget = ShapeID(), formula = FormulaText("cost + me.cost + sum(inside.cost) + {\"Budget\"}.cost + {\"Plan\"}.cost", names: ["Budget": budget, "Plan": ShapeID()])
        expectEqual(formula.renamed(.value(of: budget, from: "cost", to: "price", isIts: true)).text,
                    "price + me.price + sum(inside.cost) + {\"Budget\"}.price + {\"Plan\"}.cost")
        expectEqual(formula.renamed(.value(of: budget, from: "Cost", to: "unit price", isIts: false)).text,
                    "cost + me.cost + sum(inside.cost) + {\"Budget\"}.unit price + {\"Plan\"}.cost")
        expectEqual(formula.renamed(.value(of: ShapeID(), from: "cost", to: "price", isIts: false)), formula)
        let tested = FormulaText("count(inside[cost > me.cost])", names: [:])
        expectEqual(tested.renamed(.value(of: budget, from: "cost", to: "price", isIts: true)).text, "count(inside[cost > me.price])", "in a test a bare name is the item's")
    },
    test("what a formula reads last is what a value made of it would be called, and no word of the language is") {
        func last(_ text: String) -> String? { (try? FormulaTree(reading: text))?.lastNameRead }
        expectEqual(last("sum(inside.points)"), "points")
        expectEqual(last("cost * quantity"), "quantity")
        expectEqual(last("{\"Budget\"}.total spend + 1"), "total spend")
        expectEqual(last("count(orders)"), "orders")
        expectEqual([last("3 * 140"), last("count(inside)"), last("today + 3"), last("1 +")], [nil, nil, nil, nil])
        expectEqual(["today", "Inside", "and", "yes", "me"].filter(FormulaText.isWord), ["today", "Inside", "and", "yes", "me"])
        expectEqual(["cost", "orders", "color"].filter(FormulaText.isWord), [])
    },
])

@MainActor let haltingTests = Suite("A world that isn't ready", [
    test("stopped by notReady at any read, a formula is run again from its start and comes to what it comes to") {
        let board = Boards.orders()
        for formula in ["avg(orders.total)", "sum(orders[not paid].total)", "join(sort(orders, total).title)", "if(averageOrder > 50, 'big', 'small')", "count({:is-a('Order')}[total > 60])"] {
            let plain = board.evaluate("globex", FormulaText(formula)).outcome
            let slow = SlowWorld(board)
            var runs = 0, outcome: FormulaAnswer.Outcome?
            while outcome == nil, runs < 200 {
                runs += 1
                outcome = try? FormulaEvaluator().evaluate(FormulaText(formula), for: board.id("globex"), in: slow).outcome
            }
            expectEqual(outcome, plain, formula)
            expect(runs > 1, "\(formula) was stopped")
        }
    },
])

/// A world that has nothing ready the first time it is asked for it.
final class SlowWorld: FormulaWorld {
    let board: TestBoard
    private var ready: Set<String> = []

    init(_ board: TestBoard) { self.board = board }

    private func ask(_ what: String) throws(FormulaHalt) {
        if ready.insert(what).inserted { throw .notReady }
    }

    var today: FormulaDay { board.today }
    func subjects(_ shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaSubject?] { try ask("subjects \(shapes)"); return try board.subjects(shapes) }
    func names(for key: FormulaNamesKey) throws(FormulaHalt) -> FormulaNames { try board.names(for: key) }
    func values(in slot: String, of shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaValue] { try ask("values \(slot) \(shapes)"); return try board.values(in: slot, of: shapes) }
    func items(_ list: FormulaList, of shapes: [ShapeID]) throws(FormulaHalt) -> [[FormulaItem]] { try ask("items \(list) \(shapes)"); return try board.items(list, of: shapes) }
    func found(by query: String, names: [String: ShapeID], for shape: ShapeID?) throws(FormulaHalt) -> [ShapeID] { try ask("found \(query)"); return try board.found(by: query, names: names, for: shape) }
    func titles(of shapes: [ShapeID]) throws(FormulaHalt) -> [String?] { try ask("titles \(shapes)"); return try board.titles(of: shapes) }
    func isValueSomewhere(_ name: String) throws(FormulaHalt) -> Bool { try board.isValueSomewhere(name) }
    func isRowSomewhere(_ name: String) throws(FormulaHalt) -> Bool { try board.isRowSomewhere(name) }
    func shapes(called title: String) -> [ShapeID] { board.shapes(called: title) }
    func glance(at slot: String, of shape: ShapeID) -> FormulaValue { board.glance(at: slot, of: shape) }
    func numberNames() -> [String] { board.numberNames() }
}
