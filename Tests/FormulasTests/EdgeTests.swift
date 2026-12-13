import Canvas
import Formulas
import Foundation
import TestKit

// Where the language is easy to get wrong: numbers and days at their ends, names written in any script, shapes of several kinds in
// one list, what a world is asked for, and what it costs.

@MainActor private func says(_ board: TestBoard, _ shape: String, _ formula: String, _ want: String, file: StaticString = #fileID, line: UInt = #line) {
    expectEqual(board.says(shape, formula), want, "\(shape)  \(formula)", file: file, line: line)
}

/// A world that notes each time the day is asked for, and keeps what closed parts came to, as the one that keeps a file's answers
/// does.
private final class NotingWorld: FormulaWorld {
    let board: TestBoard
    private(set) var daysAsked = 0
    private(set) var partsKept: [FormulaClosedPart: FormulaPartAnswer] = [:]
    private(set) var queriesAsked = 0

    init(_ board: TestBoard) { self.board = board }

    var today: FormulaDay {
        daysAsked += 1
        return board.today
    }

    func closedAnswer(of part: FormulaClosedPart, names: [String: ShapeID]) throws(FormulaHalt) -> FormulaPartAnswer? {
        if let kept = partsKept[part] { return kept }
        let evaluation = try FormulaEvaluator().evaluate(part, names: names, in: self)
        if let problem = evaluation.problem { throw .problem(problem) }
        partsKept[part] = evaluation.value.map { FormulaPartAnswer($0, lacks: evaluation.lacks) }
        return partsKept[part]
    }

    func subjects(_ shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaSubject?] { try board.subjects(shapes) }
    func names(for key: FormulaNamesKey) throws(FormulaHalt) -> FormulaNames { try board.names(for: key) }
    func values(in slot: String, of shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaValue] { try board.values(in: slot, of: shapes) }
    func items(_ list: FormulaList, of shapes: [ShapeID]) throws(FormulaHalt) -> [[FormulaItem]] { try board.items(list, of: shapes) }
    func found(by query: String, names: [String: ShapeID], for shape: ShapeID?) throws(FormulaHalt) -> [ShapeID] {
        queriesAsked += 1
        return try board.found(by: query, names: names, for: shape)
    }
    func titles(of shapes: [ShapeID]) throws(FormulaHalt) -> [String?] { try board.titles(of: shapes) }
    func isValueSomewhere(_ name: String) throws(FormulaHalt) -> Bool { try board.isValueSomewhere(name) }
    func isRowSomewhere(_ name: String) throws(FormulaHalt) -> Bool { try board.isRowSomewhere(name) }
    func shapes(called title: String) -> [ShapeID] { board.shapes(called: title) }
    func glance(at slot: String, of shape: ShapeID) -> FormulaValue { board.glance(at: slot, of: shape) }
    func numberNames() -> [String] { board.numberNames() }

    func evaluate(_ shape: String?, _ text: String) throws -> FormulaEvaluation {
        try FormulaEvaluator().evaluate(FormulaText(text), for: shape.map { board.id($0) }, in: self)
    }
}

