import Canvas
import Formulas
import Foundation
import TestKit

// What the language works out on the boards of the design's examples: each check is a formula for a shape and what it says. A
// problem is said as one line, its message and then what was meant; the hint's quotes are taken off both sides where it has them,
// since the app quotes every hint and the examples quote only a name's.

private func plainHint(_ line: String) -> String {
    line.replacingOccurrences(of: "; “", with: "; ").replacingOccurrences(of: "”?", with: "?")
}

@MainActor private func says(_ board: TestBoard, _ shape: String, _ formula: String, _ want: String, file: StaticString = #fileID, line: UInt = #line) {
    expectEqual(plainHint(board.says(shape, formula)), plainHint(want), "\(shape)  \(formula)", file: file, line: line)
}

@MainActor private func shows(_ board: TestBoard, _ shape: String, _ slot: String, _ want: String, file: StaticString = #fileID, line: UInt = #line) {
    expectEqual(board.shows(shape, slot), want, "\(shape).\(slot)", file: file, line: line)
}

@MainActor let orderChecks = Suite("Orders", [
    test("a customer's orders, by the row, by the query it is short for, by what points at it, in any case") {
        let board = Boards.orders()
        says(board, "acme", "avg(orders.total)", "48.5")
        says(board, "acme", "=avg(orders.total)", "48.5")
        says(board, "acme", "AVG( Orders.Total )", "48.5")
        says(board, "acme", "avg({:start-of(arrow:is-a(\"Placed by\"):ends-at(:scope))}.total)", "48.5")
        says(board, "acme", "avg({:edge-to(:scope)}.total)", "48.5")
        says(board, "acme", "avg(incoming.total)", "48.5")
        says(board, "globex", "avg(orders.total)", "80")
    },
    test("a function of none: the average of none is blank, the sum of none is 0, the count of none is 0") {
        let board = Boards.orders()
        says(board, "initech", "avg(orders.total)", "–")
        says(board, "initech", "sum(orders.total)", "0")
        says(board, "initech", "count(orders)", "0")
    },
    test("a test after a row keeps the shapes it holds for") {
        let board = Boards.orders()
        says(board, "globex", "sum(orders[paid].total)", "110")
        says(board, "globex", "sum(orders[not paid].total)", "130")
        says(board, "globex", "count(orders[total > 60])", "2")
    },
    test("days, and something worked out for each") {
        let board = Boards.orders()
        says(board, "globex", "max(orders.placed)", "Dec 9")
        says(board, "globex", "today - max(orders.placed)", "3")
        says(board, "globex", "sum(orders.(total * 2))", "480")
        says(board, "globex", "join(orders.title)", "#1043, #1044, #1045")
    },
    test("dividing by nothing is blank") {
        let board = Boards.orders()
        says(board, "globex", "count(orders[paid]) / count(orders)", "0.33")
        says(board, "initech", "count(orders[paid]) / count(orders)", "–")
    },
    test("what other shapes show, from a query, from a row, from the shape across it") {
        let board = Boards.orders()
        says(board, "globex", "averageOrder / avg({:is-a(\"Customer\")}.averageOrder)", "1.25")
        says(board, "acme", "sum({:is-a(\"Customer\")}[region = me.region].orders.total)", "97")
        says(board, "o1", "placedBy.averageOrder", "48.5")
        says(board, "o1", "total / sum(placedBy.orders.total)", "0.33")
    },
    test("a test that holds gives a value, one that doesn't gives none, and words join with &") {
        let board = Boards.orders()
        says(board, "acme", "if(averageOrder > 50, \"green\")", "–")
        says(board, "globex", "if(averageOrder > 50, \"green\")", "green")
        says(board, "acme", "name & \", \" & region", "Acme, West")
        says(board, "acme", "if(average order > 50, 'big', 'small')", "small")
    },
    test("a name is a row's as it spells it, or run together") {
        let board = Boards.orders()
        says(board, "o1", "placed by.average order", "48.5")
        says(board, "o1", "placedBy.averageOrder", "48.5")
    },
    test("several values where one fits, a name that is none, a function that is none, a formula that stops") {
        let board = Boards.orders()
        says(board, "acme", "orders.total * 2", "! 2 values where one fits: sum, avg, max, first…")
        says(board, "acme", "avg(orders.totl)", "! An Order has no “totl”; “total”?")
        says(board, "acme", "avg(ordrs.total)", "! Nothing is called “ordrs”; “orders”?")
        says(board, "acme", "avrg(orders.total)", "! There is no “avrg”; “avg”?")
        says(board, "acme", "avg(orders.total", "! A ) is missing.")
        says(board, "acme", "avg(orders.total) +", "! Something is missing after +")
        says(board, "acme", "name + 1", "! “Acme” isn’t a number.")
        says(board, "acme", "avg({:edge-to(:scope)", "! A { isn’t closed.")
        says(board, "acme", "orders.", "! A name is missing after the dot.")
        says(board, "acme", "avg(orders.total) and", "! Something is missing after and")
        says(board, "acme", "(1 + 2", "! A ) is missing.")
        says(board, "acme", "value", "! Nothing is called “value”.")
    },
    test("a test after the braces, on the shapes a query finds") {
        let board = Boards.orders()
        says(board, "acme", "sum({:is-a(\"Order\")}[total > 60].total)", "245")
        says(board, "acme", "count({:is-a(\"Customer\")}[averageOrder > 60])", "1")
    },
    test("a row is shapes, never numbers") {
        let board = Boards.orders()
        says(board, "initech", "sum(orders)", "! “orders” is shapes, not numbers; orders.total?")
        says(board, "acme", "sum(orders)", "! “orders” is shapes, not numbers; orders.total?")
    },
    test("what is sorted by is each one's own") {
        let board = Boards.orders()
        says(board, "acme", "last(sort({:is-a(\"Customer\")}, sum(orders[not paid].total))).title", "Globex")
    },
    test("a title with quotes in it is written as a query writes it") {
        let board = Boards.orders()
        board.update("globex") { $0.title = "Bob \"Big\" O’Neil" }
        board.answers("\"Bob \\\"Big\\\" O’Neil\"") { _, _ in ["globex"] }
        says(board, "acme", "{\"Bob \\\"Big\\\" O’Neil\"}.average order", "80")
    },
    test("an arrow's own values are read off the arrow, and the other end's off the shape") {
        let board = Boards.orders()
        board.type("product", "Product", color: "green", fields: [board.field("price", .number)], note: "tProduct")
        board.relation("contains", "Contains", from: "order", to: "product", toRow: "orders", fields: [board.field("quantity", .number)], declaredBy: "r1")
        board.note("lamp", "Lamp", types: ["product"], own: [("price", .number(10))])
        board.note("rug", "Rug", types: ["product"], own: [("price", .number(25))])
        board.arrow("c1", from: "o1", to: "lamp", type: "contains", own: [("quantity", .number(2))])
        board.arrow("c2", from: "o1", to: "rug", type: "contains", own: [("quantity", .number(1))])
        board.arrow("c3", from: "o2", to: "lamp", type: "contains", own: [("quantity", .number(4))])
        says(board, "o1", "sum(contains.(quantity * price))", "45")
        says(board, "o1", "sum(contains.quantity)", "3")
        says(board, "lamp", "sum(orders.quantity)", "6")
        says(board, "lamp", "sum(orders[quantity > 2].total)", "65")
        says(board, "o1", "contains[quantity > 1].title", "Lamp")
        // Two arrows from one shape are one shape; what the arrows say is read off each.
        board.arrow("c9", from: "o1", to: "lamp", type: "contains", own: [("quantity", .number(3))])
        says(board, "o1", "sum(contains.(quantity * price))", "75")
        says(board, "o1", "sum(contains.quantity)", "6")
        says(board, "o1", "count(contains)", "2")
        says(board, "o1", "sum(contains.price)", "35")
    },
    test("two arrows from one shape are one shape in a row") {
        let board = Boards.orders()
        board.arrow("a9", from: "o2", to: "acme", type: "placedBy")
        says(board, "acme", "sum(orders.total)", "97")
        says(board, "acme", "count(orders)", "2")
    },
    test("of two values with one name, the row's wording comes first, and then the key") {
        let board = Boards.orders()
        board.setType("order", field: "total") { $0.label = "gross" }
        board.addField("order", board.field("total2", .number, label: "total"))
        board.update("o1") { $0.own.append(("total2", .number(1))) }
        board.update("o2") { $0.own.append(("total2", .number(1))) }
        says(board, "acme", "sum(orders.total)", "2")
        says(board, "acme", "sum(orders.gross)", "97")
    },
    test("take is the first of a list, as many as said, shapes and their arrows kept") {
        let board = Boards.orders()
        board.setArrowValues("a3", [("rank", .number(3))])
        board.setArrowValues("a4", [("rank", .number(1))])
        board.setArrowValues("a5", [("rank", .number(2))])
        says(board, "globex", "join(take(sort(orders.total), 2))", "60, 70")
        says(board, "globex", "join(take(sort(orders.total), 2.9))", "60, 70")
        says(board, "globex", "join(take(sort(orders.total), 9))", "60, 70, 110")
        says(board, "globex", "count(take(orders, 0))", "0")
        says(board, "globex", "count(take(orders, -1))", "0")
        says(board, "globex", "count(take(orders, blank))", "0")
        says(board, "globex", "join(take(sort(orders, rank), 2).title)", "#1044, #1045")
        says(board, "globex", "sum(take(sort(orders, rank), 1).arrow.rank)", "1")
        says(board, "globex", "take(sort(orders.total), 1) + 1", "61")
        says(board, "globex", "take(orders.total, 2)", "! 2 values where one fits: sum, avg, max, first…")
        says(board, "globex", "take(orders.total)", "! take takes a list and how many.")
    },
    test("a day beside words that write one is that day, and beside others they don't compare") {
        let board = Boards.orders()
        says(board, "globex", "count(orders[placed >= \"2026-11-01\"])", "2")
        says(board, "globex", "sum(orders[placed < \"2026-11-01\"].total)", "110")
        says(board, "o1", "placed = \"2026-11-03\"", "yes")
        says(board, "o1", "placed > \"soon\"", "! Nov 3, 2026 and “soon” don’t compare.")
    },
    test("the day, a third, a number under a tenth, blank, and a name nothing is called") {
        let board = Boards.orders()
        says(board, "acme", "today", "Dec 12")
        says(board, "acme", "1 / 3", "0.33")
        says(board, "acme", "0.001234", "0.00123")
        says(board, "acme", "blank = region", "no")
        says(board, "acme", "first(nickname, name)", "! Nothing is called “nickname”.")
        says(board, "acme", "round(avg(orders.total), 0)", "49")
    },
])

