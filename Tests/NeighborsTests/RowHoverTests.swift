import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Keyboard
import Neighbors
import Queries
import Selection
import TestKit
import Topology

// One row hovered (`editor.hoveredRow`: a docket's, which stands alone, as an API's endpoint does): it is the subject, lit as a
// shape is, at once and after the rest, with what it leads to alone, row to row; the rows come in at are marked in their shapes;
// and going from row to row is going from subject to subject. Dockets, rosters and boxes joined by straps, wired at rows.

/// Straps as wires, bound at rows, and which of a shape's rows stand alone, off the main actor: a docket's all do, a roster's none.
@MainActor func rowWires() -> [any CanvasPlugin] {
    [DocketsPlugin(), RostersPlugin(), StrapsPlugin(), Contributor(id: "row-wires") { registrar in
        registrar.edges(Strap.self) { record, _, sink in
            guard let strap = record.typed(as: Strap.self)?.props, let from = strap.from, let to = strap.to else { return }
            sink.emit(WireEdge.id, from: from.shape, to: to.shape, fromPart: from.part, toPart: to.part)
        }
        registrar.queryPartNames(of: Docket.kind, standAlone: { _, _ in true }) { _, _ in nil }
        registrar.queryPartNames(of: Roster.kind) { _, _ in nil }
    }]
}

private let a = RosterRow(name: "a"), b = RosterRow(name: "b"), c = RosterRow(name: "c")

/// A request's board, as a shop's API and a payment service's are: docket `shop`, whose row a asks `bank`'s row b and fills roster
/// `refunds`, and whose row b reads roster `orders`; `refunds`, whose row b is a key to `orders`; box `page`, which asks `shop`'s
/// row a; and `far`, which nothing reaches.
struct Request {
    let shop = ShapeID(), bank = ShapeID(), refunds = ShapeID(), orders = ShapeID(), page = ShapeID(), far = ShapeID()
    let asks = ShapeID(), fills = ShapeID(), reads = ShapeID(), key = ShapeID(), opens = ShapeID()
    /// The rows of the dockets and the rosters alike.
    var rows: [RosterRow] { [a, b, c] }

    func frame(_ shape: ShapeID) -> CGRect {
        switch shape {
        case shop: CGRect(x: 300, y: 100, width: 200, height: 90)
        case bank: CGRect(x: 700, y: 100, width: 200, height: 90)
        case refunds: CGRect(x: 700, y: 300, width: 200, height: 70)
        default: CGRect(x: 300, y: 300, width: 200, height: 70)
        }
    }

    func file(adding extra: [AnyShapeRecord] = [], boards: [ShapeID: CanvasDocument] = [:]) -> CanvasFile {
        func strap(_ id: ShapeID, _ from: PartAddress, _ to: PartAddress) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, Strap(from: from, to: to))) }
        return CanvasFile(root: CanvasDocument(shapes: [
            AnyShapeRecord(ShapeRecord(id: shop, Docket(frame(shop), rows: [a, b, c]))),
            AnyShapeRecord(ShapeRecord(id: bank, Docket(frame(bank), rows: [a, b, c]))),
            AnyShapeRecord(ShapeRecord(id: refunds, Roster(frame(refunds), rows: [a, b, c]))),
            AnyShapeRecord(ShapeRecord(id: orders, Roster(frame(orders), rows: [a, b, c]))),
            box(page, at: CGPoint(x: 0, y: 100)), box(far, at: CGPoint(x: 0, y: 500)),
            strap(asks, at(shop, a), at(bank, b)), strap(fills, at(shop, a), at(refunds)), strap(reads, at(shop, b), at(orders)),
            strap(key, at(refunds, b), at(orders, a)), strap(opens, at(page), at(shop, a)),
        ] + extra), children: boards)
    }

    func at(_ shape: ShapeID, _ row: RosterRow? = nil) -> PartAddress { PartAddress(shape, part: row?.id) }

    /// The middle of the docket's row `index`, or of the line of its own.
    func point(_ docket: ShapeID, _ index: Int?) -> CGPoint {
        let rect = index.map { Docket.row($0, in: frame(docket)) } ?? Docket.line(in: frame(docket))
        return CGPoint(x: rect.midX, y: rect.midY)
    }
}

