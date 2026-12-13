import Canvas
import Foundation
import Formulas

// The boards the checks read: orders and their customers, a sprint of tasks, a trip's costs with no types, steps that follow each
// other, and cars with a rule. What a query in braces finds is written out for each text the checks use.

func day(_ iso: String) -> FormulaValue { .day(FormulaDay(iso: iso)!) }

extension TestBoard {
    /// The shapes of a type, in file order.
    func shapes(isA title: String) -> [String] {
        let wanted = types.filter { TestNames.plain($0.value.title) == TestNames.plain(title) }.map(\.key)
        return shapes.filter { entry in entry.shape.isTypeNote == nil && entry.shape.types.contains { wanted.contains($0) } }.map(\.key)
    }

    func allNotes() -> [String] {
        shapes.filter { !$0.shape.isFrame && $0.shape.isTypeNote == nil }.map(\.key)
    }

    func answers(_ text: String, _ find: @escaping (TestBoard, String?) -> [String]) {
        queries[text] = { [unowned self] scope in find(self, scope) }
    }

    func answersTypes(_ titles: [String]) {
        for title in titles { answers(":is-a(\"\(title)\")") { board, _ in board.shapes(isA: title) } }
    }

    func answersTitles(_ titles: [String]) {
        for title in titles {
            answers("\"\(title)\"") { board, _ in board.shapes.filter { $0.shape.title == title && $0.shape.isTypeNote == nil }.map(\.key) }
        }
    }
}

enum Boards {
    static func orders() -> TestBoard {
        let board = TestBoard()
        let number = FormulaKind.number
        board.type("customer", "Customer", color: "teal", fields: [
            board.field("name", .text), board.field("region", .choice([.text("East"), .text("West")])),
            board.field("averageOrder", number, label: "average order", formula: "avg(orders.total)"),
        ], note: "tCustomer")
        board.type("order", "Order", color: "yellow", fields: [board.field("total", number), board.field("placed", .day), board.field("paid", .yesNo)], note: "tOrder")
        board.relation("placedBy", "Placed by", from: "order", to: "customer", fromRow: "placed by", toRow: "orders", declaredBy: "r0")
        board.note("acme", "Acme", types: ["customer"], own: [("name", .text("Acme")), ("region", .text("West"))])
        board.note("globex", "Globex", types: ["customer"], own: [("name", .text("Globex")), ("region", .text("East"))])
        board.note("initech", "Initech", types: ["customer"], own: [("name", .text("Initech")), ("region", .text("West"))])
        let orders: [(String, String, Double, String, Bool)] = [
            ("o1", "#1041", 32, "2026-11-03", true), ("o2", "#1042", 65, "2026-11-20", true), ("o3", "#1043", 110, "2026-10-12", true),
            ("o4", "#1044", 70, "2026-11-28", false), ("o5", "#1045", 60, "2026-12-09", false),
        ]
        for (key, title, total, placed, paid) in orders {
            board.note(key, title, types: ["order"], own: [("total", .number(total)), ("placed", day(placed)), ("paid", .yes(paid))])
        }
        for (key, order, customer) in [("a1", "o1", "acme"), ("a2", "o2", "acme"), ("a3", "o3", "globex"), ("a4", "o4", "globex"), ("a5", "o5", "globex")] {
            board.arrow(key, from: order, to: customer, type: "placedBy")
        }
        board.answersTypes(["Customer", "Order"])
        board.answers(":start-of(arrow:is-a(\"Placed by\"):ends-at(:scope))") { board, scope in
            board.arrows.filter { $0.arrow.type == "placedBy" && $0.arrow.to == scope }.map { $0.arrow.from }
        }
        board.answers(":edge-to(:scope)") { board, scope in
            board.arrows.filter { $0.arrow.to == scope && $0.arrow.declares == nil }.map { $0.arrow.from }
        }
        return board
    }

