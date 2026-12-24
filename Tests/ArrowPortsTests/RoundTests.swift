import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import CoreGraphics
import Foundation
import Geometry
import TestKit

// A new arrow with a shape in its way bends round it (`ArrowConnections.bend(ofNew:id:beside:goesRound:in:)`), whether a port's drag
// makes it or a request does: over it as it runs on to the right, under it as it comes back, on the side with fewer lines to cross, and
// straight where nothing is in the way or no bend clears it. Only as it's made: nothing moved later bends an arrow, and `canvas draw`
// says it wants none (`ConnectionRequest.goesRound`). And a loop made with no side named takes one no arrow is at.

/// How much slower a debug build may be than the budget, as Types' cost tests say it.
#if DEBUG
private let debugFactor = 8.0
#else
private let debugFactor = 1.0
#endif

/// In the middle of the way from A to B.
private let between = CGRect(x: 340, y: 150, width: 60, height: 60)

extension PortBoard {
    @discardableResult
    fileprivate func box(_ rect: CGRect) -> ShapeID { h.add(Box(rect)) }

    fileprivate func line(_ id: ShapeID) throws -> [CGPoint] { try require(h.editor.arrowGeometry(of: id)).bodyPoints() }

    /// How far an arrow's line keeps from a box; negative where it runs over it.
    fileprivate func keeps(_ id: ShapeID, from rect: CGRect) throws -> CGFloat {
        let line = try line(id)
        for distance in stride(from: CGFloat(0), through: 200, by: 1) where zip(line, line.dropFirst()).contains(where: { segment(from: $0, to: $1, crosses: rect.insetBy(dx: -distance, dy: -distance)) }) {
            return distance - 1
        }
        return 200
    }

    /// The side of A's a loop bows out of.
    fileprivate func loopSide(_ id: ShapeID) throws -> PortSide {
        let middle = try require(h.editor.arrowGeometry(of: id)).middle
        if middle.x > boxA.maxX { return .right }
        if middle.x < boxA.minX { return .left }
        return middle.y < boxA.minY ? .top : .bottom
    }
}