@MainActor let edgeTests = Suite("Edges of the language", [
    test("a number past the largest is nothing, and a zero has no sign") {
        let board = Boards.orders()
        let large = "1" + String(repeating: "0", count: 308)
        says(board, "acme", "\(large) * 10", "–")
        says(board, "acme", "sum(\(large), \(large))", "–")
        says(board, "acme", "round(1, 400)", "1")
        for formula in ["-0", "0 * -1", "0 / -5", "round(-0.2)", "-(1 - 1)"] {
            let json = try String(decoding: JSONEncoder().encode(require(board.evaluate("acme", formula).value).json), as: UTF8.self)
            expectEqual(json, "0", formula)
        }
        // A thousand written with its comma is two things, and never 1.
        says(board, "acme", "1,480", "! “,” is out of place.")
        says(board, "acme", "1.2.3", "! “1.2.3” isn’t a number.")
    },
    test("a number under a tenth shows three figures, a half going up as at two decimals") {
        expectEqual(FormulaValue.shown(number: 0.03125), "0.0313")
        expectEqual(FormulaValue.shown(number: -0.03125), "-0.0313")
        expectEqual(FormulaValue.shown(number: 0.125), "0.13")
        expectEqual(FormulaValue.shown(number: 0.05), "0.05")
        expectEqual(FormulaValue.shown(number: 0.099999), "0.1")
        expectEqual(FormulaValue.shown(number: 1e-7), "0.0000001")
    },
    test("a number is written out in digits however large or small, and reads back as itself") {
        for number: Double in [1e300, 1.7976931348623157e308, 1e-200, 5e-324, 1.25e-7, 123_456_789_012_345_683_968, 9_007_199_254_740_992, 1.5e16, 0.1 + 0.2] {
            let digits = try FormulaTree(reading: "0 + " + String(format: "%.1100f", number)).canonical
            expect(!digits.contains("e"), digits)
            let again = try FormulaTree(reading: digits)
            var read: Double?
            if case .binary(_, _, let right) = again.root.content, case .constant(.number(let value)) = right.content { read = value }
            expectEqual(read, number)
            expectEqual(again.canonical, digits)
        }
    },
    test("a day and part of a day is the day it falls in, and one past the calendar is nothing") {
        let board = Boards.orders()
        says(board, "acme", "today + 0.5", "Dec 12")
        says(board, "acme", "today - 0.5", "Dec 11")
        says(board, "acme", "2024-02-28 + 1", "Feb 29, 2024")
        says(board, "acme", "2026-02-28 + 1", "Mar 1")
        says(board, "acme", "today + 0.1 * 3 * 10", "Dec 15")
        // Nine tenths added one by one come to a little under 3.
        says(board, "acme", "today + (0.6 + 0.6 + 0.6 + 0.6 + 0.6)", "Dec 15")
        let large = "1" + String(repeating: "0", count: 300)
        for formula in ["today + \(large)", "today - \(large)", "\(large) + today", "today + 4000000", "today - 4000000", "date(\(large), 1, 1)", "date(0, 1, 1)", "date(2026, -\(large), 1)"] {
            says(board, "acme", formula, "–")
        }
        says(board, "acme", "date(2026, 14, 0)", "Jan 31, 2027")
        says(board, "acme", "date(2024, 2 + 12, 29)", "Mar 1, 2025")
        says(board, "acme", "9999-12-31", "Dec 31, 9999")
        says(board, "acme", "9999-12-31 + 1", "–")
    },
    test("a day no calendar has is a slip, not a subtraction") {
        expectEqual(problem(reading: "due < 2026-02-30")?.message, "“2026-02-30” isn’t a date.")
        expectEqual(problem(reading: "due < 2026-02-30")?.range, 6..<16)
        expectEqual(problem(reading: "2026-13-01")?.message, "“2026-13-01” isn’t a date.")
        expect(problem(reading: "2026 - 02 - 30") == nil, "with spaces it is a subtraction")
        expect(problem(reading: "12026-02-30") == nil)
    },
    test("the day is asked of the world only by a formula that says it or shows one") {
        let world = NotingWorld(Boards.orders())
        expectEqual(try world.evaluate("acme", "avg(orders.total) + count(orders[placed > 2026-11-04])").value, .number(49.5))
        expectEqual(world.daysAsked, 0)
        expectEqual(try world.evaluate("globex", "today - max(orders.placed)").value, .number(3))
        expectEqual(world.daysAsked, 1)
    },
    test("ranges count characters, whatever they are made of") {
        let board = Boards.orders()
        let text = "'👩‍👩‍👧 cafe\u{301}' & ordrs"
        let range = try require(board.evaluate("acme", text).problem?.range)
        expectEqual(String(Array(text)[range]), "ordrs")
        expectEqual(range, 11..<16)
    },
    test("a name is found in any script, whole letters and all, and one of no letters as it is written") {
        let board = Boards.orders()
        board.update("acme") { $0.own += [("Größe", .number(2)), ("cafe\u{301}", .number(3)), ("🎉", .number(4)), ("🚀", .number(5)), ("3d prints", .number(6)), ("on-time", .number(7)), ("値段", .number(8))] }
        says(board, "acme", "GRÖSE", "! Nothing is called “GRÖSE”; “größe”?")
        says(board, "acme", "größe + caf\u{e9}", "5")
        says(board, "acme", "me.'🎉' * me.'🚀'", "20")
        says(board, "acme", "me.'3d prints' + me.'on-time' + onTime + 値段", "28")
    },
    test("a word of the language is a word only where nothing on the shape is called so") {
        let board = Boards.orders()
        board.update("acme") { $0.own += [("sum", .number(2)), ("from", .text("Dune")), ("parent", .number(3)), ("not", .number(5)), ("blank", .number(7))] }
        says(board, "acme", "sum + sum(1, sum)", "5")
        says(board, "acme", "from & parent", "Dune3")
        says(board, "acme", "me.'not' + me.'blank' + me.'Blank'", "19")
        says(board, "globex", "me.title", "Globex")
    },
    test("of two rows with one name the first is read") {
        let board = Boards.orders()
        board.relation("returned", "Returned by", from: "order", to: "customer", fromRow: "returned by", toRow: "orders", declaredBy: "r2")
        board.arrow("b1", from: "o3", to: "acme", type: "returned")
        says(board, "acme", "count(orders)", "2")
        // A kept formula says which it means.
        expectEqual(board.evaluate("acme", FormulaText("join(orders.title)", names: ["orders": board.id("r2")])).value, .text("#1043"))
    },
    test("a relationship of a type with itself gives two rows by one arrow, and a kept name is the one it says") {
        let board = Boards.plan()
        for (name, want) in [("after", "Design"), ("before", "Test")] {
            expectEqual(board.evaluate("build", FormulaText("join(\(name).title)", names: [name: board.id("p0")])).value, .text(want), name)
        }
    },
    test("a shape that leads to itself is one of its own, and nothing goes round") {
        let board = Boards.plan()
        board.arrow("self", from: "design", to: "design", type: "after")
        says(board, "design", "join(after.after.after.title)", "Design")
        says(board, "design", "count(after[title = me.title])", "1")
        says(board, "build", "join(after.after.title)", "Design")
    },
    test("if without a third, and and or over nothing and over lists") {
        let board = Boards.orders()
        says(board, "acme", "if(no, 1)", "–")
        says(board, "acme", "if(blank, 1, 2)", "2")
        says(board, "acme", "if(orders, 'some', 'none')", "some")
        says(board, "initech", "if(orders, 'some', 'none')", "none")
        says(board, "initech", "orders or orders.total", "no")
        says(board, "acme", "orders and blank", "no")
        says(board, "acme", "not orders.paid", "! 2 values where one fits: any, all, count…")
        says(board, "o1", "not placedBy", "no")
        says(board, "acme", "not blank", "yes")
    },
    test("values of two kinds are not the same, and have no order") {
        let board = Boards.orders()
        says(board, "acme", "5 = '5'", "no")
        says(board, "acme", "yes = 1", "no")
        says(board, "acme", "'' = blank", "no")
        says(board, "acme", "5 < '6'", "! 5 and “6” don’t compare.")
        says(board, "acme", "yes < 2", "! yes and 2 don’t compare.")
        says(board, "o1", "placed < total", "! Nov 3, 2026 and 32 don’t compare.")
        says(board, "acme", "blank < 1", "–")
        says(board, "o1", "placedBy = 'acme'", "yes")
        says(board, "o1", "placedBy = 5", "! “placedBy” is shapes, not numbers; “placedBy.average order”?")
    },
    test("me is the formula's own shape at every depth, and a bare name the nearest item's") {
        let board = Boards.orders()
        says(board, "acme", "count({:is-a(\"Customer\")}[region = me.region and count(orders[placedBy = me]) = count(me.orders)])", "1")
        says(board, "o1", "join(placedBy.orders[total >= me.total].(title & ' ' & placedBy.orders[total > 40].title))", "#1041 #1042, #1042 #1042")
        says(board, "globex", "count(orders[total = max(me.orders.total)])", "1")
    },
    test("what `me` lacks is said as a bare name is, whatever other shapes have") {
        let board = Boards.orders()
        for formula in ["me.paid", "me[paid]", "me.(paid)", "paid", "me[region = 'West'].paid"] {
            expectEqual(board.evaluate("acme", formula).problem?.message, "Nothing is called “paid”.", formula)
        }
        says(board, "o1", "placedBy.placedBy", "–")
    },
    test("a name some other shape has adds nothing here, off a row as off any list, and one nothing has is said") {
        let board = Boards.orders()
        board.update("globex") { $0.own.append(("weight", .number(3))) }
        says(board, "acme", "sum(orders.weight)", "0")
        says(board, "acme", "count(orders[weight > 1])", "0")
        says(board, "acme", "count(orders[weigth > 1])", "! An Order has no “weigth”.")
        says(board, "acme", "sum(orders.weigth)", "! An Order has no “weigth”.")
        // As soon as one has it, that one counts, and nothing was ever wrong.
        board.update("o1") { $0.own.append(("weight", .number(2))) }
        says(board, "acme", "sum(orders.weight)", "2")
    },
    test("a bare name that none of the items has and the formula's own shape does is one whose me. was left out") {
        let board = Boards.orders()
        for (formula, name) in [
            ("count(orders[total > averageOrder])", "averageOrder"),
            ("orders[total = max(orders.total)].placed", "orders"),
            ("sum(orders.(total / averageOrder))", "averageOrder"),
            ("join(sort(orders, region).title)", "region"),
            ("count(orders[region = 'East' and paid])", "region"),
            ("count({:is-a(\"Customer\")}[count(orders[total > averageOrder]) > 1])", "averageOrder"),
        ] {
            says(board, "globex", formula, "! An Order has no “\(name)”; “me.\(name)”?")
        }
        says(board, "globex", "count(orders[total > me.averageOrder])", "1")
        // Nothing to ask it of, and a shape that has none of its own either: it is only without it.
        says(board, "initech", "count(orders[total > averageOrder])", "0")
        says(board, "o1", "count(placedBy.orders[total > averageOrder])", "0")
        // After a dot it can only be the items'.
        says(board, "globex", "join(orders.region)", "–")
        // As soon as one has it, it is that one's.
        board.update("o3") { $0.own.append(("averageOrder", .number(1))) }
        says(board, "globex", "count(orders[total > averageOrder])", "1")
    },
    test("a shape of no type may yet be given the name, where one of a type has what its type says; a place is as what it holds") {
        let trip = Boards.trip()
        trip.update("total") { $0.own.append(("budget", .number(500))) }
        says(trip, "total", "sum(incoming[cost > budget].cost)", "0")
        let board = Boards.sprint(), want = "! None of them has a “capacity”; “me.capacity”?"
        says(board, "s12", "count(inside[points > capacity])", want)
        board.frame("doing", "Doing", in: "s12")
        for key in ["login", "export"] { board.update(key) { $0.container = "doing" } }
        says(board, "s12", "count(inside[points > capacity])", want)
        board.note("aside", "Aside", in: "doing")
        says(board, "s12", "count(inside[points > capacity])", "0")
        says(board, "doing", "count(inside[points > capacity])", "0")
        // Nothing but an empty place is nothing to ask.
        board.frame("s14", "Sprint 14", types: ["sprint"], own: [("capacity", .number(22))])
        board.frame("later", "Later", in: "s14")
        says(board, "s14", "count(inside[points > capacity])", "0")
    },
    test("a part kept for every formula says which names it left out, for a shape that has one to say so") {
        let part = "{:is-a(\"Order\")}[total > averageOrder]"
        for order in [["o1", "globex", "o2"], ["globex", "o1", "initech"]] {
            let world = NotingWorld(Boards.orders())
            for shape in order {
                let evaluation = try world.evaluate(shape, "count(\(part))")
                if shape.hasPrefix("o") {
                    expectEqual(evaluation.value, .number(0), shape)
                    expectEqual(evaluation.lacks, [], "nothing of the order's own formula is another's to say")
                } else {
                    expectEqual(evaluation.problem?.line, "An Order has no “averageOrder”; “me.averageOrder”?", shape)
                }
            }
            expectEqual(world.partsKept.values.map(\.lacks), [[FormulaLack(name: "averageOrder", message: "An Order has no “averageOrder”.", place: 1)]])
            expectEqual(world.queriesAsked, 1, "worked out once, whoever asks")
        }
        // However deep in the part it is, and wherever the part stands in a formula, the slip is the name itself.
        let world = NotingWorld(Boards.orders()), deep = "count({:is-a(\"Customer\")}[count(\(part)) = 0])"
        expectEqual(try world.evaluate("o1", deep).value, .number(3))
        for formula in ["count(\(part))", deep, "averageOrder + \(deep)", "count(orders) + count( {:is-a(\"Order\")}[ total>averageOrder ] )"] {
            let problem = try require(try world.evaluate("globex", formula).problem, formula)
            expectEqual(problem.hint, "me.averageOrder")
            expectEqual(String(Array(formula)[try require(problem.range)]), "averageOrder", formula)
            expect(problem.range?.lowerBound != 0, formula)
        }
        expectEqual(world.queriesAsked, 3, "once for each of the two parts, and once for the customers one of them looks through")
    },
    test("a member a group doesn't have is blank, and one that it has is read through every step") {
        let board = Boards.orders()
        board.addField("order", board.field("shipping", .any))
        board.update("o1") { $0.own.append(("shipping", .group(["city": .text("Oslo"), "rate": .number(5)]))) }
        board.update("o2") { $0.own.append(("shipping", .group(["city": .text("Rome")]))) }
        says(board, "acme", "join(orders.shipping.city)", "Oslo, Rome")
        says(board, "acme", "sum(orders.shipping.rate)", "5")
        says(board, "acme", "join(orders.shipping[rate > 1].city)", "Oslo")
        says(board, "o2", "shipping.rate", "–")
        board.addField("order", board.field("lines", .any))
        board.update("o1") { $0.own.append(("lines", .list([.group(["price": .number(3), "n": .number(2)]), .group(["price": .number(9)])]))) }
        says(board, "o1", "sum(lines.(price * n))", "6")
        says(board, "o1", "sum(lines[n = blank].price)", "9")
        says(board, "o1", "title.size", "! “#1041” has no “size”.")
        // Nor is it a slip to ask for one, of what a list holds or of what may be one, as the names alone tell it.
        for formula in ["sum(lines.(price * n))", "sum(lines[n = blank].price)", "first(sort(lines, price)).n", "shipping[rate > 1].city"] {
            expect(try FormulaChecker().problem(in: FormulaText(formula), for: board.key(of: "o1"), in: board) == nil, formula)
        }
        expect(try FormulaChecker().problem(in: FormulaText("sum(orders.lines[n > 1].price)"), for: board.key(of: "acme"), in: board) == nil)
        expectEqual(try FormulaChecker().problem(in: FormulaText("count(orders[n > 1])"), for: board.key(of: "acme"), in: board)?.message, "An Order has no “n”.")
    },
    test("a choice is judged against every kind of shape in the list") {
        let board = Boards.sprint()
        board.addField("task", board.field("status", .choice([.text("todo"), .text("done")])))
        board.addField("bug", board.field("status", .choice([.text("open"), .text("fixed")])))
        board.update("crash") { $0.own.append(("status", .text("open"))) }
        says(board, "s12", "count(inside[status = 'Open'])", "1")
        says(board, "s12", "count(inside[status = 'opne'])", "! status is never “opne”; “open”?")
        says(board, "s12", "count(inside[status = open])", "! “open” is a choice; “\"open\"”?")
        // Looked into, whatever comes first in the list.
        board.note("retro", "Retro", in: "s12")
        says(board, "s12", "count(inside[status = 'opne'])", "! status is never “opne”; “open”?")
        // One that has a status of its own may say anything.
        board.update("retro") { $0.own.append(("status", .text("opne"))) }
        says(board, "s12", "count(inside[status = 'opne'])", "1")
    },
    test("open places within open places are looked into as far as they go, and one with the name stands for what it holds") {
        let board = Boards.sprint()
        board.frame("outer", "Outer", in: "s12")
        board.frame("middle", "Middle", in: "outer")
        board.frame("inner", "Inner", in: "middle")
        board.update("login") { $0.container = "inner" }
        board.update("export") { $0.container = "middle" }
        says(board, "s12", "sum(inside.points)", "24")
        says(board, "s12", "count(inside[not done])", "4")
        says(board, "s12", "sum(inside.(points * 2))", "48")
        board.update("middle") { $0.own.append(("points", .number(100))) }
        says(board, "s12", "sum(inside.points)", "116")
        says(board, "outer", "sum(inside.points)", "100")
    },
])

