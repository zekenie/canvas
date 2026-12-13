import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasUI
import Formulas
import Foundation
import ShippedTesting
import TestKit
import Topology
import Types

// What an agent asks of a board of formulas, and what `canvas` answers, over the shipped app: the design's boards drawn by `canvas
// draw` as the page of the canvas skill draws them (customers and their orders, a sprint, a trip, a plan), and each ask the design
// tells with the command it runs and what it prints. A shape's id is what the board made it, so each answer is held to its
// shape with its id left out, and its id held to the shape's own.

private let orderTypes = #"""
sticky-note "Order" schema: "{\"type\": \"object\", \"properties\": {\"total\": {\"type\": \"number\"}, \"placed\": {\"type\": \"string\", \"format\": \"date\"}, \"paid\": {\"type\": \"boolean\"}}}"
sticky-note "Placed by" right of "Order" relationship: true schema: "{\"type\": \"object\"}"
sticky-note "Customer" right of "Placed by" schema: "{\"type\": \"object\", \"properties\": {\"name\": {\"type\": \"string\"}, \"region\": {\"type\": \"string\", \"enum\": [\"East\", \"West\"]}}}"
edge "Order" -> "Placed by"
edge "Placed by" -> "Customer" text: "orders"
"""#

private let orderNotes = #"""
sticky-note "Acme" below "Customer" is: "Customer" fieldValues: {"name": "Acme", "region": "West"}
sticky-note "Globex" right of "Acme" is: "Customer" fieldValues: {"name": "Globex", "region": "East"}
sticky-note "Initech" right of "Globex" is: "Customer" fieldValues: {"name": "Initech", "region": "West"}
sticky-note "#1041" below "Order" is: "Order" fieldValues: {"total": 32, "placed": "2026-11-03", "paid": true}
sticky-note "#1042" below "#1041" is: "Order" fieldValues: {"total": 65, "placed": "2026-11-20", "paid": true}
sticky-note "#1043" below "#1042" is: "Order" fieldValues: {"total": 110, "placed": "2026-10-12", "paid": true}
sticky-note "#1044" below "#1043" is: "Order" fieldValues: {"total": 70, "placed": "2026-11-28", "paid": false}
sticky-note "#1045" below "#1044" is: "Order" fieldValues: {"total": 60, "placed": "2026-12-09", "paid": false}
edge "#1041" -> "Acme" is: "Placed by"
edge "#1042" -> "Acme" is: "Placed by"
edge "#1043" -> "Globex" is: "Placed by"
edge "#1044" -> "Globex" is: "Placed by"
edge "#1045" -> "Globex" is: "Placed by"
"""#

private let averageOrder = #"sticky-note "Customer" formulas: {"averageOrder": "avg(orders.total)"}"#

private let sprintTypes = #"""
sticky-note "Task" schema: "{\"type\": \"object\", \"properties\": {\"points\": {\"type\": \"number\"}, \"due\": {\"type\": \"string\", \"format\": \"date\"}, \"done\": {\"type\": \"boolean\"}}}"
sticky-note "Bug" below "Task" schema: "{\"type\": \"object\", \"properties\": {\"severity\": {\"type\": \"number\"}, \"done\": {\"type\": \"boolean\"}}}" formulas: {"points": "severity * 2"}
sticky-note "Sprint" below "Bug" schema: "{\"type\": \"object\", \"properties\": {\"capacity\": {\"type\": \"number\"}}}" formulas: {"points": "sum(inside.points)"}
frame "Sprint 12" right of "Task" size: 1000x900 is: "Sprint" fieldValues: {"capacity": 22}
frame "Sprint 13" right of "Sprint 12" size: 500x900 is: "Sprint" fieldValues: {"capacity": 22}
"""#

private let sprintNotes = [
    #"""
    sticky-note "Fix login" in "Sprint 12" is: "Task" fieldValues: {"points": 5, "due": "2026-12-09", "done": false}
    sticky-note "CSV export" right of "Fix login" in "Sprint 12" is: "Task" fieldValues: {"points": 3, "due": "2026-12-18", "done": false}
    sticky-note "Search" below "Fix login" in "Sprint 12" is: "Task" fieldValues: {"points": 8, "due": "2026-12-21", "done": false}
    sticky-note "Invites" right of "Search" in "Sprint 12" is: "Task" fieldValues: {"points": 2, "due": "2026-12-08", "done": true}
    sticky-note "Crash on save" below "Search" in "Sprint 12" is: "Bug" fieldValues: {"severity": 3, "done": false}
    sticky-note "Billing page" in "Sprint 13" is: "Task" fieldValues: {"points": 8, "due": "2027-01-08", "done": false}
    sticky-note "Flicker" below "Billing page" in "Sprint 13" is: "Bug" fieldValues: {"severity": 1, "done": false}
    """#,
]

private let stepType = #"sticky-note "Step" schema: "{\"type\": \"object\", \"properties\": {\"days\": {\"type\": \"number\"}}}" formulas: {"ends": "max(after.ends, 0) + days"} text: "A step: how many days it takes, and the day it ends""#

private let planNotes = #"""
sticky-note "After" right of "Step" relationship: true schema: "{\"type\": \"object\"}" text: "What has to end first"
edge "Step" -> "After"
edge "After" -> "Step" text: "before"
sticky-note "Design" below "Step" is: "Step" fieldValues: {"days": 3}
sticky-note "Build" right of "Design" is: "Step" fieldValues: {"days": 5}
sticky-note "Copy" below "Build" is: "Step" fieldValues: {"days": 2}
sticky-note "Test" right of "Build" is: "Step" fieldValues: {"days": 2}
sticky-note "Launch" right of "Test" is: "Step" fieldValues: {"days": 1}
edge "Build" -> "Design" is: "After"
edge "Copy" -> "Design" is: "After"
edge "Test" -> "Build" is: "After"
edge "Test" -> "Copy" is: "After"
edge "Launch" -> "Test" is: "After"
"""#

private let tripNotes = #"""
sticky-note "Flights" text: "Flights" fieldValues: {"cost": 1480}
sticky-note "Hotel" below "Flights" text: "Hotel, three nights" formulas: {"cost": "3 * 140"}
sticky-note "Food" below "Hotel" text: "Food" formulas: {"cost": "4 * 3 * 30"}
sticky-note "Total" right of "Hotel" formulas: {"cost": "sum(incoming.cost)"}
sticky-note "Each of us" below "Total" formulas: {"cost": "incoming.cost / 4"}
edge "Flights" -> "Total"
edge "Hotel" -> "Total"
edge "Food" -> "Total"
edge "Total" -> "Each of us"
"""#

/// The shipped app's server over a new board of its own, and `canvas` run against it.
@MainActor private final class Desk {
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

    /// What `canvas` printed, which it printed where `status` says: the answer on standard output, a refusal on standard error.
    func run(_ arguments: [String], _ input: String? = nil) throws -> (status: Int32, json: JSON) {
        let result = try canvas(server, arguments + ["--board", "\(board.number)"], input: input)
        return (result.status, try JSON(text: result.status == 0 ? result.output : result.error))
    }

    func ask(_ arguments: [String], _ input: String? = nil) throws -> JSON {
        let result = try run(arguments, input)
        expectEqual(result.status, 0, result.json.compactText)
        return result.json
    }

    func draw(_ script: String, _ options: [String] = []) throws -> JSON { try ask(["draw", "-"] + options, script) }

    /// What `canvas help <command>` says, as the app describes the command.
    func help(_ command: String) throws -> String {
        let result = try canvas(server, ["help", command])
        expectEqual(result.status, 0, result.error)
        return result.output
    }

    /// The error `canvas` refused with.
    func refused(_ arguments: [String]) throws -> JSON {
        let result = try run(arguments)
        expectEqual(result.status, 1, result.json.compactText)
        return result.json["error"] ?? .null
    }

    /// The board the design's customers and orders are on, its Customer type without the formula yet.
    func customers() throws {
        _ = try draw(orderTypes)
        _ = try draw(orderNotes)
    }

    /// The shape called `title`, as the app has it.
    func id(of title: String) throws -> String {
        let found = try ask(["query", "\"\(title)\"", "--brief"])
        return try require(found["rows"]?.arrayValue?.first?["id"]?.stringValue, title)
    }
}

/// An answer with every id, place, view and board left out: what is said of each shape, whichever shape the board made it.
private func without(_ json: JSON) -> JSON {
    switch json {
    case .object(let members): .object(members.filter { !["id", "board", "at", "inView"].contains($0.key) }.mapValues(without))
    case .array(let items): .array(items.map(without))
    default: json
    }
}

private func rows(_ json: JSON) -> [JSON] { json["rows"]?.arrayValue ?? [] }

/// A page's fenced blocks, each its tag and its lines, in order.
private func fencedBlocks(in text: String) -> [(tag: String, body: String)] {
    var blocks: [(tag: String, body: String)] = [], open: (tag: String, lines: [String])?
    for line in text.components(separatedBy: "\n") {
        if let block = open {
            if line.hasPrefix("```") {
                blocks.append((block.tag, block.lines.joined(separator: "\n")))
                open = nil
            } else {
                open?.lines.append(line)
            }
        } else if line.hasPrefix("```") {
            open = (String(line.dropFirst(3)), [])
        }
    }
    return blocks
}

/// The words of a shell line that quotes with single quotes alone.
private func shellWords(_ line: String) -> [String] {
    var words: [String] = [], word = "", quoted = false, started = false
    for character in line {
        if character == "'" {
            quoted.toggle()
            started = true
        } else if character == " ", !quoted {
            if started { words.append(word) }
            word = ""
            started = false
        } else {
            word.append(character)
            started = true
        }
    }
    if started { words.append(word) }
    return words
}

@MainActor let calculateShippedTests = Suite("canvas calculate and what it reads, over the design's boards", [
    test("give every customer the average of its orders: written once on the type, each customer's answer in its row and the type's row says who has one") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.customers()
        let drawn = try desk.draw(averageOrder)
        expectEqual(without(drawn["changes"] ?? .null), [["line": 1, "did": "updated", "kind": "sticky-note", "title": "Customer",
                                                           "computed": ["averageOrder": ["shapes": 3, "blank": 1, "first": [["title": "Acme", "answer": 48.5], ["title": "Globex", "answer": 80]]]]]])
        expectEqual(drawn["warnings"], [])
        expectEqual(drawn["pending"], nil)
    },
    test("what do Globex's unpaid orders come to: 130, from #1044 and #1045, and #1043 is paid, left out with the value that did it") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.customers()
        let file = desk.editor.file
        let answer = try desk.ask(["calculate", #""Globex""#, "sum(orders[not paid].total)", "--why"])
        expectEqual(without(answer), ["query": "\"Globex\"", "formula": "sum(orders[not paid].total)", "count": 1, "rows": [[
            "title": "Globex", "answer": 130,
            "read": [["title": "#1044", "total": 70, "paid": false], ["title": "#1045", "total": 60, "paid": false]],
            "leftOut": [["title": "#1043", "paid": true]]]]])
        expectEqual(rows(answer).first?["id"]?.stringValue, try desk.id(of: "Globex"))
        expectEqual(rows(answer).first?["read"]?.arrayValue?.first?["id"]?.stringValue, try desk.id(of: "#1044"))
        expectEqual(desk.editor.file, file, "nothing was drawn")
    },
    test("which customers average over 50: --fields computed gives each row's id, title and computed alone") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.customers()
        _ = try desk.draw(averageOrder)
        let answer = try desk.ask(["query", #":is-a("Customer")[fieldValues.averageOrder>50]"#, "--fields", "computed"])
        expectEqual(without(answer), ["query": #":is-a("Customer")[fieldValues.averageOrder>50]"#, "count": 1, "rows": [["title": "Globex", "computed": ["averageOrder": 80]]]])
        expectEqual(rows(answer).first?.objectValue?.keys.sorted(), ["computed", "id", "title"])
        let all = try desk.ask(["query", ":is-a(\"Customer\")", "--fields", "computed"])
        expectEqual(rows(all).map { $0["title"]?.stringValue }, ["Acme", "Globex", "Initech"])
        expectEqual(rows(all).map { $0["computed"] }, [["averageOrder": 48.5], ["averageOrder": 80], nil], "none for a customer with no orders")
        let refusal = try desk.refused(["query", "customer", "--fields", "computed", "--fields", "zzz"])
        expectEqual(refusal["reason"], "unknown_attribute")
        let mixed = try desk.ask(["query", #""Acme""#, "--fields", "computed", "--fields", "text"])
        expect(rows(mixed).first?["kind"] != nil, "with another attribute, the rest of the row stays")
    },
    test("why is Acme's average order 48.5, and why doesn't Initech have one: the formula and whose it is, what it read, and nothing to read") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.customers()
        _ = try desk.draw(averageOrder)
        let why = try desk.ask(["calculate", #""Acme""#, "averageOrder", "--why"])
        expectEqual(without(why), ["query": "\"Acme\"", "formula": "averageOrder", "count": 1, "rows": [[
            "title": "Acme", "answer": 48.5, "formula": "avg(orders.total)", "from": "Customer",
            "read": [["title": "#1041", "total": 32], ["title": "#1042", "total": 65]]]]])
        let blank = try desk.ask(["calculate", #""Initech""#, "averageOrder", "--why"])
        expectEqual(without(blank), ["query": "\"Initech\"", "formula": "averageOrder", "count": 1, "rows": [[
            "title": "Initech", "answer": .null, "formula": "avg(orders.total)", "from": "Customer", "read": []]]])
        let typed = try desk.ask(["calculate", "\"#1041\"", "total", "--why"])
        expectEqual(rows(typed).first?["typed"], true, "typed on the order, no formula fills it")
        expectEqual(rows(typed).first?["formula"], nil)
    },
    test("why a value typed over a formula is what it is: it is typed, and what the formula under it, whose it is, would come to") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.customers()
        _ = try desk.draw(averageOrder)
        _ = try desk.draw(#"sticky-note "Acme" fieldValues: {"averageOrder": 60}"#)
        let over = try desk.ask(["calculate", #""Acme""#, "averageOrder", "--why"])
        expectEqual(without(over), ["query": "\"Acme\"", "formula": "averageOrder", "count": 1, "rows": [[
            "title": "Acme", "answer": 60, "typed": true, "typedOver": ["formula": "avg(orders.total)", "from": "Customer", "answer": 48.5],
            "read": [["title": "Acme", "averageOrder": 60]]]]])
    },
    test("why a value a shape's own formula fills is what it is: the formula is the shape's, with no type to have it") {
        let desk = try Desk()
        defer { desk.close() }
        _ = try desk.draw(tripNotes)
        let why = try desk.ask(["calculate", #""Total""#, "cost", "--why"])
        expectEqual(without(why), ["query": "\"Total\"", "formula": "cost", "count": 1, "rows": [[
            "title": "Total", "answer": 2260, "formula": "sum(incoming.cost)", "from": "Total",
            "read": [["title": "Flights", "cost": 1480], ["title": "Hotel", "cost": 420], ["title": "Food", "cost": 360]]]]])
    },
    test("why a value has no answer: a loop is said of all in it, and a formula that is wrong says how and whose it is") {
        let desk = try Desk()
        defer { desk.close() }
        _ = try desk.draw(stepType)
        _ = try desk.draw(planNotes)
        _ = try desk.draw(#"edge "Design" -> "Test" is: "After""#)
        let loop = try require(rows(try desk.ask(["calculate", #""Build""#, "ends", "--why"])).first)
        expectEqual(loop["answer"], nil)
        expectEqual(loop["problem"], "Design, Build, Copy and Test wait for each other.")
        expectEqual(loop["from"], "Step")
        let waits = try require(rows(try desk.ask(["calculate", #""Launch""#, "ends", "--why"])).first)
        expectEqual(waits["problem"], "Test is in a loop.", "and what reads one waits for it")
        _ = try desk.draw(#"sticky-note "Step" formulas: {"ends": "max(aftr.ends) + days"}"#)
        let slip = try require(rows(try desk.ask(["calculate", #""Design""#, "ends", "--why"])).first)
        expectEqual(slip["problem"], "Nothing is called “aftr”; “after”?")
        expectEqual(slip["formula"], "max(aftr.ends) + days")
        expectEqual(slip["from"], "Step")
    },
    test("a shape a test let through says what the test read of it; one the answer is worked out from, each value that went in") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.customers()
        let paid = try require(rows(try desk.ask(["calculate", #""Globex""#, "count(orders[paid])", "--why"])).first)
        expectEqual(without(paid), ["title": "Globex", "answer": 1, "read": [["title": "#1043", "paid": true]],
                                    "leftOut": [["title": "#1044", "paid": false], ["title": "#1045", "paid": false]]])
        let doubled = try require(rows(try desk.ask(["calculate", #""Acme""#, "sum(orders[paid].(total * 2))", "--why"])).first)
        expectEqual(without(doubled), ["title": "Acme", "answer": 194, "read": [["title": "#1041", "total": 32, "paid": true], ["title": "#1042", "total": 65, "paid": true]]])
        // What is read of where an order leads is no value of the order's.
        let region = try require(rows(try desk.ask(["calculate", #""Acme""#, "sum({:is-a('Order')}[placedBy.region = me.region].total)", "--why"])).first)
        expectEqual(without(region), ["title": "Acme", "answer": 97, "read": [["title": "#1041", "total": 32], ["title": "#1042", "total": 65]],
                                      "leftOut": [["title": "#1043"], ["title": "#1044"], ["title": "#1045"]]])
    },
    test("a value read off the arrow that led to a shape is under the shape's arrow, once for each arrow") {
        let desk = try Desk()
        defer { desk.close() }
        _ = try desk.draw(#"""
        sticky-note "Invoice" schema: "{\"type\": \"object\", \"properties\": {}}"
        sticky-note "Line" right of "Invoice" relationship: true schema: "{\"type\": \"object\", \"properties\": {\"quantity\": {\"type\": \"number\"}}}"
        sticky-note "Product" right of "Line" schema: "{\"type\": \"object\", \"properties\": {\"price\": {\"type\": \"number\"}}}"
        edge "Invoice" -> "Line" text: "lines"
        edge "Line" -> "Product"
        sticky-note "No. 1" below "Invoice" is: "Invoice"
        sticky-note "Pen" below "Product" is: "Product" fieldValues: {"price": 2}
        sticky-note "Ink" below "Pen" is: "Product" fieldValues: {"price": 5}
        edge "No. 1" -> "Pen" is: "Line" fieldValues: {"quantity": 10}
        edge "No. 1" -> "Ink" is: "Line" fieldValues: {"quantity": 3}
        """#)
        @MainActor func why(_ formula: String) throws -> JSON { without(try require(rows(try desk.ask(["calculate", #""No. 1""#, formula, "--why"])).first)) }
        expectEqual(try why("sum(lines.(quantity * price))"), ["title": "No. 1", "answer": 35, "read": [
            ["title": "Pen", "price": 2, "arrow": ["quantity": 10]], ["title": "Ink", "price": 5, "arrow": ["quantity": 3]]]])
        expectEqual(try why("sum(lines.quantity)"), ["title": "No. 1", "answer": 13, "read": [
            ["title": "Pen", "arrow": ["quantity": 10]], ["title": "Ink", "arrow": ["quantity": 3]]]])
        // Two arrows to one shape: what they say is said of each, and a shape they say nothing of is one.
        let toPen = try require(desk.editor.document.shapes.first { $0[FieldValuesProperty.self]?.values["quantity"] == 10 })
        desk.editor.transact { transaction in
            var other = toPen.copy(as: ShapeID(UUID(uuidString: "00000000-0000-4000-8000-000000000E01")!))
            other[FieldValuesProperty.self] = FieldValues(["quantity": 1])
            transaction.insert(other)
        }
        expectEqual(try why("lines.quantity")["read"], [
            ["title": "Pen", "arrow": ["quantity": 10]], ["title": "Pen", "arrow": ["quantity": 1]], ["title": "Ink", "arrow": ["quantity": 3]]])
        expectEqual(try why("sum(lines.price)")["read"], [["title": "Pen", "price": 2], ["title": "Ink", "price": 5]])
        expectEqual(try why("sum(lines[quantity > 5].price) + count({:is-a('Product')})"), ["title": "No. 1", "answer": 4, "read": [
            ["title": "Pen", "price": 2, "arrow": ["quantity": 10]], ["title": "Ink"]]], "one read by a query beside is no second")
    },
    test("a value read inside a group or a list of them is said with what holds it") {
        let desk = try Desk()
        defer { desk.close() }
        _ = try desk.draw(#"""
        sticky-note "Parcel" schema: "{\"type\": \"object\", \"properties\": {\"to\": {\"type\": \"object\", \"properties\": {\"city\": {\"type\": \"string\"}}}, \"things\": {\"type\": \"array\", \"items\": {\"type\": \"object\", \"properties\": {\"count\": {\"type\": \"number\"}}}}}}"
        sticky-note "P1" right of "Parcel" is: "Parcel" fieldValues: {"to": {"city": "Leeds"}, "things": [{"count": 2}, {"count": 1}]}
        """#)
        let city = try require(rows(try desk.ask(["calculate", #""P1""#, "to.city", "--why"])).first)
        expectEqual(without(city), ["title": "P1", "answer": "Leeds", "read": [["title": "P1", "to": ["city": "Leeds"]]]])
        let things = try require(rows(try desk.ask(["calculate", ":is-a(\"Parcel\")", "sum(things.count)", "--why"])).first)
        expectEqual(without(things), ["title": "P1", "answer": 3, "read": [["title": "P1", "things": [["count": 2], ["count": 1]]]]])
    },
    test("a value whose key is a member every shape has stands beside it, under values") {
        let desk = try Desk()
        defer { desk.close() }
        _ = try desk.draw(#"""
        sticky-note "Part" schema: "{\"type\": \"object\", \"properties\": {\"id\": {\"type\": \"number\"}, \"cost\": {\"type\": \"number\"}}}"
        sticky-note "Wheel" below "Part" is: "Part" fieldValues: {"id": 7, "cost": 12}
        """#)
        let row = try require(rows(try desk.ask(["calculate", #""Wheel""#, "id * 100 + cost", "--why"])).first)
        expectEqual(row["answer"], 712)
        expectEqual(row["read"], [["id": .string(try desk.id(of: "Wheel")), "title": "Wheel", "cost": 12, "values": ["id": 7]]])
    },
    test("what was read is said under the key of the value the formula read: a field called title and not the shape's, a field by what it is called before one kept so") {
        let desk = try Desk()
        defer { desk.close() }
        _ = try desk.draw(#"""
        sticky-note "Book" schema: "{\"type\": \"object\", \"properties\": {\"title\": {\"type\": \"string\"}, \"pages\": {\"type\": \"number\", \"title\": \"weight\"}, \"weight\": {\"type\": \"number\", \"title\": \"pages\"}}}"
        sticky-note "B1" below "Book" is: "Book" fieldValues: {"title": "Emma", "pages": 3, "weight": 5}
        """#)
        @MainActor func why(_ formula: String) throws -> JSON { without(try require(rows(try desk.ask(["calculate", #""B1""#, formula, "--why"])).first)) }
        expectEqual(try why("title & '!'"), ["title": "B1", "answer": "Emma!", "read": [["title": "B1", "values": ["title": "Emma"]]]])
        expectEqual(try why("weight * 2"), ["title": "B1", "answer": 6, "read": [["title": "B1", "pages": 3]]])
    },
    test("a color that was read is said by its name, whoever gave it; one given by hand says so, with what the formula under it comes to") {
        let desk = try Desk()
        defer { desk.close() }
        _ = try desk.draw(#"""
        sticky-note "Thing" schema: "{\"type\": \"object\", \"properties\": {\"hot\": {\"type\": \"boolean\"}}}" formulas: {"$color": "if(hot, 'red')"}
        sticky-note "Stove" below "Thing" is: "Thing" fieldValues: {"hot": true}
        sticky-note "Lamp" below "Stove" is: "Thing" fieldValues: {"hot": true} color: green
        sticky-note "Plain" below "Lamp" color: orange
        sticky-note "Bare" below "Plain"
        """#)
        @MainActor func why(_ title: String, _ formula: String) throws -> JSON { without(try require(rows(try desk.ask(["calculate", "\"\(title)\"", formula, "--why"])).first)) }
        let formula: JSON = "if(hot, 'red')"
        expectEqual(try why("Stove", "color"), ["title": "Stove", "answer": "red", "formula": formula, "from": "Thing", "read": [["title": "Stove", "hot": true]]])
        expectEqual(try why("Lamp", "color"), [
            "title": "Lamp", "answer": "green", "typed": true, "typedOver": ["formula": formula, "from": "Thing", "answer": "red"], "read": [["title": "Lamp", "color": "green"]],
        ])
        expectEqual(try why("Plain", "color"), ["title": "Plain", "answer": "orange", "typed": true, "read": [["title": "Plain", "color": "orange"]]])
        expectEqual(try why("Bare", "color")["answer"], .null)
        let counted = without(try desk.ask(["calculate", "count({sticky-note:not([schema])}[color = 'orange'])", "--why"]))
        expectEqual(counted["answer"], 1)
        expectEqual(counted["read"], [["title": "Plain", "color": "orange"]])
        expectEqual(counted["leftOut"], [["title": "Stove", "color": "red"], ["title": "Lamp", "color": "green"], ["title": "Bare"]])
    },
    test("what's each customer's average order: a name nothing has is refused with the one like it and where, and the right one answers each") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.customers()
        let slip = try desk.refused(["calculate", #":is-a("Customer")"#, "avg(order.total)"])
        expectEqual(slip, ["reason": "bad_formula", "message": "Nothing is called “order”.", "hint": "did you mean orders?", "column": 5, "length": 5, "statement": "avg(order.total)", "status": 1])
        let answer = try desk.ask(["calculate", #":is-a("Customer")"#, "avg(orders.total)"])
        expectEqual(rows(answer).map { $0["title"] }, ["Acme", "Globex", "Initech"])
        expectEqual(rows(answer).map { $0["answer"] ?? "missing" }, [48.5, 80, .null])
        let alone = try desk.refused(["calculate", "avg(orders.total)"])
        expectEqual(alone["message"], "“orders” is read from a shape.")
        expectEqual(alone["hint"], "put a query before the formula, to say which shapes")
        expectEqual(alone["column"], 5)
        expectEqual(alone["length"], 6)
        expectEqual(try desk.ask(["calculate", #"avg({:is-a("Order")}.total)"#])["answer"], 67.4)
        let unread = try desk.refused(["calculate", "sum(orders.total"])
        expectEqual(unread["reason"], "bad_formula")
        expectEqual(unread["statement"], "sum(orders.total")
    },
    test("is there room in Sprint 12 for 5 more points: no, 22 less the 24 its tasks and bug already come to, which it read off itself") {
        let desk = try Desk()
        defer { desk.close() }
        _ = try desk.draw(sprintTypes)
        for script in sprintNotes { _ = try desk.draw(script) }
        let answer = try desk.ask(["calculate", #""Sprint 12""#, "capacity - points", "--why"])
        expectEqual(without(answer), ["query": "\"Sprint 12\"", "formula": "capacity - points", "count": 1, "rows": [[
            "title": "Sprint 12", "answer": -2, "read": [["title": "Sprint 12", "capacity": 22, "points": 24]]]]])
        let points = try desk.ask(["calculate", #""Sprint 12""#, "points", "--why"])
        expectEqual(rows(points).first?["formula"], "sum(inside.points)")
        expectEqual(rows(points).first?["from"], "Sprint")
        expectEqual(rows(points).first?["read"]?.arrayValue?.map { $0["title"] }, ["Fix login", "CSV export", "Search", "Invites", "Crash on save"])
        expectEqual(rows(points).first?["read"]?.arrayValue?.compactMap { $0["points"]?.numberValue }, [5, 3, 8, 2, 6], "a bug's own points are what its formula gave")
    },
    test("put the launch plan up, with the day each step ends: the formula is on the type, and a step's answer says which steps it waited for") {
        let desk = try Desk()
        defer { desk.close() }
        _ = try desk.draw(stepType)
        let drawn = try desk.draw(planNotes)
        let answer = try desk.ask(["calculate", #":is-a("Step")"#, "ends", "--why"])
        let steps = rows(answer)
        expectEqual(steps.map { $0["title"] }, ["Design", "Build", "Copy", "Test", "Launch"])
        expectEqual(steps.map { $0["answer"] }, [3, 8, 5, 10, 11])
        expectEqual(Set(steps.map { $0["formula"] }), ["max(after.ends, 0) + days"])
        expectEqual(Set(steps.map { $0["from"] }), ["Step"])
        expectEqual(without(steps[3]["read"] ?? .null), [["title": "Build", "ends": 8], ["title": "Copy", "ends": 5], ["title": "Test", "days": 2]])
        expectEqual(without(steps[0]["read"] ?? .null), [["title": "Design", "days": 3]])
        let computed = drawn["changes"]?.arrayValue?.first { $0["title"] == "Launch" }?["computed"]
        expectEqual(computed, ["ends": 11])
    },
    test("total the trip and split it four ways, then what would it come to each if there were five: the board is left at four") {
        let desk = try Desk()
        defer { desk.close() }
        let drawn = try desk.draw(tripNotes)
        expectEqual(drawn["warnings"]?.arrayValue?.compactMap { $0["message"]?.stringValue }.filter { $0.contains("formula") || $0.contains("called") }, [])
        let total = drawn["changes"]?.arrayValue?.first { $0["title"] == "Total" }?["computed"]
        let each = drawn["changes"]?.arrayValue?.first { $0["title"] == "Each of us" }?["computed"]
        expectEqual(total, ["cost": 2260])
        expectEqual(each, ["cost": 565])
        let file = desk.editor.file
        let now = try desk.ask(["query", #""Each of us""#])
        expectEqual(rows(now).first?["computed"], ["cost": 565])
        expectEqual(rows(try desk.ask(["calculate", #""Each of us""#, "incoming.cost / 5"])).first?["answer"], 452)
        expectEqual(desk.editor.file, file)
    },
    test("canvas help calculate says what it takes and lists the functions this app has, as the registry has them") {
        let desk = try Desk()
        defer { desk.close() }
        let help = try desk.help("calculate")
        expect(help.contains("Usage: canvas calculate [<query>|-] <formula>|- [--limit <number>] [--why] [--board <board>]"), help)
        let words = help.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for function in FormulaFunctionTable.standard.functions { expect(words.contains(": \(function.gives)."), "\(function.name) in the help") }
        expect(words.contains("reference/formulas.md") && words.contains("--why says what each answer was read from"), "and what it does")
    },
    test("a draw and a query go on without answers that haven't come, and say pending: true; with every answer in, they leave it out") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.customers()
        let drawn = try desk.draw(averageOrder)
        expectEqual(drawn["pending"], nil)
        expectEqual(try desk.ask(["query", ":is-a(\"Customer\")", "--fields", "computed"])["pending"], nil)
        let topology = try require(desk.editor.topology)
        let busy = topology.keepsSettling(feedsChecks: true) { true }
        defer { busy.cancel() }
        let again = try desk.draw(#"sticky-note "Customer" formulas: {"lastOrder": "max(orders.placed)"}"#)
        expectEqual(again["pending"], true)
        expect(again["warnings"]?.arrayValue?.contains { $0["message"]?.stringValue?.hasPrefix("Answers are still arriving") == true } == true, "and the warning that said it before")
        let asked = try desk.ask(["calculate", #""Acme""#, "averageOrder"])
        expectEqual(asked["pending"], true)
        expectEqual(rows(asked).first?["answer"], 48.5, "the answers it has")
    },
    test("the page on formulas prints what it says: each canvas calculate and canvas query it shows is run over the board its own blocks draw, and prints its JSON, ids and places left out") {
        let desk = try Desk()
        defer { desk.close() }
        let path = "\(skillFolder)/reference/formulas.md"
        for example in try skillExamples(in: path) where example.command == .draw && !example.fails { _ = try desk.draw(example.script) }
        let blocks = fencedBlocks(in: try String(contentsOfFile: path, encoding: .utf8))
        var compared = 0
        for (index, block) in blocks.enumerated() where block.tag == "bash" && index + 1 < blocks.count && blocks[index + 1].tag == "json" {
            let words = shellWords(block.body.components(separatedBy: "\n")[0])
            guard words.count > 2, words[0] == "canvas", ["calculate", "query"].contains(words[1]) else { continue }
            var arguments = Array(words.dropFirst())
            if let at = arguments.firstIndex(of: "--board") { arguments.removeSubrange(at...at + 1) }
            let printed = try desk.ask(arguments)
            expectEqual(without(printed), without(try JSON(text: blocks[index + 1].body)), block.body)
            compared += 1
        }
        expect(compared >= 3, "the page's commands: \(compared)")
    },
])
