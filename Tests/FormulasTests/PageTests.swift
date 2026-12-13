import Canvas
import Formulas
import Foundation
import TestKit

// What the page on formulas promises, a sentence at a time: what it says a formula comes to, of something and of nothing, and what
// it prints when one is wrong, the message and what was meant apart, as the command line keeps them.

@MainActor private func says(_ board: TestBoard, _ shape: String, _ formula: String, _ want: String, file: StaticString = #fileID, line: UInt = #line) {
    expectEqual(board.says(shape, formula), want, "\(shape)  \(formula)", file: file, line: line)
}

@MainActor let pageTests = Suite("The page on formulas", [
    test("every function, of nothing") {
        let board = Boards.orders()
        for (formula, want) in [
            ("sum(orders.total)", "0"), ("avg(orders.total)", "–"), ("min(orders.total)", "–"), ("max(orders.total)", "–"), ("count(orders.total)", "0"),
            ("any(orders.paid)", "no"), ("all(orders.paid)", "–"), ("first(orders.total)", "–"), ("last(orders.total)", "–"), ("sort(orders.total)", "–"),
            ("sort(orders, total)", "–"), ("unique(orders.total)", "–"), ("join(orders.title, ', ')", "–"), ("contains(blank, 'a')", "no"), ("contains(orders.title, 'a')", "no"),
            ("round(orders.total, 1)", "–"), ("abs(orders.total)", "–"), ("date(2026, blank, 1)", "–"), ("year(orders.placed)", "–"), ("month(blank)", "–"), ("day(blank)", "–"),
        ] { says(board, "initech", formula, want) }
    },
    test("a function of a list takes several things and reads them all together") {
        let board = Boards.orders()
        says(board, "acme", "avg(orders.total, 0)", "32.33")
        says(board, "initech", "avg(orders.total, 0)", "0")
        board.update("initech") { $0.own = [("name", .text("Initech"))] }
        says(board, "initech", "first(region, 'none')", "none")
        says(board, "acme", "first(region, 'none')", "West")
        says(board, "globex", "last(sort(orders, placed)).title", "#1045")
        says(board, "acme", "last(sort({:is-a(\"Customer\")}, sum(orders[not paid].total))).title", "Globex")
        let plan = Boards.plan()
        says(plan, "design", "max(after.ends, 0)", "0")
        says(plan, "test", "max(after.ends, 0) + days", "10")
        says(plan, "test", "after[ends = max(me.after.ends)].title", "Build")
    },
    test("which customer hasn't ordered is a count, and the same asked of the last order leaves out who never did") {
        let board = Boards.orders()
        board.today = FormulaDay(year: 2027, month: 1, day: 5)
        for (shape, count, last) in [("acme", "red", "yes"), ("globex", "–", "no"), ("initech", "red", "–")] {
            says(board, shape, "if(count(orders[placed >= today - 30]) = 0, 'red')", count)
            says(board, shape, "today - max(orders.placed) > 30", last)
        }
        says(board, "initech", "if(averageOrder > 50, 'big', 'small')", "small")
    },
    test("a total for each region, and what the arrow says where both say it") {
        let board = Boards.orders()
        says(board, "acme", "sum({:is-a(\"Order\")}[placedBy.region = me.region].total)", "97")
        board.type("product", "Product", fields: [board.field("price", .number), board.field("quantity", .number)], note: "tProduct")
        board.relation("contains", "Contains", from: "order", to: "product", fields: [board.field("quantity", .number)], declaredBy: "r1")
        board.note("lamp", "Lamp", types: ["product"], own: [("price", .number(10)), ("quantity", .number(400))])
        board.arrow("c1", from: "o1", to: "lamp", type: "contains", own: [("quantity", .number(2))])
        says(board, "o1", "sum(contains.(quantity * price))", "! “quantity” is on Product and on Contains; “arrow.quantity”?")
        says(board, "o1", "sum(contains.quantity)", "! “quantity” is on Product and on Contains; “arrow.quantity”?")
        says(board, "o1", "sum(contains.(arrow.quantity * price))", "20")
        expectEqual(board.evaluate("o1", "sum(contains.quantity)").problem?.range, 13..<21)
    },
    test("text takes either quote, and a day, a number of days and the two together are told apart") {
        let board = Boards.orders()
        says(board, "acme", "name & ' ' & \"from\" & ' ' & region", "Acme from West")
        says(board, "o5", "today - placed", "3")
        says(board, "o5", "placed - 30", "Nov 9")
        says(board, "acme", "date(2026, 12, 31) = 2026-12-31", "yes")
        says(board, "acme", "year(today) & '-' & month(today) & '-' & day(today)", "2026-12-12")
        says(board, "acme", "today & ''", "Dec 12, 2026")
        says(board, "acme", "contains(name, 'CM') and contains({:is-a(\"Customer\")}.name, 'acme') and not contains({:is-a(\"Customer\")}.name, 'cm')", "yes")
    },
    test("each message and what it offers") {
        let sprint = Boards.sprint(), orders = Boards.orders(), trip = Boards.trip()
        trip.update("flights") { $0.own = [("cost", .text("soon"))] }
        for (board, shape, formula, message, hint) in [
            (sprint, "s12", "sum(inside)", "“inside” is shapes, not numbers.", "inside.points"),
            (trip, "total", "sum(incoming.cots)", "None of them has a “cots”.", "cost"),
            (orders, "acme", "avg(orders.totl)", "An Order has no “totl”.", "total"),
            (orders, "acme", "count(orders[total > averageOrder])", "An Order has no “averageOrder”.", "me.averageOrder"),
            (orders, "acme", "avg(ordrs.total)", "Nothing is called “ordrs”.", "orders"),
            (orders, "acme", "region = 'Wset'", "region is never “Wset”.", "West"),
            (sprint, "login", "if(due, 'red')", "“due” is a date, not yes or no.", "due != blank"),
            (orders, "globex", "orders.total", "3 values where one fits: sum, avg, max, first…", nil),
            (trip, "total", "{\"Flights\"}.cost + 1", "Flights’s cost is “soon”, not a number.", nil),
        ] as [(TestBoard, String, String, String, String?)] {
            let problem = board.evaluate(shape, formula).problem
            expectEqual(problem?.message, message, formula)
            expectEqual(problem?.hint, hint, formula)
        }
        let unread = orders.evaluate(nil, "avg(orders.total)").problem
        expectEqual(unread?.message, "“orders” is read from a shape.")
        expectEqual(unread?.advice, "put a query before the formula, to say which shapes")
        expect(unread?.hint == nil)
        expectEqual(problem(reading: "sum(inside.points")?.kind, .unfinished)
    },
    test("words where numbers go add nothing to a total and are said where one number goes") {
        let board = Boards.trip()
        board.update("flights") { $0.own = [("cost", .text("TBD"))] }
        says(board, "total", "sum(incoming.cost)", "780")
        says(board, "total", "{\"Flights\"}.cost * 2", "! Flights’s cost is “TBD”, not a number.")
    },
    test("contains looks for a part in one text, and for a whole item in several") {
        let board = Boards.orders()
        says(board, "acme", "contains(name, 'ACM')", "yes")
        says(board, "globex", "contains(orders.title, '104')", "no")
        says(board, "globex", "contains(orders.title, '#1044')", "yes")
        // Where there may be one or several, each is asked.
        for (shape, want) in [("acme", "yes"), ("globex", "yes"), ("initech", "no")] { says(board, shape, "any(orders.(contains(title, '104')))", want) }
        board.update("acme") { $0.own.append(("tags", .list([.text("party")]))) }
        says(board, "acme", "contains(tags, 'Party')", "yes")
        board.update("acme") { $0.own.append(("marks", .list([.text("party"), .text("art deco")]))) }
        says(board, "acme", "contains(marks, 'art')", "no")
        says(board, "acme", "contains(orders.total, 65)", "yes")
        says(board, "acme", "contains(name, blank)", "no")
    },
    test("a day and part of a day is that day, however the part came about") {
        let board = Boards.orders()
        says(board, "o5", "placed + 0.5", "Dec 9")
        says(board, "o5", "placed - 0.5", "Dec 8")
        says(board, "o5", "placed + 3 * (1 / 3)", "Dec 10")
        says(board, "o5", "placed + 1.5 + 1.5 = placed + 3", "no")
        says(board, "o5", "(placed + 0.5) - placed", "0")
    },
    test("what is sorted, picked or kept once still says what its arrow holds") {
        let board = Boards.orders()
        for (key, rank) in [("a3", 3.0), ("a4", 1), ("a5", 2)] { board.setArrowValues(key, [("rank", .number(rank))]) }
        says(board, "globex", "last(sort(orders, total)).rank", "3")
        says(board, "globex", "first(sort(orders, arrow.rank)).title", "#1044")
        says(board, "globex", "join(sort(orders, total).rank)", "2, 1, 3")
        says(board, "globex", "sum(unique(orders).(rank * total))", "520")
        says(board, "globex", "first(orders[rank < 3]).arrow.rank", "1")
    },
    test("days where a number goes are said, with what takes them") {
        let board = Boards.orders()
        says(board, "acme", "sum(orders.placed)", "! Nov 3 is a date, not a number; “max(orders.placed)”?")
        says(board, "acme", "avg(orders.placed)", "! Nov 3 is a date, not a number; “max(orders.placed)”?")
        says(board, "o1", "placed * 2", "! A date can’t be multiplied.")
        says(board, "o1", "round(placed)", "! Nov 3 is a date, not a number.")
    },
    test("a member a group lacks is blank, as a value nobody typed is") {
        let board = Boards.orders()
        board.addField("order", board.field("shipping", .any))
        board.update("o1") { $0.own.append(("shipping", .group(["city": .text("Oslo")]))) }
        says(board, "o1", "shipping.city", "Oslo")
        says(board, "o1", "shipping.street", "–")
        says(board, "o1", "if(shipping.street, 'sent', 'where to?')", "where to?")
        says(board, "o2", "shipping.city", "–")
        says(board, "acme", "join(orders.shipping.street)", "–")
    },
    test("a day the calendar lacks is no day as it is written, and runs on where a formula makes one") {
        let board = Boards.orders()
        expectEqual(problem(reading: "placed < 2026-02-29")?.message, "“2026-02-29” isn’t a date.")
        expect(problem(reading: "placed < 2028-02-29") == nil)
        says(board, "acme", "date(2026, 2, 29)", "Mar 1")
        says(board, "acme", "date(2026, 12 + 1, 0)", "Dec 31")
        // Typed, it is words.
        board.update("o1") { $0.own.append(("due", .text("2026-02-30"))) }
        says(board, "o1", "due & '!'", "2026-02-30!")
        says(board, "o1", "due < today", "! “2026-02-30” and Dec 12, 2026 don’t compare.")
    },
    test("blanks are left out of a list, and no in a test; an empty list is no, and a shape is yes") {
        let board = Boards.orders()
        says(board, "acme", "avg(5, 3, blank)", "4")
        says(board, "acme", "count(5, 3, blank)", "2")
        says(board, "acme", "5 + blank", "–")
        says(board, "acme", "first(blank, 'b', 'c')", "b")
        says(board, "acme", "last('b', 'c', blank)", "c")
        says(board, "acme", "join('b', blank, 'c', '-')", "b-c")
        board.note("o6", "#1046", types: ["order"])
        says(board, "o1", "not placedBy", "no")
        says(board, "o6", "not placedBy", "yes")
        says(board, "initech", "if(orders, 'some', 'none')", "none")
        says(board, "acme", "if(orders, 'some', 'none')", "some")
        says(board, "o6", "if(paid, 'yes', 'no')", "no")
        says(board, "o6", "if(paid, 'yes')", "–")
    },
    test("a shape is counted as it is, and its values by how many have one") {
        let board = Boards.orders()
        board.note("o6", "#1046", types: ["order"])
        board.arrow("a6", from: "o6", to: "acme", type: "placedBy")
        says(board, "acme", "count(orders)", "3")
        says(board, "acme", "count(orders.total)", "2")
        says(board, "acme", "count(orders[total > 50])", "1")
        says(board, "acme", "orders[total > 50].total", "65")
    },
])