@MainActor let listTests = Suite("Lists", [
    test("a list of values is sorted least first, each kind by itself, blanks left out") {
        let board = Boards.orders()
        says(board, "globex", "join(sort(orders.total))", "60, 70, 110")
        says(board, "globex", "last(sort(orders.placed))", "Dec 9")
        expectEqual(board.evaluate("acme", "sort(unique({:is-a(\"Customer\")}.region))", several: true).value, .list([.text("East"), .text("West")]))
        // A list of several kinds has one order, so what comes first doesn't hang on where things began.
        board.addField("order", board.field("extra", .any))
        for (key, value) in [("o3", FormulaValue.text("b")), ("o4", .number(2)), ("o5", .text("a"))] { board.update(key) { $0.own.append(("extra", value)) } }
        says(board, "globex", "join(sort(orders.extra))", "2, a, b")
    },
    test("shapes are sorted by what each has, its arrow's values too, or by what a shape it leads to is called") {
        let board = Boards.orders()
        board.setArrowValues("a3", [("rank", .number(3))])
        board.setArrowValues("a4", [("rank", .number(1))])
        board.setArrowValues("a5", [("rank", .number(2))])
        says(board, "globex", "join(sort(orders, rank).title)", "#1044, #1045, #1043")
        says(board, "globex", "last(sort(orders, rank)).arrow.rank", "3")
        says(board, "acme", "join(sort({:is-a(\"Order\")}, placedBy).title)", "#1041, #1042, #1043, #1044, #1045")
        says(board, "globex", "sort(orders)", "! sort needs what to sort “orders” by; “sort(orders, total)”?")
        says(board, "globex", "sort(orders, totl)", "! An Order has no “totl”; “total”?")
    },
    test("a place in a sorted list is looked into as it is in the list") {
        let board = Boards.sprint()
        board.frame("doing", "Doing", in: "s12")
        for key in ["login", "export"] { board.update(key) { $0.container = "doing" } }
        says(board, "s12", "sum(inside.points)", "24")
        says(board, "s12", "sum(sort(inside, title).points)", "24")
        says(board, "s12", "sum(unique(inside).points)", "24")
    },
    test("each once is by what a formula reads as the same: any case, a day however written, lists by what they hold") {
        let board = Boards.orders()
        says(board, "acme", "join(unique('a', 'A', 'b', 0.1 + 0.2, 0.3, 2026-12-09, '2026-12-09'))", "a, b, 0.3, Dec 9, 2026")
        let pair = FormulaValue.group(["w": .number(1), "h": .number(2)])
        board.addField("order", board.field("size", .any))
        board.update("o3") { $0.own.append(("size", pair)) }
        board.update("o4") { $0.own.append(("size", pair)) }
        says(board, "globex", "count(unique(orders.size))", "1")
    },
    test("joining takes everything but the last, which goes between") {
        let board = Boards.orders()
        says(board, "acme", "join(name, region, orders.title, ' / ')", "Acme / West / #1041 / #1042")
        says(board, "acme", "join(orders.title)", "#1041, #1042")
        says(board, "initech", "join(orders.title, ' ')", "–")
    },
    test("days where a total goes are said, with what to write for them") {
        let board = Boards.orders()
        for formula in ["round(today)", "round(1.5, today)", "abs(today)", "-today", "date(today, 1, 1)", "round(first(orders.placed, today), 1)"] {
            let message = board.evaluate("globex", formula).problem?.message
            expect(message?.hasSuffix("is a date, not a number.") == true, "\(formula): \(message ?? "no problem")")
        }
        says(board, "globex", "sum(orders.placed)", "! Oct 12 is a date, not a number; “max(orders.placed)”?")
        says(board, "acme", "max(orders.placed, orders.total)", "! Nov 3, 2026 and 32 don’t compare.")
    },
    test("several of what picks one are read in order") {
        let board = Boards.orders()
        says(board, "initech", "first(orders.total, 0)", "0")
        says(board, "acme", "last(orders.total, blank)", "65")
        says(board, "acme", "first('', region)", "West")
    },
])

