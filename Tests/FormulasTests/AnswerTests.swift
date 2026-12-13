@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import TestKit
import Topology

// The answers the service keeps as a file changes (`editor.formulas`).

@MainActor let answerTests = Suite("Kept answers", [
    test("a type's formulas are worked out on every shape of it, over the shapes their arrows lead to") {
        let h = try shop()
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        expectEqual(h.shows(id(11), "averageOrder"), "90")
        expectEqual(h.shows(id(10), "unpaid"), "1")
        expectEqual(h.shows(id(11), "big"), "yes")
        expectEqual(h.shows(id(20), "share"), "33.33")
        expectEqual(h.shows(id(11), TintFormulas.kept), "red")
        expectEqual(h.shows(id(1), "averageOrder"), "nothing", "a type has no answers: it has the formula")
        expectRight(h)
    },
    test("a value typed moves the answers that read it, and nothing else is worked out") {
        let h = try shop(), mirror = Mirror(h)
        h.settleFormulas()
        mirror.forget()
        let before = h.formulas.work
        h.type(96, in: "total", of: id(21))
        expectEqual(h.shows(id(10), "averageOrder"), "64", "at once: it is a small file")
        h.settleFormulas()
        expectEqual(h.formulas.work.lists, before.lists, "no list is asked again")
        // The average, whether it is big and the color on Acme, what its orders come to, and the share of each; not how many are unpaid.
        expectEqual(h.formulas.work.formulas - before.formulas, 6)
        expectEqual(mirror.told.map(\.slots), [[id(10): ["averageOrder", "big", TintFormulas.kept], id(20): ["share"], id(21): ["share"]]])
        expectEqual(mirror.missed(h), [])
        expectRight(h)
    },
    test("an arrow drawn asks again what its two ends lead to, and nobody else, however many arrows its type has") {
        let h = try bigShop(customers: 60, orders: 600)
        h.settleFormulas()
        let before = h.formulas.work
        h.link(id(900), from: id(10_001), to: id(1_002), of: [id(3)])
        h.settleFormulas()
        // The customer's orders, and whom the order was placed by.
        expectEqual(h.formulas.work.lists - before.lists, 2)
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.formulas.work.lists - before.lists, 4)
        expectRight(h)
    },
    test("a change that leaves an answer as it was stops there") {
        let h = try shop()
        h.settleFormulas()
        let before = h.formulas.work
        // Two orders less alike, their average the same.
        h.editor.undoHistory.group("Both") {
            h.type(30, in: "total", of: id(20))
            h.type(66, in: "total", of: id(21))
        }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        let after = h.formulas.work
        h.rename(id(21), "Second")
        h.editor.transact { $0.moveBox(id(21), to: CGPoint(x: 900, y: 40)) }
        h.settleFormulas()
        expectEqual(h.formulas.work.formulas, after.formulas, "what an order is called and where it is, no formula reads")
        expect(after.formulas > before.formulas)
        expectRight(h)
    },

    // MARK: What stands over what

    test("what is typed stands over an answer, which is kept beside it") {
        let h = try shop()
        h.settleFormulas()
        h.type(60, in: "averageOrder", of: id(10))
        expectEqual(h.shows(id(10), "averageOrder"), "nothing", "what is typed shows, from the commit on")
        expectEqual(h.formulas.sources(of: id(10))["averageOrder"], nil)
        h.settleFormulas()
        expectEqual(h.formulas.covered(of: id(10), "averageOrder").map(\.value), [.number(48)])
        expectEqual(h.shows(id(10), "big"), "yes", "and is what others read")
        h.type(2, in: "total", of: id(20))
        h.settleFormulas()
        expectEqual(h.formulas.covered(of: id(10), "averageOrder").map(\.value), [.number(33)], "it goes on being worked out")
        h.type("", in: "averageOrder", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "33", "nothing typed is nothing over it")
        expectEqual(h.shows(id(10), "big"), "no")
        expectRight(h)
    },
    test("the shapes that say something of their own over a type's formula are known: typed, or by a formula of theirs") {
        let h = try shop()
        h.settleFormulas()
        expectEqual(h.formulas.shapes(over: id(1), "averageOrder"), [])
        h.type(50, in: "averageOrder", of: id(10))
        h.give("sum(orders.total)", in: "averageOrder", of: id(11))
        h.settleFormulas()
        expectEqual(h.formulas.shapes(over: id(1), "averageOrder"), [id(10), id(11)])
        expectEqual(h.formulas.shapes([id(10), id(20)], over: id(1), "averageOrder"), [id(10)], "asked of some shapes alone")
        expectEqual(h.formulas.shapes(over: id(1), "unpaid"), [])
        expectEqual(h.formulas.shapes(filledBy: id(1), "averageOrder").intersection([id(10), id(11)]), [])
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.formulas.shapes(over: id(1), "averageOrder"), [id(10)])
    },
    test("a shape's own formula stands before its type's, and what is typed before both") {
        let h = try shop()
        h.settleFormulas()
        h.give("max(orders.total)", in: "averageOrder", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "64")
        expectEqual(h.formulas.sources(of: id(10))["averageOrder"], .own)
        expectEqual(h.formulas.covered(of: id(10), "averageOrder").map(\.source), [.giver(id(1))])
        h.type(1, in: "averageOrder", of: id(10))
        h.settleFormulas()
        expectEqual(h.formulas.covered(of: id(10), "averageOrder").map(\.value), [.number(64), .number(48)])
        h.editor.undo()
        expectEqual(h.shows(id(10), "averageOrder"), "64", "undone, the answer is back at once")
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        expectEqual(h.formulas.sources(of: id(10))["averageOrder"], .giver(id(1)))
        expectRight(h)
    },
    test("a shape with no type has values and formulas of its own, and others read them by name") {
        let h = try shop()
        h.editor.transact { $0.insert(record(id(40), Chore(unit), "Insurance", [:])) }
        h.type(180, in: "cost", of: id(40))
        h.give("cost * 2", in: "both years", of: id(40))
        h.give("{\"Insurance\"}.both years", names: ["Insurance": id(40)], in: "fee", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(40), "both years"), "360")
        expectEqual(h.shows(id(10), "fee"), "360")
        h.rename(id(40), "Cover")
        h.settleFormulas()
        expectEqual(h.shows(id(10), "fee"), "360", "a title in braces is the shape it meant, whatever it is called now")
        expectRight(h)
    },
    test("a title in braces whose shape has gone means whatever is called so, until that shape is back") {
        let h = try shop()
        for (n, cost) in [(40, 5), (41, 7)] {
            h.editor.transact { $0.insert(record(id(n), Chore(unit), "Cover", ["cost": .number(Double(cost))])) }
        }
        h.give("{\"Cover\"}.cost", names: ["Cover": id(40)], in: "fee", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "fee"), "5")
        h.editor.transact { $0.delete(inFile: [id(40)]) }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "fee"), "7")
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(10), "fee"), "5")
        expectRight(h)
    },
    test("a title in braces nothing is called by yet is a slip until something is") {
        let h = try shop()
        h.give("{\"Cover\"}.cost", in: "fee", of: id(10))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "fee")?.problem?.kind, .slip)
        h.editor.transact { $0.insert(record(id(40), Chore(unit), "Cover", ["cost": 5])) }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "fee"), "5")
        h.rename(id(40), "Insurance")
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "fee")?.problem?.kind, .slip)
        expectRight(h)
    },
    test("a color that comes to nothing gives way to what the type gives; any other value is then blank") {
        let h = try shop()
        h.settleFormulas()
        expectEqual(h.shows(id(10), TintFormulas.kept), "nothing", "not big, so the type's blue")
        expectEqual(h.formulas.sources(of: id(10))[TintFormulas.kept], nil)
        h.give("color", in: "seen", of: id(10))
        h.editor.transact { $0.delete(inFile: [id(32)]) }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "seen"), "blue")
        expectEqual(h.shows(id(11), "averageOrder"), "–", "the average of no orders is nothing")
        expectEqual(h.formulas.sources(of: id(11))["averageOrder"], .giver(id(1)))
        h.editor.transact { $0.update(inFile: id(1)) { $0[Recipes.self]?.tint = "green" } }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "seen"), "green", "what the type gives is read as it is now")
        h.give("if(yes, 'red')", in: TintFormulas.kept, of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "seen"), "red")
        @MainActor func says(_ slot: String) throws -> [FormulaValue?] {
            let record = try require(h.editor.shape(inFile: id(10)))
            return [h.formulas.held(in: slot, on: record), h.formulas.value(in: slot, on: record)]
        }
        expectEqual(try says(TintFormulas.kept), [nil, .text("red")])
        h.editor.transact { $0.update(inFile: id(10)) { $0[Tint.self] = "blue" } }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "seen"), "blue", "and one picked stands over every formula")
        expectEqual(try says(TintFormulas.kept), [.text("blue"), .text("blue")], "what the shape says itself is a property's as a value's")
        expectEqual(try says("seen"), [nil, .text("blue")])
        expectEqual(try says("nothing"), [nil, nil])
        expectRight(h)
    },

    test("an answer that is nothing for want of anything in a row says which, as the row is called now") {
        let h = try shop(), mirror = Mirror(h)
        h.recast(id(1), "averageOrder", "avg(orders.total)", names: ["orders": id(5)])
        h.change(id(2)) { $0.fields.append(field("region", formula: "placedBy.region")) }
        h.give("first(inside.total)", in: "held", of: id(11))
        h.give("last(me.orders.total)", in: "own", of: id(11))
        h.give("count(orders[count(placedBy.orders) > 3])", in: "many", of: id(11))
        h.editor.transact { $0.delete(inFile: [id(32)]) }
        h.settleFormulas()
        @MainActor func nothing(_ shape: ShapeID, _ slot: String) -> String? { h.formulas.answer(of: shape, slot).flatMap { $0.value == .blank ? $0.nothing : nil } }
        expectEqual(nothing(id(11), "averageOrder"), "no orders")
        expectEqual(nothing(id(11), "own"), "no orders")
        expectEqual(nothing(id(11), "held"), "–", "no row of the shape's is empty")
        expectEqual(nothing(id(11), "many"), nil, "a count of none is 0")
        expectEqual(nothing(id(10), "averageOrder"), nil)
        expectEqual(h.formulas.answer(of: id(22), "region")?.emptyRow, "placed by")
        expectEqual(nothing(id(22), "region"), "–", "“no placed by” is nobody's words")
        expectEqual(try h.working(of: id(11), "averageOrder")?.emptyRow, "orders")
        mirror.forget()
        h.rename(id(2), "Purchase")
        h.settleFormulas()
        expectEqual(nothing(id(11), "averageOrder"), "no purchases")
        expect(mirror.slots[id(11)]?.contains("averageOrder") ?? false, "and who shows it is told")
        expectRight(h)
    },

    // MARK: Trouble

    test("a slip in a type's formula is said once, at the type, and what reads its answers waits for the type") {
        let h = try shop(), mirror = Mirror(h)
        h.settleFormulas()
        mirror.forget()
        h.recast(id(1), "averageOrder", "avg(ordrs.total)")
        h.settleFormulas()
        let slip = "Nothing is called “ordrs”; “orders”?"
        expectEqual(h.formulas.problem(ofGiver: id(1), "averageOrder")?.line, slip)
        expectEqual(h.shows(id(10), "averageOrder"), "! waits for Customer | Customer: \(slip)")
        expectEqual(h.shows(id(10), "big"), "! waits for Customer | Customer: \(slip)", "what reads it says the trouble at the root")
        expectEqual(h.formulas.answer(of: id(10), "big")?.problem?.kind, .waits)
        expectEqual(mirror.slots[id(1)], ["averageOrder"], "the type is told of too")
        mirror.forget()
        h.rename(id(1), "Client")
        h.settleFormulas()
        expectEqual(h.shows(id(10), "big"), "! waits for Client | Client: \(slip)")
        expectEqual(mirror.missed(h), [])
        h.recast(id(1), "averageOrder", "avg(orders.total)")
        h.settleFormulas()
        expectEqual(h.formulas.problem(ofGiver: id(1), "averageOrder")?.line, nil)
        expectEqual(h.shows(id(10), "big"), "no")
        expectRight(h)
    },
    test("a type's formula is checked before any shape is of the type") {
        let h = try shop()
        h.editor.transact { $0.insert(type(id(7), "Visit", [field("days", .number, formula: "nights - 1"), field("late", .yesNo, formula: "sum(days")])) }
        h.settleFormulas()
        expectEqual(h.formulas.problem(ofGiver: id(7), "days")?.line, "Nothing is called “nights”.")
        expectEqual(h.formulas.problem(ofGiver: id(7), "late")?.kind, .unfinished)
        // A name some shape has of its own is no slip: that shape may be of the type one day.
        h.type(3, in: "nights", of: id(10))
        h.settleFormulas()
        expectEqual(h.formulas.problem(ofGiver: id(7), "days")?.line, nil)
    },
    test("a type checks its shapes by formulas no row shows, kept as the answers are") {
        let h = try shop()
        h.settleFormulas()
        @MainActor func comes(_ shape: ShapeID, to name: String, by giver: ShapeID = id(1)) -> FormulaValue? {
            h.formulas.answer(of: shape, "$check:" + name, from: .giver(giver))?.value
        }
        @MainActor func check(_ checks: [String: String], on type: ShapeID) {
            h.editor.transact { $0.update(inFile: type) { $0[Recipes.self]?.checks = checks } }
            h.settleFormulas()
        }
        let names = try require(h.formulas.names(for: FormulaNamesKey([id(1)])))
        check(["modest": "averageOrder < 60"], on: id(1))
        expectEqual(comes(id(10), to: "modest"), .yes(true))
        expectEqual(comes(id(11), to: "modest"), .yes(false))
        expectEqual(h.formulas.table.values(of: id(11)).keys.sorted(), ["$check:modest", TintFormulas.kept, "averageOrder", "big", "unpaid"])
        let checked = try require(h.formulas.names(for: FormulaNamesKey([id(1)])))
        expect(checked.values == names.values && checked != names, "it gives no name")
        // It follows the board, and says nothing for want of anything to say it of.
        h.type(200, in: "total", of: id(21))
        h.settleFormulas()
        expectEqual(comes(id(10), to: "modest"), .yes(false))
        for order in [id(20), id(21)] { h.editor.transact { $0.delete([order]) } }
        h.settleFormulas()
        expectEqual(comes(id(10), to: "modest"), .blank)
        expectRight(h)

        // What isn't yes or no is the type's slip, found on its shapes; so is one that names nothing.
        check(["modest": "averageOrder"], on: id(1))
        expectEqual(h.formulas.problem(ofGiver: id(1), "$check:modest")?.line, "A check is yes or no.")
        expectEqual(h.formulas.slip(ofGiver: id(1), "$check:modest")?.line, "A check is yes or no.")
        expectEqual(h.formulas.answer(of: id(11), "$check:modest")?.problem?.kind, .waits)
        check(["modest": "averageOrdr < 60"], on: id(1))
        expectEqual(h.formulas.problem(ofGiver: id(1), "$check:modest")?.line, "Nothing is called “averageOrdr”; “average order”?")
        check([:], on: id(1))
        expectEqual(h.formulas.problem(ofGiver: id(1), "$check:modest"), nil)
        expectEqual(h.formulas.answer(of: id(11), "$check:modest"), nil)
        expectRight(h)
    },
    test("two types' checks called the same are two, and a type with nothing but a check has it worked out") {
        let h = try shop()
        h.editor.transact {
            $0.insert(type(id(7), "Visit", [field("nights", .number)]))
            $0.insert(type(id(8), "Stay", [field("nights", .number)]))
            $0.insert(record(id(70), Chore(unit), "Rome", of: [id(7), id(8)], ["nights": 3]))
        }
        h.settleFormulas()
        expectEqual(h.formulas.sources(of: id(70)), [:])
        h.editor.transact {
            $0.update(inFile: id(7)) { $0[Recipes.self]?.checks = ["short": "nights < 2"] }
            $0.update(inFile: id(8)) { $0[Recipes.self]?.checks = ["short": "nights < 5"] }
        }
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(70), "$check:short", from: .giver(id(7)))?.value, .yes(false))
        expectEqual(h.formulas.answer(of: id(70), "$check:short", from: .giver(id(8)))?.value, .yes(true))
        expectEqual(h.formulas.formula(of: id(70), "$check:short", from: .giver(id(8)))?.text, "nights < 5")
        let picture = try still(h), formulas = try require(picture.formulas)
        expectEqual(formulas.answer(of: id(70), "$check:short", from: .giver(id(7)))?.value, .yes(false), "also where nothing lands later")
        expectRight(h)
    },
    test("words where a number goes are said on the shape that reads them, and what reads that one waits for it") {
        let h = try shop()
        h.editor.transact { $0.insert(record(id(40), Chore(unit), "Flights", [:])) }
        h.type("soon", in: "cost", of: id(40))
        h.give("{\"Flights\"}.cost + 1", names: ["Flights": id(40)], in: "cost", of: id(10))
        h.give("{\"Acme\"}.cost * 2", names: ["Acme": id(10)], in: "cost", of: id(11))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "cost"), "! Flights: “soon” | Flights’s cost is “soon”, not a number.")
        expectEqual(h.formulas.answer(of: id(11), "cost")?.problem?.kind, .waits)
        expectEqual(h.formulas.answer(of: id(11), "cost")?.problem?.shapes, [id(10)])
        expectRight(h)
    },
    test("an answer has to fit where it goes") {
        let h = try shop()
        h.give("'North'", in: "region", of: id(11))
        h.give("orders.total", in: "fee", of: id(10))
        h.give("'mauve'", in: TintFormulas.kept, of: id(10))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(11), "region")?.problem?.kind, .unfit)
        expect(h.formulas.answer(of: id(10), "fee")?.problem?.message.hasPrefix("2 values where one fits") == true)
        expectEqual(h.shows(id(10), TintFormulas.kept), "! no color | No color is called “mauve”.")
        expectRight(h)
    },

    // MARK: Loops

    test("an arrow that closes a loop is told on every shape in it, and what reads one waits for it") {
        let h = try plan(), mirror = Mirror(h)
        h.settleFormulas()
        expectEqual([10, 11, 12, 13].map { h.shows(id($0), "ends") }, ["3", "8", "10", "11"])
        mirror.forget()
        h.link(id(23), from: id(12), to: id(10))
        h.settleFormulas()
        let loop = "! loops | Design, Build and Test wait for each other."
        expectEqual([10, 11, 12, 13].map { h.shows(id($0), "ends") }, [loop, loop, loop, "! waits for Test | Test is in a loop."])
        expectEqual(h.formulas.answer(of: id(10), "ends")?.problem?.shapes, [id(10), id(11), id(12)])
        expectEqual(mirror.missed(h), [])
        h.editor.undo()
        h.settleFormulas()
        expectEqual([10, 11, 12, 13].map { h.shows(id($0), "ends") }, ["3", "8", "10", "11"])
        expectEqual(mirror.missed(h), [])
        expectRight(h)
    },
    test("a value that reads itself is a loop of one") {
        let h = try shop()
        h.give("sum(orders.total) + me.owed", in: "owed", of: id(10))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "owed")?.problem?.kind, .loop)
        expectEqual(h.formulas.answer(of: id(10), "owed")?.problem?.shapes, [id(10)])
        h.give("sum(orders.total)", in: "owed", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "owed"), "96")
    },
    test("a loop is the same whichever of its shapes is asked first, and typing a value in it opens it") {
        let h = try plan()
        h.link(id(23), from: id(13), to: id(10))
        h.settleFormulas()
        for first in 10 ... 13 {
            let picture = try still(h)
            _ = picture.formulas?.answer(of: id(first), "ends")
            expectEqual((10 ... 13).map { picture.shows(id($0), "ends") }, (10 ... 13).map { h.shows(id($0), "ends") }, "asking #\(first) first")
        }
        h.type(4, in: "ends", of: id(11))
        h.settleFormulas()
        expectEqual([12, 13, 10].map { h.shows(id($0), "ends") }, ["6", "7", "10"])
        expectRight(h)
    },

    test("a loop of many names the first of them") {
        let h = try shop()
        let ring = (0 ..< 7).map { id(50 + $0) }
        h.editor.transact { transaction in for (n, id) in ring.enumerated() { transaction.insert(record(id, Chore(unit), "R\(n)")) } }
        for (n, shape) in ring.enumerated() { h.give("{#\(ring[(n + 1) % 7].rawValue.uuidString)}.next", in: "next", of: shape) }
        h.settleFormulas()
        expectEqual(h.shows(id(53), "next"), "! loops | R0, R1, R2, R3 and 3 more wait for each other.")
    },
    test("a loop that comes apart lets go of what only reads it, though the shapes in it are the same") {
        let h = try plan()
        // The two go round by x alone, and by x and y together.
        h.give("{\"Build\"}.x + {\"Build\"}.y", names: ["Build": id(11)], in: "x", of: id(10))
        h.give("{\"Design\"}.x", names: ["Design": id(10)], in: "x", of: id(11))
        h.give("{\"Design\"}.y", names: ["Design": id(10)], in: "y", of: id(11))
        h.give("x", in: "y", of: id(10))
        h.settleFormulas()
        let loop = "! loops | Design and Build wait for each other."
        expectEqual([(10, "x"), (11, "x"), (10, "y"), (11, "y")].map { h.shows(id($0.0), $0.1) }, [loop, loop, loop, loop])
        h.give("{\"Build\"}.x", names: ["Build": id(11)], in: "x", of: id(10))
        h.settleFormulas()
        let waits = "! waits for Design | Design is in a loop."
        expectEqual([(10, "x"), (11, "x"), (10, "y"), (11, "y")].map { h.shows(id($0.0), $0.1) }, [loop, loop, waits, waits])
        expectRight(h)
    },

    // MARK: Names

    test("a relationship renamed changes nothing a formula that keeps its names comes to") {
        let h = try shop()
        h.recast(id(2), "share", "total / sum(placed by.orders.total) * 100", names: ["placed by": id(4)])
        h.settleFormulas()
        h.rename(id(4), "bought by")
        h.settleFormulas()
        expectEqual(h.shows(id(20), "share"), "33.33")
        h.recast(id(2), "share", "total / sum(placed by.orders.total) * 100")
        h.settleFormulas()
        expectEqual(h.formulas.problem(ofGiver: id(2), "share")?.message, "Nothing is called “placed by”.", "where one that keeps none says what is missing")
        expectRight(h)
    },
    test("a shape's names are asked for once, and again only when they may have changed") {
        let h = try shop()
        h.settleFormulas()
        let made = h.formulas.namesMade
        h.type(12, in: "total", of: id(21))
        h.link(id(33), from: id(22), to: id(10), of: [id(3)])
        h.editor.transact { $0.insert(record(id(23), Chore(unit), "Four", of: [id(2)], ["total": 8])) }
        h.settleFormulas()
        expectEqual(h.formulas.namesMade, made)
        h.rename(id(4), "bought by")
        h.settleFormulas()
        expect(h.formulas.namesMade > made)
        expectRight(h)
    },
    test("a type given its first formula has it worked out on every shape of it, and taken away, on none") {
        let h = try shop(), mirror = Mirror(h)
        h.settleFormulas()
        h.recast(id(3), "rush", "from.total > 50")
        h.settleFormulas()
        expectEqual([30, 31, 32].map { h.shows(id($0), "rush") }, ["no", "yes", "yes"])
        expectEqual(mirror.missed(h), [])
        h.recast(id(3), "rush", nil)
        h.settleFormulas()
        expectEqual([30, 31, 32].map { h.shows(id($0), "rush") }, ["nothing", "nothing", "nothing"])
        expectEqual(mirror.missed(h), [])
        expectRight(h)
    },
    test("something a query's word goes by beside shapes moves the answers through it") {
        let h = try shop()
        h.give("count({:kin})", in: "kin", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "kin"), "0")
        h.rename(id(2), "A purchase")
        h.settleFormulas()
        expectEqual(h.shows(id(10), "kin"), "3", "every order is of a type that starts with an A now, and says nothing new itself")
        expectRight(h)
    },
    test("a new day moves what says today, and nothing else") {
        let clock = Clock(), h = try shop(today: { clock.day })
        h.give("today + 1", in: "tomorrow", of: id(10))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "tomorrow")?.value, .day(decemberDay.later(1)))
        let before = h.formulas.work
        h.formulas.dayMayHaveChanged()
        h.settleFormulas()
        expectEqual(h.formulas.work.formulas, before.formulas, "the same day, as after a nap")
        clock.day = decemberDay.later(1)
        h.formulas.dayMayHaveChanged()
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "tomorrow")?.value, .day(decemberDay.later(2)))
        expectEqual(h.formulas.work.formulas, before.formulas + 1)
    },

    // MARK: Shapes that come and go

    test("a shape deleted has no answers from the commit on, and brought back has them again") {
        let h = try shop(), mirror = Mirror(h)
        h.settleFormulas()
        h.editor.transact { $0.delete(inFile: [id(10)]) }
        expectEqual(h.formulas.answers(of: id(10)), [:])
        h.settleFormulas()
        expectEqual(mirror.missed(h), [])
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        expectEqual(mirror.missed(h), [])
        // And where both come before anything has landed.
        h.editor.transact { $0.delete(inFile: [id(11)]) }
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(11), "averageOrder"), "90")
        expectEqual(mirror.missed(h), [])
        expectRight(h)
    },
    test("another file put in place is worked out from nothing") {
        let h = try shop(), mirror = Mirror(h)
        h.settleFormulas()
        let other = h.editor.file
        h.type(100, in: "total", of: id(20))
        h.give("1 + 1", in: "two", of: id(22))
        h.settleFormulas()
        h.editor.replaceFile(with: other)
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        expectEqual(h.shows(id(22), "two"), "nothing")
        expectEqual(mirror.missed(h), [])
        expectRight(h)
    },
    test("a loop in another file put in place names its shapes in that file's order") {
        let h = try plan()
        h.link(id(23), from: id(12), to: id(10))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "ends")?.problem?.shapes, [id(10), id(11), id(12)])
        // The same shapes and arrows, the last of the loop's put first.
        var shapes = Array(h.editor.file.root.shapes)
        shapes.insert(shapes.remove(at: try require(shapes.firstIndex { $0.id == id(12) })), at: 0)
        h.editor.replaceFile(with: CanvasFile(root: CanvasDocument(shapes: shapes)))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "ends")?.problem?.shapes, [id(12), id(10), id(11)])
        expectEqual(h.shows(id(10), "ends"), "! loops | Test, Design and Build wait for each other.")
        expectRight(h)
    },
    test("what was typed just before another file was put in place is typed no longer") {
        let h = try shop(), other = h.editor.file
        h.settleFormulas()
        h.type(7, in: "averageOrder", of: id(10))
        h.editor.replaceFile(with: other)
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        expectRight(h)
    },
    test("what is in a place is on a board of its own as well") {
        let h = try shop()
        let pocket = id(50), corral = id(51), inner = BoardID(owner: pocket)
        h.editor.transact { transaction in
            transaction.insert(record(pocket, Pocket(unit), "Week", own: ["points": "sum(inside.points)", "most": "max({:scope chore}.points)"]))
            transaction.insert(record(corral, Corral(CGRect(x: 0, y: 400, width: 600, height: 300)), "Sprint", own: ["points": "sum(inside.points)"]))
        }
        h.editor.transact(on: inner) { transaction in
            for n in 60 ... 62 { transaction.insert(record(id(n), Chore(unit), "Task \(n)", ["points": .number(Double(n - 59))])) }
        }
        h.editor.transact { transaction in
            transaction.insert(record(id(63), Chore(unit), "Near", ["points": 5]))
            transaction.setContainer(id(63), to: corral)
        }
        h.settleFormulas()
        expectEqual(h.shows(pocket, "points"), "6")
        expectEqual(h.shows(corral, "points"), "5")
        h.editor.transact { _ = $0.move([id(63)], from: .root, to: inner) }
        h.settleFormulas()
        expectEqual(h.shows(pocket, "points"), "11")
        expectEqual(h.shows(pocket, "most"), "5")
        expectEqual(h.shows(corral, "points"), "0")
        expectRight(h)
    },
])

