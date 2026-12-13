import Canvas
import Formulas
import Foundation
import TestKit

// What a problem says was meant is written as it would stand in the formula, and the place it names is the place it goes: put there,
// the formula reads, and comes to something. A face writes it there at a press, and an agent by the problem's place.

/// The formula with what was meant written where the problem is; nil where it says neither.
private func mended(_ text: String, _ problem: FormulaProblem) -> String? {
    guard let hint = problem.hint, let range = problem.range else { return nil }
    let characters = Array(text)
    return String(characters[..<range.lowerBound]) + hint + String(characters[range.upperBound...])
}

/// What a formula's problem is at: the words of it.
private func place(_ text: String, _ problem: FormulaProblem?) -> String? { problem?.range.map { String(Array(text)[$0]) } }

extension Boards {
    /// Accounts and the invoices made out to them, called what no formula can say bare: a digit first, a word of the language's, signs.
    static func ledger() -> TestBoard {
        let board = TestBoard(), number = FormulaKind.number
        board.type("account", "Account", fields: [
            board.field("net", number, label: "Net and gross"), board.field("plan", number, label: "2026 budget"), board.field("today", number, label: "Today"),
            board.field("tier", .choice([.text("Pay as you go"), .text("5\" pipe")])),
        ], note: "tAccount")
        board.type("invoice", "Invoice", fields: [
            board.field("amount", number, label: "2026 amount"), board.field("net", number, label: "Net or gross"), board.field("sent", .day, label: "Sent & signed"),
        ], note: "tInvoice")
        board.relation("madeOut", "Made out", from: "invoice", to: "account", fromRow: "made out to", toRow: "2026 invoices", declaredBy: "r0")
        board.note("north", "North", types: ["account"], own: [("net", .number(8)), ("plan", .number(20)), ("today", .number(3)), ("tier", .text("Pay as you go"))])
        board.note("i1", "One", types: ["invoice"], own: [("amount", .number(5)), ("net", .number(4)), ("sent", day("2026-11-03"))])
        board.note("i2", "Two", types: ["invoice"], own: [("amount", .number(7)), ("net", .number(6)), ("sent", day("2026-12-01"))])
        board.arrow("a1", from: "i1", to: "north", type: "madeOut")
        board.arrow("a2", from: "i2", to: "north", type: "madeOut")
        return board
    }
}