@MainActor let arrowRoundTests = Suite("A new arrow with a shape in its way", [
    test("by request it goes round: over what's between on the way to the right, under it on the way back, clear of it and of each other") {
        let board = try PortBoard()
        let post = board.box(between)
        let there = try board.put(ConnectionRequest(from: board.a, to: board.b, channel: Wire.id))
        let back = try board.put(ConnectionRequest(from: board.b, to: board.a, channel: Wire.id))
        expect(try board.keeps(there, from: between) >= 20)
        expect(try board.keeps(back, from: between) >= 20)
        let (over, under) = try (board.line(there).map(\.y), board.line(back).map(\.y))
        expect(over.min()! < between.minY && over.max()! < between.maxY, "over it")
        expect(under.max()! > between.maxY, "under it")
        // A third the same way as the first keeps clear of both.
        let third = try board.put(ConnectionRequest(from: board.a, to: board.b, channel: Wire.id))
        expect(try board.keeps(third, from: between) >= 4)
        let middles = try [there, back, third].map { try require(board.h.editor.arrowGeometry(of: $0)).middle }
        expect(middles[2].distance(to: middles[0]) >= 26 && middles[2].distance(to: middles[1]) >= 26, "\(middles)")
        // The bend is the arrow's own from then on: what it went round taken away, or put back, changes nothing.
        let bend = board.bend(there)
        board.h.editor.transact("Delete") { $0.delete([post]) }
        expectEqual(board.bend(there), bend)
    },
    test("a port's drag shows it as it will be, and lets it go so: one step, which one Undo takes back; aimed slowly at a spot, and to a disc, too") {
        for (target, speed, rect) in [(boxB.center, fast, between), (CGPoint(x: 500, y: 160), slow, between), (discC.center, fast, CGRect(x: 330, y: 300, width: 80, height: 80))] as [(CGPoint, CGFloat, CGRect)] {
            let board = try PortBoard(more: [morePorts(Disc.self, on: Wire.self)])
            board.box(rect)
            let before = board.h.editor.document
            board.connect(to: target, speed: speed, release: false)
            let shown = try require(board.arrows.first)
            expect(shown.props.bend != 0, "\(target): shown")
            board.h.release()
            let made = try require(board.arrows.first)
            expectEqual(made.props.bend, shown.props.bend, "\(target)")
            expect(try board.keeps(made.id, from: rect) >= 4, "\(target): clear of it")
            expectEqual(board.h.editor.undoHistory.undoName, "Add Arrow")
            board.h.editor.undo()
            expectEqual(board.h.editor.document, before, "\(target)")
        }
    },
    test("dragged on past the shape in its way it is straight again, and over the next one bent as that one needs") {
        let board = try PortBoard()
        board.box(between)
        board.connect(to: boxB.center, release: false)
        expect(board.arrows.first?.props.bend != 0)
        board.h.drag(to: CGPoint(x: 380, y: 340), speed: fast)
        expectEqual(board.arrows.first?.props.bend, 0, "on nothing")
        board.h.drag(to: boxB.center, speed: fast)
        expect(board.arrows.first?.props.bend != 0)
        board.h.release()
    },
    test("straight with nothing in the way: a shape beside the line, one under an end, one it runs to, what holds both ends, one it only grazes") {
        let beside = try PortBoard()
        beside.box(CGRect(x: 340, y: 184, width: 60, height: 60))
        beside.box(CGRect(x: 240, y: 160, width: 60, height: 40))
        expectEqual(beside.bend(try beside.put(ConnectionRequest(from: beside.a, to: beside.b))), 0, "a gap of 4, and one that lies over A")
        let held = try PortBoard(more: [CorralsPlugin()])
        let corral = held.h.add(Corral(CGRect(x: 40, y: 40, width: 660, height: 600)))
        held.h.editor.put([held.a, held.b], in: corral)
        expectEqual(held.bend(try held.put(ConnectionRequest(from: held.a, to: held.b))), 0)
        let grazed = try PortBoard()
        grazed.box(CGRect(x: 340, y: 179, width: 60, height: 60))
        expectEqual(grazed.bend(try grazed.put(ConnectionRequest(from: grazed.a, to: grazed.b))), 0, "by a point")
    },
    test("straight where no bend clears what is in the way, and for one a script asks for") {
        let walled = try PortBoard()
        walled.box(CGRect(x: 340, y: -1500, width: 60, height: 3600))
        expectEqual(walled.bend(try walled.put(ConnectionRequest(from: walled.a, to: walled.b))), 0)
        let scripted = try PortBoard()
        scripted.box(between)
        expectEqual(scripted.bend(try scripted.put(ConnectionRequest(from: scripted.a, to: scripted.b, goesRound: false))), 0)
    },
    test("on the side with fewer lines to cross, and in what holds both ends where one side leaves it") {
        let crossed = try PortBoard()
        let post = crossed.box(between), over = crossed.box(CGRect(x: 340, y: -160, width: 60, height: 60))
        try crossed.put(ConnectionRequest(from: post, to: over))
        let under = try crossed.put(ConnectionRequest(from: crossed.a, to: crossed.b))
        expect(try crossed.line(under).map(\.y).max()! > between.maxY, "the way over runs across the line there")
        // The corral's top edge is just over the boxes: over a tall post the arrow would leave it.
        let held = try PortBoard(more: [CorralsPlugin()])
        let tall = CGRect(x: 340, y: 90, width: 60, height: 150)
        let inner = held.box(tall), corral = held.h.add(Corral(CGRect(x: 40, y: 70, width: 660, height: 570)))
        held.h.editor.put([held.a, held.b, inner], in: corral)
        let inside = try held.put(ConnectionRequest(from: held.a, to: held.b))
        expect(try held.line(inside).allSatisfy { $0.y > 70 })
    },
    test("into a container past another shape: it goes round that, not round the container; an arrow moved or made again keeps its bend") {
        let p = try PaddockBoard()
        let id = try p.board.put(ConnectionRequest(from: p.board.a, to: p.box, channel: Wire.id))
        expect(try p.board.keeps(id, from: boxB) >= 4)
        let bend = try require(p.board.bend(id))
        expect(bend != 0)
        let again = try require(p.board.make(ConnectionRequest(from: p.board.a, to: p.box, channel: Wire.id), existing: id))
        expectEqual(again.typed(as: Arrow.self)?.props.bend, bend)
        // One made straight stays so when a shape is put in its way.
        let straight = try p.board.put(ConnectionRequest(from: p.board.a, to: p.board.b, channel: Wire.id))
        p.board.box(between)
        expectEqual(p.board.bend(straight), 0)
    },
    test("a loop with no side named takes the first of right, top, bottom and left no arrow is at, with room there; a second goes round it; a script's is on the right") {
        let board = try PortBoard()
        @MainActor func loop(_ goesRound: Bool = true) throws -> ShapeID { try board.put(ConnectionRequest(from: board.a, to: board.a, goesRound: goesRound)) }
        try board.put(ConnectionRequest(from: board.a, to: board.b))
        let first = try loop()
        expectEqual(try board.loopSide(first), .top, "the way on leaves by the right")
        let second = try loop()
        expectEqual(try board.loopSide(second), .top)
        expectEqual(board.bend(second), -98, "round the first")
        expectEqual(try board.loopSide(loop(false)), .right)
        let low = try PortBoard()
        try low.put(ConnectionRequest(from: low.a, to: low.b))
        low.box(CGRect(x: 80, y: 20, width: 200, height: 40))
        expectEqual(try low.loopSide(low.put(ConnectionRequest(from: low.a, to: low.a))), .bottom, "something is just over it")
        let alone = try PortBoard()
        expectEqual(try alone.loopSide(alone.put(ConnectionRequest(from: alone.a, to: alone.a))), .right)
    },
    test("what it costs: a way round on a board of 10,000 shapes, a long line through a crowd of them, is a step of a drag") {
        let board = try PortBoard()
        // A crowd at every place but the row both ends are in, where one stands in the way in twenty.
        var crowd: [AnyShapeRecord] = []
        for row in 0..<100 {
            for column in 0..<100 where row != 50 || column % 20 == 10 {
                crowd.append(AnyShapeRecord(ShapeRecord(Box(CGRect(x: 1_000 + CGFloat(column) * 160, y: 1_000 + CGFloat(row) * 130, width: 80, height: 50)))))
            }
        }
        board.h.editor.transact { transaction in for record in crowd { transaction.insert(record) } }
        let a = board.h.add(Box(CGRect(x: 1_000, y: 7_500, width: 80, height: 50))), b = board.h.add(Box(CGRect(x: 4_200, y: 7_500, width: 80, height: 50)))
        _ = board.h.editor.shapeContext.shapes(touching: .zero)
        var times: [Duration] = []
        for _ in 0..<5 { times.append(threadCPUTime { _ = board.make(ConnectionRequest(from: a, to: b)) }) }
        times.sort()
        let median = Double(times[2].components.attoseconds) / 1e15
        print("  arrowRound: \(String(format: "%.1f", median)) ms (budget 16)")
        expect(times[2] < .milliseconds(16) * debugFactor, "\(times[2])")
    },
])
