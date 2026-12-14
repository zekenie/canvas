import Canvas
import CanvasTesting
import Foundation
import Queries
import QueryLanguage
import TestKit
import Topology

// A walk from row to row (`LayeredWalk`): an edge's end may be at a row of a shape, and a row that stands alone (a docket's, as
// an API's endpoint) is a place of its own, which a path comes in at and goes on from, while one that is read with its shape (a
// roster's, as a table's column) is its shape, and the edges at it are followed only from the start or from a shape come to along
// another such. Dockets, rosters and chores joined by straps, each a wire from its start's row to its end's.

/// Straps emit a wire from what their start is bound to, to what their end is, with each end's part.
@MainActor private func strapWires() -> Contributor {
    Contributor(id: "strap-wires") { registrar in
        registrar.edges(Strap.self) { record, _, sink in
            guard let strap = record.typed(as: Strap.self)?.props, let from = strap.from, let to = strap.to else { return }
            sink.emit(WireEdge.id, from: from.shape, to: to.shape, fromPart: from.part, toPart: to.part)
        }
    }
}

/// Rows by their names, off the main actor: a docket's stand alone, as its `parts(of:)` says, and a roster's don't.
@MainActor private func rowNames() -> Contributor {
    Contributor(id: "row-names") { registrar in
        registrar.queryPartNames(of: Docket.kind, standAlone: { _, _ in true }) { record, part in
            record.typed(as: Docket.self)?.props.rows.first { $0.id == part }?.name
        }
        registrar.queryPartNames(of: Roster.kind) { record, part in record.typed(as: Roster.self)?.props.rows.first { $0.id == part }?.name }
    }
}

/// Every shape's rows: a row's id is its shape's own, so the same three serve them all.
private let a = RosterRow(name: "a"), b = RosterRow(name: "b"), c = RosterRow(name: "c")

private func at(_ shape: Int, _ row: RosterRow? = nil) -> PartAddress { PartAddress(id(shape), part: row?.id) }
private func docket(_ n: Int) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id(n), Docket(unit, rows: [a, b, c]))) }
private func roster(_ n: Int) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id(n), Roster(unit, rows: [a, b, c]))) }
private func strap(_ n: Int, _ from: PartAddress, _ to: PartAddress) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id(n), Strap(from: from, to: to))) }
/// A pill that stands for a row of a shape, or (none given) the shape.
private func pill(_ n: Int, for place: PartAddress) -> AnyShapeRecord {
    AnyShapeRecord(ShapeRecord(id: id(n), Proxy(unit, stands: [Citation(place.shape)], row: place.part)))
}

/// The step an arrow's light takes: along wires, and out of a pill to what it stands for; and the wires it runs.
private let down = ":edge-from(:scope, wire|stands-for), :end-of(:scope, wire)", downWires = ":starts-at(:scope, wire)"
private let up = ":edge-to(:scope, wire|stands-for), :start-of(:scope, wire)", upWires = ":ends-at(:scope, wire)"

/// `shapes`, and a strap for each of `wires`, the k-th (from 0) with id 100 + k.
@MainActor private func harness(_ shapes: [AnyShapeRecord], _ wires: [(PartAddress, PartAddress)]) throws -> EditorHarness {
    let straps = wires.enumerated().map { strap(100 + $0.offset, $0.element.0, $0.element.1) }
    return try EditorHarness(plugins: queryPlugins(more: [DocketsPlugin(), RostersPlugin(), StrapsPlugin(), StandInsPlugin(), strapWires(), rowNames()]),
                             file: CanvasFile(root: CanvasDocument(shapes: shapes + straps)))
}

@MainActor private func walked(_ start: PartAddress, upward: Bool = false, on h: EditorHarness, file: StaticString = #fileID,
                              line: UInt = #line) throws -> QueryReach {
    let request = QueryReachRequest(step: upward ? up : down, between: upward ? upWires : downWires, start: start)
    return try reaching([request], on: h, file: file, line: line)[0].get()
}

extension QueryReach {
    /// The rows come in at, each with its hop.
    fileprivate var rows: [PartAddress: Int] { Dictionary(zip(parts, partHops), uniquingKeysWith: { first, _ in first }) }
    /// The shapes met, each with its hop.
    fileprivate var shapeHops: [Int: Int] { met.mapValues(\.hop) }
}

