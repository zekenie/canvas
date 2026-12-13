@_spi(Host) import Canvas
import Arrows
import CanvasRPC
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Mentions
import StickyNotes
import TestKit
import Titles
import Types

// What the list by a formula offers at one place after another of the five boards, on the shipped app: which rows, in which order, what each says
// and what picking it writes.

extension Story {
    /// A plain note with a number on it.
    func plain(_ title: String, _ values: [String: JSONValue], at origin: CGPoint) {
        note(title, CGRect(origin: origin, size: CGSize(width: 180, height: 100)))
        guard let id = ids[title] else { return }
        editor.transact { $0.update(id) { record in
            record[TitleProperty.self] = title
            record[FieldValuesProperty.self] = FieldValues(values)
        } }
        settle()
    }

    /// The order's yes or no is called something else: in its schema and on every order.
    fileprivate func callPaid(_ name: String) throws {
        expect(editor.fieldDefiner?.renameField("paid", to: name, in: try id("Order")) == true)
        settle()
        begin()
    }
}

/// The words of a row, without what it comes to.
private func words(_ rows: [String]) -> [String] { rows.map { $0.components(separatedBy: " | ")[0] } }

@MainActor let suggestingListTests = Suite("What the list by a formula offers, shipped", [
    test("several where one goes: the formulas in words it begins, then what makes one of it, no row twice") {
        let s = try SuggestingBoard.sprint.story()
        defer { s.close() }
        let rows = words(try s.list("Sprint 12", "inside"))
        expectEqual(rows.first, "how many are inside")
        expectEqual(Set(rows).count, rows.count, "\(rows)")
    },
    test("what comes to nothing, listed where nothing else is there, says so") {
        let s = try SuggestingBoard.orders.story()
        defer { s.close() }
        expectEqual(try s.list("Acme", "average unpaid").first, "average of unpaid orders’ total | –")
    },
    test("a row of a relationship between two of one type holds several at either end of it") {
        let s = try SuggestingBoard.plan.story()
        defer { s.close() }
        expectEqual(try s.list("Test", "how many aft").first, "how many after | 2")
        expect(try s.list("Test", "largest days").contains("largest of after’s days | 5"))
    },
    test("a line named color lists the colors a formula can give before anything is written") {
        let s = try SuggestingBoard.sprint.story()
        defer { s.close() }
        let rows = words(try s.list("Bug", name: "color"))
        expect(rows.contains("green when done"), "\(rows)")
    },
    test("in braces with nothing typed, how a query of these shapes can start") {
        let s = try SuggestingBoard.orders.story()
        defer { s.close() }
        expectEqual(Array(words(try s.list("Customer", name: "extra", "{")).prefix(4)), [":is-a(\"", ":edge-to(:scope)", ":start-of(", ":scope > *"])
        expectEqual(try s.picking(":is-a(\"", "Customer", name: "extra", "{"), "{:is-a(\"")
    },
    test("after braces, the names of what they find, what each comes to, and of what those lead to") {
        let s = try SuggestingBoard.orders.story()
        defer { s.close() }
        expectEqual(Array(try s.list("Customer", name: "extra", "{\"Acme\"}.").prefix(4)), ["name | Acme", "region | West", "average order | 48.5", "orders | #1041, #1042"])
        expectEqual(try s.list("Customer", name: "extra", "{\"Acme\"}.orders.to"), ["total | 32, 65"])
        expectEqual(words(try s.list("Customer", name: "extra", "count({\"Acme\"}.orders[pa")), ["paid"])
        expectEqual(words(try s.list("Customer", name: "extra", "count({:is-a(\"Order\")}[to")), ["total"])
    },
    test("a formula the shape or the type has is not offered for another value of it") {
        let s = try SuggestingBoard.orders.story()
        defer { s.close() }
        expectEqual(words(try s.list("Customer", name: "extra", "")).filter { $0 == "average of orders’ total" }, [])
        expectEqual(words(try s.list("Acme", "")).filter { $0 == "average of orders’ total" }, [])
        expectEqual(words(try s.list("Customer", slot: "averageOrder", "average")).filter { $0 == "average of orders’ total" }.count, 1, "its own formula is")
    },
    test("a yes or no is said in words that read, whatever it is called") {
        for (name, rows) in [
            ("late", ["sum of orders’ total that aren’t late", "how many orders aren’t late"]), ("in stock", ["sum of orders’ total that aren’t in stock", "how many orders aren’t in stock"]),
            ("shipped", ["sum of unshipped orders’ total", "how many orders aren’t shipped"]), ("done", ["sum of orders’ total that aren’t done", "how many orders aren’t done"]),
        ] {
            let s = try SuggestingBoard.orders.story()
            defer { s.close() }
            try s.callPaid(name)
            let listed = words(try s.list("Customer", name: "extra", "not")) + words(try s.list("Customer", name: "extra", "sum not"))
            for row in rows { expect(listed.contains(row), "\(name): “\(row)” is one of \(listed)") }
        }
    },
    test("one of a row's is called by its one") {
        for (row, one) in [("entries", "entry"), ("addresses", "address"), ("boxes", "box"), ("staff", "staff"), ("status", "status"), ("news", "news"), ("invoices", "invoice")] {
            let s = try SuggestingBoard.orders.story()
            defer { s.close() }
            var arrow = try require(s.editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }.first { $0.props.text.plainText().hasPrefix("orders") })
            arrow.props.text = MentionText(plain: row)
            s.editor.transact { $0.update(arrow.id) { $0 = AnyShapeRecord(arrow) } }
            s.begin()
            try s.open(SuggestingPlace(shape: "Customer", text: "largest"))
            expect(s.listed.dropFirst().first?.hasPrefix("largest of \(row)") == true, "\(s.listed)")
            s.press(.down, .return, .return)
            s.land()
            s.out()
            let names = s.editor.fieldDefiner?.fields(of: try s.id("Customer")).map(\.name) ?? []
            expect(names.contains("largest \(one)"), "\(row): \(names)")
        }
    },
    test("in a type's formula one shape's value is offered by its title where the shape is of no type, and none of those that are") {
        let s = try SuggestingBoard.orders.story()
        defer { s.close() }
        s.plain("Rates", ["tax": 0.2], at: CGPoint(x: 700, y: 60))
        s.begin()
        let rows = try s.list("Customer", name: "extra", "2 * tax")
        expect(rows.contains("Rates tax | 0.2"), "\(rows)")
        expectEqual(try s.picking("Rates tax", "Customer", name: "extra", "2 * tax"), "2 * {\"Rates\"}.tax")
        expect(!(try s.list("Customer", name: "extra", "2 * to")).contains { $0.hasPrefix("#") })
    },
    test("a title two shapes share names neither, so no value is offered by it") {
        let s = try SuggestingBoard.trip.story()
        defer { s.close() }
        s.plain("Taxi", ["fare": 30], at: CGPoint(x: 700, y: 60))
        expectEqual(try s.list("Insurance", "2 * fa"), ["Taxi fare | 30"])
        s.add("Taxi again", StickyNote(frame: CGRect(x: 900, y: 60, width: 180, height: 100), text: "Taxi", givenHeight: 100)) { $0[TitleProperty.self] = "Taxi" }
        expectEqual(try s.list("Insurance", "2 * fa"), [])
    },
    test("a word in the middle of a formula is gone on from whole, and a function takes the bracket that is there") {
        let s = try SuggestingBoard.orders.story()
        defer { s.close() }
        expectEqual(try s.picking("total", "Customer", name: "extra", "sum(orders.toxx) + 1", caret: 13), "sum(orders.total) + 1")
        expectEqual(try s.picking("count", "Customer", name: "extra", "1 + cou(orders)", caret: 7), "1 + count(orders)")
    },
    test("a title is gone on from in the quotes that are there") {
        let s = try SuggestingBoard.orders.story()
        defer { s.close() }
        expectEqual(try s.picking("Acme", "Customer", name: "extra", "{\"Ac\"}.region", caret: 4), "{\"Acme\"}.region")
        expectEqual(try s.picking("Order", "Customer", name: "extra", "count({:is-a(\"Or\")})", caret: 16), "count({:is-a(\"Order\")})")
    },
    test("a brace in a string opens no query, and a name in quotes after a dot is gone on from") {
        let s = try SuggestingBoard.trip.story()
        defer { s.close() }
        expectEqual(try s.list("Insurance", "'a{b' & toda"), ["today | Dec 12"])
        s.plain("Deposit", ["2026 fee": 12], at: CGPoint(x: 700, y: 60))
        try s.arrow("Deposit", "Insurance")
        s.begin()
        expectEqual(try s.list("Insurance", "sum(incoming.'20"), ["2026 fee | 12"])
        expectEqual(try s.picking("2026 fee", "Insurance", "sum(incoming.'20"), "sum(incoming.'2026 fee'")
    },
    test("names in another script, with spaces and with words of the language, are gone on from as they are said") {
        let s = try SuggestingBoard.trip.story()
        defer { s.close() }
        s.plain("Étage", ["prix été": 4, "合計": 9, "total and tax": 7], at: CGPoint(x: 700, y: 60))
        try s.arrow("Étage", "Insurance")
        s.begin()
        for (typed, row, said) in [("sum(incoming.pr", "prix été | 4", "sum(incoming.prix été"), ("sum(incoming.合", "合計 | 9", "sum(incoming.合計"), ("sum(incoming.tot", "total and tax | 7", "sum(incoming.totalAndTax")] {
            expectEqual(try s.list("Insurance", typed), [row])
            expectEqual(try s.picking(row, "Insurance", typed), said)
        }
    },
    test("a frame with nothing in it yet is offered what is left of its limit once") {
        let s = try SuggestingBoard.sprint.story()
        defer { s.close() }
        try s.frame("Sprint 14", of: "Sprint", CGRect(x: 330, y: 660, width: 300, height: 200), ["capacity": 20])
        s.begin()
        let rows = words(try s.list("Sprint 14", ""))
        expectEqual(rows.filter { $0 == "capacity minus points" }.count, 1, "\(rows)")
    },
    test("a type's formula is tried on the one of its shapes with the most to read, the first in the file of several") {
        for _ in 0..<4 {
            let s = try SuggestingBoard.rule.story()
            defer { s.close() }
            expectEqual(try s.list("Vintage", name: "extra", "ye").first { $0.hasPrefix("year |") }, "year | 1990")
        }
    },
])