@MainActor let closedPartTests = Suite("Parts that read the same for every shape", [
    test("one inside a test is a part too, where nothing of the item or the shape is in it") {
        func parts(_ text: String) throws -> [String] { try FormulaTree(reading: text).closedParts.map(\.text) }
        expectEqual(try parts("count(orders[total > avg({:is-a(\"Order\")}.total)])"), ["avg({:is-a(\"Order\")}.total)"])
        expectEqual(try parts("count(orders[total > avg({:is-a(\"Order\")}[placedBy = me].total)])"), ["{:is-a(\"Order\")}"])
        expectEqual(try parts("orders.({\"Acme\"}.cost * total)"), ["{\"Acme\"}.cost"])
        expectEqual(try parts("{:is-a(\"Order\")}[total > avg({:is-a(\"Order\")}.total)]"), ["{:is-a(\"Order\")}[total > avg({:is-a(\"Order\")}.total)]"])
        expectEqual(try parts("sort(orders, {\"Acme\"}.cost)"), ["{\"Acme\"}.cost"])
    },
    test("one is asked of the world, which works it out without being asked for it again") {
        let world = NotingWorld(Boards.orders())
        for (shape, count) in [("acme", 0.0), ("globex", 2)] {
            expectEqual(try world.evaluate(shape, "count(orders[total > avg({:is-a(\"Order\")}.total)])").value, .number(count), shape)
        }
        expectEqual(world.queriesAsked, 1)
        expectEqual(world.partsKept.count, 1)
        // A formula that is one whole is kept as well.
        expectEqual(try world.evaluate("acme", "avg({:is-a(\"Order\")}.total)").value, .number(67.4))
        expectEqual(world.queriesAsked, 1)
    },
    test("whose words stand where a number goes is said, though the world kept the answer") {
        let board = Boards.trip()
        board.update("flights") { $0.own = [("cost", .text("soon"))] }
        let want = "Flights’s cost is “soon”, not a number."
        expectEqual(try NotingWorld(board).evaluate("total", "{\"Flights\"}.cost * count(incoming)").problem?.message, want)
        expectEqual(board.evaluate("total", "{\"Flights\"}.cost * count(incoming)").problem?.message, want)
        expectEqual(board.evaluate("total", "{\"Flights\"}.cost * count(incoming)").problem?.shapes, [board.id("flights")])
    },
])