@MainActor let sprintChecks = Suite("Sprints", [
    test("what is inside a place, and what a shape is not") {
        let board = Boards.sprint()
        says(board, "s12", "sum(inside.points)", "24")
        says(board, "s12", "sum(inside)", "! “inside” is shapes, not numbers; inside.points?")
        says(board, "s12", "inside + 1", "! 5 shapes where one value fits: count, first…")
        says(board, "s12", "avg(inside.severity)", "3")
        says(board, "s12", "avg({:is-a(\"Bug\")})", "! “{:is-a(\"Bug\")}” is shapes, not numbers; {:is-a(\"Bug\")}.severity?")
    },
    test("counts, every one, and a test against another value of the place") {
        let board = Boards.sprint()
        says(board, "s12", "count(inside[done]) / count(inside)", "0.2")
        says(board, "s12", "all(inside.done)", "no")
        says(board, "s12", "sum(inside.points) <= capacity", "no")
        says(board, "s12", "count({:scope > :is-a(\"Bug\")})", "1")
        says(board, "s12", "capacity - points", "-2")
    },
    test("a task is late by its day") {
        let board = Boards.sprint()
        says(board, "login", "if(due < today and not done, \"red\")", "red")
        says(board, "export", "if(due < today and not done, \"red\")", "–")
        says(board, "invite", "if(due < today and not done, \"red\")", "–")
        says(board, "login", "due + 7", "Dec 16")
        says(board, "login", "year(today) - year(due)", "0")
    },
    test("what a formula fills: a color that is none gives way to the type's, a field is its type's formula") {
        let board = Boards.sprint()
        shows(board, "login", "$color", "red")
        shows(board, "export", "$color", "blue")
        shows(board, "crash", "points", "6")
        shows(board, "s12", "points", "24")
        shows(board, "s13", "points", "10")
        board.update("billing") { $0.container = "s12" }
        shows(board, "s12", "points", "32")
        shows(board, "s13", "points", "2")
    },
    test("a sprint in columns: a frame with no value of that name is looked into, one that has it stands for what it holds") {
        let board = Boards.sprint()
        board.frame("doing", "Doing", in: "s12")
        for key in ["login", "export", "search"] { board.update(key) { $0.container = "doing" } }
        shows(board, "s12", "points", "24")
        says(board, "s12", "sum(inside[not done].points)", "22")
        says(board, "s12", "count(inside)", "3")
        says(board, "s12", "count(inside[not done])", "4")
        says(board, "s12", "join(inside.title)", "Invites, Crash on save, Doing")
        says(board, "doing", "sum(inside.points)", "16")
        board.update("doing") { $0.own.append(("limit", .number(3))) }
        shows(board, "s12", "points", "24")
        board.update("doing") { $0.formulas["points"] = "sum(inside.points)" }
        shows(board, "s12", "points", "24")
    },
    test("a plain note alone in a sprint has no points, and that is no slip of the type's") {
        let board = Boards.sprint()
        board.update("billing") { $0.container = nil }
        board.update("flicker") { $0.container = nil }
        board.note("retro", "Retro idea", in: "s13")
        shows(board, "s13", "points", "0")
        shows(board, "s12", "points", "24")
        says(board, "s13", "avg(inside.points)", "–")
        says(board, "s13", "sum(inside.pionts)", "! Retro idea has no “pionts”.")
    },
    test("a test on what is inside: a number only some have") {
        let board = Boards.sprint()
        says(board, "s12", "count(inside[severity > 2])", "1")
        says(board, "s12", "count(inside[size > 2])", "! None of them has a “size”.")
        says(board, "s12", "count({:is-a(\"Task\")}[color = 'red'])", "1")
    },
])

