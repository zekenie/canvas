@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import TestKit

// Containers that keep what they hold in a line (`ShapeContaining.contentLine`), with CanvasTesting's ladders: 10 between two, 30 over
// the first, 20 in from the sides, 10 under the last and then a foot of 20, never less than 140 × 100. A fixture drag tool
// (ContainerTests') stands in for Selection.

@MainActor private func columnHarness(_ more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), LaddersPlugin(), WorkshopPlugin(kit: nil), PilesPlugin(), PocketsPlugin(), FreezingPlugin(), dragPlugin()] + more)
    h.editor.viewportDidResize(to: CGSize(width: 1_000, height: 800))
    return h
}

extension EditorHarness {
    fileprivate func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 100, _ height: CGFloat = 50) -> ShapeID {
        add(Box(CGRect(x: x, y: y, width: width, height: height)))
    }
    fileprivate func at(_ id: ShapeID) -> CGPoint? { editor.document[id]?.box?.origin }
    fileprivate func size(_ id: ShapeID) -> CGSize? { editor.document[id]?.box?.size }
    /// What a column holds, first to last.
    fileprivate func line(_ column: ShapeID) -> [ShapeID] { editor.shapeContext.line(in: column)?.ids ?? [] }
    /// A column at (100, 100) with a box in it for each height, first to last: at (120, 130) and down.
    fileprivate func column(_ heights: [CGFloat]) -> (ShapeID, [ShapeID]) {
        let column = add(Ladder(at: CGPoint(x: 100, y: 100)))
        let ids = heights.map { box(2_000, 2_000, 100, $0) }
        for id in ids.reversed() { editor.put([id], in: column) }
        return (column, ids)
    }
    /// Drags from the middle of `id`, by `delta`, in a few steps.
    fileprivate func drag(_ id: ShapeID, by delta: CGPoint) {
        let frame = editor.document[id]!.box!, from = CGPoint(x: frame.midX, y: frame.midY)
        press(at: from)
        for step in 1...4 { drag(to: from + delta * (CGFloat(step) / 4)) }
        release()
    }
}

/// Which shapes something is drawn over, a service's to learn from a commit (`HatRack`), as an index learns what a constraint is on.
@MainActor private final class Hats {
    var worn: Set<ShapeID> = [], next: Set<ShapeID> = []
}

@MainActor private final class HatRack: EditorService {
    private let hats: Hats
    private weak var editor: CanvasEditor?
    init(_ hats: Hats, _ editor: CanvasEditor) { (self.hats, self.editor) = (hats, editor) }
}

extension HatRack {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard hats.worn != hats.next else { return }
        hats.worn = hats.next
        editor.roomOverDidChange(for: hats.worn)
    }
}

/// A column of four drawers (`Drawer`: 20 a layer, a fold of it that's open 10 layers more), the last in a corral of its own, and two boxes on
/// the board under it.
@MainActor private struct Dresser {
    let h: EditorHarness, column: ShapeID, drawers: [ShapeID], corral: ShapeID, under: [ShapeID]

    init(open: [Int] = []) throws {
        h = try columnHarness()
        drawers = (0..<4).map { [h] in h.add(Drawer(CGRect(x: 2_000, y: 2_000 + CGFloat($0) * 400, width: 100, height: 20), layers: 1, open: $0 == 0 ? open : [])) }
        corral = h.add(Corral(CGRect(x: 1_980, y: 3_180, width: 140, height: 56)))
        h.editor.put([drawers[3]], in: corral)
        column = h.add(Ladder(at: CGPoint(x: 100, y: 100)))
        for id in [corral] + drawers[..<3].reversed() { h.editor.put([id], in: column) }
        let foot = h.editor.document[column]!.box!.maxY
        under = [h.box(100, foot + 10), h.box(120, foot + 70)]
    }
    func turn(_ index: Int) { h.editor.turn(10, of: drawers[index]) }
    /// The column, what's in it and what's under it, each where it is.
    var places: [CGRect] { ([column] + drawers + [corral] + under).compactMap { h.editor.document[$0]?.box } }
    /// Whether the column is as big as what it holds.
    var isTight: Bool { h.editor.document[column]?.box.map { $0.maxY } == h.editor.shapeContext.line(in: column)?.frames.last.map { $0.maxY + 30 } }
}