@MainActor let checkSoundnessTests = Suite("The check says nothing of what may be answered", [
    test("the words every shape has are no slip on shapes whose names aren't known") {
        let board = Boards.sprint()
        let key = board.key(of: "s12")
        for formula in ["count({:is-a(\"Task\")}[points > 4 and color = 'red'])", "count({:is-a(\"Task\")}[title = 'x'])", "{:is-a(\"Task\")}[inside].parent.title",
                        "sort({:is-a(\"Task\")}, title)", "{:is-a(\"Task\")}[incoming or outgoing].(parent.title)"] {
            expect(try FormulaChecker().problem(in: FormulaText(formula), for: key, in: board) == nil, formula)
        }
    },
    test("a shape at the end of a row may be more than the row says") {
        let board = Boards.orders()
        board.type("rush", "Rush order", fields: [board.field("total", .yesNo), board.field("region", .choice([.text("North")]))], note: "tRush")
        board.update("o1") { $0.types.append("rush"); $0.own = [("total", .yes(true)), ("region", .text("North"))] }
        func slip(_ formula: String) throws -> String? {
            let found = try FormulaChecker().problem(in: FormulaText(formula), for: board.key(of: "acme"), in: board)
            return found?.message
        }
        expect(try slip("count(orders[total])") == nil, "a total that is yes or no, on a rush order")
        says(board, "acme", "count(orders[region = 'North'])", "1")
        expect(try slip("count(orders[region = 'North'])") == nil)
        expectEqual(try slip("count(orders[region = 'South'])"), "region is never “South”.")
        // The formula's own shape is what its types say.
        expectEqual(try slip("region = 'North'"), "region is never “North”.")
    },
    test("what comes of several things is told only where they are all one kind") {
        let board = Boards.orders()
        func slip(_ formula: String) throws -> String? {
            let found = try FormulaChecker().problem(in: FormulaText(formula), for: board.key(of: "acme"), in: board)
            return found?.message
        }
        expect(try slip("sum(first(orders, 0))") == nil)
        says(board, "initech", "sum(first(orders, 0))", "0")
        expect(try slip("if(first(orders.paid, averageOrder), 1)") == nil)
        expectEqual(try slip("sum(first(orders))"), "“first(orders)” is a shape, not a number.")
        expectEqual(try slip("any(orders.total)"), "“orders.total” is a number, not yes or no.")
    },
    test("over boards where every list has something and every value is there, a slip is a problem for every shape") {
        let board = Boards.orders()
        board.type("rush", "Rush order", fields: [board.field("total", .text), board.field("courier", .choice([.text("DHL"), .text("UPS")]))], note: "tRush")
        board.update("o2") { $0.types.append("rush"); $0.own = [("total", .text("many")), ("courier", .text("UPS")), ("paid", .yes(true)), ("placed", day("2026-11-20"))] }
        board.arrow("a6", from: "o1", to: "initech", type: "placedBy")
        board.update("initech") { $0.own.append(("nickname", .yes(true))) }
        var random = SplitMix64(state: 5)
        func pick(_ items: [String]) -> String { items[Int(random.next() % UInt64(items.count))] }
        let names = ["total", "paid", "placed", "region", "name", "average order", "courier", "nickname", "orders", "placedBy", "Title", "color", "totl", "inside"]
        var slips = 0, silent = 0
        for _ in 0..<3_000 {
            var formula = pick(["orders", "me", "{:is-a(\"Order\")}", "{:is-a(\"Customer\")}"])
            for _ in 0..<Int(1 + random.next() % 3) {
                formula += pick(["." + pick(names), "[" + pick(names) + "]", "[" + pick(names) + " = '" + pick(["West", "UPS", "Wset", "many"]) + "']", "[region = " + pick(names) + "]"])
            }
            formula = pick(["count(\(formula))", "sum(\(formula))", "any(\(formula))"])
            guard let slip = try FormulaChecker().problem(in: FormulaText(formula), for: board.key(of: "acme"), in: board) else {
                silent += 1
                continue
            }
            slips += 1
            // Where a step keeps nothing, what follows is unasked: nothing comes of it, but no value ever does.
            for shape in ["acme", "globex", "initech"] {
                let value = board.evaluate(shape, formula).value
                expect(value == nil || [.blank, .number(0), .yes(false)].contains(value), "\(shape)  \(formula)  \(slip.line)  \(String(describing: value))")
            }
        }
        expect(slips > 300 && silent > 300, "\(slips) slips, \(silent) with none")
    },
])