@MainActor let mendTests = Suite("What was meant, where it goes", [
    test("what was meant, written where the problem is, reads and comes to something") {
        let orders = Boards.orders(), sprint = Boards.sprint(), ledger = Boards.ledger()
        for (board, shape, formula, want) in [
            (orders, "acme", "avg(ordrs.total)", "avg(orders.total)"), (orders, "acme", "avg(orders.totl)", "avg(orders.total)"), (orders, "acme", "average(orders.total)", "avg(orders.total)"),
            (orders, "acme", "count(orders[total > averageOrder])", "count(orders[total > me.averageOrder])"), (orders, "acme", "sum(orders)", "sum(orders.total)"),
            (orders, "acme", "count(orders[total])", "count(orders[total != blank])"), (orders, "acme", "sum(orders.placed)", "max(orders.placed)"),
            (orders, "acme", "if(region = 'Wset', 1, 2)", "if(region = 'West', 1, 2)"), (orders, "acme", "if(region = \"Wset\", 1, 2)", "if(region = \"West\", 1, 2)"),
            (orders, "acme", "if(region = “Wset”, 1, 2)", "if(region = “West”, 1, 2)"), (orders, "acme", "if(region = West, 1, 2)", "if(region = \"West\", 1, 2)"),
            (orders, "acme", "if(( 'Wset' ) = region, 1, 2)", "if(( 'West' ) = region, 1, 2)"), (orders, "acme", "if(region = (West), 1, 2)", "if(region = \"West\", 1, 2)"),
            (orders, "acme", "now()", "today()"), (orders, "acme", "count(sort(orders))", "count(sort(orders, total))"),
            (sprint, "s12", "sum(inside)", "sum(inside.points)"), (sprint, "s12", "max(inside.(points) , inside)", "max(inside.(points) , inside.points)"),
            // Names no formula can say bare: run together, after `me.`, in quotes after a dot.
            (ledger, "north", "net ande gross", "NetAndGross"), (ledger, "north", "x2026 budget + 1", "me.'2026 budget' + 1"), (ledger, "north", "me.'2026 budgt'", "me.'2026 budget'"),
            (ledger, "north", "sum(incoming)", "sum(incoming.'2026 amount')"), (ledger, "north", "sum(incoming.'2026 amont')", "sum(incoming.'2026 amount')"),
            (ledger, "north", "sum(me.'2026 invocies'.amount)", "sum(me.'2026 invoices'.amount)"), (ledger, "north", "count(sort(incoming))", "count(sort(incoming, NetOrGross))"),
            // The formula's own shape's, which what it is asked of has none of.
            (ledger, "north", "count(incoming[NetAndGross > 5])", "count(incoming[me.NetAndGross > 5])"),
            (ledger, "i1", "made out to * 2", "made out to.NetAndGross * 2"), (ledger, "i1", "year(made out)", "year(made out to)"),
            (ledger, "north", "if(tier = 'Pay as yuo go', 1, 2)", "if(tier = 'Pay as you go', 1, 2)"), (ledger, "north", "if(tier = \"5 pipe\", 1, 2)", "if(tier = \"5\\\" pipe\", 1, 2)"),
            (ledger, "north", "if(tier = '5 pipe', 1, 2)", "if(tier = '5\" pipe', 1, 2)"),
        ] {
            let problem = try require(board.evaluate(shape, formula).problem, formula)
            let now = mended(formula, problem)
            expectEqual(now, want, "\(formula)  \(problem.line)")
            // What was meant may have something else to say, of its own, but never a slip of its writing.
            guard let now, !now.hasPrefix("year(") else { continue }
            let again = board.evaluate(shape, now).problem
            expect(again == nil, "\(now): \(again?.line ?? "")")
        }
    },
    test("what names alone show wrong is written so as well") {
        let orders = Boards.orders(), ledger = Boards.ledger()
        for (board, shape, formula, want) in [
            (orders, "acme", "avg(orders.totl)", "avg(orders.total)"), (orders, "acme", "region = 'Wset'", "region = 'West'"), (orders, "acme", "sum(orders)", "sum(orders.total)"),
            (ledger, "north", "x2026 budget + 1", "me.'2026 budget' + 1"), (ledger, "north", "me.'2026 budgt'", "me.'2026 budget'"), (ledger, "i1", "made out to.'2026 budgt'", "made out to.'2026 budget'"),
            (ledger, "i1", "made out to * 2", "made out to.NetAndGross * 2"), (ledger, "north", "tier = 'Pay as yuo go'", "tier = 'Pay as you go'"),
        ] {
            let found = try FormulaChecker().problem(in: FormulaText(formula), for: board.key(of: shape), in: board)
            let problem = try require(found, formula), now = try require(mended(formula, problem), formula)
            expectEqual(now, want, "\(formula)  \(problem.line)")
            let again = try FormulaChecker().problem(in: FormulaText(now), for: board.key(of: shape), in: board)
            expect(again == nil, "\(now): \(again?.line ?? "")")
        }
    },
    test("after a dot no word is meant that isn't said there, and `me` and `today` are") {
        let board = Boards.orders()
        expectEqual(board.says("acme", "todya"), "! Nothing is called “todya”; “today”?")
        expectEqual(board.says("acme", "count(orders.todya)"), "! An Order has no “todya”.")
        expectEqual(board.says("acme", "count(orders.incomign)"), "! An Order has no “incomign”; “incoming”?")
    },
    test("shapes where a number goes are told with each value of theirs that is one, what most of them have first") {
        let board = Boards.sprint()
        let problem = board.evaluate("s12", "sum(inside)").problem
        expectEqual(problem?.hint, "inside.points")
        expectEqual(problem?.options, ["points", "severity"])
        let orders = Boards.ledger(), key = orders.key(of: "i1")
        let named = try FormulaChecker().problem(in: FormulaText("made out to * 2"), for: key, in: orders)
        expectEqual(named?.options, ["Net and gross", "2026 budget", "Today"])
    },
    test("a test of several things says which of them is no yes or no") {
        let board = Boards.orders()
        for (formula, want) in [("any(orders.paid, orders.total)", "orders.total"), ("all(orders.paid, 5)", "5"), ("any(blank, 'x')", "'x'"), ("all(orders.total, orders.paid)", "orders.total")] {
            let problem = board.evaluate("acme", formula).problem
            expectEqual(place(formula, problem), want, "\(formula): \(problem?.line ?? "nothing")")
            expect(problem?.message.hasPrefix("“\(want)” is ") == true, problem?.message ?? "nothing")
        }
        // Whatever stands in it is read, so a formula reads the same however its values stand.
        expectEqual(board.says("acme", "any(yes, orders.paid)"), "yes")
        expectEqual(board.says("acme", "all(no, orders.paid)"), "no")
        expectEqual(board.says("initech", "all(orders.paid, orders.paid)"), "–")
        expectEqual(board.says("initech", "all(orders.paid, yes)"), "yes")
    },
    test("a function of one value says which of what it was given it can't take, and where") {
        let board = Boards.orders(), sprint = Boards.sprint()
        sprint.frame("empty", "Empty", types: ["sprint"])
        for (board, shape, formula, want, message) in [
            (board, "acme", "abs(orders.total)", "orders.total", "2 values where one fits: sum, avg, max, first…"), (board, "acme", "round(orders.total, 1)", "orders.total", "2 values where one fits: sum, avg, max, first…"),
            (board, "o1", "round(total, placed)", "placed", "Nov 3 is a date, not a number."), (board, "acme", "year(orders.placed)", "orders.placed", "2 values where one fits: max, min, first…"),
            (board, "acme", "year('soon')", "'soon'", "“soon” isn’t a date."), (board, "acme", "contains(orders, orders)", "orders", "2 shapes where one value fits: count, first…"),
            (board, "o1", "month(placed by)", "placed by", "“placed by” is shapes, not dates."), (board, "acme", "day(first(orders))", "first(orders)", "“first(orders)” is a shape, not a date."),
            (sprint, "empty", "abs(inside)", "inside", "“inside” is shapes, not numbers."), (sprint, "empty", "round(inside)", "inside", "“inside” is shapes, not numbers."),
            (sprint, "empty", "year(inside)", "inside", "“inside” is shapes, not dates."),
        ] {
            let problem = board.evaluate(shape, formula).problem
            expectEqual(problem?.message, message, formula)
            expectEqual(place(formula, problem), want, formula)
        }
        // What takes one value of several goes round what it was given, never round the function.
        let formula = "abs(orders.total)", problem = try require(board.evaluate("acme", formula).problem)
        expectEqual(problem.options, ["sum", "avg", "max", "first"])
        expectEqual(board.evaluate("acme", "day(first(orders))").problem?.hint, "first(orders).placed")
        let asked = try FormulaChecker().problem(in: FormulaText("year(placed by)"), for: board.key(of: "o1"), in: board)
        expectEqual(asked?.message, "“placed by” is shapes, not dates.")
        expect(try FormulaChecker().problem(in: FormulaText("year(placed)"), for: board.key(of: "o1"), in: board) == nil)
    },
    test("what another program's function does is said in words where no name stands for it") {
        let board = Boards.orders()
        for (formula, want) in [
            ("sumif(orders.total, paid)", "There is no “sumif”; put the test in brackets: sum(orders[paid].total)."),
            ("COUNTIFS(orders, paid)", "There is no “COUNTIFS”; put the test in brackets: count(orders[paid])."),
            ("averageif(orders.total, paid)", "There is no “averageif”; put the test in brackets: avg(orders[paid].total)."),
            ("iferror(average order, 0)", "There is no “iferror”; first(a, b) is the first that isn’t blank."),
            ("concat(name, region)", "There is no “concat”; & joins words: a & b."),
            ("vlookup(name)", "There is no “vlookup”; a row’s name leads to the other shape: placed by.region."),
            ("len(name)", "There is no “len”."), ("NOW()", "There is no “NOW”; “today”?"), ("mean(orders.total)", "There is no “mean”; “avg”?"),
        ] {
            let problem = board.evaluate("acme", formula).problem
            expectEqual(problem?.line, want)
            expect(problem?.hint == nil || problem?.advice == nil, formula)
        }
    },
    test("a number rounded past what it holds is itself, and before it, nothing") {
        let board = Boards.orders(), large = "1" + String(repeating: "0", count: 300)
        for (formula, want) in [
            ("round(5, 400)", 5), ("round(0, 400)", 0), ("round(2.5, 400)", 2.5), ("round(-2.5, 400)", -2.5), ("round(\(large), 20) = \(large)", nil), ("round(\(large)) = \(large)", nil),
            ("round(5, 0 - 400)", 0), ("round(1250, 0 - 2)", 1300), ("round(-1250, 0 - 2)", -1300), ("round(1.005, 2)", 1.01), ("round(0.1 + 0.2, 1)", 0.3), ("round(1.25, 1.9)", 1.3),
            ("round(123456789012345.678, 2)", 123_456_789_012_345.678),
        ] as [(String, Double?)] {
            let value = board.evaluate("acme", formula).value
            expectEqual(value, want.map { .number($0) } ?? .yes(true), formula)
        }
        expectEqual(board.says("acme", "round(blank, 2)"), "–")
        expectEqual(board.says("acme", "round(5, blank)"), "–")
    },
    test("a path that begins with a value written out reads back") {
        for formula in ["(5).total", "(5.25).total", "(2026-03-03).total", "'a'.total", "yes.total", "blank.total", "(5)[total > 1]", "(-5).total", "(5).(total * 2)", "(1 + 2).total"] {
            let tree = try FormulaTree(reading: formula)
            let again = try? FormulaTree(reading: tree.canonical)
            expectEqual(again?.root, tree.root, "\(formula) is written \(tree.canonical)")
        }
    },
])