@MainActor private let openingInLines: [TestCase] = [
    test("what opens in one pushes what's under the column, and closed again gives it all back: each alone, two in both orders, and one in a container there") {
        let c = try Dresser(), start = c.places
        for turns in [[0], [2], [3], [0, 1], [1, 0], [3, 0], [0, 3]] {
            for index in turns { c.turn(index) }
            let grown = CGFloat(turns.count) * 200
            expectEqual(c.places[0].height, start[0].height + grown, "\(turns)")
            expectEqual(c.places.suffix(2).map(\.minY), start.suffix(2).map { $0.minY + grown }, "\(turns): what's under it goes down by as much")
            expect(c.isTight)
            for index in turns { c.turn(index) }
            expectEqual(c.places, start, "\(turns), closed")
        }
    },
    test("what was open from the start closes the column up, and opens into the room that left") {
        let c = try Dresser(open: [10]), start = c.places
        c.turn(0)
        expectEqual(c.places[0].height, start[0].height - 200)
        expectEqual(c.places.suffix(2), start.suffix(2), "nothing was pushed by it, so nothing goes back")
        c.turn(0)
        expectEqual(c.places, start)
    },
    test("one closed and another opened in one step: what's under the column is as far under it, and where it was with both closed") {
        let c = try Dresser(), start = c.places
        c.turn(0)
        let open = c.places
        c.h.editor.transact("Turn") { transaction in
            transaction.update(c.drawers[0], as: Drawer.self) { $0.props.open = [] }
            transaction.update(c.drawers[1], as: Drawer.self) { $0.props.open = [10] }
        }
        expectEqual([c.places[0]] + c.places.suffix(2), [open[0]] + open.suffix(2))
        expect(c.isTight)
        c.turn(1)
        expectEqual(c.places, start)
    },
    test("what was pushed and then put in a column stays in its line as what pushed it closes") {
        let c = try Dresser(), h = c.h
        let pusher = h.add(Drawer(CGRect(x: 800, y: 100, width: 100, height: 20), layers: 1, open: [])), box = h.box(800, 130)
        h.editor.turn(10, of: pusher)
        expectEqual(h.at(box)?.y, 330)
        h.editor.transact("Put In") { $0.stand([box], at: LineSpot(in: c.column, after: c.drawers[0])) }
        let there = c.places, at = h.at(box)
        h.editor.turn(10, of: pusher)
        expectEqual([h.at(box)], [at])
        expectEqual(c.places, there)
        expect(c.isTight)
    },
    test("taken out of the column while it's open, it closes where it is, and the column is as big as what's left") {
        let c = try Dresser(), h = c.h
        c.turn(0)
        h.editor.transact("Take Out") {
            $0.setContainer([c.drawers[0]], to: nil)
            $0.translate([c.drawers[0]], by: CGPoint(x: 900, y: 0))
        }
        let left = c.places[0]
        expect(c.isTight)
        c.turn(0)
        expectEqual(c.places[0], left)
        expect(c.isTight)
    },
    test("opened and closed at random some hundreds of times, with Undo between, it's tight all the way and back where it began with all closed") {
        let c = try Dresser(), start = c.places
        var open: Set<Int> = [], seed = 7
        for _ in 0..<300 {
            seed = (seed * 1_103_515_245 + 12_345) % 2_147_483_648
            let index = (seed >> 8) % 4
            c.turn(index)
            if seed % 5 == 0 { c.h.editor.undo() } else { open.formSymmetricDifference([index]) }
            guard c.isTight, c.places.suffix(2).map(\.minY) == start.suffix(2).map({ $0.minY + CGFloat(open.count) * 200 }) else {
                expect(false, "\(open.sorted()): \(c.places)")
                break
            }
        }
        for index in open { c.turn(index) }
        expectEqual(c.places, start)
    },
]

