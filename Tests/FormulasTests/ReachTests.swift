@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import TestKit
import Topology

// What a change reaches. Each test changes one thing that an answer goes by only one way, which no other change of the same commit
// would have the answer looked at for.

@MainActor let reachTests = Suite("Kept answers, what a change reaches", [
    test("an end of an arrow that comes back is at the end of it again, with nothing written of the arrow") {
        let h = try shop()
        h.editor.transact { $0.insert(record(id(40), Chore(unit), "Dune", ["cost": 5])) }
        h.link(id(41), from: id(10), to: id(40))
        h.give("to.cost + 1", in: "cost", of: id(41))
        h.give("count(from)", in: "total", of: id(41))
        h.settleFormulas()
        expectEqual(h.shows(id(41), "cost"), "6")
        h.editor.transact { $0.delete(inFile: [id(40)]) }
        h.settleFormulas()
        expectRight(h, "one end gone")
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(41), "cost"), "6")
        expectRight(h, "back")
    },
    test("a shape that goes is at the end of no edge, whatever carries one to it") {
        let h = try shop()
        h.editor.transact { transaction in for n in [20, 21] { transaction.update(inFile: id(n)) { $0[Flagged.self] = true } } }
        h.editor.transact { $0.update(inFile: id(10)) { $0[Flagged.self] = true } }
        h.give("count({:edge-to(*, flag)})", in: "flagged", of: id(11))
        h.settleFormulas()
        expectEqual(h.shows(id(11), "flagged"), "3")
        h.editor.transact { $0.delete(inFile: [id(1)]) }
        h.settleFormulas()
        expectEqual(h.shows(id(11), "flagged"), "2")
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(11), "flagged"), "3")
        expectRight(h)
    },
    test("a place something was taken out of is asked again, with nothing written of it") {
        let h = try places()
        h.give("count({:scope:has(> chore)})", in: "holds", of: near)
        h.give("count({corral:has(> chore)})", in: "holding", of: reader)
        h.settleFormulas()
        expectEqual(h.shows(near, "holds"), "1")
        expectEqual(h.shows(reader, "holding"), "2")
        h.editor.transact { $0.setContainer(inNear, to: nil) }
        h.settleFormulas()
        expectEqual(h.shows(near, "holds"), "0")
        expectEqual(h.shows(reader, "holding"), "1")
        expectRight(h)
    },
    test("a shape in a place that no longer holds any is in none, with nothing written of it") {
        let h = try places()
        h.give("parent.title", in: "where", of: inNear)
        h.give("count({corral chore})", in: "held", of: reader)
        h.settleFormulas()
        expectEqual(h.shows(inNear, "where"), "Near")
        h.editor.transact { _ = $0.turn(near, into: Chore(unit)) }
        h.settleFormulas()
        expectRight(h, "a chore holds nothing")
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(inNear, "where"), "Near")
        expectRight(h)
    },
    test("a list holding what is in a place is in the file's order as the place moves in it") {
        let h = try places()
        h.link(id(60), from: inNear, to: reader)
        h.link(id(61), from: inFar, to: reader)
        h.give("join(incoming.title, ' ')", in: "from", of: reader)
        h.settleFormulas()
        expectEqual(h.shows(reader, "from"), "One Two")
        h.editor.transact { $0.bringToFront(near) }
        h.settleFormulas()
        expectEqual(h.shows(reader, "from"), "Two One")
        expectRight(h)
    },
    test("a list whose arrows move in the file's order is in that order") {
        let h = try shop()
        for (n, cost) in [(60, 1), (61, 2)] { h.editor.transact { $0.insert(record(id(n), Link(from: id(20), to: id(22)), nil, ["cost": .number(Double(cost))])) } }
        h.give("join(incoming.arrow.cost, ' ')", in: "costs", of: id(22))
        h.settleFormulas()
        expectEqual(h.shows(id(22), "costs"), "1 2")
        h.editor.transact { $0.bringToFront(id(60)) }
        h.settleFormulas()
        expectEqual(h.shows(id(22), "costs"), "2 1")
        expectRight(h)
    },
    test("a loop names its shapes in the file's order as one of them moves in it") {
        let h = try shop()
        h.give("{\"Two\"}.x", names: ["Two": id(21)], in: "x", of: id(20))
        h.give("{\"One\"}.x", names: ["One": id(20)], in: "x", of: id(21))
        h.settleFormulas()
        expectEqual(h.shows(id(20), "x"), "! loops | One and Two wait for each other.")
        h.editor.transact { $0.bringToFront(id(20)) }
        h.settleFormulas()
        expectEqual(h.shows(id(20), "x"), "! loops | Two and One wait for each other.")
        expectRight(h)
    },
    test("a word that goes by where shapes are is asked again as one only moves") {
        let h = try shop()
        h.give("count({:edge-to(:scope, wire):east})", in: "near", of: id(10))
        h.give("count({chore:east})", in: "all", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "near"), "0")
        h.editor.transact { $0.moveBox(id(20), to: CGPoint(x: 900, y: 0)) }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "near"), "1")
        expectEqual(h.shows(id(10), "all"), "1")
        expectRight(h)
    },
    test("what is in a place that is put in another is in both, with nothing written of it") {
        let h = try places()
        h.give("count({corral:not(#\(near.rawValue.uuidString)) chore})", in: "held", of: reader)
        h.settleFormulas()
        expectEqual(h.shows(reader, "held"), "1")
        h.editor.transact { $0.setContainer(near, to: far) }
        h.settleFormulas()
        expectEqual(h.shows(reader, "held"), "2")
        expectRight(h)
    },
    test("a title stands for a place once what is called so is one, whatever else was written") {
        let h = try places()
        h.give("count({chore:inside(\"Plan\")})", in: "planned", of: reader)
        h.editor.transact { $0.insert(record(id(60), Chore(unit), "Plan")) }
        h.settleFormulas()
        expect(h.shows(reader, "planned").hasPrefix("! doesn’t read"), h.shows(reader, "planned"))
        h.editor.transact { _ = $0.turn(id(60), into: Corral(unit)) }
        h.settleFormulas()
        expectEqual(h.shows(reader, "planned"), "0")
        h.editor.transact { $0.setContainer(reader, to: id(60)) }
        h.settleFormulas()
        expectEqual(h.shows(reader, "planned"), "1")
        h.editor.transact { $0.setContainer(reader, to: nil) }
        h.editor.transact { _ = $0.turn(id(60), into: Chore(unit)) }
        h.settleFormulas()
        expect(h.shows(reader, "planned").hasPrefix("! doesn’t read"), h.shows(reader, "planned"))
        expectRight(h)
    },
    test("a type of edge nobody declares can be asked for as long as the file has one") {
        let h = try shop()
        h.give("count({:edge-to(*, flag)})", in: "flagged", of: id(11))
        h.settleFormulas()
        expect(h.shows(id(11), "flagged").hasPrefix("! doesn’t read"), h.shows(id(11), "flagged"))
        h.editor.transact { $0.update(inFile: id(20)) { $0[Flagged.self] = true } }
        h.settleFormulas()
        expectEqual(h.shows(id(11), "flagged"), "1")
        h.editor.transact { $0.update(inFile: id(20)) { $0[Flagged.self] = nil } }
        h.settleFormulas()
        expect(h.shows(id(11), "flagged").hasPrefix("! doesn’t read"), h.shows(id(11), "flagged"))
        expectRight(h)
    },
    test("a name is checked by what its values are as they become others, and not only by whether there is one") {
        let h = try shop()
        h.give("count({chore}[region = 'Eest'])", in: "east", of: id(22))
        h.settleFormulas()
        expect(h.shows(id(22), "east").hasPrefix("! doesn’t read"), h.shows(id(22), "east"))
        h.change(id(2)) { $0.fields.append(field("region", .text)) }
        h.settleFormulas()
        expectEqual(h.shows(id(22), "east"), "0")
        h.change(id(2)) { $0.fields.removeLast() }
        h.settleFormulas()
        expect(h.shows(id(22), "east").hasPrefix("! doesn’t read"), h.shows(id(22), "east"))
        expectRight(h)
    },
    test("what a formula waits for is the first trouble it comes by, in whichever of its parts") {
        let h = try shop()
        for n in [11, 20, 21] { h.give("'words' * 2", in: "fee", of: id(n)) }
        for (n, names) in [(11, "Bolt"), (20, "One")] {
            let other = n == 11 ? "One" : "Bolt"
            h.give("{\"\(names)\"}.fee + total + {\"\(other)\"}.fee", in: "closed", of: id(22))
            h.give("{\"\(names)\"}.fee + sum(placed by.orders.fee)", in: "shared", of: id(21))
            h.settleFormulas()
            expect(h.shows(id(22), "closed").hasPrefix("! waits for \(names)"), h.shows(id(22), "closed"))
            expect(h.shows(id(21), "shared").hasPrefix("! waits for \(names)"), h.shows(id(21), "shared"))
        }
        h.give("sum(placed by.orders.fee) + {\"Bolt\"}.fee", in: "shared", of: id(22))
        h.give("sum(placed by.orders.fee) + {\"Bolt\"}.fee", in: "shared", of: id(21))
        h.settleFormulas()
        expect(h.shows(id(22), "shared").hasPrefix("! waits for Bolt"), h.shows(id(22), "shared"))
        expect(h.shows(id(21), "shared").hasPrefix("! waits for One"), h.shows(id(21), "shared"))
        expectRight(h)
    },
    test("what every shape of one other reads of it is worked out once for them all, and is no other's") {
        let h = try bigShop(customers: 2, orders: 40)
        h.settleFormulas()
        // Two customers' three formulas and color; each order's share, and what the orders of each customer come to.
        expectEqual(h.formulas.work.formulas, 2 * 4 + 40 + 2)
        let before = h.formulas.work
        h.type(1_000, in: "total", of: id(10_000))
        h.settleFormulas()
        expectEqual(h.formulas.work.formulas - before.formulas, 3 + 20 + 1)
        expectRight(h)
        h.recast(id(2), "share", "total / sum(placed by.orders[total > me.total].total)")
        h.settleFormulas()
        expectRight(h, "a test that reads the order itself is each order's own")
    },
    test("what is wrong with a part every shape of one other reads is said where it stands in each formula that has it") {
        let h = try shop()
        h.type("soon", in: "memo", of: id(20))
        for (slot, formula) in [("near", "sum(placed by.orders.memo)"), ("far", "total * 2 + sum(placed by.orders.memo)")] {
            h.give(formula, in: slot, of: id(21))
            h.settleFormulas()
            let problem = h.formulas.answer(of: id(21), slot)?.problem
            expectEqual(problem?.message, "One’s memo is “soon”, not a number.")
            expectEqual(problem?.range.map { String(Array(formula)[$0]) }, "placed by.orders.memo")
        }
        expectRight(h)
    },
    test("what the arrow that led to another shape says is each arrow's, whatever else leads there") {
        let h = try shop()
        h.type(true, in: "rush", of: id(30))
        for order in [20, 21] { h.give("count(placed by[rush])", in: "hurried", of: id(order)); h.give("any(placed by.rush)", in: "rushed", of: id(order)) }
        h.settleFormulas()
        expectEqual([20, 21].map { h.shows(id($0), "rushed") }, ["yes", "no"])
        expectEqual([20, 21].map { h.shows(id($0), "hurried") }, ["1", "0"])
        expectRight(h)
        // A value the arrow has as well is no less a question for being read of one customer.
        h.change(id(3)) { $0.fields.append(field("unpaid")) }
        h.give("sum(placed by.unpaid)", in: "owed", of: id(20))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(20), "owed")?.problem?.message, "“unpaid” is on Customer and on Placed by.")
        expectRight(h)
    },
    test("a part that says the shape itself, or asks a query about it, is that shape's, and one is kept with what its names name") {
        let h = try shop()
        let formulas = [("others", "count(placed by.orders[title != me.title])"), ("same", "count(placed by.orders[title = {:scope}.title])"),
                        ("all", "sum(placed by.orders.total)")]
        for (slot, formula) in formulas { h.give(formula, names: ["placed by": id(4), "orders": id(5)], in: slot, of: id(20)) }
        // Another relationship's row, called as the first's was.
        h.editor.transact { transaction in
            transaction.insert(type(id(6), "Returned by", [], relates: true))
            transaction.insert(record(id(7), Link(from: id(2), to: id(6)), "returned by"))
            transaction.insert(record(id(8), Link(from: id(6), to: id(1)), "orders"))
            transaction.update(id(5)) { $0[Caption.self] = "sales" }
        }
        h.settleFormulas()
        expectEqual(formulas.map { h.shows(id(20), $0.0) }, ["1", "1", "96"])
        expectRight(h)
    },
    test("a formula that finds a shape by its title reads the names that shape has now") {
        // Of no type itself, and what is called so is still somebody's: nothing but what the shape it finds answers to has changed.
        let h = try shop()
        h.editor.transact { transaction in
            transaction.insert(record(id(12), Chore(unit), "Reader"))
            transaction.insert(type(id(6), "Returned by", [], relates: true))
            transaction.insert(record(id(7), Link(from: id(2), to: id(6)), "returned by"))
            transaction.insert(record(id(8), Link(from: id(6), to: id(1)), "returns"))
            transaction.update(id(5)) { $0[Caption.self] = "orders" }
        }
        h.give("count({\"Acme\"}.orders)", in: "few", of: id(12))
        h.settleFormulas()
        expectEqual(h.shows(id(12), "few"), "2")
        h.editor.transact { transaction in
            transaction.update(id(5)) { $0[Caption.self] = "returns" }
            transaction.update(id(8)) { $0[Caption.self] = "orders" }
        }
        h.settleFormulas()
        expectEqual(h.shows(id(12), "few"), "0")
        expectRight(h)
    },
    test("a shape on another board is inside what that board is of, and of the one it was on no more") {
        let h = try shop(), pockets = [id(50), id(51)]
        h.editor.transact { transaction in for pocket in pockets { transaction.insert(record(pocket, Pocket(unit))) } }
        h.editor.transact(on: BoardID(owner: pockets[0])) { $0.insert(record(id(52), Chore(unit), "Pen")) }
        for pocket in pockets { h.give("count(inside)", in: "held", of: pocket) }
        h.settleFormulas()
        expectEqual(pockets.map { h.shows($0, "held") }, ["1", "0"])
        h.editor.transact { _ = $0.move([id(52)], from: BoardID(owner: pockets[0]), to: BoardID(owner: pockets[1])) }
        h.settleFormulas()
        expectEqual(pockets.map { h.shows($0, "held") }, ["0", "1"])
        expectRight(h)
        // Alone on either board it stands at the same place in both: that it is elsewhere is all that has changed.
        let plain = try EditorHarness { try CanvasEditor(registry: Registry(plugins: goods()), file: h.editor.file, scheduler: $0, stackingKeys: .sequential) }
        plain.settleFormulas()
        for (from, to) in [(1, 0), (0, 1)] {
            plain.editor.transact { _ = $0.move([id(52)], from: BoardID(owner: pockets[from]), to: BoardID(owner: pockets[to])) }
            plain.settleFormulas()
            expectEqual(plain.shows(pockets[to], "held"), "1")
            expectRight(plain)
        }
    },
    test("what a part of one other shape comes to stands in a loop as what it reads would") {
        let h = try shop()
        h.recast(id(2), "total", "sum(placed by.orders.total) / 2")
        h.editor.transact { $0.update(inFile: id(21)) { $0[Typed.self] = nil } }
        h.settleFormulas()
        expectEqual(h.shows(id(21), "total"), "! loops | Two waits for itself.")
        expectRight(h)
        h.editor.transact { $0.update(inFile: id(20)) { $0[Typed.self] = nil } }
        h.settleFormulas()
        expectEqual(h.shows(id(21), "total"), "! loops | One and Two wait for each other.")
        h.type(5, in: "total", of: id(20))
        h.type(5, in: "total", of: id(21))
        h.settleFormulas()
        expectEqual(h.shows(id(20), "share"), "50")
        expectRight(h)
    },
    test("a type's first formula is worked out on shapes nothing was read of till then") {
        let h = try shop(), crate = id(70)
        h.editor.transact { transaction in
            transaction.insert(type(crate, "Crate", [field("weight")]))
            transaction.insert(record(id(71), Chore(unit), "Box", of: [crate]))
        }
        h.settleFormulas()
        h.recast(crate, "weight", "1 + 1")
        h.settleFormulas()
        expectEqual(h.shows(id(71), "weight"), "2")
        expectRight(h)
    },
    test("a yes or no nobody typed is read as no") {
        let h = try shop()
        h.give("join(orders.paid, ' ')", in: "paying", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "paying"), "yes no")
        expectRight(h)
    },
    test("a row shapes of one type have of each other is what either end of an arrow leads to") {
        let h = try shop()
        h.editor.transact { transaction in
            transaction.insert(type(id(6), "Beside", [], relates: true))
            transaction.insert(record(id(7), Link(from: id(2), to: id(6)), "beside"))
            transaction.insert(record(id(8), Link(from: id(6), to: id(2)), "beside"))
        }
        for order in [id(20), id(21), id(22)] { h.give("join(beside.title, ' ')", in: "near", of: order) }
        @MainActor func shown() -> [String] { [id(20), id(21), id(22)].map { h.shows($0, "near") } }
        h.settleFormulas()
        h.link(id(40), from: id(20), to: id(21), of: [id(6)])
        h.link(id(41), from: id(22), to: id(20), of: [id(6)])
        h.settleFormulas()
        expectEqual(shown(), ["Two Three", "One", "One"])
        h.link(id(42), from: id(22), to: id(22), of: [id(6)])
        h.settleFormulas()
        expectEqual(h.shows(id(22), "near"), "One Three", "to itself, once")
        expectRight(h)
        h.editor.transact { $0.delete(inFile: [id(41)]) }
        h.settleFormulas()
        expectEqual(shown(), ["Two", "One", "Three"])
        // One end called something else: each is a row of its own again.
        h.rename(id(8), "before")
        h.settleFormulas()
        expectEqual(shown(), ["Two", "–", "Three"])
        expectRight(h)
    },
    test("a list no formula goes through any more is not asked again") {
        let h = try shop()
        // The second time it is one that was let go of before.
        for round in 0 ..< 2 {
            h.give("count({chore})", in: "chores", of: id(11))
            h.settleFormulas()
            h.give(nil, in: "chores", of: id(11))
            h.settleFormulas()
            let before = h.formulas.work
            h.editor.transact { $0.insert(record(id(40 + round), Chore(unit), "Dune")) }
            h.settleFormulas()
            expectEqual(h.formulas.work.lists, before.lists, "in round \(round)")
        }
    },
    test("one shape among many that moves in the file's order has only itself asked of") {
        let h = try shop()
        // A word that judges a shape by where it is has every shape asked again: what a shape is called is its own.
        h.give("join({chore[caption^=T]}.title, ' ')", in: "chores", of: id(11))
        for (n, title) in [(40, "Ta"), (41, "Tb"), (42, "Tc")] { h.editor.transact { $0.insert(record(id(n), Chore(unit), title)) } }
        h.settleFormulas()
        expectEqual(h.shows(id(11), "chores"), "Two Three Ta Tb Tc")
        h.editor.transact { $0.bringToFront(id(40)) }
        h.settleFormulas()
        expectEqual(h.shows(id(11), "chores"), "Two Three Tb Tc Ta")
        h.editor.transact { $0.sendToBack(id(42)) }
        h.settleFormulas()
        expectEqual(h.shows(id(11), "chores"), "Tc Two Three Tb Ta")
        h.rename(id(41), "Sb")
        h.settleFormulas()
        expectEqual(h.shows(id(11), "chores"), "Tc Two Three Ta")
        expectRight(h)
    },
    test("a list that goes by every shape is asked only of those a change wrote, or put elsewhere") {
        let h = try shop()
        h.give("count({chore[caption^=T]}) + count({chore})", in: "all", of: id(11))
        h.editor.transact { $0.insert(record(id(40), Corral(CGRect(x: 500, y: 0, width: 300, height: 300)))) }
        h.settleFormulas()
        let before = h.formulas.work
        h.rename(id(20), "Uno")
        h.editor.transact { $0.setContainer(id(20), to: id(40)) }
        h.settleFormulas()
        expectEqual(h.formulas.work.wholeLists - before.wholeLists, 0)
        expect(h.formulas.work.lists > before.lists)
        expectRight(h)
    },
    test("a place taken out of another takes what is in it out, with nothing written of either") {
        let h = try places()
        h.editor.transact { $0.setContainer(near, to: far) }
        h.give("count({:scope chore})", in: "held", of: far)
        h.settleFormulas()
        expectEqual(h.shows(far, "held"), "2")
        h.editor.transact { $0.setContainer(near, to: nil) }
        h.settleFormulas()
        expectEqual(h.shows(far, "held"), "1")
        expectRight(h)
    },
    test("what is on a board moves in the file's order with the place whose board it is") {
        let h = try shop()
        h.editor.transact { transaction in for n in [50, 51] { transaction.insert(record(id(n), Pocket(unit))) } }
        for n in [50, 51] { h.editor.transact(on: BoardID(owner: id(n))) { $0.insert(record(id(n + 10), Chore(unit), "In \(n)", of: [id(2)])) } }
        h.give("join({:edge-to(#\(id(2).rawValue.uuidString), sort)}.title, ' ')", in: "few", of: id(10))
        h.give("join({chore[caption^=A]}.title, ' ') & join({chore}.title, ' ')", in: "all", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "few"), "One Two Three In 50 In 51")
        h.editor.transact { $0.sendToBack(id(51)) }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "few"), "In 51 One Two Three In 50")
        expectRight(h)
    },
    test("a shape that is asked what it is called, and after that what it says, leaves nothing to be done") {
        let h = try shop(), reader = id(41)
        h.editor.transact { transaction in
            transaction.insert(record(id(40), Chore(unit), "Loose", ["total": 5]))
            transaction.insert(record(reader, Chore(unit), "Reader"))
        }
        h.settleFormulas()
        h.give("if(1 = 1, {\"Loose\"}) * 2", names: ["\"Loose\"": id(40)], in: "much", of: reader)
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: reader, "much")?.problem?.message, "“if(1 = 1, {\"Loose\"})” is a shape, not a number.")
        expectRight(h)
    },
    test("what waits for the main actor is worked out once that has said, whatever else the change had worked out") {
        let h = try shop()
        h.editor.transact { $0.insert(record(id(40), Tile(unit, label: "Sign"))) }
        h.settleFormulas()
        // What a tile is called is nobody's but the main actor's to say, and each shape's name is asked for a title.
        h.editor.transact { transaction in
            for (shape, formula) in [(10, "count({chore:not(\"Sign\")})"), (11, "unpaid + 1")] {
                transaction.update(inFile: id(shape)) { $0[FormulasProperty.self] = ShapeFormulas(["sum": KeptFormula(FormulaText(formula))]) }
            }
        }
        h.settleFormulas()
        expectEqual([10, 11].map { h.shows(id($0), "sum") }, ["8", "2"])
        expectRight(h)
    },
    test("a shape whose own edge leads nowhere any more is found by what it is asked of itself") {
        let h = try shop()
        h.editor.transact { $0.update(inFile: id(20)) { $0[Flagged.self] = true } }
        h.give("count({:scope:dangling(flag)})", in: "lost", of: id(20))
        h.settleFormulas()
        expectEqual(h.shows(id(20), "lost"), "0")
        h.editor.transact { $0.delete(inFile: [id(2)]) }
        h.settleFormulas()
        expectEqual(h.shows(id(20), "lost"), "1")
        expectRight(h)
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(20), "lost"), "0")
        expectRight(h)
    },
    test("an arrow whose end goes dangles, with nothing written of the arrow") {
        let h = try shop()
        h.give("count({link:dangling(wire)})", in: "loose", of: id(11))
        h.settleFormulas()
        expectEqual(h.shows(id(11), "loose"), "0")
        h.editor.transact { $0.delete(inFile: [id(21)]) }
        h.settleFormulas()
        expectRight(h)
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(11), "loose"), "0")
        expectRight(h)
        h.link(id(60), from: id(20), to: id(99))
        h.settleFormulas()
        expectEqual(h.shows(id(11), "loose"), "1")
        h.editor.transact { $0.insert(record(id(99), Chore(unit), "Late")) }
        h.settleFormulas()
        expectEqual(h.shows(id(11), "loose"), "0", "its end is there now")
        expectRight(h)
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(11), "loose"), "1")
        expectRight(h)
    },
    test("an arrow at a shape that stands for others is at each of them, whatever says which those are") {
        let h = try shop()
        let buoy = id(50), reader = id(11)
        h.editor.transact { $0.insert(record(buoy, Buoy(unit, for: [id(10)]))) }
        h.link(id(51), from: id(20), to: buoy)
        h.link(id(52), from: buoy, to: id(21))
        h.give("count(incoming)", in: "in", of: id(22))
        h.give("count(incoming)", in: "in", of: buoy)
        h.give("to.title & from.title", in: "ends", of: id(51))
        h.give("join(to.title, ' ')", in: "ends", of: id(52))
        h.give("count({link:not(:ends-at(\"Three\"))})", in: "other", of: reader)
        h.give("join(from.title, ' ')", in: "starts", of: id(52))
        h.settleFormulas()
        expectEqual(h.shows(id(51), "ends"), "AcmeOne")
        @MainActor func stands(for shapes: [ShapeID]) {
            h.editor.transact { $0.update(inFile: buoy, as: Buoy.self) { $0.props.stands = shapes.map(Citation.init) } }
            h.settleFormulas()
            expectRight(h, "for \(shapes.count)")
        }
        let others = h.shows(reader, "other")
        stands(for: [id(22)])
        expectEqual(h.shows(id(51), "ends"), "ThreeOne")
        expectEqual(h.shows(id(22), "in"), "1")
        expect(h.shows(reader, "other") != others, "an arrow nothing was written of ends there now")
        stands(for: [id(10), id(22)])
        expectEqual(h.shows(id(52), "starts"), "Acme Three")
        // One it can't stand for is none of them, and with none an arrow at it is at the buoy itself.
        h.editor.transact { $0.update(inFile: id(22)) { $0[Flagged.self] = true } }
        h.settleFormulas()
        expectEqual(h.shows(id(52), "starts"), "Acme")
        expectRight(h)
        h.editor.transact { $0.delete(inFile: [id(10)]) }
        h.settleFormulas()
        expectEqual(h.shows(buoy, "in"), "1")
        expectRight(h)
    },
    test("a shape that stands for what somebody says later is read through once they say, with no commit") {
        let h = try shop(), buoy = id(50)
        h.editor.transact { $0.insert(record(buoy, Buoy(unit), "Whoever")) }
        h.editor.transact { $0.update(inFile: buoy, as: Buoy.self) { $0.props.asks = "the third" } }
        h.link(id(51), from: id(10), to: buoy)
        h.give("count(incoming)", in: "in", of: id(22))
        h.settleFormulas()
        expectEqual(h.shows(id(22), "in"), "0")
        h.editor.topology?.provide([buoy: ProvidedForwarding(key: ForwardingKey("the third"), shapes: [id(22)], revision: 1)])
        // With no timer to fire: what waits for the edges to settle waits for this.
        spinRunLoop(until: { h.editor.topology?.isSettling == false }, timeout: 10)
        expectEqual(h.shows(id(22), "in"), "1")
        h.editor.topology?.provide([buoy: ProvidedForwarding(key: ForwardingKey("the third"), shapes: [id(21)], revision: 2)])
        h.settleFormulas()
        expectEqual(h.shows(id(22), "in"), "0")
    },
    test("what a formula no longer goes by leaves room for what it goes by next, however often it is written again") {
        let h = try shop()
        h.settleFormulas()
        @MainActor func writeAgain() {
            h.recast(id(1), "averageOrder", "avg({chore:edge-to(:scope, wire)}.total) + sum({chore:east}.weight)")
            h.recast(id(2), "share", "total / sum(placed by.incoming.total) * 100")
            h.settleFormulas()
            h.recast(id(1), "averageOrder", "avg(orders.total) + count({chore}[title != 'One'])")
            h.recast(id(2), "share", "total / sum(placed by.orders.total) * 100")
            h.settleFormulas()
        }
        for _ in 0 ..< 2 { writeAgain() }
        let kept = try require(h.formulas.rowsKept)
        for _ in 0 ..< 10 { writeAgain() }
        // Where a run was stopped, and what was let go of by then, says how many it takes at most: never as many again.
        let now = try require(h.formulas.rowsKept)
        expect(now < kept + kept / 2, "\(kept) rows, then \(now)")
        expectRight(h)
    },
    test("what was let go of as nothing read it is found anew once something does") {
        let h = try shop(), texts = ["weighed": "count({chore}.weight)", "chores": "count({chore})"]
        for round in 0 ..< 3 {
            for (slot, text) in texts { h.give(text, in: slot, of: id(11)) }
            h.recast(id(1), "averageOrder", "avg(orders.nope)")
            h.settleFormulas()
            expect(h.shows(id(11), "weighed").hasPrefix("!"), "nobody has one")
            expect(h.formulas.problem(ofGiver: id(1), "averageOrder") != nil, "in round \(round)")
            h.editor.transact { $0.insert(record(id(71), Chore(unit), "Box", ["weight": 2])) }
            h.settleFormulas()
            expectEqual(h.shows(id(11), "weighed"), "1")
            expectRight(h, "in round \(round)")
            h.editor.transact { $0.delete(inFile: [id(71)]) }
            h.settleFormulas()
            expectRight(h, "in round \(round), with it gone")
            for slot in texts.keys { h.give(nil, in: slot, of: id(11)) }
            h.recast(id(1), "averageOrder", "avg(orders.total)")
            h.settleFormulas()
            expect(h.formulas.problem(ofGiver: id(1), "averageOrder") == nil)
        }
    },
    test("where nothing lands, another day and another formula of a type's are there as soon as they are asked for") {
        let h = try shop(), clock = Clock()
        h.give("today", in: "now", of: id(10))
        let picture = try still(h, today: { clock.day }), formulas = try require(picture.formulas)
        var told: [[ShapeID: Set<String>]] = []
        let first = picture.shows(id(10), "now")
        clock.day = decemberDay.later(1)
        formulas.dayMayHaveChanged()
        expect(picture.shows(id(10), "now") != first, "the day after \(first)")
        expectEqual(formulas.problem(ofGiver: id(1), "averageOrder"), nil)
        formulas.onChange { told.append($0.slots) }
        picture.transact { $0.update(inFile: id(1)) { record in
            guard let place = record[Recipes.self]?.fields.firstIndex(where: { $0.key == "averageOrder" }) else { return }
            record[Recipes.self]?.fields[place].formula = "avg(orders.nope)"
        } }
        expect(told.contains { $0[id(1)]?.contains("averageOrder") == true }, "\(told)")
        expect(formulas.problem(ofGiver: id(1), "averageOrder") != nil)
    },
    test("a formula being written goes by the names the file has as it is written") {
        let h = try shop(), key = try require(h.formulas.key(of: try require(h.editor.file.record(id(11))))), crate = id(70)
        let text = FormulaText("count({chore}.Heft)", order: .labelsFirst)
        h.settleFormulas()
        // Until what came last has been taken in, the names are read off the file.
        h.formulas.cutsRuns = { 0 }
        h.type(1, in: "total", of: id(20))
        expect(h.formulas.problem(with: text, for: key) != nil, "nobody has one")
        h.editor.transact { $0.insert(record(id(71), Chore(unit), "Box", ["heft": 2])) }
        expect(h.formulas.problem(with: text, for: key) == nil, "before anything is worked out")
        h.editor.transact { $0.delete(inFile: [id(71)]) }
        expect(h.formulas.problem(with: text, for: key) != nil)
        expectEqual(h.formulas.bound(text, for: key).text, "count({chore}.Heft)")
        h.editor.transact { $0.insert(type(crate, "Crate", [field("weight", .number, "Heft")])) }
        expect(h.formulas.problem(with: text, for: key) == nil)
        expectEqual(h.formulas.bound(text, for: key).text, "count({chore}.weight)")
        h.relabel(crate, "weight", "Load")
        expect(h.formulas.problem(with: text, for: key) != nil)
        let next = FormulaText("count({chore}.Load)", order: .labelsFirst)
        expectEqual(h.formulas.bound(next, for: key).text, "count({chore}.weight)")
        // Asked as a change is delivered, before whoever gives the names has said that they are others, it is asked again after.
        var early: String?
        let following = h.editor.topology?.follow { [weak h] _ in
            h?.editor.onceSettled { if let h, early == nil { early = h.formulas.bound(next, for: key).text } }
        }
        h.editor.transact { transaction in
            transaction.insert(record(id(72), Link(from: id(20), to: id(21))))
            transaction.update(inFile: crate) { $0[Recipes.self]?.fields[0].label = "Burden" }
        }
        expectEqual(early, "count({chore}.weight)", "as it was")
        expect(h.formulas.problem(with: next, for: key) != nil)
        _ = following
    },
    test("a word that goes by what types are called is asked again as one is renamed, where nothing it went by was written") {
        let h = try shop()
        h.give("count({:edge-to(:scope, wire):kin})", in: "kin", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "kin"), "0")
        h.rename(id(2), "An order")
        h.settleFormulas()
        expectEqual(h.shows(id(10), "kin"), "2")
        expectRight(h)
    },
    test("a shape that is there already and is given a type, or loses it, is found by what it is of, which no fact of the types says") {
        let h = try shop(), mirror = Mirror(h), order = id(2).rawValue.uuidString
        h.give("count({:is-of(#\(order))})", in: "all", of: id(10))
        h.give("count({:edge-to(:scope, wire):is-of(*)})", in: "few", of: id(10))
        h.give("count({link:is-of(\"Placed by\"):ends-at(:scope)})", in: "placed", of: id(10))
        // One nothing is known of yet, an order of a type the order's type is of, and an arrow.
        h.editor.transact { $0.insert(record(id(23), Chore(unit), "Four")) }
        h.link(id(33), from: id(23), to: id(10))
        h.settleFormulas()
        @MainActor func says(_ all: String, _ few: String, _ placed: String, _ what: String, line: UInt = #line) {
            h.settleFormulas()
            expectEqual(["all", "few", "placed"].map { h.shows(id(10), $0) }, [all, few, placed], what, line: line)
            expectEqual(mirror.missed(h), [], what, line: line)
            expectRight(h, what, line: line)
        }
        says("3", "2", "2", "a note of no type, and an arrow of none")
        h.make(id(23), of: [id(2)])
        says("4", "3", "2", "the note is an order now")
        h.make(id(33), of: [id(3)])
        says("4", "3", "3", "and its arrow says who placed it")
        h.make(id(20), of: [])
        says("3", "2", "3", "another is none any more")
        h.editor.undo()
        says("4", "3", "3", "and is one again")
        // Of a type that is made of the type asked for: what others say of them, which the types' facts do.
        h.make(id(11), of: [id(1)])
        h.make(id(1), of: [id(2)])
        says("7", "3", "3", "a customer is an order: the type, and both customers")
        h.make(id(1), of: [])
        says("4", "3", "3", "and is not")
    },
    test("a word that goes by shapes no edge leads to is asked again as one of them says something else") {
        let h = try shop()
        h.give("count({:edge-to(:scope, wire):namesake})", in: "few", of: id(10))
        h.give("count({chore:namesake})", in: "all", of: id(10))
        h.settleFormulas()
        expectEqual([h.shows(id(10), "few"), h.shows(id(10), "all")], ["0", "3"], "a type is a chore too")
        h.rename(id(3), "One")
        h.settleFormulas()
        expectEqual([h.shows(id(10), "few"), h.shows(id(10), "all")], ["1", "4"])
        h.rename(id(3), "Three")
        h.settleFormulas()
        expectEqual([h.shows(id(10), "few"), h.shows(id(10), "all")], ["0", "4"])
        expectRight(h)
    },
    test("a query about a shape that went is asked again once the shape is back, though it could not be asked meanwhile") {
        let h = try shop()
        h.give("count({link:ends-at(:scope)})", in: "in", of: id(10))
        h.give("{\"Acme\"}.in + 1", in: "more", of: id(11))
        h.settleFormulas()
        expectEqual(h.shows(id(11), "more"), "3")
        h.editor.transact { $0.delete(inFile: [id(10)]) }
        h.settleFormulas()
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(11), "more"), "3")
        expectRight(h)
    },
    test("so it is where a run was stopped in between") {
        for steps in 0 ..< 40 {
            let h = try shop()
            h.give("count({link:ends-at(:scope)})", in: "in", of: id(10))
            h.settleFormulas()
            h.formulas.cutsRuns = { steps }
            h.editor.transact { $0.delete(inFile: [id(10)]) }
            h.scheduler.advance(by: .zero)
            h.editor.undo()
            h.formulas.cutsRuns = nil
            h.settleFormulas()
            expectEqual(h.shows(id(10), "in"), "2", "after \(steps)")
        }
    },
    test("a loop is whole wherever the run that came by it was stopped") {
        for steps in 0 ..< 40 {
            let h = try plan()
            h.settleFormulas()
            h.formulas.cutsRuns = { steps }
            h.link(id(23), from: id(12), to: id(10))
            h.scheduler.advance(by: .zero)
            h.formulas.cutsRuns = nil
            h.settleFormulas()
            expectEqual([10, 11, 12, 13].map { h.formulas.answer(of: id($0), "ends")?.problem?.short ?? "" }, ["loops", "loops", "loops", "waits for Test"], "after \(steps)")
        }
    },
    test("a title a formula reads is what the shape is called now") {
        let h = try shop()
        h.give("join(orders.title, ' ')", in: "called", of: id(10))
        h.give("placed by", in: "whose", of: id(20))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "called"), "One Two")
        h.rename(id(20), "First")
        h.rename(id(10), "Apex")
        h.settleFormulas()
        expectEqual(h.shows(id(10), "called"), "First Two")
        expectEqual(h.shows(id(20), "whose"), "Apex")
        expectRight(h)
    },
    test("a name is somebody's from when a type has it until that type goes, though no shape is of the type") {
        let h = try shop(), crate = id(70)
        h.give("count({chore}.weight)", in: "weighed", of: id(10))
        h.settleFormulas()
        let wrong = h.shows(id(10), "weighed")
        expect(wrong != "0")
        h.editor.transact { $0.insert(type(crate, "Crate", [field("weight")])) }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "weighed"), "0")
        expectRight(h)
        h.editor.transact { $0.delete(inFile: [crate]) }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "weighed"), wrong)
        expectRight(h)
        // So it is while some shape has a value of its own called so.
        h.editor.transact { $0.insert(record(id(71), Chore(unit), "Box", ["weight": 2])) }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "weighed"), "1")
        h.editor.transact { $0.delete(inFile: [id(71)]) }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "weighed"), wrong)
        expectRight(h)
    },
    test("a value that is of another kind somewhere else is no slip any more, and is one again once it isn't") {
        let h = try shop(), crate = id(70)
        h.recast(id(2), "share", "count({chore}[region = 'Nowhere'])")
        h.settleFormulas()
        let slip = h.formulas.problem(ofGiver: id(2), "share")
        expect(slip != nil, "no choice of a region is called so")
        expectRight(h)
        h.editor.transact { $0.insert(type(crate, "Crate", [field("region", .text)])) }
        h.settleFormulas()
        expect(h.formulas.problem(ofGiver: id(2), "share") == nil, "some shape may say anything there")
        expectRight(h)
        h.editor.transact { $0.delete(inFile: [crate]) }
        h.settleFormulas()
        expectEqual(h.formulas.problem(ofGiver: id(2), "share"), slip)
        expectRight(h)
    },
    test("what is typed that its field does not take is nothing to whoever reads it") {
        let h = try shop()
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        h.type("lots", in: "total", of: id(20))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "64")
        expectRight(h)
        h.type(96, in: "total", of: id(20))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "80")
    },
    test("a shape that a word says something else of is asked of again, in a list that goes by every shape") {
        let h = try shop()
        h.editor.transact { $0.insert(record(id(40), Chore(unit, estimate: 2), "Dune")) }
        h.give("count({chore:heavy})", in: "heavy", of: id(11))
        h.settleFormulas()
        expectEqual(h.shows(id(11), "heavy"), "0")
        h.editor.transact { $0.update(inFile: id(40), as: Chore.self) { $0.props.estimate = 8 } }
        h.settleFormulas()
        expectEqual(h.shows(id(11), "heavy"), "1")
        expectRight(h)
    },
    test("several shapes one change moves are each asked of, and where others may have changed with them so is every one") {
        let h = try places()
        h.give("join({chore[caption^=A]}.title, ' ')", in: "chores", of: reader)
        h.give("count({corral:has(> chore)})", in: "holding", of: reader)
        for (n, title) in [(40, "A1"), (41, "A2"), (42, "A3"), (43, "A4")] { h.editor.transact { $0.insert(record(id(n), Chore(unit), title)) } }
        h.settleFormulas()
        expectEqual(h.shows(reader, "chores"), "A1 A2 A3 A4")
        h.editor.transact { transaction in
            transaction.bringToFront(id(41))
            transaction.bringToFront(id(40))
            transaction.sendToBack(id(43))
        }
        h.settleFormulas()
        expectEqual(h.shows(reader, "chores"), "A4 A3 A2 A1")
        h.editor.transact { transaction in
            transaction.bringToFront(far)
            transaction.setContainer(inNear, to: nil)
        }
        h.settleFormulas()
        expectEqual(h.shows(reader, "holding"), "1")
        expectRight(h)
    },
    test("an arrow on a place's board is not among what is inside it, and one to a shape that is nowhere leads to none") {
        let h = try places(), pocket = id(60)
        h.editor.transact { $0.insert(record(pocket, Pocket(unit), "Pocket")) }
        h.editor.transact(on: BoardID(owner: pocket)) { transaction in
            transaction.insert(record(id(61), Chore(unit), "Under"))
            transaction.insert(record(id(62), Chore(unit), "Beside"))
            transaction.insert(record(id(63), Link(from: id(61), to: id(62))))
        }
        h.link(id(64), from: reader, to: id(99))
        h.give("count(inside)", in: "held", of: pocket)
        h.give("count(outgoing)", in: "out", of: reader)
        h.give("to.title", in: "end", of: id(64))
        h.settleFormulas()
        expectEqual(h.shows(pocket, "held"), "2")
        expectEqual(h.shows(reader, "out"), "0")
        expectRight(h)
        h.editor.transact { $0.insert(record(id(99), Chore(unit), "Late")) }
        h.settleFormulas()
        expectEqual(h.shows(reader, "out"), "1")
        expectEqual(h.shows(id(64), "end"), "Late")
        expectRight(h)
    },
    test("another file put in place is read for all that was read of the one before") {
        @MainActor func file(_ isOther: Bool) throws -> EditorHarness {
            let h = try places(), plan = id(60), loose = id(61)
            h.editor.transact { transaction in
                transaction.insert(isOther ? record(plan, Corral(unit), "Plan") : record(plan, Chore(unit), "Plan"))
                transaction.insert(type(id(64), "Kind", []))
                transaction.insert(record(loose, Chore(unit), "Loose", ["cost": isOther ? 7 : 5]))
                if isOther {
                    transaction.setContainer(loose, to: plan)
                    transaction.insert(record(id(62), Chore(unit), "Crate", ["weight": 2]))
                    transaction.insert(record(id(63), Link(from: reader, to: loose)))
                    // Its type of edge can be asked of only where the file has one.
                    transaction.insert(record(id(65), Chore(unit), "Marked", of: [id(64)]))
                    transaction.update(id(65)) { $0[Flagged.self] = true }
                }
            }
            h.give("count({chore:inside(\"Plan\")})", in: "planned", of: reader)
            h.give("{#\(loose.rawValue.uuidString)}.cost", in: "cost", of: reader)
            h.give("count({chore}.weight)", in: "weighed", of: reader)
            h.give("count(outgoing)", in: "out", of: reader)
            h.give("count({:edge-to(*, flag)})", in: "marked", of: reader)
            return h
        }
        let h = try file(false), other = try file(true).editor.file, slots = ["planned", "cost", "weighed", "out", "marked"]
        h.settleFormulas()
        let before = slots.map { h.shows(reader, $0) }, first = h.editor.file
        expectEqual([before[1], before[3]], ["5", "0"])
        h.editor.replaceFile(with: other)
        h.settleFormulas()
        expectEqual(slots.map { h.shows(reader, $0) }, ["1", "7", "1", "1", "1"])
        expectRight(h)
        h.editor.replaceFile(with: first)
        h.settleFormulas()
        expectEqual(slots.map { h.shows(reader, $0) }, before)
        expectRight(h)
    },
    test("what is inside a place is what is seen there: no board is opened, and what stands for a shape adds none of it") {
        let h = try places()
        let pocket = id(60)
        h.editor.transact { transaction in
            transaction.insert(record(pocket, Pocket(unit), "Pocket", in: near))
            transaction.insert(record(id(61), Buoy(unit, for: [inFar]), "For Two", in: near))
        }
        h.editor.transact(on: BoardID(owner: pocket)) { $0.insert(record(id(62), Chore(unit), "Under", ["cost": 100])) }
        h.type(3, in: "cost", of: inNear)
        h.type(40, in: "cost", of: inFar)
        h.give("sum(inside.cost)", in: "total", of: near)
        h.give("sum({chore:inside(:scope)}.cost)", in: "under", of: near)
        h.settleFormulas()
        expectEqual(h.shows(near, "total"), "3")
        expectEqual(h.shows(near, "under"), "103", "a query goes all the way down")
        h.type(7, in: "cost", of: pocket)
        h.settleFormulas()
        expectEqual(h.shows(near, "total"), "10", "the card has one of its own")
        expectRight(h)
    },
])