@MainActor let rowHoverTests = Suite("Neighbors: a row hovered", [
    test("the row's own chain, hop 1 at once and the rest once the pointer rests, the rows come in at marked; another row is another subject, the dim staying") {
        let r = Request()
        let h = try neighborHarness(r.file(), settings: reachSettings(pulse: true), more: rowWires())
        h.move(to: r.point(r.shop, 0))
        h.settle()
        expectEqual(h.reach.subject, r.at(r.shop, a))
        expectEqual(h.rings.filter { $0.light == .out }, [Ring(.out, 0, 1, [r.bank, r.refunds, r.asks, r.fills])], "not orders, which another row reads")
        expectEqual(h.marks[r.at(r.bank, b)], Mark(.out, 1))
        expect(!h.reach.dims)
        h.wait(150)
        expect(h.reach.dims)
        expectEqual(h.focus?[r.shop], 1, "the whole shape the row is of is kept")
        expectEqual(h.focus?[r.orders], nil)
        // On to the next row of the same shape: its hop 1 at once, over the dim that stays, and not the last row's.
        let asked = h.reach.asked
        h.move(to: r.point(r.shop, 1))
        h.settle()
        expectEqual(h.reach.subject, r.at(r.shop, b))
        expectEqual(h.reach.asked, asked + 1)
        expect(h.reach.dims)
        expectEqual(h.rings.filter { $0.light == .out }, [Ring(.out, 0, 1, [r.orders, r.reads])])
        expectEqual(h.marks.filter { $0.value.light == .out }, [:], "a roster's rows are read with it")
        // Along the row nothing is asked; off the rows the shape as a whole is, with what every row of it leads to.
        h.move(to: CGPoint(x: 480, y: r.point(r.shop, 1).y))
        h.settle()
        expectEqual(h.reach.asked, asked + 1)
        h.move(to: r.point(r.shop, nil))
        h.settle()
        expectEqual(h.reach.subject, r.at(r.shop))
        expectEqual(h.rings.filter { $0.light == .out }, [Ring(.out, 0, 1, [r.bank, r.refunds, r.orders, r.asks, r.fills, r.reads])])
    },
    test("from a shape come to at a row the reach goes on from that row, marked at its own hop, and ⌥'s the other way") {
        let r = Request()
        let h = try neighborHarness(r.file(), lights: keyedLights(), more: rowWires())
        h.editor.hovered = r.page
        h.settle()
        expectEqual(h.rings, [Ring(.out, 0, 1, [r.shop, r.opens])])
        expectEqual(h.marks, [r.at(r.shop, a): Mark(.out, 1)], "at once, from the one hop")
        h.wait(150)
        expectEqual(h.rings, [Ring(.out, 0, 1, [r.shop, r.opens]), Ring(.out, 0, 0.3, [r.bank, r.refunds, r.asks, r.fills])])
        expectEqual(h.marks, [r.at(r.shop, a): Mark(.out, 1), r.at(r.bank, b): Mark(.out, 0.3)])
        h.hold(.option)
        h.move(to: r.point(r.bank, 1))
        h.settle()
        expectEqual(h.reach.subject, r.at(r.bank, b))
        expectEqual(h.rings, [Ring(.into, 0, 1, [r.shop, r.asks])])
        h.wait(150)
        expectEqual(h.rings, [Ring(.into, 0, 1, [r.shop, r.asks]), Ring(.into, 0, 0.6, [r.page, r.opens])])
        expectEqual(h.marks, [r.at(r.shop, a): Mark(.into, 1)])
        h.move(to: r.point(r.bank, 0))
        h.settle()
        expectEqual(h.rings, [], "nothing asks the bank's other row")
    },
    test("the shape hovered isn't lit nor its row marked, and its other rows the reach comes in at are; hovered as a whole, none of its own is") {
        let r = Request(), on = ShapeID(), back = ShapeID()
        let extra = [AnyShapeRecord(ShapeRecord(id: on, Strap(from: r.at(r.shop, a), to: r.at(r.shop, c)))),
                     AnyShapeRecord(ShapeRecord(id: back, Strap(from: r.at(r.bank, b), to: r.at(r.shop, a))))]
        let h = try neighborHarness(r.file(adding: extra), lights: [testLights()[0]], more: rowWires())
        h.move(to: r.point(r.shop, 0))
        h.settle()
        expectEqual(h.marks, [r.at(r.bank, b): Mark(.out, 1), r.at(r.shop, c): Mark(.out, 1)])
        h.wait(150)
        expectEqual(h.marks, [r.at(r.bank, b): Mark(.out, 1), r.at(r.shop, c): Mark(.out, 1)])
        expect(h.rings.allSatisfy { !$0.shapes.contains(r.shop) })
        expectEqual(h.rings, [Ring(.out, 0, 1, [r.bank, r.refunds, r.asks, r.fills, on])])
        expectEqual(h.focus?[back], 0.35, "the way back to the row is spared")
        h.move(to: r.point(r.shop, nil))
        h.settle()
        expectEqual(h.marks, [r.at(r.bank, b): Mark(.out, 1)])
        h.wait(150)
        expectEqual(h.marks, [r.at(r.bank, b): Mark(.out, 1)])
    },
    test("a request doesn't divide: from a row each hop fades the same however many things the one before does, where a shape as a whole shares out") {
        let r = Request(), first = ShapeID(), second = ShapeID()
        // The bank's row b goes on to two shapes nothing else leads to.
        let extra = [AnyShapeRecord(ShapeRecord(id: first, Strap(from: r.at(r.bank, b), to: r.at(r.far)))),
                     AnyShapeRecord(ShapeRecord(id: second, Strap(from: r.at(r.bank, b), to: r.at(r.page))))]
        let h = try neighborHarness(r.file(adding: extra), lights: [testLights()[0]], more: rowWires())
        @MainActor func strength(_ shape: ShapeID) -> Double? { h.rings.first { $0.shapes.contains(shape) }?.strength }
        h.move(to: r.point(r.shop, 0))
        h.settle()
        h.wait(150)
        expectEqual([r.bank, r.refunds, r.far, r.page, first, second].map(strength), [1, 1, 0.6, 0.6, 0.6, 0.6])
        h.move(to: r.point(r.shop, nil))
        h.settle()
        h.wait(150)
        expectEqual([r.bank, r.far, r.page].map(strength), [1, 0.3, 0.3], "as a whole, by its share of what the bank leads to")
    },
    test("a row two lights shown together come in at is marked once, by the first") {
        let r = Request(), answers = ShapeID()
        let extra = [AnyShapeRecord(ShapeRecord(id: answers, Strap(from: r.at(r.bank, b), to: r.at(r.shop, a))))]
        let h = try neighborHarness(r.file(adding: extra), more: rowWires())
        h.move(to: r.point(r.shop, 0))
        h.settle()
        expectEqual(h.rings.filter { $0.shapes.contains(r.bank) }.map(\.ring).sorted(), [0, 1], "a ring for each light")
        expectEqual(h.marks[r.at(r.bank, b)], Mark(.out, 1))
        expectEqual(h.editor.outlines.tinted.flatMap(\.parts).filter { $0.shape == r.bank }, [r.at(r.bank, b)], "once")
    },
    test("a row of a shape on another board has its card lit, and no mark") {
        let r = Request(), card = ShapeID(), inner = ShapeID(), to = ShapeID()
        let within = board(AnyShapeRecord(ShapeRecord(id: inner, Docket(r.frame(r.shop), rows: [a, b, c]))),
                           AnyShapeRecord(ShapeRecord(id: to, Strap(from: r.at(r.shop, c), to: r.at(inner, b)))))
        let h = try neighborHarness(r.file(adding: [pocket(card, at: CGPoint(x: 1000, y: 100))], boards: [card: within]), lights: [testLights()[0]], more: rowWires())
        h.move(to: r.point(r.shop, 2))
        h.settle()
        expectEqual(h.rings, [Ring(.out, 0, 1, [card])])
        expectEqual(h.marks, [:])
    },
    test("a commit that takes the row's arrow elsewhere asks again, and one that takes the row from under the pointer changes the subject") {
        let r = Request()
        let h = try neighborHarness(r.file(), lights: [testLights()[0]], more: rowWires())
        h.move(to: r.point(r.shop, 0))
        h.settle()
        h.editor.transact("Rewire") { $0.update(r.asks, as: Strap.self) { $0.props.to = r.at(r.bank, c) } }
        h.settleCommits()
        expectEqual(h.marks, [r.at(r.bank, c): Mark(.out, 1)])
        h.editor.transact("Reorder") { $0.update(r.shop, as: Docket.self) { $0.props.rows = [b, a, c] } }
        h.settle()
        expectEqual(h.reach.subject, r.at(r.shop, b), "row b is there now")
        expectEqual(h.rings, [Ring(.out, 0, 1, [r.orders, r.reads])])
    },
])