@MainActor let tripChecks = Suite("A trip", [
    test("notes with no types add up by their names, and a note is never a number") {
        let board = Boards.trip()
        says(board, "each", "incoming / 4", "! “incoming” is shapes, not numbers; incoming.cost?")
        says(board, "each", "incoming.cost / 4", "565")
        says(board, "total", "sum(incoming)", "! “incoming” is shapes, not numbers; incoming.cost?")
        says(board, "total", "count(incoming)", "4")
        says(board, "total", "sort(incoming)", "! sort needs what to sort “incoming” by; sort(incoming, cost)?")
        says(board, "total", "join(sort(incoming, cost).title)", "Food, Hotel, Flights, Insurance")
        says(board, "insurance", "sum(incoming)", "! “incoming” is shapes, not numbers; incoming.cost?")
        says(board, "insurance", "incoming * 2", "! “incoming” is shapes, not numbers; incoming.cost?")
        says(board, "insurance", "sum(incoming.cost)", "0")
    },
    test("a shape named by its title in braces, and what is meant by a name that is one") {
        let board = Boards.trip()
        says(board, "total", "flights * 2", "! Nothing is called “flights”; {\"Flights\"}.cost?")
        says(board, "total", "{\"Flights\"}.cost * 2", "2960")
        says(board, "total", "{\"Flights\"} * 2", "! “{\"Flights\"}” is a shape, not a number; {\"Flights\"}.cost?")
    },
    test("a formula on a note reads what the others show") {
        let board = Boards.trip()
        shows(board, "hotel", "cost", "420")
        shows(board, "total", "cost", "2260")
        shows(board, "each", "cost", "565")
        board.update("flights") { $0.own = [("cost", .number(940))] }
        shows(board, "each", "cost", "430")
    },
    test("one note can hold several values, and its words are words, a number among them too") {
        let board = Boards.trip()
        board.update("flights") { $0.own = [("cost", .number(940))] }
        board.note("n", "Numbers", own: [("taxRate", .number(0.2)), ("launch", day("2026-12-18"))])
        board.note("p", "12")
        board.answers("\"Numbers\"") { _, _ in ["n"] }
        says(board, "n", "tax rate * 100", "20")
        says(board, "total", "{\"Numbers\"}.launch", "Dec 18")
        says(board, "total", "cost * (1 + {\"Numbers\"}.taxRate)", "2064")
        says(board, "p", "me * 2", "! “me” is a shape, not a number.")
        says(board, "p", "count({sticky-note}[cost > 400])", "4")
    },
    test("words among numbers are left out, as a note with no cost is; nothing but words, or one where one goes, says whose") {
        let board = Boards.trip()
        board.update("insurance") { $0.own = [("cost", .text("TBD"))] }
        shows(board, "total", "cost", "2260")
        says(board, "total", "max(incoming.cost)", "1480")
        says(board, "total", "{\"Insurance\"}.cost * 2", "! Insurance’s cost is “TBD”, not a number.")
        for key in ["flights", "hotel", "food"] { board.update(key) { $0.own = []; $0.formulas = [:] } }
        says(board, "total", "sum(incoming.cost)", "! Insurance’s cost is “TBD”, not a number.")
    },
    test("two arrows from one shape are one shape; what the arrows say is read off each") {
        let board = Boards.trip()
        board.arrow("t9", from: "flights", to: "total")
        shows(board, "total", "cost", "2260")
        says(board, "total", "count(incoming)", "4")
        says(board, "total", "sum(incoming.(cost * 2))", "4520")
    },
    test("any name can be said: after a dot, in quotes") {
        let board = Boards.trip()
        let names: [(String, Double)] = [("line-count", 4), ("rent and tax", 5), ("no", 7), ("2026 budget", 9)]
        board.update("flights") { shape in shape.own += names.map { (key: $0.0, value: FormulaValue.number($0.1)) } }
        for (name, value) in names {
            says(board, "flights", "me.'\(name)' * 2", String(Int(value * 2)))
            says(board, "total", "sum(incoming.'\(name)')", String(Int(value)))
        }
    },
])

