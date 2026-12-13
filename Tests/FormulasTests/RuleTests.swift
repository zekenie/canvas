import Canvas
import CanvasTesting
import Formulas
import Foundation
import TestKit

// The rules of the language that are easy to miss.

@MainActor private func says(_ board: TestBoard, _ shape: String, _ formula: String, _ want: String, file: StaticString = #fileID, line: UInt = #line) {
    expectEqual(board.says(shape, formula), want, "\(shape)  \(formula)", file: file, line: line)
}

@MainActor let ruleTests = Suite("Rules of the language", [
    test("names match as written, then by their letters and digits, then by key") {
        let board = Boards.orders()
        for name in ["average order", "Average Order", "AVERAGE  ORDER", "averageOrder", "averageorder", "average_order"] { says(board, "acme", name, "48.5") }
        // A key is read where no row is called so: `total` is `gross` on a row, and is still its key.
        board.setType("order", field: "total") { $0.label = "gross" }
        says(board, "acme", "sum(orders.gross)", "97")
        says(board, "acme", "sum(orders.total)", "97")
        // A row called so comes first, whatever another's key is.
        board.addField("order", board.field("gross", .number))
        board.update("o1") { $0.own.append(("gross", .number(1))) }
        says(board, "acme", "sum(orders.gross)", "97")
    },
    test("a formula that is kept reads a name by key first, so no name a row is given later is what it meant") {
        let board = Boards.orders()
        board.setType("order", field: "total") { $0.label = "gross" }
        board.addField("order", board.field("gross", .number, label: "net"))
        board.addField("order", board.field("fee", .number, label: "total"))
        board.update("o1") { $0.own += [("gross", .number(1)), ("fee", .number(2))] }
        @MainActor func comes(_ formula: String, _ order: FormulaText.NameOrder) -> FormulaValue? { board.evaluate("acme", FormulaText(formula, order: order)).value }
        expectEqual(comes("sum(orders.gross)", .labelsFirst), .number(97))
        expectEqual(comes("sum(orders.gross)", .keysFirst), .number(1))
        expectEqual(comes("sum(orders.Gross)", .keysFirst), .number(1), "by its letters and digits too, before any label")
        expectEqual(comes("sum(orders.total)", .labelsFirst), .number(2))
        expectEqual(comes("sum(orders.total)", .keysFirst), .number(97))
        expectEqual(comes("sum(orders.net)", .keysFirst), .number(1), "and by what it is called where that is no key")
        expectEqual(comes("count(orders[gross > 10])", .keysFirst), .number(0), "in a test too")
        // What is wrong is told by the same order.
        let key = board.key(of: "o1")
        board.setType("order", field: "fee") { $0.kind = .day }
        func slip(_ formula: String, _ order: FormulaText.NameOrder) throws -> String? {
            let found = try FormulaChecker().problem(in: FormulaText(formula, order: order), for: key, in: board)
            return found?.message
        }
        expectEqual(try slip("not total", .labelsFirst), "“total” is a date, not yes or no.")
        expectEqual(try slip("not total", .keysFirst), "“total” is a number, not yes or no.")
    },
    test("a value the givers define comes before one a shape has besides, however each is called") {
        let board = Boards.orders()
        board.setType("order", field: "total") { $0.label = "gross" }
        // One order has a value nothing defines, kept under what another value is called.
        board.update("o1") { $0.own.append(("gross", .number(1))) }
        for order in [FormulaText.NameOrder.keysFirst, .labelsFirst] {
            expectEqual(board.evaluate("acme", FormulaText("sum(orders.gross)", order: order)).value, .number(97), "the same value on every order")
            expectEqual(board.evaluate("o1", FormulaText("gross", order: order)).value, .number(32))
        }
        // What nothing defines is read by every name of its own.
        board.update("o1") { $0.own.append(("handlingFee", .number(3))) }
        for name in ["handlingFee", "handling fee", "Handling Fee"] { says(board, "o1", name, "3") }
        says(board, "acme", "sum(orders.handling fee)", "3")
    },
    test("a value comes before a row, and both before the words every shape has") {
        let board = Boards.orders()
        board.addField("customer", board.field("orders", .number))
        board.update("acme") { $0.own.append(("orders", .number(5))) }
        says(board, "acme", "orders", "5")
        says(board, "globex", "count(orders)", "0")
        board.update("acme") { $0.own.append(("color", .text("crimson"))) }
        says(board, "acme", "color", "crimson")
        says(board, "globex", "color", "teal")
        says(board, "acme", "me.color", "crimson")
    },
    test("a value called as a word of the language is read after a dot, in quotes") {
        let board = Boards.orders()
        board.update("acme") { $0.own.append(("today", .number(3))) }
        says(board, "acme", "today", "Dec 12")
        says(board, "acme", "me.'today'", "3")
        board.update("acme") { $0.own.append(("yes", .number(4))); $0.own.append(("2027 plan", .number(5))) }
        says(board, "acme", "me.'yes' + me.'2027 plan'", "9")
    },
    test("a name a formula binds to an arrow that declares a row is that row, whatever the row is called now") {
        let board = Boards.orders()
        let bound = FormulaText("sum(buys.total)", names: ["buys": board.id("r0")])
        expectEqual(board.evaluate("acme", bound).value, .number(97))
        expectEqual(board.evaluate("globex", bound).value, .number(240))
        // Unbound, it is a name nothing is called.
        expectEqual(board.evaluate("acme", "sum(buys.total)").problem?.message, "Nothing is called “buys”.")
        // The row's own name is still its own where nothing binds it, and bound names that aren't the row's mean nothing.
        let other = FormulaText("sum(orders.total)", names: ["orders": board.id("acme")])
        expectEqual(board.evaluate("acme", other).value, .number(97))
    },
    test("a shape counts once in a row, unless the value is the arrow's") {
        let board = Boards.trip()
        board.arrow("t9", from: "flights", to: "total")
        board.update("flights") { $0.own.append(("quantity", .number(9))) }
        says(board, "total", "count(incoming)", "4")
        says(board, "total", "count(incoming.cost)", "3")
        board.setArrowValues("t1", [("quantity", .number(2))])
        board.setArrowValues("t9", [("quantity", .number(3))])
        says(board, "total", "sum(incoming.arrow.quantity)", "5")
    },
    test("both sides of and and or are read, only the taken side of if") {
        let board = Boards.orders()
        board.asks = []
        expectEqual(board.says("o4", "paid and total > 5"), "no")
        expect(board.asks.contains("values total 1"), "the right side of an and is read though the left is no")
        board.asks = []
        expectEqual(board.says("o1", "if(paid, 1, total)"), "1")
        expect(!board.asks.contains { $0.hasPrefix("values total") }, "the side of an if that isn't taken is not read")
        says(board, "o1", "paid and placed > \"soon\"", "! Nov 3, 2026 and “soon” don’t compare.")
        says(board, "o1", "paid or placed > \"soon\"", "! Nov 3, 2026 and “soon” don’t compare.")
        says(board, "o1", "if(paid, 1, placed > \"soon\")", "1")
    },
    test("a blank in arithmetic is blank, a function of a list leaves blanks out, words among numbers add nothing") {
        let board = Boards.orders()
        board.update("o3") { $0.own = [("placed", day("2026-10-12")), ("paid", .yes(true))] }
        says(board, "o3", "total + 1", "–")
        says(board, "o3", "total / 0", "–")
        says(board, "globex", "avg(orders.total)", "65")
        says(board, "globex", "count(orders.total)", "2")
        says(board, "acme", "avg(5, 3, blank)", "4")
        says(board, "acme", "sum('TBD', 5, 6)", "11")
        says(board, "acme", "1 / 0", "–")
    },
    test("a day less a day is a number of days, a day and a number is a day, a percent is a hundredth, = at the start is no part of it") {
        let board = Boards.orders()
        says(board, "acme", "today - 2026-12-09", "3")
        says(board, "acme", "2026-12-31 - 30", "Dec 1")
        says(board, "acme", "2026-12-31 + 1", "Jan 1, 2027")
        says(board, "acme", "2027-01-05 - 2026-12-31", "5")
        says(board, "acme", "50%", "0.5")
        says(board, "acme", "200 * 5%", "10")
        says(board, "acme", "= 1 + 1", "2")
        says(board, "acme", "  =1+1", "2")
        says(board, "acme", "2026-12-31 * 2", "! A date can’t be multiplied.")
        says(board, "acme", "1 - 2026-12-31", "! A date can’t be taken from a number.")
    },
    test("the operators and quotes of a written formula read as the ones they stand for") {
        let board = Boards.orders()
        says(board, "acme", "region == “west”", "yes")
        says(board, "acme", "region = ‘West’", "yes")
        says(board, "acme", "region <> 'East'", "yes")
        says(board, "acme", "region ≠ 'East'", "yes")
        says(board, "acme", "3 × 4 ÷ 2 − 1", "5")
        says(board, "acme", "1 ≤ 1 and 2 ≥ 2", "yes")
        says(board, "acme", "'it\\'s'", "it's")
        says(board, "acme", "\"say \\\"hi\\\"\"", "say \"hi\"")
    },
    test("numbers compare to 15 figures") {
        let board = Boards.orders()
        says(board, "acme", "0.1 + 0.2 = 0.3", "yes")
        says(board, "acme", "0.1 + 0.2 <= 0.3", "yes")
        says(board, "acme", "0.1 + 0.2 < 0.3", "no")
        says(board, "acme", "0.1 + 0.2 != 0.3", "no")
        says(board, "acme", "round(2.5) + round(-2.5) + round(0.285, 2)", "0.29")
    },
    test("an answer that is a shape is its title") {
        let board = Boards.sprint()
        says(board, "login", "parent", "Sprint 12")
        says(board, "s12", "first(inside)", "Fix login")
        says(board, "s12", "last(sort(inside, points))", "Search")
    },
    test("an answer is checked against what it fills") {
        expectEqual(FormulaKind.number.problem(answer: .text("many"), label: "total")?.message, "Total is a number.")
        expectEqual(FormulaKind.day.problem(answer: .number(5), label: "due")?.message, "Due is a date.")
        expectEqual(FormulaKind.yesNo.problem(answer: .number(1), label: "paid")?.message, "Paid is yes or no.")
        let region = FormulaKind.choice([.text("East"), .text("West")])
        expectEqual(region.problem(answer: .text("North"), label: "region")?.message, "Region is East or West.")
        expectEqual(region.problem(answer: .text("north"), label: "region")?.short, "isn’t East or West")
        expect(region.problem(answer: .text("WEST"), label: "region") == nil, "a choice is any case")
        let many = FormulaKind.choice(["a", "b", "c", "d", "e"].map { .text($0) })
        expectEqual(many.problem(answer: .text("z"), label: "letter")?.message, "Letter is a or b or c or d.")
        for kind in [FormulaKind.text, .any, .number] { expect(kind.problem(answer: .blank, label: "x") == nil, "a blank is no answer to refuse") }
        expect(FormulaKind.text.problem(answer: .number(5), label: "words") == nil)
        expectEqual(FormulaKind.number.problem(typed: .text("soon"))?.message, "“soon” isn’t a number.")
        expect(FormulaKind.text.problem(typed: .number(5)) == nil && FormulaKind.number.problem(typed: .number(5)) == nil)
    },
    test("lists are in file order, as the world gives them, and sorting keeps blanks last") {
        let board = Boards.orders()
        says(board, "globex", "join(sort(orders, total).title)", "#1045, #1044, #1043")
        says(board, "globex", "join(orders.title, ' | ')", "#1043 | #1044 | #1045")
        board.update("o4") { $0.own = [("placed", day("2026-11-28")), ("paid", .yes(false))] }
        says(board, "globex", "join(sort(orders, total).title)", "#1045, #1043, #1044")
    },
    test("a formula for none reads a query of its own, and says which name needs a shape") {
        let board = Boards.orders()
        expectEqual(board.evaluate(nil, "avg({:is-a(\"Order\")}.total)").value, .number(67.4))
        expectEqual(board.evaluate(nil, "avg(orders.total)").problem?.line, "“orders” is read from a shape; put a query before the formula, to say which shapes.")
        expectEqual(board.evaluate(nil, "avg(ordrs.total)").problem?.message, "Nothing is called “ordrs”.")
        expectEqual(board.evaluate(nil, "color").problem?.message, "“color” is read from a shape.")
        expectEqual(board.evaluate(nil, "today").value, .day(board.today))
        expectEqual(board.evaluate(nil, "{:scope}").problem?.message, "The query :scope isn’t one the test board answers.")
    },
    test("a list is an answer where it is asked for") {
        let board = Boards.orders()
        expectEqual(board.evaluate("globex", "orders.total", several: true).value, .list([.number(110), .number(70), .number(60)]))
        expectEqual(board.evaluate("acme", "orders.total").problem?.short, "2 values")
    },
])