@MainActor let costTests = Suite("What a formula costs", [
    test("over 10,000 items a formula costs each item once, by any way through it") {
        let few = ManyWorld(1_000), many = ManyWorld(10_000)
        for formula in ["sum({all}.total)", "count({all}[total > 50 and not paid])", "sum({all}.(total * 2 + 1))", "last(sort({all}, total)).total",
                        "count(unique({all}.total))", "count({all}[total = max({all}.total)])", "join({all}.name)"] {
            @MainActor func cost(_ world: ManyWorld) throws -> (time: Duration, asks: Int) {
                var best = Duration.seconds(60)
                for _ in 0..<3 {
                    world.asks = 0
                    var evaluation: FormulaEvaluation?
                    best = min(best, try threadCPUTime { evaluation = try FormulaEvaluator().evaluate(FormulaText(formula), for: nil, in: world) })
                    expect(evaluation?.value != nil, "\(formula)  \(String(describing: evaluation?.outcome))")
                }
                return (best, world.asks)
            }
            let small = try cost(few), large = try cost(many)
            expectEqual(small.asks, large.asks, "asks don't grow with the items: \(formula)")
            expect(large.time < .milliseconds(500), "\(formula) took \(large.time)")
            expect(large.time < small.time * 25 + .milliseconds(5), "\(formula) took \(small.time) over 1,000 and \(large.time) over 10,000")
        }
    },
    test("a formula as deep as may be is read, checked and worked out on a thread's small stack") {
        let board = Boards.orders()
        let deep = [String(repeating: "(", count: 95) + "1" + String(repeating: ")", count: 95),
                    String(repeating: "abs(", count: 95) + "1" + String(repeating: ")", count: 95),
                    "orders" + String(repeating: "[count(placedBy.orders", count: 30) + String(repeating: ") > 0]", count: 30) + ".total",
                    String(repeating: "-", count: 95) + "1", String(repeating: "if(yes, ", count: 95) + "1" + String(repeating: ")", count: 95)]
        let key = board.key(of: "acme"), id = board.id("acme")
        nonisolated(unsafe) let world = board
        nonisolated(unsafe) var done = 0, written = 0
        let finished = DispatchSemaphore(value: 0)
        let thread = Thread {
            for text in deep {
                _ = try? FormulaChecker().problem(in: FormulaText(text), for: key, in: world)
                if let evaluation = try? FormulaEvaluator().evaluate(FormulaText(text), for: id, in: world, allowsSeveral: true), evaluation.value != nil { done += 1 }
            }
            finished.signal()
        }
        thread.stackSize = 512 << 10
        thread.start()
        finished.wait()
        expectEqual(done, deep.count)
        let chain = "1" + String(repeating: " + 1", count: 95)
        let smaller = Thread {
            for text in [chain] + deep where (try? FormulaTree(reading: text))?.canonical.isEmpty == false { written += 1 }
            finished.signal()
        }
        smaller.stackSize = 192 << 10
        smaller.start()
        finished.wait()
        expectEqual(written, deep.count + 1)
        expectEqual(problem(reading: String(repeating: "(", count: 5_000))?.message, "This is nested too deeply to read.")
        expectEqual(problem(reading: String(repeating: "1", count: 10_001))?.message, "A formula is at most 10000 characters.")
    },
])