@MainActor let awayTests = Suite("Kept answers, off the main actor and at once", [
    test("a file too large for the main actor is worked out off it, and a change that comes meanwhile is in what lands") {
        let h = try bigShop(customers: 60, orders: 600), mirror = Mirror(h)
        h.wait(0)
        expect(h.formulas.isBusy, "more than a millisecond's")
        h.type(1_000, in: "total", of: id(10_000))
        h.editor.transact { $0.delete(inFile: [id(10_061)]) }
        h.settleFormulas()
        expect(!h.formulas.isBusy)
        expectEqual(mirror.missed(h), [])
        expectEqual(mirror.told.last?.isSettled, true)
        expectEqual(h.editor.topology?.isSettling, false)
        expectRight(h)
    },
    test("where nothing lands later an answer is worked out as it is asked for, with what it needs and nothing else") {
        let h = try shop(), picture = try still(h), formulas = try require(picture.formulas)
        h.settleFormulas()
        expectEqual(formulas.work.formulas, 0, "nothing until it is asked")
        expectEqual(picture.shows(id(10), "averageOrder"), "48")
        // Acme's four formulas, and none of Bolt's or the orders'.
        expectEqual(formulas.work.formulas, 4)
        expectEqual(picture.shows(id(10), "big"), "no")
        expectEqual(formulas.work.formulas, 4, "and kept")
        for record in Goods.records(in: h.editor) { expectEqual(formulas.answers(of: record.id), h.formulas.answers(of: record.id)) }
        expectEqual(formulas.problem(ofGiver: id(1), "averageOrder"), nil)
    },
    test("there, a change names the answers it may have moved, of those that were asked for") {
        let h = try shop(), picture = try still(h), formulas = try require(picture.formulas)
        var told: [[ShapeID: Set<String>]] = []
        formulas.onChange { told.append($0.slots) }
        expectEqual(picture.shows(id(10), "averageOrder"), "48")
        @MainActor func type(_ value: JSONValue, of order: ShapeID) { picture.transact { $0.update(inFile: order) { $0[Typed.self]?.values["total"] = value } } }
        type(96, of: id(21))
        expectEqual(told.count, 1)
        expectEqual(told.first?.keys.map { $0 }, [id(10)], "not the orders', which nobody asked")
        expectEqual(picture.shows(id(10), "averageOrder"), "64")
        type(1, of: id(22))
        expectEqual(told.count, 1, "nor Bolt's")
        h.type(96, in: "total", of: id(21))
        h.type(1, in: "total", of: id(22))
        h.settleFormulas()
        for record in Goods.records(in: h.editor) { expectEqual(formulas.answers(of: record.id), h.formulas.answers(of: record.id)) }
    },
    test("an editor let go of while a run is away takes it along, and whoever waits for a working is told nothing") {
        var h: EditorHarness? = try bigShop(customers: 40, orders: 400)
        weak var editor = h?.editor
        h?.wait(0)
        expectEqual(h?.formulas.isBusy, true)
        var isTold = false
        let asking = Task { @MainActor [formulas = try require(h?.formulas)] in
            _ = await formulas.working(FormulaText("avg(orders.total)"), filling: "averageOrder", on: id(1_000))
            isTold = true
        }
        h = nil
        spinRunLoop(until: { isTold }, timeout: 10)
        asking.cancel()
        spinRunLoop(until: { editor == nil }, timeout: 10)
    },
])