@MainActor let planChecks = Suite("A plan", [
    test("the day a step ends is when the last of its steps before it ends, and its days") {
        let board = Boards.plan()
        for (key, ends) in [("design", "3"), ("build", "8"), ("copy", "5"), ("test", "10"), ("launch", "11")] { shows(board, key, "ends", ends) }
    },
])

@MainActor let ruleChecks = Suite("A rule", [
    test("a rule worked out: how old a car is, and how far it went a year") {
        let board = Boards.rule()
        says(board, "z4", "year(today) - year >= 25", "no")
        says(board, "z4", "year(today) - year", "21")
        says(board, "benz", "year(today) - year >= 25", "yes")
        says(board, "benz", "miles / (year(today) - year)", "8055.56")
    },
])

@MainActor let kindChecks = Suite("Kinds", [
    test("an answer that is none of the choices is told as the field says it") {
        let board = Boards.orders()
        board.setType("customer", field: "region") { $0.formula = "avg(orders.total)" }
        board.update("globex") { $0.own = [("name", .text("Globex"))] }
        shows(board, "globex", "region", "! isn’t East or West | Region is East or West.")
    },
    test("a typed value of the wrong kind reads as blank where another formula reads it, and is told on its shape") {
        let board = Boards.orders()
        board.update("o1") { $0.own = [("total", .text("soon")), ("placed", day("2026-11-03")), ("paid", .yes(true))] }
        shows(board, "acme", "averageOrder", "65")
        shows(board, "o1", "total", "! isn’t a number | “soon” isn’t a number.")
    },
])
