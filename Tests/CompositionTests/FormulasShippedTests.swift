import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import Constraints
import Foundation
import Formulas
import LanguageModels
import Mentions
import Queries
import References
import ShippedTesting
import StickyNotes
import TestKit
import Titles
import Types

// Formulas through `canvas` as shipped, over the Customer board: an order has a total, an order is placed by a customer, and a
// customer has the average of its orders' totals. A draw writes the formula and says what it came to; a query reads it, held or
// worked out; a document and a rehearsal do as a draw does.

let customerTypes = #"""
sticky-note "Order" schema: "{\"type\": \"object\", \"properties\": {\"total\": {\"type\": \"number\"}, \"placed\": {\"type\": \"string\", \"format\": \"date\"}, \"paid\": {\"type\": \"boolean\"}}}"
sticky-note "Placed by" right of "Order" relationship: true schema: "{\"type\": \"object\"}"
sticky-note "Customer" right of "Placed by" schema: "{\"type\": \"object\", \"properties\": {\"name\": {\"type\": \"string\"}, \"region\": {\"type\": \"string\", \"enum\": [\"East\", \"West\"]}}}" formulas: {"averageOrder": "avg(orders.total)"}
edge "Order" -> "Placed by"
edge "Placed by" -> "Customer" text: "orders"
"""#

let customerNotes = #"""
sticky-note "Acme" below "Customer" is: "Customer" fieldValues: {"name": "Acme", "region": "West"}
sticky-note "Bolt" right of "Acme" is: "Customer" fieldValues: {"name": "Bolt"}
sticky-note "#1041" below "Order" is: "Order" fieldValues: {"total": 32, "placed": "2026-11-03", "paid": true}
sticky-note "#1042" below "#1041" is: "Order" fieldValues: {"total": 65, "placed": "2026-11-20"}
edge "#1041" -> "Acme" is: "Placed by"
edge "#1042" -> "Acme" is: "Placed by"
"""#

private let customerBoard = customerTypes + "\n" + customerNotes

/// The shipped app's server over a new board of its own, and `canvas` run against it.
@MainActor final class CustomerDesk {
    private let pasteboard = NSPasteboard.withUniqueName()
    let board: BoardDocument
    private let server: CommandServer
    var editor: CanvasEditor { board.editor }

    init() throws {
        try configureBoards(pasteboard: pasteboard)
        board = windowedBoard()
        server = try startCommandServer(boards: [board], frontmost: board)
    }

    func close() {
        server.stop()
        board.close()
        pasteboard.releaseGlobally()
    }

    func run(_ arguments: [String], _ input: String? = nil) throws -> JSON {
        let result = try canvas(server, arguments + ["--board", "\(board.number)"], input: input)
        guard result.status == 0 else { throw Refused(said: try JSON(text: result.error)) }
        return try JSON(text: result.output)
    }

    func draw(_ script: String, _ options: [String] = []) throws -> JSON { try run(["draw", "-"] + options, script) }
    func query(_ query: String, _ options: [String] = []) throws -> JSON { try run(["query", "-"] + options, query) }

    func kinds() throws -> [JSON] { try JSON(text: canvas(server, ["kinds"]).output).arrayValue ?? [] }

    /// What `canvas draw` refuses a script with.
    func refused(_ script: String) throws -> JSON {
        do { throw Refused(said: try draw(script)) } catch let error as Refused { return error.said["error"] ?? .null }
    }

    struct Refused: Error, CustomStringConvertible {
        let said: JSON
        var description: String { said.compactText }
    }
}

private func rows(_ result: JSON) -> [JSON] { (result["changes"] ?? result["rows"])?.arrayValue ?? [] }
private func row(_ result: JSON, _ title: String) -> JSON? { rows(result).first { $0["title"]?.stringValue == title } }
private func titles(_ result: JSON) -> [String] { rows(result).compactMap { $0["title"]?.stringValue } }
private func messages(_ result: JSON) -> [String] { (result["warnings"]?.arrayValue ?? []).compactMap { $0["message"]?.stringValue } }

/// What the Customer type's row says of a formula that gave Acme `answer` and Bolt nothing.
private func forAcme(_ answer: JSON) -> JSON { ["shapes": 2, "blank": 1, "first": [["title": "Acme", "answer": answer]]] }

@MainActor let formulasShippedTests = Suite("Formulas through canvas, shipped", [
    test("the Customer board is drawn from nothing in one run, its answers in the rows, in one step; a dry run says the same, and the same again is unchanged") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let before = desk.editor.file
        let dry = try desk.draw(customerBoard, ["--dry-run"])
        expectEqual(desk.editor.file, before)
        let drawn = try desk.draw(customerBoard)
        for result in [dry, drawn] {
            expectEqual(row(result, "Customer")?["computed"], ["averageOrder": forAcme(48.5)])
            expectEqual(row(result, "Acme")?["computed"], ["averageOrder": 48.5])
            expectEqual(row(result, "Bolt")?["computed"], nil, "an answer that is blank is left out")
            expectEqual(row(result, "#1041")?["computed"], nil, "nothing gives an order a value")
            expectEqual(messages(result), [])
        }
        expectEqual(Set(rows(drawn).compactMap { $0["did"]?.stringValue }), ["created", "connected"])
        let made = desk.editor.file
        let again = try desk.draw(customerBoard)
        expectEqual(Set(rows(again).compactMap { $0["did"]?.stringValue }), ["unchanged"])
        expectEqual(row(again, "Acme")?["computed"], ["averageOrder": 48.5])
        expectEqual(desk.editor.file, made)
        desk.editor.undo()
        expectEqual(desk.editor.file.shapeCount, 0, "one step")
    },
    test("formulas: alone changes the ones it names and keeps the rest of the type; null takes one off and leaves its field; a field it names gets a kind that holds what it comes to") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(customerBoard)
        let more = try desk.draw(#"sticky-note "Customer" formulas: {"averageOrder": "max(orders.total)", "lastOrder": "max(orders.placed)", "big": "averageOrder > 50"}"#)
        expectEqual(row(more, "Customer")?["computed"]?["averageOrder"], forAcme(65))
        expectEqual(row(more, "Customer")?["computed"]?["lastOrder"], forAcme("2026-11-20"))
        let schema = try desk.query(#""Customer""#, ["--fields", "schema"])
        let properties = try JSON(text: try require(rows(schema).first?["properties"]?["schema"]?.stringValue))["properties"]
        expectEqual(properties?["averageOrder"], ["type": "number", "x-canvas-formula": "max(orders.total)"])
        expectEqual(properties?["lastOrder"], ["type": "string", "format": "date", "x-canvas-formula": "max(orders.placed)"])
        expectEqual(properties?["big"]?["type"], "boolean")
        expectEqual(properties?["region"]?["enum"], ["East", "West"])
        let off = try desk.draw(#"sticky-note "Customer" formulas: {"averageOrder": null, "big": null}"#)
        expectEqual(row(off, "Customer")?["computed"], ["lastOrder": forAcme("2026-11-20")])
        let left = try desk.query(#""Customer""#, ["--fields", "schema"])
        expectEqual(try JSON(text: try require(rows(left).first?["properties"]?["schema"]?.stringValue))["properties"]?["averageOrder"], ["type": "number"])
    },
    test("a query's test reads what a shape shows, typed or worked out, and its rows keep the two apart, --brief too") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(customerBoard)
        let found = try desk.query("sticky-note[fieldValues.averageOrder>40]")
        expectEqual(titles(found), ["Acme"])
        expectEqual(rows(found).first?["computed"], ["averageOrder": 48.5])
        expectEqual(rows(found).first?["properties"]?["fieldValues"], ["name": "Acme", "region": "West"])
        expectEqual(row(try desk.query(#":is-a("Customer")"#, ["--brief"]), "Acme")?["computed"], ["averageOrder": 48.5])
        expectEqual(try desk.query(#"sticky-note:contains("48.5")"#)["count"], 0, "words are read of what was typed")

        let over = try desk.draw(#"sticky-note "Bolt" fieldValues: {"averageOrder": 60}"#)
        expectEqual(messages(over), [#""Bolt": a formula of Customer gives "averageOrder", and this value stands in the answer's place"#])
        expectEqual(titles(try desk.query("sticky-note[fieldValues.averageOrder>40]")), ["Acme", "Bolt"])
        expectEqual(row(try desk.query(#":is-a("Customer")"#), "Bolt")?["computed"], nil, "typed, so nothing is worked out")

        // An order's total moves the answer, and what asks by it, with nothing of the customer's touched.
        _ = try desk.draw("sticky-note \"#1042\" fieldValues: {\"total\": 8}\nsticky-note \"Bolt\" fieldValues: {\"averageOrder\": null}")
        expectEqual(titles(try desk.query("sticky-note[fieldValues.averageOrder>40]")), [])
        expectEqual(titles(try desk.query("sticky-note[fieldValues.averageOrder=20]")), ["Acme"])
    },
    test("a place that accepts customers by what a formula gives them flags one as its answer moves, with nothing of it or the place changed") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(customerBoard)
        _ = try desk.draw(#"frame "Regulars" right of "Customer" size: 400x400"#)
        _ = try desk.draw("""
            sticky-note "Cleo" in "Regulars" is: "Customer" fieldValues: {"name": "Cleo"}
            edge "#1041" -> "Cleo" is: "Placed by"
            edge "#1042" -> "Cleo" is: "Placed by"
            """)
        let place = try require(desk.editor.document.shapes.first { $0[TitleProperty.self] == "Regulars" }?.id)
        let cleo = try require(desk.editor.document.shapes.first { $0[TitleProperty.self] == "Cleo" }?.id)
        desk.editor.transact { $0.update(place) { $0[ConstraintsProperty.self] = ConstraintList([Constraint(says: "only regulars", query: "sticky-note[fieldValues.averageOrder>40]")]) } }
        let index = try require(desk.editor.constraintIndex)
        @MainActor func breakers() -> Set<ShapeID> { index.breakers(of: .shape(place)) }
        _ = spinRunLoop(until: { index.isSettled }, timeout: 5)
        expectEqual(breakers(), [])
        _ = try desk.draw(##"sticky-note "#1042" fieldValues: {"total": 8}"##)
        expect(spinRunLoop(until: { breakers() == [cleo] }, timeout: 5), "flagged as the answer lands")
        desk.editor.undo()
        expect(spinRunLoop(until: { breakers().isEmpty }, timeout: 5), "and not once it is back")
    },
    test("a place and a reference follow what a shape's own formula comes to, with no type anywhere") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(#"frame "Over budget" size: 400x400"#)
        let drawn = try desk.draw("""
            sticky-note "Flights" right of "Over budget" text: "Flights" fieldValues: {"cost": 1480}
            sticky-note "Hotel" below "Flights" text: "Hotel" fieldValues: {"nights": 3} formulas: {"cost": "nights * 140"}
            sticky-note "Total" in "Over budget" text: "Total" formulas: {"cost": "sum(incoming.cost)"}
            edge "Flights" -> "Total"
            edge "Hotel" -> "Total"
            reference query: "[fieldValues.cost>2000]" below "Hotel"
            """, ["--reveal"])
        expectEqual(row(drawn, "Hotel")?["computed"], ["cost": 420])
        expectEqual(row(drawn, "Total")?["computed"], ["cost": 1900])
        expectEqual(drawn["warnings"]?.arrayValue ?? [], [])
        let shapes = desk.editor.document.shapes
        let place = try require(shapes.first { $0[TitleProperty.self] == "Over budget" }?.id), total = try require(shapes.first { $0[TitleProperty.self] == "Total" }?.id)
        let pill = try require(shapes.first { $0.kind.rawValue == "reference" }?.id)
        desk.editor.transact { $0.update(place) { $0[ConstraintsProperty.self] = ConstraintList([Constraint(says: "over 1,500", query: "sticky-note[fieldValues.cost>1500]")]) } }
        let index = try require(desk.editor.constraintIndex), references = try require(desk.editor.references)
        @MainActor func breakers() -> Set<ShapeID> { index.breakers(of: .shape(place)) }
        @MainActor func stoodFor() -> [ShapeID] { if case .found(_, let found)? = references.state(of: pill) { found.standsFor } else { [] } }
        _ = spinRunLoop(until: { index.isSettled }, timeout: 5)
        expectEqual(breakers(), [])
        _ = try desk.draw(#"sticky-note "Hotel" fieldValues: {"nights": 5}"#)
        expect(spinRunLoop(until: { stoodFor() == [total] }, timeout: 5), "2180 is over 2000")
        _ = try desk.draw(#"sticky-note "Hotel" formulas: {"cost": "nights * 2"}"#)
        expect(spinRunLoop(until: { breakers() == [total] }, timeout: 5), "1490 isn't over 1500")
        expect(spinRunLoop(until: { stoodFor().isEmpty }, timeout: 5))
    },
    test("a formula that counts the notes of a type counts one that was there already as it is given the type, or loses it, and by undo: no other type is touched") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(#"""
            sticky-note "Task" schema: "{\"type\": \"object\", \"properties\": {\"points\": {\"type\": \"number\"}}}"
            sticky-note "Login" below "Task" is: "Task" fieldValues: {"points": 3}
            sticky-note "Search" below "Login" fieldValues: {"points": 5}
            sticky-note "Board" right of "Task" formulas: {"tasks": "count({:is-a('Task')})", "points": "sum({:is-a('Task')}.points)"}
            """#)
        let shapes = desk.editor.document.shapes, formulas = try require(desk.editor.formulas)
        @MainActor func id(_ title: String) throws -> ShapeID { try require(shapes.first { $0[TitleProperty.self] == title }?.id) }
        let task = try id("Task"), search = try id("Search"), board = try id("Board")
        @MainActor func come(to tasks: Double, _ points: Double, _ what: String, line: UInt = #line) {
            expect(spinRunLoop(until: { formulas.answer(of: board, "tasks")?.value == .number(tasks) && formulas.answer(of: board, "points")?.value == .number(points) }, timeout: 5),
                   "\(what): \(String(describing: formulas.answers(of: board).mapValues(\.outcome)))", line: line)
        }
        come(to: 1, 3, "as drawn")
        desk.editor.transact("Is a Task") { $0.update(search) { $0[IsAProperty.self] = [TypeLink(task)] } }
        come(to: 2, 8, "given the type")
        desk.editor.transact("Remove Type") { $0.update(search) { $0[IsAProperty.self] = nil } }
        come(to: 1, 3, "which is taken away")
        desk.editor.undo()
        come(to: 2, 8, "and back")
    },
    test("a formula that finds tables by a column's type goes by what its enum is called now, asked of every table or of one; the words written once the enum is gone") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(#"""
            enum-type "order_status" values: "pending\npaid"
            table "orders" right of "order_status" columns: "id uuid pk\nstatus order_status"
            sticky-note "Board" below "orders" formulas: {"every": "count({table[columns.type='order_status']})", "one": "count({'orders'[columns.type='order_status']})", "renamed": "count({table[columns.type='order_state']})", "oneRenamed": "count({'orders'[columns.type='order_state']})"}
            """#)
        let shapes = desk.editor.document.shapes, formulas = try require(desk.editor.formulas)
        @MainActor func id(_ title: String) throws -> ShapeID { try require(shapes.first { $0[TitleProperty.self] == title }?.id) }
        let status = try id("order_status"), board = try id("Board")
        @MainActor func come(to counts: [Double], _ what: String, line: UInt = #line) {
            expect(spinRunLoop(until: { ["every", "one", "renamed", "oneRenamed"].map { formulas.answer(of: board, $0)?.value } == counts.map { .number($0) } }, timeout: 5),
                   "\(what): \(String(describing: formulas.answers(of: board).mapValues(\.outcome)))", line: line)
        }
        come(to: [1, 1, 0, 0], "as drawn")
        desk.editor.transact("Rename") { $0.update(status) { $0[TitleProperty.self] = "order_state" } }
        come(to: [0, 0, 1, 1], "renamed, with nothing of the table's written")
        desk.editor.transact("Delete") { $0.delete([status]) }
        come(to: [1, 1, 0, 0], "the enum gone")
        desk.editor.undo()
        come(to: [0, 0, 1, 1], "and back")
    },
    test("an arrow holds values of its own and works one out from them and its ends, with no type: in a script, its row, a query, a document and an undo") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let script = """
            sticky-note "Berlin" text: "Berlin" fieldValues: {"zone": 2}
            sticky-note "Prague" right of "Berlin" gap: 260 text: "Prague" fieldValues: {"zone": 5}
            edge "Berlin" -> "Prague" fieldValues: {"hours": 4} formulas: {"cost": "hours * 90", "zones": "to.zone - from.zone", "cheap": "cost < 400"}
            """
        @MainActor func arrow() throws -> AnyShapeRecord { try require(desk.editor.document.shapes.first { $0.kind.rawValue == "arrow" }) }
        for options in [["--dry-run"], []] {
            let result = try desk.draw(script, options)
            expectEqual(rows(result).last?["computed"], ["cost": 360, "zones": 3, "cheap": true])
            expectEqual(messages(result), [])
        }
        expectEqual(try arrow()[FieldOrderProperty.self], ["hours", "cost", "zones", "cheap"], "as the script says them")
        let made = desk.editor.file
        expectEqual(rows(try desk.draw(script)).map { $0["did"] }, ["unchanged", "unchanged", "unchanged"])
        expectEqual(desk.editor.file, made)
        let found = try desk.query("arrow[fieldValues.cost=360]")
        expectEqual(rows(found).first?["computed"]?["zones"], 3)
        expectEqual(messages(found), [], "a name a shape gives a value of its own is one a query may ask for")

        let typed = try desk.draw(#"edge "Berlin" -> "Prague" fieldValues: {"cost": 300}"#)
        expectEqual(rows(typed).last?["computed"], ["zones": 3, "cheap": true])
        expectEqual(typed["warnings"]?.arrayValue?.first?["hint"], "leave cost out; null puts the answer back", typed.compactText)
        desk.editor.undo()
        expectEqual(desk.editor.file, made, "one step")
        let off = try desk.draw(#"edge "Berlin" -> "Prague" formulas: {"zones": null, "cheap": null}"#)
        expectEqual(rows(off).last?["computed"], ["cost": 360])
        desk.editor.undo()
        desk.editor.undo()
        expectEqual(desk.editor.file.shapeCount, 0)

        let error = try desk.refused(script.replacingOccurrences(of: "hours * 90", with: "hours *") + "\nsticky-note \"Brno\" nope: 1")
        expectEqual(error["errors"]?.arrayValue?.map { $0["reason"] }, ["bad_formula", "unknown_attribute"], error.compactText)
        expectEqual(error["errors"]?.arrayValue?.first?["line"], 3)

        let document: JSON = ["drawing": "Trip", "nodes": [
            ["key": "a", "kind": "sticky-note", "props": ["title": "Berlin"], "place": ["at": [0, 0]]],
            ["key": "b", "kind": "sticky-note", "props": ["title": "Prague"], "place": ["at": [600, 0]]],
        ], "edges": [["from": "a", "to": "b", "props": ["fieldValues": ["hours": 4], "formulas": ["cost": "hours * 90"]]]]]
        for did in ["created", "unchanged"] {
            let applied = try desk.run(["apply", "-"], document.compactText)
            expectEqual(Set(applied["edges"]?.arrayValue?.compactMap { $0["did"]?.stringValue } ?? []), [did], applied.compactText)
            expectEqual(messages(applied), [])
        }
        expectEqual(rows(try desk.query("arrow[fieldValues.cost]")).first?["computed"], ["cost": 360])
    },
    test(":typed-over finds what says something else than its type's formula: typed there, or worked out by its own; by name too, and as the test of a place") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(customerBoard)
        _ = try desk.draw(#"""
            sticky-note "Customer" formulas: {"averageOrder": "avg(orders.total)", "orderCount": "count(orders)"}
            sticky-note "Placed by" formulas: {"share": "from.total / 100"}
            sticky-note "Loose" below "#1042" fieldValues: {"averageOrder": 3} formulas: {"orderCount": "1 + 1"}
            """#)
        @MainActor func over(_ query: String) throws -> [String] { titles(try desk.query(query)) }
        expectEqual(try over(":typed-over"), [], "a shape of no type is over nothing, nor is a type's own note")
        _ = try desk.draw(##"""
            sticky-note "Bolt" fieldValues: {"averageOrder": 60}
            sticky-note "Acme" formulas: {"orderCount": "count(orders) + 1"}
            edge "#1041" -> "Acme" is: "Placed by" fieldValues: {"share": 1}
            """##)
        expectEqual(try over("sticky-note:typed-over"), ["Acme", "Bolt"])
        expectEqual(try desk.query("arrow:typed-over")["count"], 1)
        expectEqual(try over(#":typed-over("averageOrder")"#), ["Bolt"])
        expectEqual(try over(#":typed-over("order count")"#), ["Acme"], "by the words a person sees")
        expectEqual(try over(#":typed-over("region")"#), [], "no formula gives a region")
        expectEqual(try desk.query(#":typed-over("order count")"#)["query"], #":typed-over("order count")"#)

        _ = try desk.draw(#"frame "Regulars" right of "Customer" size: 400x400"#)
        _ = try desk.draw(#"sticky-note "Cleo" in "Regulars" is: "Customer""#)
        let shapes = desk.editor.document.shapes
        let place = try require(shapes.first { $0[TitleProperty.self] == "Regulars" }?.id), cleo = try require(shapes.first { $0[TitleProperty.self] == "Cleo" }?.id)
        desk.editor.transact { $0.update(place) { $0[ConstraintsProperty.self] = ConstraintList([Constraint(says: "as worked out", query: ":not(:typed-over)")]) } }
        let index = try require(desk.editor.constraintIndex)
        @MainActor func breakers() -> Set<ShapeID> { index.breakers(of: .shape(place)) }
        _ = spinRunLoop(until: { index.isSettled }, timeout: 5)
        expectEqual(breakers(), [])
        _ = try desk.draw(#"sticky-note "Cleo" fieldValues: {"averageOrder": 1}"#)
        expect(spinRunLoop(until: { breakers() == [cleo] }, timeout: 5))
        _ = try desk.draw(#"sticky-note "Customer" formulas: {"averageOrder": null}"#)
        expect(spinRunLoop(until: { breakers().isEmpty }, timeout: 5), "the type gives it no more")
    },
    test("what is hard to write on one shape: a name of several words, a loop, a name nothing has, words that are no formula, and null for what isn't there") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw("sticky-note \"A\" fieldValues: {\"unit price\": 4}\nsticky-note \"B\" below \"A\"\nedge \"A\" -> \"B\"\nedge \"B\" -> \"A\"")
        /// What the row of the script's last statement says each value came to, else its trouble; what the run warned of; or its refusal.
        @MainActor func says(_ script: String) throws -> String {
            do {
                let result = try desk.draw(script, ["--dry-run"]), row = rows(result).last
                return messages(result).first ?? row?["problems"]?.arrayValue?.first?["message"]?.stringValue ?? row?["computed"]?.compactText ?? "nothing"
            } catch let error as CustomerDesk.Refused { return error.said["error"]?["message"]?.stringValue ?? "" }
        }
        for (script, said) in [
            (#"sticky-note "A" formulas: {"line total": "unitPrice * 2"}"#, #"{"lineTotal":8}"#),
            (#"sticky-note "A" formulas: {"unit price": "7"}"#, #"{"unit price":7}"#),
            (#"sticky-note "A" formulas: {"x": "sum(incoming.y)"}"# + "\n" + #"sticky-note "B" formulas: {"y": "sum(incoming.x)"}"#, "A and B wait for each other."),
            (#"sticky-note "A" formulas: {"x": "x + 1"}"#, "A waits for itself."),
            (#"sticky-note "A" formulas: {"x": "prise * 2"}"#, #""A": x: Nothing is called “prise”."#),
            (#"sticky-note "A" fieldValues: {"cost": "$1,480"}"# + "\n" + #"sticky-note "B" formulas: {"x": "sum(incoming.cost)"}"#, "A’s cost is “$1,480”, not a number."),
            (#"sticky-note "A" formulas: {"x": null}"#, #""A": x: it has no value called that, so nothing was taken off"#),
            (#"sticky-note "A" formulas: {}"#, "nothing"),
            (#"sticky-note "A" formulas: null"#, #""A": formulas: takes a formula for each value"#),
            (#"sticky-note "A" formulas: {"": "1"}"#, #""A": "" is no name for a value: it has no letter or digit in it"#),
            (#"sticky-note "A" formulas: {"x": ""}"#, #""A": x: Nothing to work out yet."#),
            (#"edge "A" -> "B" formulas: {"x": "from"}"#, #"{"x":"A"}"#),
            (#"edge "A" -> "B" formulas: {"x": "sum(inside.y)"}"#, #"edge "A" -> "B": x: None of them has a “y”."#),
            (#"subboard "S" left of "A" formulas: {"n": "count(inside)"}"#, #"{"n":0}"#),
        ] { expectEqual(try says(script), said, script) }
    },
    test("what can't be read is refused before anything is drawn, every mistake of the script together, each saying where in the formula it is") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(customerTypes)
        let before = desk.editor.file
        let error = try desk.refused("sticky-note \"Customer\" formulas: {\"averageOrder\": \"avg(orders.total\", \"late\": \"count(orders) +\"}\nsticky-note \"Zed\" right of \"Customer\" formulas: {\"x\": 1}")
        let errors = error["errors"]?.arrayValue ?? []
        expectEqual(errors.map { $0["reason"] }, ["bad_formula", "bad_formula", "invalid_value"])
        expectEqual(errors.first?["statement"], "avg(orders.total")
        expect(errors.first?["column"] != nil && errors.first?["length"] != nil, error.compactText)
        expect(errors.last?["message"]?.stringValue?.contains("1 is no formula") == true, error.compactText)
        expectEqual(desk.editor.file, before)
    },
    test("a name nothing has is drawn, and warned of with what was meant; what a formula can't make of a note's own values is in that note's problems") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(customerBoard)
        let slip = try desk.draw(#"sticky-note "Customer" formulas: {"averageOrder": "avg(ordrs.total)"}"#)
        let warning = slip["warnings"]?.arrayValue?.first
        expectEqual(warning?["message"], #""Customer": averageOrder: Nothing is called “ordrs”."#)
        expectEqual(warning?["hint"], "did you mean orders?")
        let region = try desk.draw(#"sticky-note "Customer" formulas: {"averageOrder": null, "region": "if(count(orders) > 1, 'North', 'East')"}"#
            + "\nsticky-note \"Bolt\"\nsticky-note \"Acme\" fieldValues: {\"region\": null}")
        expectEqual(row(region, "Acme")?["problems"]?.arrayValue?.compactMap { $0["field"] }, ["region"], region.compactText)
        expectEqual(row(region, "Bolt")?["computed"], ["region": "East"])
    },
    test("a rehearsal says what each run would come to, and changes nothing") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(customerBoard)
        let before = desk.editor.file
        let scripts = ["min(orders.total)", "max(orders.total)"].map { "sticky-note \"Customer\" formulas: {\"averageOrder\": \"\($0)\"}" }
        let runs = try desk.run(["rehearse", "-"], JSON.array(scripts.map(JSON.string)).compactText)["runs"]?.arrayValue ?? []
        expectEqual(runs.map { row($0, "Customer")?["computed"]?["averageOrder"] }, [forAcme(32), forAcme(65)])
        expectEqual(desk.editor.file, before)
    },
    test("a document says the same formulas, bound once its edges are drawn; applied twice it is unchanged") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        func node(_ key: String, _ x: Double, _ y: Double, _ props: JSON) -> JSON { ["key": .string(key), "kind": "sticky-note", "props": props, "place": ["at": [.number(x), .number(y)]]] }
        let number: JSON = ["type": "number"]
        let document: JSON = ["drawing": "Shop", "nodes": [
            node("t:order", 0, 0, ["title": "Order", "schema": ["type": "object", "properties": ["total": number]]]),
            node("t:placed", 400, 0, ["title": "Placed by", "relationship": true, "schema": ["type": "object"]]),
            node("t:customer", 800, 0, ["title": "Customer", "schema": ["type": "object", "properties": ["name": ["type": "string"]]],
                                        "formulas": ["averageOrder": "avg(orders.total)"]]),
            node("acme", 800, 400, ["title": "Acme", "is": ["t:customer"], "fieldValues": ["name": "Acme"]]),
            node("o1", 0, 400, ["title": "#1041", "is": ["t:order"], "fieldValues": ["total": 32]]),
            node("o2", 0, 800, ["title": "#1042", "is": ["t:order"], "fieldValues": ["total": 65]]),
        ], "edges": [
            ["from": "t:order", "to": "t:placed"],
            ["from": "t:placed", "to": "t:customer", "props": ["text": "orders"]],
            ["from": "o1", "to": "acme", "props": ["is": ["t:placed"]]],
            ["from": "o2", "to": "acme", "props": ["is": ["t:placed"]]],
        ]]
        let first = try desk.run(["apply", "-"], document.compactText)
        expectEqual(messages(first), [], first.compactText)
        expectEqual(row(try desk.query(#":is-a("Customer")"#), "Acme")?["computed"], ["averageOrder": 48.5])
        let made = desk.editor.file
        let again = try desk.run(["apply", "-"], document.compactText)
        expectEqual(Set(again["nodes"]?.arrayValue?.compactMap { $0["did"]?.stringValue } ?? []), ["unchanged"])
        expectEqual(desk.editor.file, made)
    },
    test("the skill's page on formulas names every function, and the messages it lists are what a draw says over the page's own board") {
        let path = "\(skillFolder)/reference/formulas.md"
        let tables = markdownTables(in: try String(contentsOfFile: path, encoding: .utf8))
        let functions = try require(tables.first { $0.first == ["function", "comes to", "of nothing"] })
        let named = functions.dropFirst().flatMap { backticked($0[0]).map { String($0.prefix { $0 != "(" }) } }
        expectEqual(Set(named), Set(FormulaFunctionTable.standard.functions.map(\.name)))

        let slips = try require(tables.first { $0.first == ["message", "hint, as printed", "why"] }), shapes = try require(tables.first { $0.first == ["message", "why"] })
        let desk = try CustomerDesk()
        defer { desk.close() }
        for example in try skillExamples(in: path) where example.command == .draw && !example.fails { _ = try desk.draw(example.script) }
        func probing(_ type: String, _ formula: String) -> String { "sticky-note \"\(type)\" formulas: {\"probe\": \"\(formula)\"}\nsticky-note \"Acme\"\nsticky-note \"#1042\"" }
        let wrong = [("Sprint", "sum(inside)"), ("Sprint", "sum(inside.pionts)"), ("Customer", "avg(orders.totl)"), ("Customer", "count(orders[total > averageOrder])"),
                     ("Customer", "avg(ordrs.total)"), ("Customer", "average(orders.total)"), ("Customer", "sumif(orders.total, paid)"), ("Customer", "year(orders)"),
                     ("Customer", "region = 'Wset'"), ("Customer", "count({'Acmee'})"),
                     ("Customer", "count({:is-a('Customer')[fieldValues.averageOrder>60]})"), ("Task", "if(due, 1, 2)")]
        let said = try wrong.map { type, formula -> [String] in
            let warning = try desk.draw(probing(type, formula), ["--dry-run"])["warnings"]?.arrayValue?.first { $0["attribute"] == "formulas" }
            return [(warning?["message"]?.stringValue ?? "").replacingOccurrences(of: "\"\(type)\": probe: ", with: ""), warning?["hint"]?.stringValue ?? ""]
        }
        expectEqual(slips.dropFirst().map { [backticked($0[0]).first ?? "", backticked($0[1]).first ?? ""] }, said)
        let own = [probing("Customer", "orders.total"), "sticky-note \"Customer\" formulas: {\"region\": \"'North'\"}\nsticky-note \"Acme\" fieldValues: {\"region\": null}",
                   probing("Order", "placedBy.name * 2"), probing("Customer", "sum(orders.placed)"), probing("Customer", "probe + 1")]
        let problems = try own.map { script in rows(try desk.draw(script, ["--dry-run"])).compactMap { $0["problems"]?.arrayValue?.first?["message"]?.stringValue }.first ?? "" }
        expectEqual(shapes.dropFirst().map { backticked($0[0]).first ?? "" }, problems)
    },
    test("canvas kinds says formulas: beside fieldValues:, on every kind that holds values") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let kinds = try desk.kinds()
        func holding(_ name: String) -> [String] { kinds.filter { $0["attributes"]?[name] != nil }.compactMap { $0["kind"]?.stringValue } }
        expectEqual(holding("formulas"), holding("fieldValues"))
        expect(Set(holding("formulas")).isSuperset(of: ["sticky-note", "frame", "subboard", "arrow"]))
        expect(kinds.first { $0["kind"] == "sticky-note" }?["attributes"]?["formulas"]?.compactText.contains("a formula for each value; on a type, for every shape of it") == true)
    },
    test("a type drawn locked keeps what its formulas name, and is unchanged drawn again") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let script = """
            sticky-note "Fare" schema: "{}" locked: true formulas: {"rate": "{'Standard'}.rate * 2"}
            sticky-note "Rates" below "Fare" gap: 500 schema: "{\\"properties\\": {\\"rate\\": {\\"type\\": \\"number\\"}}}"
            sticky-note "Standard" right of "Rates" is: "Rates" fieldValues: {"rate": 4}
            sticky-note "One" right of "Fare" gap: 300 is: "Fare"
            """
        expectEqual(row(try desk.draw(script), "One")?["computed"], ["rate": 8])
        expectEqual(rows(try desk.draw(script)).map { $0["did"] }, ["unchanged", "unchanged", "unchanged", "unchanged"])
        _ = try desk.draw(#"sticky-note "Standard" title: "Usual""#)
        expectEqual(row(try desk.draw(#"sticky-note "One""#), "One")?["computed"], ["rate": 8], "it goes on meaning the shape it meant")
    },
    test("formulas drawn on a board that isn't shown are one step there") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(#"subboard "Deep""#)
        let before = desk.editor.file
        let result = try desk.draw("""
            sticky-note "Team" in "Deep" schema: "{}" formulas: {"lead": "{'Ann'}.title"}
            sticky-note "Ann" below "Team" in "Deep"
            sticky-note "Reds" right of "Team" in "Deep" is: "Team"
            """)
        expectEqual(row(result, "Reds")?["computed"], ["lead": "Ann"])
        expect(desk.editor.board == .root)
        desk.editor.undo()
        expectEqual(desk.editor.file, before)
    },
    test("the row of a relationship type says its arrows by what they join") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(customerBoard)
        let result = try desk.draw(#"sticky-note "Placed by" formulas: {"size": "from.total / 10"}"#)
        expectEqual(row(result, "Placed by")?["computed"]?["size"]?["first"], [["from": "#1041", "to": "Acme", "answer": 3.2], ["from": "#1042", "to": "Acme", "answer": 6.5]])
    },
    test("answers that have not come when the wait is over are said to be on their way, and never as shapes without one") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let formulas = try require(desk.editor.formulas)
        // No run gets anywhere until it is let go.
        formulas.cutsRuns = { 0 }
        let result = try desk.draw(#"""
            sticky-note "Crate" schema: "{\"properties\": {\"kilos\": {\"type\": \"number\"}}}" formulas: {"grams": "kilos * 1000"}
            sticky-note "One" right of "Crate" is: "Crate" fieldValues: {"kilos": 2}
            sticky-note "Typed over" below "One" is: "Crate" fieldValues: {"kilos": 3, "grams": 2900}
            """#)
        expectEqual(row(result, "Crate")?["computed"], ["grams": ["shapes": 0, "blank": 0, "first": [], "pending": 1]], "one waits; the other has what was typed")
        expectEqual(row(result, "One")?["computed"], nil)
        expect(messages(result).contains { $0.hasPrefix("Answers are still arriving, so the rows may leave some out, and the issues") }, "\(messages(result))")
        // The rows of a run that draws nothing with a formula leave nothing out, whatever else the file is working out.
        let plain = messages(try desk.draw(#"sticky-note "Note" below "Crate""#))
        expect(!plain.contains { $0.contains("the rows may leave some out") }, "\(plain)")
        formulas.cutsRuns = nil
        expect(spinRunLoop(until: { !formulas.isBusy }, timeout: 20), "let go")
        expectEqual(row(try desk.draw(#"sticky-note "One""#), "One")?["computed"], ["grams": 2000])
    },
    test("a query waits for the answers of a file whose only formulas are its shapes' own") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let formulas = try require(desk.editor.formulas)
        formulas.cutsRuns = { 0 }
        _ = try desk.draw(#"sticky-note "Trip" formulas: {"cost": "2 * 450"}"#)
        let soon = try desk.query("[fieldValues.cost>800]")
        expect(soon["warnings"]?.arrayValue?.contains { $0["reason"] == "pending" } == true, soon.compactText)
        formulas.cutsRuns = nil
        expectEqual(try desk.query("[fieldValues.cost>800]")["count"], 1)
    },
    test("a query that tests an answer over 10,000 notes costs about what it does with the values typed in") {
        @MainActor func seconds(typed: Bool) throws -> Duration {
            let pasteboard = NSPasteboard.withUniqueName()
            defer { pasteboard.releaseGlobally() }
            try configureBoards(pasteboard: pasteboard)
            let board = windowedBoard()
            defer { board.close() }
            let editor = board.editor, type = ShapeID()
            let schema = #"{"properties": {"price": {"type": "number"}, "double": {"type": "number"\#(typed ? "" : #", "x-canvas-formula": "price * 2""#)}}}"#
            editor.transact { transaction in
                var note = StickyNote(frame: CGRect(x: 0, y: 0, width: 200, height: 200), text: MentionText(plain: ""))
                var record = AnyShapeRecord(ShapeRecord(id: type, note))
                record[TypeSchemaProperty.self] = SchemaText(schema)
                transaction.insert(record)
                for n in 0 ..< 10_000 {
                    note.frame.origin = CGPoint(x: 300 + CGFloat(n % 100) * 300, y: CGFloat(n / 100) * 300)
                    var record = AnyShapeRecord(ShapeRecord(id: ShapeID(), note))
                    record[IsAProperty.self] = [TypeLink(type)]
                    var values: JSONObject = ["price": .number(Double(n))]
                    if typed { values["double"] = .number(Double(n * 2)) }
                    record[FieldValuesProperty.self] = FieldValues(values)
                    transaction.insert(record)
                }
            }
            let queries = try require(editor.queries), formulas = try require(editor.formulas)
            expect(spinRunLoop(until: { !formulas.isBusy }, timeout: 60), "worked out")
            var request = QueryRequest("[fieldValues.double>=19000]")
            request.limit = 100
            var best = Duration.seconds(60)
            for _ in 0 ..< 3 {
                var result: QueryResult?
                best = min(best, try threadCPUTime { result = try queries.runAtOnce(request) })
                expectEqual(result?.count, 500)
            }
            return best
        }
        let typed = try seconds(typed: true), workedOut = try seconds(typed: false)
        expect(workedOut < typed * 2 + .milliseconds(10), "\(workedOut) for answers, \(typed) for typed values")
    },
])