@MainActor let liningUpTests = Suite("Lining up", openingInLines + [
    test("the line as geometry: each under the last, what is drawn over one kept clear, and a container as big as it all") {
        let line = ContentLine(gap: 10, edges: ContentInsets(top: 30, left: 20, bottom: 10, right: 20), width: 100, leastHeight: 40)
        let none = line.laidOut([], inside: ContentInsets(bottom: 20))
        expectEqual(none.container, CGSize(width: 140, height: 100))
        let laid = line.laidOut([.init(size: CGSize(width: 50, height: 50)), .init(size: CGSize(width: 300, height: 20), over: 15)], inside: ContentInsets(top: 5, left: 5, bottom: 20))
        expectEqual(laid.frames, [CGRect(x: 25, y: 35, width: 50, height: 50), CGRect(x: 25, y: 110, width: 300, height: 20)])
        expectEqual(laid.container, CGSize(width: 345, height: 160))
    },
    test("what's put in one goes first, everything else moves down, and it's as big as its line, in the one step") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 80])
        expectEqual(h.line(column), ids)
        expectEqual(ids.map { h.at($0) }, [CGPoint(x: 120, y: 130), CGPoint(x: 120, y: 190)])
        expectEqual(h.size(column), CGSize(width: 140, height: 200))
        let new = h.box(900, 900, 200, 20)
        h.editor.transact("Put") { $0.setContainer(new, to: column) }
        expectEqual(h.line(column), [new] + ids)
        expectEqual(([new] + ids).map { h.at($0)?.y }, [130, 160, 220])
        expectEqual(h.size(column), CGSize(width: 240, height: 230))
        h.editor.undo()
        expectEqual(ids.map { h.at($0)?.y }, [130, 190], "one step")
        expectEqual(h.at(new), CGPoint(x: 900, y: 900))
        expectEqual(h.size(column), CGSize(width: 140, height: 200))
    },
    test("what's let go on one stands where its middle lies: over the first, between two, under the last") {
        for (y, place) in [(CGFloat(110), 0), (150, 1), (240, 2)] {
            let h = try columnHarness()
            let (column, ids) = h.column([50, 50])                              // middles at 155 and 215
            let new = h.box(130, y, 100, 20)
            h.editor.transact { _ = $0.settle([new]) }
            var expected = ids
            expected.insert(new, at: place)
            expectEqual(h.line(column), expected, "let go at \(y)")
            expectEqual(h.line(column).map { h.at($0)?.x }, [120, 120, 120])
        }
    },
    test("several let go together stand together, in the order they lie, whatever their order in the stack") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50])
        let low = h.box(130, 190, 60, 20), high = h.box(130, 165, 60, 20)       // the higher drawn last, their middle at 187
        h.editor.transact { _ = $0.settle([low, high]) }
        expectEqual(h.line(column), [ids[0], high, low, ids[1]])
    },
    test("anything goes in, though it's bigger than the column and lies over all of it; a container let go over it does not") {
        let h = try columnHarness()
        let column = h.add(Ladder(at: CGPoint(x: 100, y: 100)))
        let big = h.box(50, 50, 600, 500)
        h.editor.transact { _ = $0.settle([big]) }
        expectEqual(h.editor.holder(of: big), column)
        expectEqual(h.at(big), CGPoint(x: 120, y: 130))
        expectEqual(h.size(column), CGSize(width: 640, height: 560))
        let other = h.add(Ladder(at: CGPoint(x: 2_000, y: 100)))
        let pen = h.add(Corral(CGRect(x: 1_900, y: 50, width: 400, height: 300)))
        h.editor.transact { _ = $0.settle([pen]) }
        expectEqual(h.editor.holder(of: pen), nil)
        expectEqual(h.editor.holder(of: other), pen, "it takes in what it lands on")
    },
    test("one dragged to another place in it moves there as it's let go; what it passes stays till then, and Undo is one step") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50, 50])                              // at 130, 190, 250
        h.press(at: CGPoint(x: 150, y: 155))
        h.drag(to: CGPoint(x: 150, y: 200))
        h.drag(to: CGPoint(x: 150, y: 225))
        expectEqual(h.at(ids[0]), CGPoint(x: 120, y: 200), "it follows the pointer")
        expectEqual(h.at(ids[1])?.y, 190, "the rest stay")
        h.release()
        expectEqual(h.line(column), [ids[1], ids[0], ids[2]])
        expectEqual([ids[1], ids[0], ids[2]].map { h.at($0) }, [130, 190, 250].map { CGPoint(x: 120, y: $0) })
        h.editor.undo()
        expectEqual(h.line(column), ids)
        expectEqual(ids.map { h.at($0)?.y }, [130, 190, 250])
    },
    test("let go where it was, or pressed and let go within a hair, it goes back to its place and leaves no step") {
        let h = try columnHarness()
        let (_, ids) = h.column([50, 50])
        let step = h.editor.undoHistory.stepMark
        h.drag(ids[0], by: CGPoint(x: 12, y: 9))
        expectEqual(h.at(ids[0]), CGPoint(x: 120, y: 130))
        h.press(at: CGPoint(x: 150, y: 155))
        h.drag(to: CGPoint(x: 152, y: 156))
        h.release()
        expectEqual(h.at(ids[0]), CGPoint(x: 120, y: 130))
        expectEqual(h.editor.undoHistory.stepMark, step, "nothing to undo")
    },
    test("Escape in the middle of a drag puts it back, the line as it was") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50])
        h.press(at: CGPoint(x: 150, y: 155))
        h.drag(to: CGPoint(x: 150, y: 400))
        h.editor.cancel()
        expectEqual(h.line(column), ids)
        expectEqual(ids.map { h.at($0)?.y }, [130, 190])
    },
    test("dragged out, the gap it left closes and the column is smaller; what is let go across its edge is nudged out") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 80, 50])
        h.drag(ids[1], by: CGPoint(x: 400, y: 0))
        expectEqual(h.editor.holder(of: ids[1]), nil)
        expectEqual(h.line(column), [ids[0], ids[2]])
        expectEqual(h.at(ids[2])?.y, 190)
        expectEqual(h.size(column), CGSize(width: 140, height: 170))
        h.drag(ids[0], by: CGPoint(x: 80, y: 0))                                // 40 of its 100 over the column
        expectEqual(h.editor.holder(of: ids[0]), nil)
        expectEqual(h.at(ids[0])?.x, 256, "16 past its edge")
    },
    test("one that changes size moves what's under it, whatever wrote it, and one that shrinks closes up") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50])
        h.editor.transact { $0.update(ids[0]) { $0.box?.size.height = 90 } }
        expectEqual(h.at(ids[1])?.y, 230)
        expectEqual(h.size(column)?.height, 210)
        h.editor.transact { $0.update(ids[0]) { $0.box = CGRect(x: 0, y: 0, width: 100, height: 20) } }
        expectEqual(ids.map { h.at($0) }, [CGPoint(x: 120, y: 130), CGPoint(x: 120, y: 160)])
    },
    test("deleting one closes the line; deleting the column leaves what it held where it is") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50, 50])
        h.editor.transact { $0.delete([ids[0]]) }
        expectEqual(h.line(column).map { h.at($0)?.y }, [130, 190])
        h.editor.transact { $0.delete([column]) }
        expectEqual(ids.dropFirst().map { h.at($0)?.y }, [130, 190])
        expectEqual(h.editor.holder(of: ids[1]), nil)
    },
    test("restacking is reordering: to the front is first, to the back last, and forward and backward one place") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50, 50])
        h.editor.transact { $0.bringToFront([ids[2]]) }
        expectEqual(h.line(column), [ids[2], ids[0], ids[1]])
        expectEqual(h.at(ids[2])?.y, 130)
        h.editor.transact { $0.sendToBack([ids[2]]) }
        expectEqual(h.line(column), ids)
        h.editor.transact { $0.bringForward([ids[2]]) }
        expectEqual(h.line(column), [ids[0], ids[2], ids[1]])
        h.editor.transact { $0.sendBackward([ids[0]]) }
        expectEqual(h.line(column), [ids[2], ids[0], ids[1]])
        expectEqual(h.line(column).map { h.at($0)?.y }, [130, 190, 250])
    },
    test("a step along the line passes the next that isn't stepping too, and stops at the ends") {
        let h = try columnHarness()
        let (column, ids) = h.column([20, 20, 20, 20])
        let loose = h.box(900, 100)
        h.editor.transact { expectEqual($0.stepInLine([ids[2], ids[3], loose], towardFirst: true), [ids[2], ids[3]]) }
        expectEqual(h.line(column), [ids[0], ids[2], ids[3], ids[1]])
        h.editor.transact { $0.stepInLine([ids[0], ids[2]], towardFirst: true) }
        expectEqual(h.line(column), [ids[0], ids[2], ids[3], ids[1]], "at the end already")
        h.editor.transact { $0.stepInLine([ids[0]], towardFirst: false) }
        expectEqual(h.line(column), [ids[2], ids[0], ids[3], ids[1]])
        expectEqual(h.line(column).map { h.at($0)?.y }, [130, 160, 190, 220])
    },
    test("a step along the line leaves a frozen one where it stands, refused, and the rest pass one place each") {
        let log = RefusalLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), LaddersPlugin(), FreezingPlugin(log: log), dragPlugin()])
        let (column, ids) = h.column([20, 20, 20])
        h.editor.freeze([ids[1]])
        h.editor.transact { expectEqual($0.stepInLine([ids[1], ids[2]], towardFirst: true), [ids[1], ids[2]]) }
        expectEqual(h.line(column), [ids[0], ids[2], ids[1]], "one place, not two")
        expectEqual(log.refusals.count, 1)
    },
    test("it makes room round it as it grows, and the container it's in grows to hold it; as it shrinks nothing comes back") {
        let h = try columnHarness()
        let (column, _) = h.column([50])                                        // to y 210
        let under = h.box(100, 256)
        let pen = h.add(Corral(CGRect(x: 80, y: 80, width: 300, height: 240)))
        h.editor.transact { $0.setContainer([column, under], to: pen) }
        let new = h.box(900, 900)
        h.editor.put([new], in: column)
        expectEqual(h.size(column)?.height, 170)
        expectEqual(h.at(under)?.y, 316, "pushed by what it grew by")
        expectEqual(h.editor.document[pen]?.box?.maxY, 382)
        h.editor.transact { $0.delete([new]) }
        expectEqual(h.size(column)?.height, 110)
        expectEqual(h.at(under)?.y, 316)
    },
    test("grown by the step that fills it, it pushes what's below by all it grew, though its line is less than the step asked for") {
        let h = try columnHarness()
        let (column, _) = h.column([])                                          // to y 200
        let under = h.box(100, 216), new = h.box(900, 900, 100, 130)
        h.editor.transact {
            $0.setContainer(new, to: column)
            $0.grow(column, toHold: CGRect(x: 120, y: 130, width: 100, height: 230), inset: 20)
        }
        expectEqual(h.size(column)?.height, 190)
        expect(try require(h.at(under)).y >= 290 + 16, "\(String(describing: h.at(under)))")
    },
    test("a column in a column, and a container in one that grows: the lines out from it all stand right in the one step") {
        let h = try columnHarness()
        let (outer, ids) = h.column([50])
        let inner = h.add(Ladder(at: CGPoint(x: 2_000, y: 2_000)))
        h.editor.put([inner], in: outer)
        expectEqual(h.at(ids[0])?.y, 240)
        let deep = h.box(3_000, 3_000, 300, 90)
        h.editor.put([deep], in: inner)
        expectEqual(h.at(deep), CGPoint(x: 140, y: 160))
        expectEqual(h.size(inner), CGSize(width: 340, height: 150))
        expectEqual(h.at(ids[0])?.y, 290)
        expectEqual(h.size(outer), CGSize(width: 380, height: 270))
        h.editor.undo()
        expectEqual(h.at(ids[0])?.y, 240)
    },
    test("a pile in one that grows moves what's under it once, not once for the pile and again for the line") {
        let h = try columnHarness()
        let column = h.add(Ladder(at: CGPoint(x: 100, y: 100)))
        let under = h.box(900, 900), pile = h.add(Pile(CGRect(x: 900, y: 900, width: 100, height: 20), layers: 2))
        h.editor.put([under, pile], in: column)
        h.editor.transact { $0.bringToFront([pile]) }
        expectEqual(h.at(under)?.y, 180)
        h.editor.setLayers(4, of: pile)
        expectEqual(h.at(under)?.y, 220)
        expectEqual(h.size(column)?.height, 200)
    },
    test("a kind with a size for a line is that size as it comes into one, however it comes, in the step that brings it") {
        let ways: [(String, @MainActor (EditorHarness, ShapeID, ShapeID) -> Void)] = [
            ("put in by name", { h, new, column in h.editor.put([new], in: column) }),
            ("stood at a place", { h, new, column in h.editor.transact { _ = $0.stand([new], at: LineSpot(in: column)) } }),
            ("let go over it", { h, new, column in h.editor.transact { transaction in
                transaction.translate([new], by: CGPoint(x: -780, y: -790))
                _ = transaction.settle([new])
            } }),
            ("dragged", { h, new, _ in h.drag(new, by: CGPoint(x: -780, y: -790)) }),
        ]
        for (way, put) in ways {
            let h = try columnHarness()
            let (column, ids) = h.column([50])
            let new = h.add(Rung(CGRect(x: 900, y: 900, width: 200, height: 60)))
            expectEqual(h.size(new), CGSize(width: 200, height: 60), "as it is, anywhere else")
            put(h, new, column)
            expectEqual(h.line(column), [new] + ids, way)
            expectEqual(h.editor.document[new]?.box, CGRect(x: 120, y: 130, width: 100, height: 20), way)
            expectEqual(h.at(ids[0])?.y, 160, way)
            expectEqual(h.size(column), CGSize(width: 140, height: 140), way)
            h.editor.undo()
            expectEqual(h.editor.document[new]?.box, CGRect(x: 900, y: 900, width: 200, height: 60), "\(way), undone in one step")
            expectEqual(h.size(column), CGSize(width: 140, height: 110), way)
        }
    },
    test("made in a line, it is that size from the start; on a board that isn't shown too") {
        let h = try columnHarness()
        let column = h.add(Ladder(at: CGPoint(x: 100, y: 100)))
        let made = ShapeRecord(Rung(CGRect(x: 0, y: 0, width: 200, height: 60)))
        h.editor.transact { transaction in
            transaction.insert(made)
            transaction.setContainer(made.id, to: column)
        }
        expectEqual(h.size(made.id), CGSize(width: 100, height: 20))
        let pocket = h.add(Pocket(CGRect(x: 600, y: 100, width: 100, height: 100))), there = BoardID(owner: pocket)
        h.editor.transact { transaction in expect(transaction.move([column], to: there)) }
        let new = h.add(Rung(CGRect(x: 900, y: 900, width: 200, height: 60)))
        h.editor.transact { transaction in
            expect(transaction.move([new], to: there))
            transaction.stand([new], at: LineSpot(in: column, after: made.id), on: there)
        }
        expectEqual(h.editor.file[there][new]?.box, CGRect(x: 120, y: 160, width: 100, height: 20))
    },
    test("its size there is its own from then on: made another, moved along the line, or carried with the column, it keeps it, and taken out it's as it was") {
        let h = try columnHarness()
        let (column, ids) = h.column([50])
        let rung = h.add(Rung(CGRect(x: 900, y: 900, width: 200, height: 60)))
        h.editor.put([rung], in: column)
        let bigger = CGSize(width: 160, height: 40)
        h.editor.transact { $0.update(rung) { $0.box?.size = bigger } }
        expectEqual(h.size(rung), bigger)
        h.drag(rung, by: CGPoint(x: 0, y: 70))
        expectEqual(h.line(column), ids + [rung])
        expectEqual(h.size(rung), bigger)
        let pocket = h.add(Pocket(CGRect(x: 600, y: 100, width: 100, height: 100))), there = BoardID(owner: pocket)
        h.editor.transact { transaction in expect(transaction.move([column], to: there)) }
        expectEqual(h.editor.file[there][rung]?.box?.size, bigger, "it came with its line")
        h.editor.transact { transaction in expect(transaction.move([column], from: there, to: .root)) }
        h.editor.put([rung], in: nil)
        expectEqual(h.size(rung), bigger)
    },
    test("one its kind keeps, one the step gives a size, and one in a step that lays everything out itself, stay the size they are") {
        let h = try columnHarness()
        let (column, _) = h.column([50])
        let size = CGSize(width: 200, height: 60), frame = CGRect(origin: CGPoint(x: 900, y: 900), size: size)
        let kept = h.add(Rung(frame, isKept: true)), given = h.add(Rung(frame)), planned = h.add(Rung(frame))
        h.editor.put([kept], in: column)
        h.editor.transact { transaction in
            transaction.givesSize(given)
            transaction.setContainer(given, to: column)
        }
        h.editor.transact { transaction in
            transaction.makesRoom = false
            transaction.setContainer(planned, to: column)
        }
        expectEqual(h.line(column).prefix(3), [planned, given, kept])
        expectEqual([planned, given, kept].map { h.size($0) }, [size, size, size])
        expectEqual([planned, given, kept].map { h.at($0)?.y }, [130, 200, 270], "stood in the line all the same")
    },
    test("dragged over a line, it's as it was until it's let go, and then goes to its place from where it was seen") {
        let h = try columnHarness()
        let (column, _) = h.column([50])
        let rung = h.add(Rung(CGRect(x: 500, y: 100, width: 200, height: 60)))
        h.press(at: CGPoint(x: 600, y: 130))
        h.drag(to: CGPoint(x: 400, y: 140))
        h.drag(to: CGPoint(x: 170, y: 140))                                     // its middle there, over the first's
        expectEqual(h.size(rung), CGSize(width: 200, height: 60))
        h.release()
        expectEqual(h.line(column).first, rung)
        expectEqual(h.editor.document[rung]?.box, CGRect(x: 120, y: 130, width: 100, height: 20))
        expectEqual(h.editor.drawingOffset(of: rung), .zero, "its middle was there already")
    },
    test("what a plugin draws over a shape is kept clear in the line") {
        let h = try columnHarness([Contributor(id: "hats") { r in r.roomOver { shape, _ in shape.kind == Disc.kind ? 15 : 0 } }])
        let (column, ids) = h.column([50])
        let disc = h.add(Disc(CGRect(x: 900, y: 900, width: 50, height: 50)))
        h.editor.put([disc], in: column)
        expectEqual(h.at(disc)?.y, 145)
        expectEqual(h.at(ids[0])?.y, 205)
        h.editor.transact { $0.sendToBack([disc]) }
        expectEqual(h.at(ids[0])?.y, 130)
        expectEqual(h.at(disc)?.y, 205)
    },
    test("a frozen shape goes where its line goes and nobody is refused; a frozen column takes nothing") {
        let log = RefusalLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), LaddersPlugin(), FreezingPlugin(log: log), dragPlugin()])
        let (column, ids) = h.column([50, 50])
        h.editor.freeze([ids[1]])
        let new = h.box(900, 900)
        h.editor.put([new], in: column)
        expectEqual(h.at(ids[1])?.y, 250)
        expectEqual(log.refusals, [])
        h.editor.freeze([column])
        let late = h.box(130, 140)
        expectEqual(h.editor.transact { $0.settle([late]) }, .refused(by: [column]))
        expectEqual(h.line(column), [new] + ids)
    },
    test("what has its middle over one goes in, however little of it lies there: a click in its corner with a tool puts a shape in") {
        let h = try columnHarness()
        let column = h.add(Ladder(at: CGPoint(x: 100, y: 100)))
        let wide = h.box(-145, 190, 500, 400)                                   // its middle at (105, 390): out
        h.editor.transact { _ = $0.settle([wide]) }
        expectEqual(h.editor.holder(of: wide), nil)
        let near = h.box(-40, 95, 300, 200)                                     // its middle at (110, 195), the column's corner
        h.editor.transact { _ = $0.settle([near]) }
        expectEqual(h.editor.holder(of: near), column)
    },
    test("two let go on either side of one, its middle between them, stay out of it; with one of them over it, both go in") {
        let h = try columnHarness()
        let (column, _) = h.column([])                                          // x 100 to 240
        let left = h.box(-60, 120), right = h.box(300, 120)
        h.editor.transact { _ = $0.settle([left, right]) }
        expectEqual(h.line(column), [])
        expectEqual([left, right].map { h.at($0)?.x }, [-60, 300])
        let over = h.box(60, 120), far = h.box(180, 160)
        h.editor.transact { _ = $0.settle([over, far]) }
        expectEqual(h.line(column), [over, far])
    },
    test("Insert at a point, beside one and at a place by name: in the line where the point is, under the one, and first") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50])                                  // at 130 and 190
        let placement = try require(h.editor.registry.placement(forTool: ToolID(placing: Plank.kind)))      // 120 × 30
        let under = try require(h.editor.insert(placement, named: "Add Plank", beside: [ids[0]]))
        expectEqual(h.line(column), [ids[0], under, ids[1]])
        expectEqual(h.at(under), CGPoint(x: 120, y: 190))
        let first = try require(h.editor.insert(placement, named: "Add Plank", at: LineSpot(in: column)))
        expectEqual(h.line(column), [first, ids[0], under, ids[1]])
        h.editor.undo()
        expectEqual(h.line(column), [ids[0], under, ids[1]], "a step")
        h.editor.place(placement, at: CGPoint(x: 103, y: 185))                  // by its edge, between the first two
        expectEqual(h.line(column).count, 4)
        expectEqual(h.line(column)[0], ids[0])
        expectEqual(h.line(column)[2], under)
        expect(h.editor.insert(ToolID(placing: Plank.kind), at: CGPoint(x: 238, y: 104)), "in its corner")
        expectEqual(h.line(column).firstIndex(of: ids[0]), 1)
        expectEqual(h.editor.insert(placement, named: "Add Plank", at: LineSpot(in: ids[0])), nil, "no line there")
    },
    test("pressed down in one, a shape stands in its place there from the press on: nothing follows the pointer, and the release changes nothing") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50])                                  // at 130 and 190
        h.editor.setTool(ToolID(placing: Plank.kind))
        h.press(at: CGPoint(x: 103, y: 185))
        let new = try require(h.line(column).dropFirst().first)
        expectEqual(h.line(column), [ids[0], new, ids[1]])
        expectEqual(h.at(new), CGPoint(x: 120, y: 190))
        expect(h.editor.session == nil)
        let put = h.editor.document
        h.drag(to: CGPoint(x: 700, y: 500))
        h.release()
        expectEqual(h.editor.document, put)
        h.editor.undo()
        expectEqual(h.line(column), ids, "one step")
        h.editor.setTool(ToolID(placing: Plank.kind))
        h.press(at: CGPoint(x: 700, y: 500))
        expect(h.editor.session != nil, "on the board it follows the pointer as ever")
        h.release()
    },
    test("a program's place in a line: several in the order given, after the one it names, whatever is among them") {
        let h = try columnHarness()
        let (column, ids) = h.column([20, 20, 20])
        let new = [h.box(900, 900), h.box(900, 100)]
        h.editor.transact { $0.stand([new[0], ids[0], new[1]], at: LineSpot(in: column, after: ids[1])) }
        expectEqual(h.line(column), [ids[1], new[0], ids[0], new[1], ids[2]])
        h.editor.transact { $0.stand([ids[2], new[1]], at: LineSpot(in: column)) }
        expectEqual(h.line(column), [ids[2], new[1], ids[1], new[0], ids[0]])
    },
    test("a drag over one marks the place it would stand, where the release puts it") {
        let h = try columnHarness()
        let (_, ids) = h.column([50, 50, 50])
        let loose = h.box(600, 300, 100, 20)
        h.press(at: CGPoint(x: 610, y: 310))
        h.drag(to: CGPoint(x: 500, y: 310))
        expectEqual((h.editor.session as? TranslatingSession)?.mark?.from, nil)
        h.drag(to: CGPoint(x: 140, y: 188))                                     // its middle at 188, past the first's at 155
        let mark = try require((h.editor.session as? TranslatingSession)?.mark)
        expectEqual([mark.from, mark.to], [CGPoint(x: 120, y: 185), CGPoint(x: 220, y: 185)])
        h.release()
        expectEqual(h.at(loose), CGPoint(x: 120, y: 190))
        expectEqual(h.at(ids[1])?.y, 220)
    },
    test("where a drag is marked in a line, the snapping guides aren't drawn: the line says where it goes") {
        let log = AdjusterLog(), h = try columnHarness([gridPlugin(log)])
        _ = h.column([50])
        _ = h.box(600, 300, 100, 20)
        h.press(at: CGPoint(x: 610, y: 310))
        h.drag(to: CGPoint(x: 500, y: 310))
        _ = renderBitmap(h.editor, size: CGSize(width: 40, height: 40))
        expectEqual(log.draws, 1)
        h.drag(to: CGPoint(x: 140, y: 188))
        _ = renderBitmap(h.editor, size: CGSize(width: 40, height: 40))
        expectEqual(log.draws, 1)
        h.release()
    },
    test("somebody else's step meanwhile leaves what the press carries where the pointer has it, its place kept") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50])
        h.press(at: CGPoint(x: 150, y: 155))
        h.drag(to: CGPoint(x: 400, y: 300))
        let held = h.at(ids[0])
        let new = h.box(900, 900)
        h.editor.put([new], in: column)
        expectEqual(h.at(ids[0]), held)
        expectEqual(h.at(new)?.y, 130)
        expectEqual(h.at(ids[1])?.y, 250)
        h.release()
        expectEqual(h.editor.holder(of: ids[0]), nil)
        expectEqual(h.at(ids[1])?.y, 190)
    },
    test("a line on a board that isn't shown stands right too, as shapes are put on it and taken off") {
        let h = try columnHarness()
        let pocket = h.add(Pocket(CGRect(x: 600, y: 100, width: 100, height: 100))), there = BoardID(owner: pocket)
        let (column, ids) = h.column([50, 50])
        h.editor.transact { transaction in expect(transaction.move([column], to: there)) }
        let new = h.box(900, 900)
        h.editor.transact { transaction in
            expect(transaction.move([new], to: there))
            transaction.translate([new], by: CGPoint(x: -770, y: -790), on: there)      // over the first
            transaction.settle([new], on: there)
        }
        let board = h.editor.file[there]
        expectEqual(([new] + ids).map { board[$0]?.box?.minY }, [130, 190, 250])
        expectEqual(board[column]?.box?.height, 230)
        h.editor.transact { transaction in expect(transaction.move([ids[0]], from: there, to: .root)) }
        expectEqual([new, ids[1]].map { h.editor.file[there][$0]?.box?.minY }, [130, 190])
    },
    test("a shape laid out taller with nothing written of it has its line stood up again in the step that made it so") {
        let h = try columnHarness()
        let column = h.add(Ladder(at: CGPoint(x: 100, y: 100)))
        let under = h.box(900, 900), pile = h.add(Pile(CGRect(x: 900, y: 900, width: 100, height: 20), layers: 1))
        h.editor.put([under, pile], in: column)
        h.editor.transact { $0.bringToFront([pile]) }
        let loose = h.box(900, 100)
        h.editor.undoHistory.group("Elsewhere") {
            h.editor.transact { $0.update(loose) { $0.box?.origin.x += 1 } }
            h.editor.setLayoutInput(Piles.waiting, true, for: pile)
        }
        expectEqual(h.at(under)?.y, 180)
        h.editor.undo()
        expectEqual(h.at(under)?.y, 160, "in that step")
    },
    test("what a line moves glides there, but the shape being edited") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50])
        h.wait(2_000)
        let new = h.box(900, 900)
        h.editor.put([new], in: column)
        expect(h.editor.isGliding(ids[0]))
        expect(h.editor.isGliding(ids[1]))
        h.wait(2_000)
        let made = ShapeRecord(Box(CGRect(x: 900, y: 900, width: 100, height: 50)))
        h.editor.transact {
            $0.insert(made)
            $0.setContainer(made.id, to: column)
        }
        expect(!h.editor.isGliding(made.id), "one the step made was never seen anywhere else")
        expect(h.editor.isGliding(new))
    },
    test("one resized by its left side or its top, put back at its place in the line, doesn't glide there; those under it do") {
        let h = try columnHarness()
        let (_, ids) = h.column([50, 50])
        h.wait(2_000)
        h.editor.transact { $0.update(ids[0]) { $0.box = CGRect(x: 90, y: 110, width: 130, height: 70) } }
        expectEqual(h.at(ids[0]), CGPoint(x: 120, y: 130))
        expect(!h.editor.isGliding(ids[0]))
        expect(h.editor.isGliding(ids[1]))
    },
    test("a board without such a container does nothing of lines, and a line that stands right is written nothing") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50])
        let before = h.editor.revision
        h.editor.transact { $0.translate([column], by: .zero) }
        expectEqual(h.editor.revision, before)
        h.editor.transact { $0.translate([column], by: CGPoint(x: 10, y: 5)) }
        expectEqual(ids.map { h.at($0) }, [CGPoint(x: 130, y: 135), CGPoint(x: 130, y: 195)])
    },
    test("a container let go in a line is judged by what it holds alone, and takes in nothing it lies over there") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50, 50])
        let pen = h.add(Corral(CGRect(x: 600, y: 100, width: 100, height: 120))), inside = h.box(610, 110, 40, 40)
        h.editor.put([inside], in: pen)
        h.drag(pen, by: CGPoint(x: -480, y: 60))
        expectEqual(h.line(column).count, 4)
        expectEqual(ids.map { h.editor.holder(of: $0) }, [column, column, column])
        expectEqual(h.editor.holder(of: inside), pen)
        h.drag(pen, by: CGPoint(x: 0, y: 120))
        expectEqual(h.line(column), ids + [pen])
        expectEqual(h.editor.holder(of: inside), pen)
    },
    test("what a step says a press is about to carry stays where it is put in a line, which stands the rest up round it") {
        let h = try columnHarness()
        let (column, ids) = h.column([50, 50])
        let copy = ShapeRecord(Box(CGRect(x: 120, y: 130, width: 100, height: 50)))
        h.editor.transact { transaction in
            transaction.insert(copy)
            transaction.willCarry([copy.id])
            transaction.stand([copy.id], at: LineSpot(in: column, after: ids[0]))
        }
        expectEqual(h.at(copy.id), CGPoint(x: 120, y: 130))
        h.editor.transact { _ = $0.stepInLine([ids[1]], towardFirst: true) }
        expectEqual(h.at(ids[1])?.y, 190, "its place is kept, and it is an ordinary shape again after")
        expectEqual(h.at(copy.id)?.y, 250)
    },
    test("what is drawn over a shape heard of after its step was committed has its room in that step still") {
        let hats = Hats()
        let h = try columnHarness([Contributor(id: "hats") { r in
            r.roomOver { shape, _ in hats.worn.contains(shape.id) ? 15 : 0 }
            r.service { editor in HatRack(hats, editor) }
        }])
        let (_, ids) = h.column([50, 50])
        hats.next = [ids[1]]
        h.editor.transact("Hat") { $0.update(ids[1], as: Box.self) { $0.frame.size.height = 60 } }
        expectEqual(h.at(ids[1])?.y, 205)
        h.editor.undo()
        expectEqual(h.at(ids[1])?.y, 190)
    },
])