/// Two places, each holding a chore, and a chore beside them.
private let near = id(50), far = id(51), inNear = id(52), inFar = id(53), reader = id(54)

@MainActor private func places() throws -> EditorHarness {
    try EditorHarness(plugins: goods(), file: CanvasFile(root: CanvasDocument(shapes: [
        record(near, Corral(unit), "Near"), record(far, Corral(unit), "Far"),
        record(inNear, Chore(unit), "One", in: near), record(inFar, Chore(unit), "Two", in: far),
        record(reader, Chore(unit), "Reader"),
    ])))
}

@MainActor let meanwhileTests = Suite("Kept answers, what comes while a run is away", [
    test("a day that turns once the run has ended, and before it is home, is the day answers are of") {
        let clock = Clock(), h = try shop(today: { clock.day })
        h.settleFormulas()
        h.sendAway { h.give("today + 1", in: "tomorrow", of: id(10)) }
        clock.day = decemberDay.later(1)
        h.formulas.dayMayHaveChanged()
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "tomorrow")?.value, .day(decemberDay.later(2)))
    },
    test("a shape that moves while a run that goes by where shapes are is away is where it is") {
        let h = try shop()
        h.settleFormulas()
        h.sendAway { h.give("count({chore:east})", in: "east", of: id(10)) }
        h.editor.transact { $0.moveBox(id(20), to: CGPoint(x: 900, y: 0)) }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "east"), "1")
        expectRight(h)
    },
    test("what was on its way to a shape that went is there when it is back") {
        let h = try bigShop(customers: 20, orders: 1_500), orders = (0 ..< 1_500).map { id(10_000 + $0) }
        h.settleFormulas()
        // Whoever hears of them takes up what there is of a turn, so a few land at a time on a machine of any speed.
        h.formulas.onChange { _ in
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            while clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start < 5_000_000 {}
        }
        h.recast(id(2), "share", "total + 1")
        // Home, with some landed and some not.
        @MainActor func landed(_ order: ShapeID) -> Bool { h.formulas.answer(of: order, "share")?.value == .number(Double((orders.firstIndex(of: order) ?? 0) % 97 + 1)) }
        var left: ShapeID?
        spinRunLoop(until: {
            h.wait(200)
            guard orders.contains(where: landed) else { return !h.formulas.isBusy }
            left = orders.first { !landed($0) }
            return true
        }, timeout: 10)
        expect(left != nil, "all landed in one turn")
        // It goes, and is back, while a run for something else has been sent away: what that comes to says nothing of it.
        h.formulas.cutsRuns = { 0 }
        h.give("1 + 1", in: "two", of: id(1_000))
        h.formulas.cutsRuns = nil
        h.wait(200)
        let order = try require(orders.first { !landed($0) })
        h.editor.transact { $0.delete(inFile: [order]) }
        h.editor.undo()
        h.settleFormulas()
        expect(landed(order), h.shows(order, "share"))
        expectEqual(orders.filter { !landed($0) }, [])
    },
    test("a word that names may have changed, and somebody who asks, are heard once the run is home") {
        let h = try shop()
        h.settleFormulas()
        h.sendAway { h.give("1 + 1", in: "two", of: id(10)) }
        h.formulas.namesDidChange()
        h.settleFormulas()
        expect(!h.formulas.isBusy)
        expectEqual(h.shows(id(10), "two"), "2")

        // It asks before the run, which has ended by then, is home: both wait for the main actor, and it came first.
        var told: FormulaEvaluation?
        let asking = Task { @MainActor [formulas = h.formulas] in told = await formulas.working(FormulaText("count(orders)"), filling: "n", on: id(10)) }
        h.sendAway { h.give("1 + 2", in: "two", of: id(10)) }
        spinRunLoop(until: { told != nil }, timeout: 10)
        expectEqual(told?.value, .number(2))
        asking.cancel()
    },
    test("names that change and change back while the run that asks for them is away are what they are at last") {
        let h = try shop(), both = FormulaNamesKey([id(2), id(1)])
        h.settleFormulas()
        // Asked for before the run has them.
        h.sendAway {
            h.editor.transact { $0.insert(record(id(40), Chore(unit), "Both", of: [id(2), id(1)], ["total": 8])) }
            expect(h.formulas.names(for: both) != nil)
            h.recast(id(2), "share", "total * 2")
        }
        // Heard once the run has been told the names, and before it is home.
        DispatchQueue.main.async { MainActor.assumeIsolated { h.recast(id(2), "share", "total / sum(placed by.orders.total) * 100") } }
        h.settleFormulas()
        expectRight(h)
    },
    test("a shape that has gone is never among what is told") {
        let h = try shop()
        var gone: [ShapeID] = []
        h.formulas.onChange { [unowned editor = h.editor] change in gone += change.slots.keys.filter { editor.file.record($0) == nil } }
        h.settleFormulas()
        h.give("cost +", in: "fee", of: id(20))
        h.recast(id(2), "share", "total +")
        h.settleFormulas()
        h.editor.transact { $0.delete(inFile: [id(10), id(20)]) }
        h.settleFormulas()
        h.editor.transact { $0.delete(inFile: [id(2)]) }
        h.settleFormulas()
        let file = h.editor.file
        h.editor.undo()
        h.settleFormulas()
        h.editor.replaceFile(with: file)
        h.settleFormulas()
        expectEqual(gone, [])
    },
    test("what was typed before another file is put in place is typed no longer, from then on") {
        let h = try shop(), file = h.editor.file
        h.type(7, in: "averageOrder", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "nothing")
        h.formulas.cutsRuns = { 0 }
        h.editor.replaceFile(with: file)
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        h.formulas.cutsRuns = nil
        h.settleFormulas()
        expectRight(h)
    },
    test("a shape another file hasn't has no answers from then on, and one it calls something else is told of by that") {
        let h = try shop()
        h.give("{#\(id(10).rawValue.uuidString)}.owes + 1", in: "more", of: id(11))
        h.give("missing one", in: "owes", of: id(10))
        h.settleFormulas()
        expect(h.shows(id(11), "more").contains("Acme"), h.shows(id(11), "more"))
        let mirror = Mirror(h)
        let other = try EditorHarness(plugins: goods(), file: h.editor.file)
        other.rename(id(10), "Apex")
        other.editor.transact { $0.delete(inFile: [id(20)]) }
        h.formulas.cutsRuns = { 0 }
        h.editor.replaceFile(with: other.editor.file)
        expectEqual(h.formulas.answers(of: id(20)), [:])
        expect(h.shows(id(11), "more").contains("Apex"), h.shows(id(11), "more"))
        expect(mirror.slots[id(11)]?.contains("more") == true, "\(mirror.slots)")
        h.formulas.cutsRuns = nil
        h.settleFormulas()
        expectRight(h)
    },
    test("a shape another file brings back has its answers again, from then on") {
        let h = try shop(), file = h.editor.file
        h.settleFormulas()
        let mirror = Mirror(h)
        h.formulas.cutsRuns = { 0 }
        h.editor.transact { $0.delete(inFile: [id(10)]) }
        expectEqual(h.shows(id(10), "averageOrder"), "nothing")
        h.editor.replaceFile(with: file)
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        h.formulas.cutsRuns = nil
        h.settleFormulas()
        expectEqual(mirror.slots[id(10)], ["averageOrder", "unpaid", "big", TintFormulas.kept])
        expectRight(h)
    },
    test("what is typed over an answer is told of before anything is worked out, and so is its going") {
        let h = try shop()
        h.settleFormulas()
        let mirror = Mirror(h)
        h.formulas.cutsRuns = { 0 }
        for value: JSONValue? in [7, nil] {
            mirror.forget()
            h.type(value, in: "averageOrder", of: id(10))
            expectEqual(mirror.slots[id(10)], ["averageOrder"])
        }
        expectEqual(h.shows(id(10), "averageOrder"), "48")
        h.formulas.cutsRuns = nil
        h.settleFormulas()
        expectRight(h)
    },
    test("an answer that comes home to a slot something was typed in meanwhile doesn't show") {
        let h = try shop()
        h.settleFormulas()
        var shown: [String] = []
        h.formulas.onChange { [unowned h] _ in shown.append(h.shows(id(10), "averageOrder")) }
        h.sendAway { h.recast(id(1), "averageOrder", "sum(orders.total)") }
        shown = []
        h.type(7, in: "averageOrder", of: id(10))
        h.settleFormulas()
        expect(!shown.isEmpty && shown.allSatisfy { $0 == "nothing" }, "\(shown)")
        h.type(nil, in: "averageOrder", of: id(10))
        h.settleFormulas()
        expectEqual(h.shows(id(10), "averageOrder"), "96")
        expectRight(h)
    },
])