/// The board a request is followed over. Dockets 1 (a shop's API: row a refunds an order, row b lists them) and 2 (a payment
/// service's: row a charges, row b refunds), rosters 3 (refunds: its row b is the order's key), 4 (orders: row b, the customer's)
/// and 5 (customers), and chore 6, which asks for a refund. Wires, from 100: the shop's refund calls the service's, and writes
/// refunds; the list reads orders; the two keys; and the chore's.
@MainActor private func story(more: [AnyShapeRecord] = [], _ wires: [(PartAddress, PartAddress)] = []) throws -> EditorHarness {
    try harness([docket(1), docket(2), roster(3), roster(4), roster(5), chore(id(6), caption: "Ask")] + more,
                [(at(1, a), at(2, b)), (at(1, a), at(3)), (at(1, b), at(4)), (at(3, b), at(4, a)), (at(4, b), at(5, a)), (at(6), at(1, a))] + wires)
}

@MainActor let rowReachTests = Suite("A reach, row to row", [
    test("from a row, its own chain alone: what it calls, at the row called, and what it writes, whose keys are not followed on") {
        let h = try story()
        let refund = try walked(at(1, a), on: h)
        expectEqual(refund.shapeHops, hops([2: 1, 3: 1]), "not orders, which refunds has a key to, nor what the list reads")
        expectEqual(refund.rows, [at(2, b): 1], "the service's refund, not its charge")
        expectEqual(refund.travelled.mapValues(\.hop), hops([100: 1, 101: 1]))
        expectEqual(refund.spared, [])
        let list = try walked(at(1, b), on: h)
        expectEqual(list.shapeHops, hops([4: 1]), "orders, and not the customers it has a key to")
        expectEqual(list.rows, [:], "a roster's rows are read with it")
        expectEqual(try walked(at(1, c), on: h).ids, [], "a row with nothing")
    },
    test("from a shape as a whole, every row's chain; and come to at a row, that row's alone") {
        let h = try story()
        let shop = try walked(at(1), on: h)
        expectEqual(shop.shapeHops, hops([2: 1, 3: 1, 4: 1]), "the key from refunds to orders is not how orders is reached")
        expectEqual(shop.spared, [], "so neither is its wire between them, spared or travelled")
        let asking = try walked(at(6), on: h)
        expectEqual(asking.shapeHops, hops([1: 1, 2: 2, 3: 2]))
        expectEqual(asking.rows, [at(1, a): 1, at(2, b): 2], "in at the shop's refund, and on from it")
    },
    test("from a shape whose rows are read with it, its keys are followed, shape to shape, as from any shape") {
        let h = try story()
        let refunds = try walked(at(3), on: h)
        expectEqual(refunds.shapeHops, hops([4: 1, 5: 2]), "orders by its key, customers by orders'")
        expectEqual(refunds.rows, [:])
        expectEqual(refunds.travelled.mapValues(\.hop), hops([103: 1, 104: 2]))
    },
    test("upstream is the same of what comes in") {
        let h = try story()
        let service = try walked(at(2, b), upward: true, on: h)
        expectEqual(service.shapeHops, hops([1: 1, 6: 2]))
        expectEqual(service.rows, [at(1, a): 1])
        expectEqual(try walked(at(2, a), upward: true, on: h).ids, [], "nothing calls the charge")
        // What reaches orders: refunds by its key, the list, and, on from refunds, what writes it and who asks for that.
        let orders = try walked(at(4), upward: true, on: h)
        expectEqual(orders.shapeHops, hops([3: 1, 1: 1, 6: 3]), "the shop is at the nearest of its rows")
        expectEqual(orders.rows, [at(1, b): 1, at(1, a): 2], "and each row is at its own hop")
        // Customers: orders by the key, then refunds by the next, and the rows that read and write them.
        expectEqual(try walked(at(5), upward: true, on: h).shapeHops, hops([4: 1, 3: 2, 1: 2, 6: 4]))
    },
    test("an edge at a shape as a whole is said of each of its rows: it is followed from any, and leads on to all") {
        // The whole shop watches chore 7; chore 8 points at the whole shop.
        let h = try story(more: [chore(id(7), caption: "Watch"), chore(id(8), caption: "Uses it")], [(at(1), at(7)), (at(8), at(1))])
        expectEqual(try walked(at(1, a), on: h).shapeHops, hops([2: 1, 3: 1, 7: 1]))
        expectEqual(try walked(at(1, c), on: h).shapeHops, hops([7: 1]))
        expectEqual(try walked(at(7), upward: true, on: h).shapeHops, hops([1: 1, 6: 2, 8: 2]), "who asks for any of its rows is upstream of it")
        let uses = try walked(at(8), on: h)
        expectEqual(uses.shapeHops, hops([1: 1, 2: 2, 3: 2, 4: 2, 7: 2]), "come to as a whole: every row's chain")
        expectEqual(uses.rows, [at(2, b): 2], "and no row of it come in at")
        expectEqual(try walked(at(1, c), upward: true, on: h).shapeHops, hops([8: 1]), "what points at the whole points at each row")
    },
    test("a shape come to some other way is gone on from along its keys once a key leads to it, at the hop it had") {
        // Orders 4 is written by the start 3 as a whole at hop 1, and comes to along keys 3 -> 5 -> 4 at hop 2; its own key is to 7.
        let h = try harness([roster(3), roster(4), roster(5), roster(7), chore(id(8))],
                            [(at(3), at(4)), (at(3, b), at(5, a)), (at(5, b), at(4, a)), (at(4, b), at(7, a)), (at(4), at(8))])
        let reach = try walked(at(3), on: h)
        expectEqual(reach.shapeHops, hops([4: 1, 5: 1, 8: 2, 7: 3]), "4 stays at hop 1, and its key is followed from the hop it is come to along one")
        expectEqual(reach.travelled.mapValues(\.hop), hops([100: 1, 101: 1, 104: 2, 103: 3]))
        expectEqual(reach.spared.map(\.carrier), [id(102)], "the key into 4, which was nearer already")
        // Within one hop it doesn't matter which is found first.
        let both = try harness([roster(3), roster(4), roster(7)], [(at(3), at(4)), (at(3, b), at(4, a)), (at(4, b), at(7, a))])
        expectEqual(try walked(at(3), on: both).shapeHops, hops([4: 1, 7: 2]))
    },
    test("from row to row of one shape, and back: the shape started in is not met, its other rows are") {
        // Row a of 1 calls row b of its own, which calls 2, which calls back row c of 1, which writes 3, and row a, where it began.
        let h = try harness([docket(1), docket(2), roster(3)],
                            [(at(1, a), at(1, b)), (at(1, b), at(2, a)), (at(2, a), at(1, c)), (at(1, c), at(3)), (at(2, a), at(1, a)), (at(1, a), at(1, a))])
        let reach = try walked(at(1, a), on: h)
        expectEqual(reach.shapeHops, hops([2: 2, 3: 4]))
        expectEqual(reach.rows, [at(1, b): 1, at(2, a): 2, at(1, c): 3])
        expectEqual(reach.parts, [at(1, b), at(2, a), at(1, c)], "nearest first")
        expectEqual(reach.travelled.mapValues(\.hop), hops([100: 1, 101: 2, 102: 3, 103: 4]))
        expectEqual(reach.spared.map(\.carrier), [id(104)], "back to the start; the row's wire to itself leads nowhere")
        // From the whole of it, its rows were all there to begin with: none is come in at, and the wires between them are spared.
        let whole = try walked(at(1), on: h)
        expectEqual(whole.shapeHops, hops([2: 1, 3: 1]))
        expectEqual(whole.rows, [at(2, a): 1])
        expectEqual(Set(whole.spared.map(\.carrier)), Set([100, 102, 104, 105].map(id)))
    },
    test("a row of a shape come to as a whole before was met with it; in the same hop, both are") {
        // Chore 5 points at docket 1 as a whole, and at docket 2, whose row comes in at row a of 1.
        let h = try harness([docket(1), docket(2), roster(3), chore(id(5))], [(at(5), at(1)), (at(5), at(2, a)), (at(2, a), at(1, a)), (at(1, a), at(3))])
        let later = try walked(at(5), on: h)
        expectEqual(later.shapeHops, hops([1: 1, 2: 1, 3: 2]))
        expectEqual(later.rows, [at(2, a): 1])
        expectEqual(later.spared, [QueryReach.Spared(carrier: id(102), from: QueryReach.End(hop: 1, share: 1), to: QueryReach.End(hop: 1, share: 1))])
        let together = try harness([docket(1), roster(3), chore(id(5))], [(at(5), at(1)), (at(5), at(1, a)), (at(1, a), at(3))])
        let reach = try walked(at(5), on: together)
        expectEqual(reach.shapeHops, hops([1: 1, 3: 2]))
        expectEqual(reach.rows, [at(1, a): 1], "its ring, and the row marked")
    },
    test("shares and ways are the walk's: what reaches a row divides among what that row leads to, and a shape's ways are shapes") {
        // Chore 6 asks for rows a and b of 1. Row a leads to 2 and 3, row b to 3.
        let h = try harness([docket(1), chore(id(2)), chore(id(3)), chore(id(6))], [(at(6), at(1, a)), (at(6), at(1, b)), (at(1, a), at(2)), (at(1, a), at(3)), (at(1, b), at(3))])
        let reach = try walked(at(6), on: h)
        expectEqual(reach.met, [1: Met(hop: 1, ways: 1, share: 1), 2: Met(hop: 2, ways: 1, share: 0.5), 3: Met(hop: 2, ways: 1, share: 1.5)],
                    "both rows lead to 3, a half and a whole, and they are one shape")
        expectEqual(Dictionary(uniqueKeysWithValues: zip(reach.parts, reach.partShares)), [at(1, a): 1, at(1, b): 1])
    },
    test("a pill for a row is that row: gone into it is lit and the walk goes on from the row, and one hovered leads on from it") {
        // The shop's refund points at pill 9, for row b of the service, which calls chore 7; its row a calls 8.
        let h = try harness([docket(1), docket(2), chore(id(7)), chore(id(8)), pill(9, for: at(2, b))],
                            [(at(1, a), at(9)), (at(2, b), at(7)), (at(2, a), at(8))])
        let refund = try walked(at(1, a), on: h)
        expectEqual(refund.shapeHops, hops([2: 1, 9: 1, 7: 2]))
        expectEqual(refund.rows, [at(2, b): 1, at(9, b): 1], "the row, where a pill drawn with the service's rows would show it too")
        expectEqual(try walked(at(9), on: h).shapeHops, hops([2: 1, 7: 2]), "the pill leads to its row, and on from it alone")
        expectEqual(try walked(at(9), on: h).rows, [at(2, b): 1])
        // ⌥: what stands for a row points at it, and not at another row.
        expectEqual(try walked(at(2, b), upward: true, on: h).shapeHops, hops([9: 1, 1: 1]))
        expectEqual(try walked(at(2, a), upward: true, on: h).ids, [])
    },
    test("a pill for a shape whose rows are read with it leads on along its keys, as the shape does, and only from the start") {
        let h = try story(more: [pill(9, for: at(3))], [(at(2, a), at(9))])
        expectEqual(try walked(at(9), on: h).shapeHops, hops([3: 1, 4: 2, 5: 3]), "refunds, then its keys")
        expectEqual(try walked(at(2, a), on: h).shapeHops, hops([3: 1, 9: 1]), "gone into from a row, no further than refunds")
    },
    test(":downstream-of and :upstream-of take a row, and go row to row from a shape as a whole too") {
        let h = try story()
        func row(_ shape: Int, _ row: RosterRow) -> String { "#\(uuid(shape))::part(\(row.id))" }
        expectMatches([
            ":downstream-of(\(row(1, a)), wire)": [2, 3],
            ":downstream-of(\(row(1, b)), wire)": [4],
            ":downstream-of(#\(uuid(1)), wire)": [2, 3, 4],
            ":downstream-of(#\(uuid(6)), wire)": [1, 2, 3],
            ":downstream-of(#\(uuid(3)), wire)": [4, 5],
            ":upstream-of(\(row(2, b)), wire)": [1, 6],
            ":upstream-of(\(row(2, a)), wire)": [],
            ":upstream-of(#\(uuid(4)), wire)": [1, 3, 6],
            // A row read with its shape can start a walk: from its own edge, and on along keys.
            ":downstream-of(\(row(3, b)), wire)": [4, 5],
            ":downstream-of(\(row(3, a)), wire)": [],
            ":upstream-of(\(row(4, a)), wire)": [1, 3, 6],
            "roster:downstream-of(\(row(1, a)))": [3],
        ], on: h)
        // A row's path back to its shape's other rows is a path back to the shape.
        let cycle = try harness([docket(1), docket(2)], [(at(1, a), at(2, a)), (at(2, a), at(1, b))])
        expectMatches([":downstream-of(\(row(1, a)))": [1, 2], ":downstream-of(\(row(1, b)))": []], on: cycle)
    },
    test("a one-hop ask from a row: its edges and the whole shape's, each word the way it reads them, with the rows come in at") {
        let h = try story(more: [chore(id(7), caption: "Watch")], [(at(1), at(7)), (at(1, a), at(2))])
        @MainActor func expectAsk(_ text: String, _ place: PartAddress, _ ids: [Int], _ parts: Set<PartAddress> = [], line: UInt = #line) throws {
            let answer = try batched([QueryMatchRequest(text, steppingFrom: place)], on: h)[0].get()
            expectEqual(answer.ids.map(number), ids, text, line: line)
            expectEqual(Set(answer.parts), parts, text, line: line)
        }
        try expectAsk("\(down), \(downWires)", at(1, a), [2, 3, 7, 100, 101, 106, 107], [at(2, b)])
        try expectAsk("\(down), \(downWires)", at(1, b), [4, 7, 102, 106])
        try expectAsk("\(down), \(downWires)", at(1), [2, 3, 4, 7, 100, 101, 102, 106, 107], [at(2, b)])
        try expectAsk("\(up), \(upWires)", at(2, b), [1, 100, 107], [at(1, a)])
        try expectAsk("\(up), \(upWires)", at(2, a), [1, 107], [at(1, a)])
        try expectAsk(":connected-to(:scope, wire)", at(1, a), [2, 3, 6, 7], [at(2, b)])
        try expectAsk(":between(:scope, roster)", at(1, a), [101])
        try expectAsk(":downstream-of(:scope, wire)", at(6), [1, 2, 3, 7], [at(1, a), at(2, b)])
        // An arrow is a place too: where it ends, and where it starts.
        try expectAsk(down, at(100), [2], [at(2, b)])
        try expectAsk(up, at(100), [1], [at(1, a)])
        // Of the shapes matched alone: the rest of a compound turns some away.
        try expectAsk("roster:edge-from(:scope, wire)", at(1, a), [3])
        // The scope alone is read so: an id's edges are all the shape's, whatever the request is bound to.
        try expectAsk(":edge-from(#\(uuid(1)), wire)", at(1, b), [2, 3, 4, 7])
        // Asked for no rows, it says none.
        var plain = QueryMatchRequest(down, steppingFrom: at(1, a))
        plain.findsParts = false
        expectEqual(found(try batched([plain], on: h)[0])?.ids, [2, 3, 7].map(id), "bound to the row all the same")
        expectEqual(found(try batched([plain], on: h)[0])?.parts, [])
        expectEqual(found(try batched([QueryMatchRequest(down, scope: id(1))], on: h)[0])?.ids, [2, 3, 4, 7].map(id), "a shape's scope is all of it")
    },
    test("a kind whose plugin doesn't say its rows stand alone has none that do: they are read with it, as a table's are") {
        let plain = [DocketsPlugin(), StrapsPlugin(), strapWires()] as [any CanvasPlugin]
        let shapes = [docket(1), docket(2), chore(id(3)), chore(id(4)), strap(100, at(1, a), at(2, a)), strap(101, at(2, b), at(3)), strap(102, at(4), at(1))]
        let h = try EditorHarness(plugins: queryPlugins(more: plain), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
        let answers = try reaching([1, 4].map { QueryReachRequest(step: ":edge-from(:scope, wire)", start: id($0)) }, on: h).map { try $0.get() }
        expectEqual(answers.map(\.shapeHops), [hops([2: 1, 3: 2]), hops([1: 1])], "followed from the start, and on along another; not from a shape come to")
        expectEqual(answers.map(\.parts), [[], []])
    },
    test("whatever the board, a reach and the words answer as the rule says, worked out the long way round") {
        for seed in 0..<40 {
            var dice = Dice(state: UInt64(seed) &+ 9001)
            let shapes = [docket(1), docket(2), docket(3), roster(4), roster(5), roster(6), chore(id(7)), chore(id(8))]
            func end() -> PartAddress {
                let shape = 1 + dice.below(8), row: RosterRow? = shape < 7 && dice.chance(75) ? [a, b, c][dice.below(3)] : nil
                return at(shape, row)
            }
            // None between a shape and a row of its own: which way such a wire runs from there, its ends don't say.
            var wires: [(PartAddress, PartAddress)] = []
            for _ in 0..<(6 + dice.below(10)) {
                let from = end(), to = end()
                if from.shape != to.shape || (from.part == nil) == (to.part == nil) { wires.append((from, to)) }
            }
            let h = try harness(shapes, wires)
            let starts = (1...8).map { at($0) } + (1...3).flatMap { shape in [a, b, c].map { at(shape, $0) } }
            for upward in [false, true] {
                let answers = try reaching(starts.map { QueryReachRequest(step: upward ? up : down, between: upward ? upWires : downWires, start: $0) }, on: h)
                for (start, answer) in zip(starts, answers) {
                    let reach = try answer.get(), expected = LongWay(wires, from: start, upward: upward)
                    let context = "seed \(seed), \(upward ? "upstream" : "downstream") of \(number(start.shape))\(start.part == nil ? "" : " at a row") in \(wires)"
                    expectEqual(reach.shapeHops, expected.shapes, context)
                    expectEqual(reach.rows, expected.rows, context)
                    expectEqual(Set(reach.carriers.map { number($0) - 100 }), expected.travelled, context)
                    expectEqual(Set(reach.spared.map { number($0.carrier) - 100 }), expected.spared, context)
                    let row = start.part.map { "::part(\($0))" } ?? "", word = upward ? "upstream-of" : "downstream-of"
                    expectEqual(Set(try matched(":\(word)(#\(start.shape)\(row), wire)", on: h).map(number)), expected.reached, context)
                }
            }
        }
    },
])

/// The rule over a board's wires, worked out with no walk of places but one of states, a place and whether it was come to along
/// an edge at a read row: what the engine is held to.
private struct LongWay {
    private struct State: Hashable {
        let place: PartAddress
        let alongReadRow: Bool
    }

    /// Each shape's hop but the start's, and each row's that stands alone, but one whose shape was come to as a whole sooner.
    private(set) var shapes: [Int: Int] = [:]
    private(set) var rows: [PartAddress: Int] = [:]
    /// The wires, by number, that run from a hop to the next, and those that run between two places of the reach and don't.
    private(set) var travelled: Set<Int> = []
    private(set) var spared: Set<Int> = []
    /// The shapes some wire followed leads to.
    private(set) var reached: Set<Int> = []

    init(_ wires: [(PartAddress, PartAddress)], from start: PartAddress, upward: Bool) {
        func standsAlone(_ end: PartAddress) -> Bool { number(end.shape) <= 3 && end.part != nil }
        func place(_ end: PartAddress) -> PartAddress { standsAlone(end) ? end : PartAddress(end.shape) }
        let runs = wires.enumerated().map { (wire: $0.offset, near: upward ? $0.element.1 : $0.element.0, far: upward ? $0.element.0 : $0.element.1) }
        func follows(_ near: PartAddress, from state: State) -> Bool {
            guard near.shape == state.place.shape else { return false }
            if near.part == nil || near.part == state.place.part { return true }
            return state.place.part == nil && (standsAlone(near) || state.alongReadRow)
        }
        func next(_ run: (wire: Int, near: PartAddress, far: PartAddress)) -> State {
            State(place: place(run.far), alongReadRow: run.near.part != nil && !standsAlone(run.near))
        }
        var distance: [State: Int] = [State(place: start, alongReadRow: true): 0]
        var layer = Array(distance.keys)
        while !layer.isEmpty {
            var found: [State] = []
            for state in layer {
                for run in runs where follows(run.near, from: state) {
                    reached.insert(number(run.far.shape))
                    let to = next(run)
                    if distance[to] == nil {
                        distance[to] = distance[state]! + 1
                        found.append(to)
                    }
                }
            }
            layer = found
        }
        // A place's hop is the nearest way to it, however it was come to; a row's shape come to sooner as a whole has the row in it.
        var hop: [PartAddress: Int] = [:]
        for (state, far) in distance { hop[state.place] = min(hop[state.place] ?? .max, far) }
        func met(_ place: PartAddress) -> (place: PartAddress, hop: Int)? {
            let whole = PartAddress(place.shape)
            if place.part != nil, let held = hop[whole], held < hop[place] ?? .max { return (whole, held) }
            return hop[place].map { (place, $0) }
        }
        for (place, far) in hop where far > 0 {
            if place.part != nil, met(place)?.place == place { rows[place] = far }
            if place.shape != start.shape { shapes[number(place.shape)] = min(shapes[number(place.shape)] ?? .max, far) }
        }
        for (state, near) in distance where met(state.place)?.place == state.place {
            for run in runs where follows(run.near, from: state) {
                guard next(run).place != state.place, let far = met(next(run).place) else { continue }
                if far.hop == near + 1 { travelled.insert(run.wire) } else { spared.insert(run.wire) }
            }
        }
        spared.subtract(travelled)
    }
}