    static func sprint() -> TestBoard {
        let board = TestBoard()
        let number = FormulaKind.number
        board.type("task", "Task", color: "blue", colorFormula: "if(due < today and not done, 'red')", fields: [board.field("points", number), board.field("due", .day), board.field("done", .yesNo)], note: "tTask")
        board.type("bug", "Bug", color: "yellow", fields: [board.field("severity", number), board.field("points", number, formula: "severity * 2"), board.field("done", .yesNo)], note: "tBug")
        board.type("sprint", "Sprint", color: "green", fields: [board.field("capacity", number), board.field("points", number, formula: "sum(inside.points)")], note: "tSprint")
        board.frame("s12", "Sprint 12", types: ["sprint"], own: [("capacity", .number(22))])
        board.frame("s13", "Sprint 13", types: ["sprint"], own: [("capacity", .number(22))])
        func task(_ key: String, _ title: String, in sprint: String, _ points: Double, _ due: String, done: Bool) {
            board.note(key, title, in: sprint, types: ["task"], own: [("points", .number(points)), ("due", day(due)), ("done", .yes(done))])
        }
        task("login", "Fix login", in: "s12", 5, "2026-12-09", done: false)
        task("export", "CSV export", in: "s12", 3, "2026-12-18", done: false)
        task("search", "Search", in: "s12", 8, "2026-12-21", done: false)
        task("invite", "Invites", in: "s12", 2, "2026-12-08", done: true)
        board.note("crash", "Crash on save", in: "s12", types: ["bug"], own: [("severity", .number(3)), ("done", .yes(false))])
        task("billing", "Billing page", in: "s13", 8, "2027-01-08", done: false)
        board.note("flicker", "Flicker", in: "s13", types: ["bug"], own: [("severity", .number(1)), ("done", .yes(false))])
        board.answersTypes(["Task", "Bug"])
        board.answers(":scope > :is-a(\"Bug\")") { board, scope in
            board.shapes.filter { $0.shape.container == scope }.map(\.key).filter { board.shapes(isA: "Bug").contains($0) }
        }
        return board
    }

    static func trip() -> TestBoard {
        let board = TestBoard()
        board.note("flights", "Flights", own: [("cost", .number(1480))])
        board.note("hotel", "Hotel", formulas: ["cost": "3 * 140"])
        board.note("food", "Food", formulas: ["cost": "4 * 3 * 30"])
        board.note("insurance", "Insurance")
        board.note("total", "Total", formulas: ["cost": "sum(incoming.cost)"])
        board.note("each", "Each of us", formulas: ["cost": "incoming.cost / 4"])
        for (key, from, to) in [("t1", "flights", "total"), ("t2", "hotel", "total"), ("t3", "food", "total"), ("t5", "insurance", "total"), ("t4", "total", "each")] {
            board.arrow(key, from: from, to: to)
        }
        board.answersTitles(["Flights", "Insurance"])
        return board
    }

    static func plan() -> TestBoard {
        let board = TestBoard()
        board.type("step", "Step", color: "blue", fields: [board.field("days", .number), board.field("ends", .number, formula: "max(after.ends, 0) + days")], note: "tStep")
        board.relation("after", "After", from: "step", to: "step", fromRow: "after", toRow: "before", declaredBy: "p0")
        for (key, title, days) in [("design", "Design", 3.0), ("build", "Build", 5), ("copy", "Copy", 2), ("test", "Test", 2), ("launch", "Launch", 1)] {
            board.note(key, title, types: ["step"], own: [("days", .number(days))])
        }
        for (key, from, to) in [("p1", "build", "design"), ("p2", "copy", "design"), ("p3", "test", "build"), ("p4", "test", "copy"), ("p5", "launch", "test")] {
            board.arrow(key, from: from, to: to, type: "after")
        }
        return board
    }

    static func rule() -> TestBoard {
        let board = TestBoard()
        board.type("vintage", "Vintage", color: "orange", fields: [board.field("model", .text), board.field("year", .number), board.field("miles", .number)], note: "tVintage")
        for (key, title, year, miles) in [("benz", "Mercedes 300D", 1990.0, 290_000.0), ("bronco", "Ford Bronco", 1977, 88_000), ("z4", "BMW Z4", 2005, 61_000), ("mustang", "Ford Mustang", 1967, 120_500)] {
            board.note(key, title, types: ["vintage"], own: [("model", .text(title)), ("year", .number(year)), ("miles", .number(miles))])
        }
        return board
    }
}