@MainActor let workingAnswerTests = Suite("Kept answers, how they were come to", [
    test("the working of an answer says what each part read and by which arrows, and comes to the same") {
        let h = try shop()
        h.settleFormulas()
        let average = try require(try h.working(of: id(10), "averageOrder"))
        expectEqual(average.value, .number(48))
        let read = try require(average.working?.reads.first)
        expectEqual(read.items.map(\.value), [.number(32), .number(64)])
        expectEqual(read.items.map(\.shape), [id(20), id(21)])
        expectEqual(read.arrows, [id(30), id(31)])
        let unpaid = try require(try h.working(of: id(10), "unpaid"))
        expectEqual(unpaid.working?.reads.first?.turnedAway.map(\.item.shape), [id(20)], "One is paid")
        expect(h.formulas.formula(of: id(10), "nonesuch") == nil)
    },
    test("the working of a formula as it is worded says where each part stands in those words") {
        let h = try shop()
        // What it is called is another value's key, and longer than its own.
        h.relabel(id(1), "averageOrder", "unpaid")
        h.relabel(id(1), "unpaid", "how many are owing")
        h.give("sum(orders.total) + averageOrder * unpaid + averageOrder", in: "all", of: id(10))
        h.settleFormulas()
        let formula = try require(h.formulas.formula(of: id(10), "all"))
        expectEqual(formula.text, "sum(orders.total) + unpaid * how many are owing + unpaid")
        let told = try require(try awaitResult(timeout: 20) { await h.formulas.working(formula, filling: "all", on: id(10)) })
        expectEqual(told.value, .number(96 + 48 * 1 + 48))
        let characters = Array(formula.text)
        expectEqual(told.working?.reads.map { String(characters[$0.range]) }, ["orders.total", "unpaid", "how many are owing", "unpaid"])
        expectEqual(told.working?.reads.map { $0.items.last?.value }, [.number(64), .number(48), .number(1), .number(48)])
    },
    test("somebody who stops waiting for a working is told nothing, and at once") {
        let h = try shop()
        h.settleFormulas()
        var isTold = false, told: FormulaEvaluation?
        h.formulas.cutsRuns = { 0 }
        let asking = Task { @MainActor [formulas = h.formulas] in
            told = await formulas.working(FormulaText("sum(orders.total)"), on: id(10))
            isTold = true
        }
        spinRunLoop(until: { h.formulas.isBusy || isTold }, timeout: 10)
        asking.cancel()
        spinRunLoop(until: { isTold }, timeout: 10)
        expect(isTold && told == nil)
        h.formulas.cutsRuns = nil
        h.settleFormulas()
    },
    test("the working of a slip says what was meant by what the shapes it reads hold, where no name says it") {
        let h = try EditorHarness(plugins: goods(), file: CanvasFile(root: CanvasDocument(shapes: [
            type(id(1), "Tin", [field("points")]), record(id(5), Chore(unit), "Beans", of: [id(1)]),
            record(id(10), Chore(unit), "Stock"), record(id(11), Chore(unit), "Nails", ["weight": 3]),
        ])))
        h.give("sum({\"Nails\"})", names: ["\"Nails\"": id(11)], in: "heft", of: id(10))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "heft")?.problem?.hint, nil, "it would not move with what is typed there")
        let problem = try h.working(of: id(10), "heft")?.problem
        expectEqual(problem?.hint, "{\"Nails\"}.weight", "not what most shapes call a number")
        expectEqual(problem?.options, ["weight"])
    },
    test("an answer worked out on the way to a working is the one everybody sees, with none of what is said to whoever asks") {
        let h = try EditorHarness(plugins: goods(), file: CanvasFile(root: CanvasDocument(shapes: [
            record(id(10), Chore(unit), "Stock"), record(id(11), Chore(unit), "Nails", ["weight": 3]), record(id(12), Chore(unit), "Shelf"),
        ])))
        h.give("if(1 = 1, {\"Nails\"}) * 2", names: ["\"Nails\"": id(11)], in: "heft", of: id(10))
        h.settleFormulas()
        let kept = try require(h.formulas.answer(of: id(10), "heft")?.problem)
        expectEqual(try h.working(of: id(10), "heft")?.problem?.hint, "if(1 = 1, {\"Nails\"}).weight")
        // Where an answer is worked out as it is asked for, the working is the first to ask for the one it reads.
        let still = try still(h), formulas = try require(still.formulas)
        _ = try awaitResult { await formulas.working(FormulaText("{\"Stock\"}.heft * 2", names: ["\"Stock\"": id(10)]), on: id(12)) }
        expectEqual(formulas.answer(of: id(10), "heft")?.problem, kept)
    },
    test("one that stands under what is typed is shown by whose it is") {
        let h = try shop()
        h.type(5, in: "averageOrder", of: id(10))
        h.settleFormulas()
        let under = try require(try h.working(of: id(10), "averageOrder", from: .giver(id(1))))
        expectEqual(under.value, .number(48))
        expect(try h.working(of: id(10), "averageOrder", from: .own) == nil, "it has none of its own")
        expectEqual(h.formulas.source(of: id(10), "averageOrder"), .giver(id(1)), "whose it is, under what is typed")
        h.give("7", in: "averageOrder", of: id(10))
        h.settleFormulas()
        expectEqual(h.formulas.source(of: id(10), "averageOrder"), .own, "its own comes first")
        expectEqual(h.formulas.source(of: id(10), "region"), nil)
    },
    test("asked for several shapes at once, a formula comes to what it is: a list of several, a shape itself, and each shape's own trouble in its place") {
        let h = try shop()
        h.settleFormulas()
        @MainActor func come(_ text: String, on shapes: [ShapeID?], isExplained: Bool = false) throws -> [FormulaAnswer.Outcome] {
            let asks = shapes.map { FormulaAsk(FormulaText(text), on: $0, allowsSeveral: true, isExplained: isExplained) }
            let evaluations = try require(try awaitResult { await h.formulas.workings(asks) })
            expectEqual(evaluations.map { $0.working != nil }, shapes.map { _ in isExplained }, "what it read is told to who asks for that")
            return evaluations.map(\.outcome)
        }
        for isExplained in [false, true] {
            expectEqual(try come("orders.total", on: [id(11), id(10)], isExplained: isExplained), [.value(.number(90)), .value(.list([.number(32), .number(64)]))])
            expectEqual(try come("orders", on: [id(10)], isExplained: isExplained), [.value(.list([.shape(id(20)), .shape(id(21))]))])
            expectEqual(try come("placed by", on: [id(20)], isExplained: isExplained), [.value(.shape(id(10)))])
        }
        let mixed = try come("total * 2", on: [id(20), id(10), id(22)])
        expectEqual([mixed[0], mixed[2]], [.value(.number(64)), .value(.number(180))])
        if case .problem(let problem) = mixed[1] { expectEqual(problem.kind, .slip, "a customer has no total") } else { expect(false, "\(mixed[1])") }
        expectEqual(try come("1 + 1", on: []), [])
        // One that is kept, or would be, holds one value still.
        expect(try require(try awaitResult { await h.formulas.working(FormulaText("orders.total"), on: id(10)) }).problem != nil)
    },
    test("what reads nothing of the shape is worked out once for all who ask at once, and not once for each") {
        let h = try bigShop(customers: 40, orders: 400)
        h.settleFormulas()
        let whole = "sum({:edge-to(#\(id(2).rawValue.uuidString), sort)}.total)", customers = (0 ..< 40).map { id(1_000 + $0) }
        let before = h.formulas.work
        let shares = try require(try awaitResult(timeout: 20) {
            await h.formulas.workings(customers.map { FormulaAsk(FormulaText("sum(orders.total) / \(whole)"), on: $0, allowsSeveral: true, isExplained: false) })
        })
        h.settleFormulas()
        expectEqual(h.formulas.work.lists - before.lists, 1, "every order is found once")
        expectEqual(h.formulas.work.formulas - before.formulas, 1, "and added up once")
        let total = shares.reduce(0) { sum, share in if case .number(let number)? = share.value { sum + number } else { sum } }
        expect(abs(total - 1) < 1e-9, "\(total)")
    },
    test("a run that is stopped goes on from the next that is asked, and tells what it had") {
        let h = try bigShop(customers: 40, orders: 400)
        h.settleFormulas()
        var runs = 0
        h.formulas.cutsRuns = {
            runs += 1
            return 20
        }
        let asks = (0 ..< 40).map { FormulaAsk(FormulaText("sum(orders.total)"), on: id(1_000 + $0)) }
        let told = try require(try awaitResult(timeout: 20) { await h.formulas.workings(asks) })
        h.formulas.cutsRuns = nil
        expect(runs > 4, "a change that comes isn't kept waiting for all of them: \(runs) runs")
        for (n, evaluation) in told.enumerated() {
            let total = (0 ..< 400).filter { $0 % 40 == n }.reduce(0) { $0 + $1 % 97 }
            expectEqual(evaluation.value, .number(Double(total)))
        }
        h.settleFormulas()
        expectRight(h)
    },
    test("what is asked and taken back holds up nobody, and is told nothing") {
        let h = try bigShop(customers: 40, orders: 400)
        h.settleFormulas()
        let asks = (0 ..< 40).map { FormulaAsk(FormulaText("sum(orders.total)"), on: id(1_000 + $0)) }
        var isDone = false, taken: [FormulaEvaluation]?
        h.formulas.cutsRuns = { 0 }
        let asking = Task { @MainActor in
            taken = await h.formulas.workings(asks)
            isDone = true
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        asking.cancel()
        h.formulas.cutsRuns = nil
        let other = try awaitResult(timeout: 20) { await h.formulas.working(FormulaText("count(orders)"), on: id(1_000)) }
        expectEqual(other?.value, .number(10))
        spinRunLoop(until: { isDone }, timeout: 10)
        expect(taken == nil)
        h.settleFormulas()
        expect(!h.formulas.isBusy)
        expectRight(h)
    },
    test("what is brought up to date for somebody who asks is kept as it would be for nobody") {
        // Only to who asks is it said which of their values was meant, which an answer that is kept would not follow.
        let h = try shop()
        h.give("sum(incoming)", in: "all", of: id(10))
        h.settleFormulas()
        let kept = "! doesn’t read | “incoming” is shapes, not numbers."
        expectEqual(h.shows(id(10), "all"), kept)
        h.give(nil, in: "all", of: id(10))
        h.settleFormulas()
        h.formulas.cutsRuns = { 0 }
        h.give("sum(incoming)", in: "all", of: id(10))
        let asking = Task { @MainActor in await h.formulas.working(FormulaText("all + 1"), on: id(10)) }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        h.formulas.cutsRuns = nil
        _ = try awaitResult(timeout: 20) { await asking.value }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "all"), kept)
        expectRight(h)
    },
    test("a formula being written comes to what it would, and nothing of it is kept") {
        let h = try shop()
        h.settleFormulas()
        @MainActor func would(_ text: String, in slot: String? = "averageOrder", on shape: ShapeID? = id(10)) throws -> FormulaEvaluation {
            try require(try awaitResult { await h.formulas.working(FormulaText(text), filling: slot, on: shape) })
        }
        expectEqual(try would("sum(orders.total)").value, .number(96))
        expectEqual(try would("if(big, 1, 2)").problem?.kind, .loop, "big reads this very value")
        expectEqual(try would("if(big, 1, 2)", in: "fee").value, .number(2), "and no other that is in no loop")
        expect(try would("orders.total").problem?.message.hasPrefix("2 values where one fits") == true)
        expectEqual(try would("'soon'").problem?.kind, .unfit)
        expectEqual(try would("avg({:edge-to(#\(id(2).rawValue.uuidString), sort)}.total)", in: nil, on: nil).value, .number(62), "for no shape")
        expectEqual(try would("sum(orders.tot").problem?.kind, .unfinished)
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        expectRight(h)
    },
    test("a name that wants its me. is said wherever its list is worked out: for the shape, for every shape, and for another") {
        let h = try shop(), named = "An Order has no"
        h.editor.transact { transaction in
            for (n, title, own) in [(40, "Limits", ["limit": 40]), (41, "Plain", [:])] as [(Int, String, [String: JSONValue])] {
                transaction.insert(record(id(n), Chore(unit), title, of: [], own))
                transaction.insert(record(id(n + 10), Link(from: id(n), to: id(10))))
            }
        }
        h.give("count(orders[total > averageOrder])", in: "above", of: id(10))
        for n in [10, 20] { h.give("count({:edge-to(#\(id(2).rawValue.uuidString), sort)}[total > averageOrder])", in: "all", of: id(n)) }
        for n in [40, 41] { h.give("count(outgoing.orders[total > limit])", in: "over", of: id(n)) }
        h.settleFormulas()
        for slot in ["above", "all"] { expectEqual(h.shows(id(10), slot), "! doesn’t read | \(named) “averageOrder”; “me.averageOrder”?") }
        expectEqual(h.shows(id(20), "all"), "0", "an order has none of its own to mean")
        expectEqual(h.shows(id(40), "over"), "! doesn’t read | \(named) “limit”; “me.limit”?")
        expectEqual(h.shows(id(41), "over"), "0")
        for (n, slot, kept, shown) in [(10, "above", "averageOrder", "average order"), (10, "all", "averageOrder", "average order"), (40, "over", "limit", "limit")] {
            let record = try require(h.editor.shape(inFile: id(n))), formula = try require(record[FormulasProperty.self]?[slot]?.formula)
            let problem = try require(h.formulas.answer(of: id(n), slot)?.problem), said = h.formulas.shown(problem, of: formula, for: h.formulas.key(of: record))
            expectEqual(String(Array(formula.text)[try require(problem.range)]), kept, "where it is in the formula that is kept")
            expectEqual(String(Array(try require(h.formulas.formula(of: id(n), slot)).text)[try require(said.range)]), shown, "and in the words that are shown")
            expectEqual(said.line, "\(named) “\(shown)”; “me.\(shown)”?", "by what it is called there")
        }
        expectRight(h)
        // The shape that the orders are read off has one: it is still not the note's.
        h.type(40, in: "limit", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(40), "over"), "! doesn’t read | \(named) “limit”; “me.limit”?")
        expectEqual(h.shows(id(41), "over"), "0")
        expectRight(h)
        // An order has one, so it is the orders'; then none has.
        h.type(50, in: "limit", of: id(21))
        h.settleFormulas()
        for n in [40, 41] { expectEqual(h.shows(id(n), "over"), "1") }
        expectRight(h)
        h.type(nil, in: "limit", of: id(21))
        h.settleFormulas()
        expectEqual(h.shows(id(40), "over"), "! doesn’t read | \(named) “limit”; “me.limit”?")
        expectEqual(h.shows(id(41), "over"), "0")
        expectRight(h)
    },
    test("a formula is checked as it is written, over the names alone") {
        let h = try shop()
        h.settleFormulas()
        let customers = FormulaNamesKey([id(1)]), before = h.formulas.work
        @MainActor func slip(_ text: String) -> String? { h.formulas.problem(with: FormulaText(text), for: customers)?.line }
        expectEqual(slip("avg(orders.total)"), nil)
        expectEqual(slip("avg(orders.totl)"), "An Order has no “totl”; “total”?")
        expectEqual(slip("regio = 'East'"), "Nothing is called “regio”; “region”?")
        expectEqual(slip("region = 'North'"), "region is never “North”.")
        expectEqual(h.formulas.work, before, "no shape is asked")
    },
    test("so are its queries, each where it stands in it, and what was meant is found among what shapes are called") {
        let h = try shop()
        h.editor.transact { $0.insert(record(id(60), Chore(unit), "Plane tickets", own: ["cost": "2 + 2"])) }
        h.settleFormulas()
        let customers = FormulaNamesKey([id(1)])
        @MainActor func slip(_ text: String, _ names: [String: ShapeID] = [:]) -> FormulaProblem? { h.formulas.problem(with: FormulaText(text, names: names), for: customers) }
        expectEqual(slip(#"count({:edge-to("Order", sort)})"#), nil)
        let title = slip(#"1 + count({ :edge-to("Ordr", sort) })"#)
        expectEqual(title?.line, "No shape is titled Ordr; “Order”?")
        expectEqual(title?.range, 21 ..< 27, "the title, where it stands")
        expectEqual(slip(#"count({:edge-to("Ordr", sort)})"#, ["Ordr": id(2)]), nil, "one kept with the shape it means")
        expectEqual(slip("count({:audited})")?.line, "“:audited” can’t be used here.")
        expectEqual(slip("count({ :edge-too(\"Order\")})")?.range, 8 ..< 17, "the word")
        expectEqual(slip("plane tickets * 2")?.line, "Nothing is called “plane tickets”; “{\"Plane tickets\"}.cost”?", "what it has to say")
        expectEqual(slip("three * 2")?.hint, #"{"Three"}"#, "one that has several")
        expectEqual(slip("placed by.total")?.hint, nil, "an arrow is called nothing")
    },
    test("what a formula most likely comes to is told from its names, and from what its parts are for where they say nothing") {
        let h = try shop()
        h.settleFormulas()
        let customers = FormulaNamesKey([id(1)]), orders = FormulaNamesKey([id(2)])
        @MainActor func kind(_ text: String, for key: FormulaNamesKey) -> FormulaKind? { h.formulas.likelyKind(of: FormulaText(text), for: key) }
        expectEqual(kind("avg(orders.total)", for: customers), .number)
        expectEqual(kind("region", for: customers), .choice([.text("East"), .text("West")]))
        expectEqual(kind("count(orders) > 2 or region = 'East'", for: customers), .yesNo)
        expectEqual(kind("region & '!'", for: customers), .text)
        expectEqual(kind("first(orders)", for: customers), .text, "a shape is its title")
        expectEqual(kind("total * 2", for: orders), .number)
        expectEqual(kind("somebody + 1", for: orders), .number, "a name nothing is called")
        expectEqual(kind("today + 7", for: orders), .day)
        expectEqual(kind("today - 2026-01-01", for: orders), .number)
        expectEqual(kind("max(today, 2026-01-01) + total", for: orders), .day)
        expectEqual(kind("max(somebody, 0)", for: orders), .number)
        expectEqual(kind("if(paid, 'done')", for: orders), .text)
        expectEqual(kind("if(paid, 1, somebody)", for: orders), .number)
        expectEqual(kind("if(paid, 1, 'one')", for: orders), nil, "one or the other")
        expectEqual(kind("somebody", for: orders), nil)
        expectEqual(kind("sum(", for: orders), nil)
    },
    test("a formula is kept with the shapes its names mean, and reads as they are called now") {
        let h = try shop()
        let customers = FormulaNamesKey([id(1)]), orders = FormulaNamesKey([id(2)])
        @MainActor func bound(_ text: String, for key: FormulaNamesKey?, keeping names: [String: ShapeID] = [:]) -> [String: ShapeID] { h.formulas.bound(FormulaText(text, names: names), for: key).names }
        expectEqual(bound("avg(orders.total)", for: customers), ["orders": id(5)])
        expectEqual(bound("total / sum(placed by.orders.total)", for: orders), ["placed by": id(4), "orders": id(5)], "each by the arrow that declares it")
        expectEqual(bound("sum({:edge-to(\"Order\", sort)}[placed by.region = 'East'].total)", for: nil), ["Order": id(2), "placed by": id(4)], "and off shapes nothing is known of")
        expectEqual(bound("me.region & {\"Acme\"}.region & today", for: customers), ["Acme": id(10)])
        expectEqual(bound("sum(orders.", for: customers), [:], "nothing of one that doesn't read")
        expectEqual(bound("count({\"orders\"}) + count(orders)", for: customers), [:], "a title written as a row is")

        h.rename(id(4), "bought by")
        h.rename(id(10), "Acme, Inc.")
        h.rename(id(2), "Sale")
        let share = FormulaText("total / sum(placed by.orders.total)", names: ["placed by": id(4), "orders": id(5)])
        let now = h.formulas.worded(share, for: orders)
        expectEqual(now, FormulaText("total / sum(bought by.sales.total)", names: ["bought by": id(4), "sales": id(5)], order: .labelsFirst))
        expectEqual(h.formulas.worded(now, for: orders), now)
        expectEqual(h.formulas.bound(now, for: orders), FormulaText("total / sum(bought by.sales.total)", names: ["bought by": id(4), "sales": id(5)]))
        expectEqual(h.formulas.worded(FormulaText("{\"Acme\"}.region", names: ["Acme": id(10)]), for: customers),
                    FormulaText("{\"Acme, Inc.\"}.region", names: ["Acme, Inc.": id(10)], order: .labelsFirst))
        expectEqual(h.formulas.worded(FormulaText("avg(orders.total)"), for: customers).text, "avg(orders.total)", "one that keeps no names says what it says")
        h.rename(id(11), "Acme, Inc.")
        let both = FormulaText("{\"Acme, Inc.\"}.unpaid + {\"Bolt\"}.unpaid", names: ["Acme, Inc.": id(10), "Bolt": id(11)])
        expectEqual(h.formulas.worded(both, for: customers), FormulaText(both.text, names: both.names, order: .labelsFirst), "one called what another name says is left as it is written")
        // Typed over, a name that is still there means what it did, whoever else is called so now.
        h.rename(id(11), "Acme")
        expectEqual(bound("{\"Acme\"}.region & \"!\"", for: customers, keeping: ["Acme": id(10)]), ["Acme": id(10)])
        expectEqual(bound("{\"Acme\"}.region & \"!\"", for: customers), ["Acme": id(11)])

        // What is nothing now goes on naming the shape it did, which may come back, until the text no longer says it.
        let gone = ["purchases": id(99), "Dora": id(98)]
        expectEqual(bound("count(purchases) + {\"Dora\"}.unpaid", for: customers, keeping: gone), gone)
        expectEqual(bound("count(purchases", for: customers, keeping: gone), gone, "nor does a text that doesn't read yet lose any")
        expectEqual(bound("count(purchases)", for: customers, keeping: gone), ["purchases": id(99)])
        expectEqual(bound("count(sales) + region", for: customers, keeping: ["sales": id(99), "region": id(98)]), ["sales": id(5)], "one that is something is that")
    },
    test("a value is kept by its key and read by its label, whatever it is called and whoever takes its name") {
        let h = try shop()
        let customers = FormulaNamesKey([id(1)]), orders = FormulaNamesKey([id(2)])
        @MainActor func kept(_ text: String, _ order: FormulaText.NameOrder = .labelsFirst, for key: FormulaNamesKey?) -> String { h.formulas.bound(FormulaText(text, order: order), for: key).text }
        @MainActor func shown(_ text: String, for key: FormulaNamesKey?) -> String { h.formulas.worded(FormulaText(text), for: key).text }
        expectEqual(kept("Average Order > 50", for: customers), "Average Order > 50", "the key's own words")
        expectEqual(shown("averageOrder > 50", for: customers), "average order > 50")

        h.relabel(id(1), "averageOrder", "Mean order")
        expectEqual(kept("mean order > 50", for: customers), "averageOrder > 50")
        expectEqual(kept("me.mean order > avg({:edge-to(\"Customer\", sort)}.mean order)", for: customers), "me.averageOrder > avg({:edge-to(\"Customer\", sort)}.averageOrder)")
        expectEqual(kept("max(total, placed by.mean order)", for: orders), "max(total, placed by.averageOrder)", "at the far end of a row")
        expectEqual(kept("sum({chore}[mean order > 1].mean order)", for: nil), "sum({chore}[averageOrder > 1].averageOrder)", "off shapes nothing is known of")
        expectEqual(shown("max(total, placed by.averageOrder)", for: orders), "max(total, placed by.Mean order)")

        // Another field takes the name the first had.
        h.change(id(1)) { $0.fields.append(field("averageOrder2", .number, "average order")) }
        expectEqual(kept("average order * 2", for: customers), "averageOrder2 * 2", "what the rows say now")
        expectEqual(kept("average order * 2", .keysFirst, for: customers), "average order * 2", "one written beside the keys says the key")
        expectEqual(shown("average order * 2", for: customers), "Mean order * 2", "which is what one that was kept means")
        expectEqual(shown("averageOrder2 * 2", for: customers), "average order * 2")
        h.give("average order * 2", in: "twice", of: id(10))
        h.type(7, in: "averageOrder2", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "twice"), "96")
        expectEqual(h.formulas.formula(of: id(10), "twice")?.text, "Mean order * 2")
        expectEqual(try h.working(of: id(10), "twice")?.value, .number(96), "and as it is shown it comes to the same")
        expectEqual(h.formulas.problem(with: FormulaText("mean ordr"), for: customers)?.line, "Nothing is called “mean ordr”; “Mean order”?")
        expectRight(h)

        // Of two called the same, the first is what the name says and the other goes by its key. One whose key is what a third is
        // called can't be said by what it is called: the formula stays as it is kept, and is read so.
        h.relabel(id(1), "averageOrder2", "Mean order")
        expectEqual(shown("averageOrder * 2", for: customers), "Mean order * 2")
        expectEqual(shown("averageOrder2 * 2", for: customers), "averageOrder2 * 2")
        expectEqual(h.formulas.worded(FormulaText("averageOrder2 * 2"), for: customers).order, .labelsFirst)
        h.change(id(1)) { $0.fields.append(field("third", .number, "average order 2")) }
        let unsaid = h.formulas.worded(FormulaText("averageOrder2 * 2"), for: customers)
        expectEqual(unsaid, FormulaText("averageOrder2 * 2"))
        expectEqual(h.formulas.bound(unsaid, for: customers), unsaid)
        expectEqual(kept("me.'average order 2' * 2", for: customers), "me.third * 2")
        expectEqual(shown("third * 2", for: customers), "averageOrder2 * 2", "by its letters and digits, where it can't be said with its spaces")

        // One a shape has of its own is called what it is kept under.
        h.type(3, in: "fee", of: id(60))
        h.editor.transact { $0.insert(record(id(60), Chore(unit), "Rent", ["movingFee": 3])) }
        expectEqual(kept("{\"Rent\"}.moving fee", for: customers), "{\"Rent\"}.moving fee")
        expectEqual(shown("{\"Rent\"}.movingFee", for: customers), "{\"Rent\"}.movingFee", "of a shape nothing is known of")
        h.relabel(id(2), "total", "Moving fee")
        expectEqual(kept("sum({chore}.moving fee)", for: customers), "sum({chore}.moving fee)", "a label that is also some shape's own value is both, and stays the name")
        expectEqual(kept("sum(orders.moving fee)", for: customers), "sum(orders.total)")
    },
])