/// So many shapes with a total, a name and a paid, all of one kind, found by any query, counting the asks made of it.
private final class ManyWorld: FormulaWorld {
    let ids: [ShapeID]
    let index: [ShapeID: Int]
    let shared = FormulaNames(title: "Order", values: [
        FormulaNames.Value(key: "total", label: "total", kind: .number, giver: ShapeID()), FormulaNames.Value(key: "name", label: "name", kind: .text, giver: ShapeID()),
        FormulaNames.Value(key: "paid", label: "paid", kind: .yesNo, giver: ShapeID()),
    ])
    var asks = 0

    init(_ count: Int) {
        ids = (0..<count).map { _ in ShapeID() }
        index = Dictionary(uniqueKeysWithValues: zip(ids, 0...))
    }

    var today: FormulaDay { FormulaDay(number: 20_000) }
    func subjects(_ shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaSubject?] { asks += 1; return shapes.map { _ in FormulaSubject(names: shared) } }
    func names(for key: FormulaNamesKey) throws(FormulaHalt) -> FormulaNames { shared }
    func values(in slot: String, of shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaValue] {
        asks += 1
        return shapes.map { shape in
            let at = index[shape] ?? 0
            return slot == "total" ? .number(Double(at * 7919 % 10_007) / 8) : slot == "name" ? .text("n\(at)") : .yes(at % 3 == 0)
        }
    }
    func items(_ list: FormulaList, of shapes: [ShapeID]) throws(FormulaHalt) -> [[FormulaItem]] { asks += 1; return shapes.map { _ in [] } }
    func found(by query: String, names: [String: ShapeID], for shape: ShapeID?) throws(FormulaHalt) -> [ShapeID] { asks += 1; return ids }
    func titles(of shapes: [ShapeID]) throws(FormulaHalt) -> [String?] { asks += 1; return shapes.map { _ in nil } }
    func isValueSomewhere(_ name: String) throws(FormulaHalt) -> Bool { true }
    func isRowSomewhere(_ name: String) throws(FormulaHalt) -> Bool { false }
    func shapes(called title: String) -> [ShapeID] { [] }
    func glance(at slot: String, of shape: ShapeID) -> FormulaValue { .blank }
    func numberNames() -> [String] { ["total"] }
}
