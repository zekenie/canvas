@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import TestKit

// Making room below a shape that grows (`Transaction.makeRoom()`, which `transact` runs as a step finishes), with
// CanvasTesting's piles standing in for tables: a pile is 20 world units a layer, and a shape below it that its new
// bottom comes nearer than 32 (`Style.roomReach`) moves down by as much as the pile grew, keeping its gap.

@MainActor private func roomHarness() throws -> EditorHarness {
    try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), PilesPlugin(), FreezingPlugin()])
}

extension EditorHarness {
    fileprivate func y(_ id: ShapeID) -> CGFloat? { editor.document[id]?.box?.minY }
    fileprivate func x(_ id: ShapeID) -> CGFloat? { editor.document[id]?.box?.minX }
    fileprivate func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 100, _ height: CGFloat = 50) -> ShapeID {
        add(Box(CGRect(x: x, y: y, width: width, height: height)))
    }
    fileprivate func keeper(_ x: CGFloat, _ y: CGFloat, layers: Int) -> ShapeID {
        add(Keeper(CGRect(x: x, y: y, width: 100, height: 20), layers: layers))
    }
    fileprivate func slate(_ x: CGFloat, _ y: CGFloat, layers: Int) -> ShapeID {
        add(Slate(CGRect(x: x, y: y, width: 100, height: 20), layers: layers))
    }
    fileprivate func pile(_ x: CGFloat, _ y: CGFloat, layers: Int, width: CGFloat = 100) -> ShapeID {
        add(Pile(CGRect(x: x, y: y, width: width, height: 20), layers: layers))
    }
    fileprivate func at(_ id: ShapeID) -> CGPoint? { editor.document[id]?.box?.origin }
    fileprivate var bytes: Data { (try? BoardCodec(registry: editor.registry).encode(editor.document)) ?? Data() }
}

@MainActor let makingRoomTests = Suite("Making room", [
    test("a pile that grows pushes what its new bottom reaches below it down by the growth, in the same step") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)                  // y 0…40
        let near = h.box(0, 60)                             // a gap of 20
        let aside = h.box(300, 60)                          // not under it
        let far = h.box(0, 300)                             // beyond the reach of what's pushed
        h.editor.setLayers(3, of: pile)                     // bottom 60
        expectEqual(h.y(near), 80, "pushed by 20, the gap of 20 kept")
        expectEqual(h.y(aside), 60, "nothing sideways")
        expectEqual(h.y(far), 300)
        expectEqual(h.editor.undoHistory.undoName, "Add Layer", "one step, its name kept")
    },
    test("a shape a step says makes room does whatever its kind, and only where it's taller, in that step") {
        let h = try roomHarness()
        let tall = h.box(0, 0, 100, 40), near = h.box(0, 60)
        h.editor.transact("Grow") { $0.update(tall) { $0.box?.size.height = 90 } }
        expectEqual(h.y(near), 60, "a box makes none by itself")
        h.editor.undo()
        h.editor.transact("Grow") { transaction in
            transaction.update(tall) { $0.box?.size.height = 90 }
            transaction.makesRoom(for: tall)
        }
        expectEqual(h.y(near), 110, "pushed by 50, the gap of 20 kept")
        h.editor.transact("Shrink") { transaction in
            transaction.update(tall) { $0.box?.size.height = 30 }
            transaction.makesRoom(for: tall)
        }
        expectEqual(h.y(near), 110)
        h.editor.undo()
        h.editor.undo()
        expectEqual(h.y(near), 60, "one step")
    },
    test("a container grown to hold a place in it goes right and down only, as far past the place as asked, and pushes what it comes to; one that holds it already, or can't, is as it was") {
        let h = try roomHarness()
        let corral = h.add(Corral(CGRect(x: 0, y: 0, width: 300, height: 200)))
        let beside = h.box(320, 40), below = h.box(20, 220), far = h.box(2_000, 40)
        var held = false
        h.editor.transact("Grow") { held = $0.grow(corral, toHold: CGRect(x: 340, y: 260, width: 100, height: 40), inset: 50) }
        expect(held)
        expectEqual(h.editor.document[corral]?.box, CGRect(x: 0, y: 0, width: 490, height: 350))
        expectEqual(h.x(beside), 510, "the gap of 20 it had")
        expectEqual(h.y(below), 370)
        expectEqual(h.x(far), 2_000)
        h.editor.undo()
        expectEqual(h.editor.document[corral]?.box, CGRect(x: 0, y: 0, width: 300, height: 200), "one step")
        expectEqual(h.x(beside), 320)
        let before = h.editor.document
        h.editor.transact("Grow") { held = $0.grow(corral, toHold: CGRect(x: 100, y: 100, width: 50, height: 50), inset: 20) }
        expect(held && h.editor.document == before, "room enough")
        for rect in [CGRect(x: -10, y: 100, width: 50, height: 50), CGRect(x: 100, y: -10, width: 50, height: 50), .null] {
            h.editor.transact("Grow") { held = $0.grow(corral, toHold: rect, inset: 20) }
            expect(!held && h.editor.document == before, "\(rect)")
        }
        // In another, that one grows round it.
        let outer = h.add(Corral(CGRect(x: -100, y: -100, width: 420, height: 320)))
        h.editor.put([corral], in: outer)
        h.editor.transact("Grow") { $0.grow(corral, toHold: CGRect(x: 340, y: 40, width: 100, height: 40), inset: 50) }
        let (inner, around) = try (require(h.editor.document[corral]?.box), require(h.editor.document[outer]?.box))
        expect(around.maxX >= inner.maxX + 16, "\(around) round \(inner)")
    },
    test("shapes a step says grew, of kinds that make no room, make it in a container, on this board or another; on the board itself none is made") {
        for isElsewhere in [false, true] {
            let ids = (0..<5).map { _ in ShapeID() }, pocket = ShapeID()
            func shape(_ props: some ShapeProps, _ id: ShapeID, in holder: ShapeID? = nil) -> AnyShapeRecord {
                AnyShapeRecord(ShapeRecord(id: id, props)).copy(as: id, container: holder)
            }
            // Each 40 tall till now, one after the other, in a corral that just holds them; and two on the board.
            let shapes = [shape(Corral(CGRect(x: 0, y: 0, width: 140, height: 120)), ids[0]),
                          shape(Box(CGRect(x: 20, y: 20, width: 100, height: 70)), ids[1], in: ids[0]), shape(Box(CGRect(x: 20, y: 60, width: 100, height: 70)), ids[2], in: ids[0]),
                          shape(Box(CGRect(x: 400, y: 20, width: 100, height: 70)), ids[3]), shape(Box(CGRect(x: 400, y: 60, width: 100, height: 70)), ids[4])]
            let owner = shape(Pocket(CGRect(x: 0, y: 900, width: 100, height: 100)), pocket)
            let file = CanvasFile(root: CanvasDocument(shapes: isElsewhere ? [owner] : shapes + [owner]), children: isElsewhere ? [pocket: CanvasDocument(shapes: shapes)] : [:])
            let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), PocketsPlugin(), PilesPlugin()], file: file)
            let before = h.file, was = Dictionary(uniqueKeysWithValues: ids.dropFirst().map { ($0, CGSize(width: 100, height: 40)) })
            h.editor.transact("Move") { $0.grew(was, on: isElsewhere ? BoardID(owner: pocket) : .root) }
            expectEqual(ids.map { h.file.record($0)?.box?.minY }, [0, 20, 90, 20, 60])
            expectEqual(h.file.record(ids[0])?.box, CGRect(x: 0, y: 0, width: 140, height: 176), "as far under the last as the gap a container keeps")
            h.editor.undo()
            expectEqual(h.file, before)
        }
    },
    test("what the new bottom doesn't reach stays, and the gap closes") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)                  // bottom 40
        let below = h.box(0, 100)                           // a gap of 60: 60 is not under 20 + 32
        h.editor.setLayers(3, of: pile)
        expectEqual(h.y(below), 100)
        h.editor.setLayers(4, of: pile)                     // a gap of 40 now: under 20 + 32
        expectEqual(h.y(below), 120, "the gap of 40 it had kept")
    },
    test("each shape pushed pushes what it now reaches, so a column moves down together") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)                  // bottom 40
        let first = h.box(0, 50), second = h.box(20, 110), third = h.box(40, 170, 200)
        let wide = h.box(-200, 400, 600)                    // 180 under the third: not reached
        h.editor.setLayers(5, of: pile)                     // +60
        expectEqual([h.y(first), h.y(second), h.y(third), h.y(wide)], [110, 170, 230, 400])
        h.editor.undo()
        expectEqual([h.y(first), h.y(second), h.y(third)], [50, 110, 170], "one Undo takes the growth and the moves")
    },
    test("one Undo is exact, and Redo puts the moves back, in the board's bytes") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)
        _ = h.box(0, 50)
        _ = h.box(0, 110)
        let before = h.bytes
        h.editor.setLayers(4, of: pile)
        let after = h.bytes
        expect(before != after)
        h.editor.undo()
        expectEqual(h.bytes, before)
        h.editor.redo()
        expectEqual(h.bytes, after)
    },
    test("a shape two growths reach moves by the larger, once") {
        let h = try roomHarness()
        let left = h.pile(0, 0, layers: 2), right = h.pile(200, 0, layers: 2)
        let under = h.box(0, 50, 300)
        h.editor.transact("Add Layer") { transaction in
            transaction.update(left, as: Pile.self) { $0.props.layers = 3 }       // +20
            transaction.update(right, as: Pile.self) { $0.props.layers = 5 }      // +60
        }
        expectEqual(h.y(under), 110)
    },
    test("shrinking pulls nothing up") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 4)                  // bottom 80
        let below = h.box(0, 90)
        h.editor.setLayers(2, of: pile)
        expectEqual(h.y(below), 90, "nothing pulled up")
        h.editor.setLayers(4, of: pile)                     // +40: the gap of 50 it has now is under 40 + 32
        expectEqual(h.y(below), 130, "growing back pushes from the gap it has now")
    },
    test("a shape laid out taller by a value set for it is measured without it") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)                  // bottom 40 at rest
        let below = h.box(0, 50)
        let steps = h.editor.undoHistory.undoName
        h.editor.setLayoutInput(Piles.waiting, true, for: pile)   // drawn a layer taller: no step, no write
        expectEqual(h.y(below), 50)
        expectEqual(h.editor.undoHistory.undoName, steps)
        h.editor.setLayers(3, of: pile)                     // at rest 40 → 60, drawn 60 → 80
        expectEqual(h.y(below), 70, "by the layer written, not the one shown")
    },
    test("in a container, what's pushed stays in it, and the container grows to hold it, pushing in its own container") {
        let h = try roomHarness()
        let pen = h.add(Corral(CGRect(x: 0, y: 0, width: 300, height: 300)))
        let pile = h.pile(16, 16, layers: 2)                // bottom 56
        let inner = h.add(Corral(CGRect(x: 16, y: 70, width: 200, height: 200)))   // bottom 270, 30 inside
        let held = h.box(30, 100)
        h.editor.put([pile, inner], in: pen)
        h.editor.put([held], in: inner)
        let next = h.box(0, 320)                            // 20 under the pen
        let beside = h.box(230, 100, 50, 20)
        h.editor.put([beside], in: pen)
        h.editor.setLayers(5, of: pile)                     // +60
        expectEqual(h.y(inner), 130, "pushed in the pen")
        expectEqual(h.y(held), 160, "what it holds goes with it")
        expectEqual(h.editor.holder(of: inner), pen)
        expectEqual(h.editor.document[pen]?.box?.height, 346, "grown to hold it the gap inside: 330 + 16")
        expectEqual(h.y(next), 366, "pushed by the pen's growth of 46")
        expectEqual(h.y(beside), 100, "not under it")
        h.editor.undo()
        expectEqual([h.y(inner), h.y(held), h.y(next)], [70, 100, 320])
        expectEqual(h.editor.document[pen]?.box?.height, 300)
    },
    test("only the shapes at its level: one on the board under a container isn't pushed by what grows in it") {
        let h = try roomHarness()
        let pen = h.add(Corral(CGRect(x: 0, y: 0, width: 300, height: 300)))
        let pile = h.pile(16, 16, layers: 2)                // bottom 56, far inside
        h.editor.put([pile], in: pen)
        let outside = h.box(0, 60)                           // on the board, across the pen's middle: another level
        h.editor.setLayers(3, of: pile)
        expectEqual(h.y(outside), 60)
        expectEqual(h.editor.document[pen]?.box?.height, 300, "nothing taken past its bottom")
    },
    test("a read-only shape never moves, and stops the push in its column") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)                  // bottom 40
        let frozen = h.box(0, 50)
        let under = h.box(0, 120, 50)                       // 20 under the frozen one, 80 under the pile
        let open = h.box(90, 50)                            // under the pile too, beside the frozen one
        h.editor.freeze([frozen])
        h.editor.setLayers(4, of: pile)                     // +40
        expectEqual(h.y(frozen), 50, "left overlapping, for the person")
        expectEqual(h.y(under), 120)
        expectEqual(h.y(open), 90)
    },
    test("a shape the step put in or moved is pushed as any is, when the growth reaches where it put it") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)                  // bottom 40
        let moved = h.box(400, 0)
        var added: ShapeID?, far: ShapeID?
        h.editor.transact("Add Layer") { transaction in
            transaction.update(pile, as: Pile.self) { $0.props.layers = 4 }       // +40: reaches 112
            transaction.update(moved) { $0.box?.origin = CGPoint(x: 0, y: 50) }
            let id = ShapeID(), other = ShapeID()
            transaction.insert(ShapeRecord(id: id, Box(CGRect(x: 0, y: 100, width: 100, height: 50))))
            transaction.insert(ShapeRecord(id: other, Box(CGRect(x: 0, y: 400, width: 100, height: 50))))
            added = id
            far = other
        }
        expectEqual(h.y(moved), 90, "pushed from where the step moved it")
        expectEqual(added.flatMap { h.y($0) }, 140, "and one it put in")
        expectEqual(far.flatMap { h.y($0) }, 400, "what the growth doesn't reach stays")
    },
    test("a shape the step puts below what it pushes is pushed with it, never run into") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)                  // bottom 40
        let first = h.box(0, 80)                            // 40 under it: not reached by +20 alone
        var added: ShapeID?
        h.editor.transact("Add Layer") { transaction in
            transaction.update(pile, as: Pile.self) { $0.props.layers = 5 }       // +60
            let id = ShapeID()
            transaction.insert(ShapeRecord(id: id, Box(CGRect(x: 0, y: 150, width: 100, height: 50))))   // 20 under the first
            added = id
        }
        expectEqual(h.y(first), 140)
        expectEqual(added.flatMap { h.y($0) }, 210, "its gap under the first kept")
    },
    test("a shape that keeps room below it (`roomKeptBelow`) as it grows leaves at least that much under its new bottom, where the gap was less; where it was more, the gap is kept") {
        let h = try roomHarness()
        let keeper = h.keeper(0, 0, layers: 2)              // bottom 40, keeps 30 below
        let near = h.box(0, 50)                             // a gap of 10
        let roomy = h.box(200, 0)                           // not under it
        h.editor.setKeeperLayers(3, of: keeper)                   // bottom 60
        expectEqual(h.y(near), 60 + Keeper.kept, "a gap of 30 under the new bottom, not the 10 it had")
        expectEqual(h.y(roomy), 0)
        let wide = h.keeper(400, 0, layers: 2)
        let far = h.box(400, 80)                            // a gap of 40
        h.editor.setKeeperLayers(3, of: wide)                     // +20
        expectEqual(h.y(far), 100, "a gap of 40 kept: more than it keeps")
        let pile = h.pile(800, 0, layers: 2)
        let tight = h.box(800, 50)
        h.editor.setLayers(3, of: pile)
        expectEqual(h.y(tight), 70, "a pile keeps none: the gap of 10 as it was")
        h.editor.undo()
        expectEqual(h.y(tight), 50)
    },
    test("a shape the step placed against the growth (`placedAgainstGrowth`) is moved only by what pushed the shape above it, never again by that growth") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)                  // bottom 40
        var placed: ShapeID?, plain: ShapeID?
        h.editor.transact("Add Layer") { transaction in
            transaction.update(pile, as: Pile.self) { $0.props.layers = 4 }       // +40: bottom 80
            let id = ShapeID(), other = ShapeID()
            transaction.insert(ShapeRecord(id: id, Box(CGRect(x: 0, y: 100, width: 100, height: 50))))        // 20 under the new bottom
            transaction.insert(ShapeRecord(id: other, Box(CGRect(x: 200, y: 0, width: 100, height: 50))))
            transaction.placedAgainstGrowth = [id]
            placed = id
            plain = other
        }
        expectEqual(placed.flatMap { h.y($0) }, 100, "where the step put it: the gap of 20 under the grown pile")
        expectEqual(plain.flatMap { h.y($0) }, 0)
        h.editor.undo()
        let again = h.pile(0, 300, layers: 2)               // bottom 340
        var below: ShapeID?
        h.editor.transact("Add Layer") { transaction in
            transaction.update(again, as: Pile.self) { $0.props.layers = 4 }      // +40: bottom 380
            let id = ShapeID()
            transaction.insert(ShapeRecord(id: id, Box(CGRect(x: 0, y: 400, width: 100, height: 50))))        // 20 under the new bottom
            below = id
        }
        expectEqual(below.flatMap { h.y($0) }, 440, "without it a shape put in is pushed by the growth, as any is")
    },
    test("a shape the step both moved and grew pushes nothing: it is where the step meant it") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)
        let near = h.box(0, 400)
        h.editor.transact("Add Layer") { transaction in
            // At 300 and four layers tall it ends at 380, 20 above the box: the step wrote that gap.
            transaction.update(pile, as: Pile.self) { $0.props.layers = 4; $0.props.frame.origin.y = 300 }
        }
        expectEqual(h.y(near), 400)
    },
    test("a pile that grows wider and taller pushes what is under its new width too") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2, width: 100)      // 0…100 across, bottom 40
        let under = h.box(120, 50, 50)                      // under the width it takes next
        h.editor.transact("Add Layer") { transaction in
            transaction.update(pile, as: Pile.self) { $0.props.layers = 3; $0.props.frame.size.width = 200 }
        }
        expectEqual(h.y(under), 70)
    },
    test("with the editor's index kept, the push finds what it reaches on the board as without it") {
        for kept in [false, true] {
            let h = try roomHarness()
            let pile = h.pile(0, 0, layers: 2)
            let first = h.box(0, 50), second = h.box(20, 110), aside = h.box(300, 60)
            var crowd: [ShapeID] = []
            for index in 0..<120 { crowd.append(h.box(CGFloat(1000 + index * 120), 5000, 100, 50)) }
            if kept { _ = h.editor.paintOrder(in: CGRect(x: -10_000, y: -10_000, width: 40_000, height: 40_000)) }
            var added: ShapeID?
            h.editor.transact("Add Layer") { transaction in
                transaction.update(pile, as: Pile.self) { $0.props.layers = 5 }   // +60
                let id = ShapeID()
                transaction.insert(ShapeRecord(id: id, Box(CGRect(x: 40, y: 190, width: 100, height: 50))))
                added = id
            }
            expectEqual([h.y(first), h.y(second), h.y(aside)], [110, 170, 60], kept ? "index kept" : "index cold")
            expectEqual(added.flatMap { h.y($0) }, 250, "the shape put in under the column, \(kept ? "index kept" : "index cold")")
            expect(crowd.allSatisfy { h.y($0) == 5000 }, "the crowd far away stays")
            h.editor.undo()
            expectEqual([h.y(first), h.y(second)], [50, 110])
        }
    },
    test("a member carried by a pushed container is not taken for one the step placed: grown later, it makes room") {
        let h = try roomHarness()
        let pen = h.add(Corral(CGRect(x: 0, y: 100, width: 300, height: 300)))
        let inner = h.pile(16, 116, layers: 2)              // bottom 156
        let held = h.box(16, 170, 100, 40)
        h.editor.put([inner, held], in: pen)
        let pile = h.pile(0, 0, layers: 2)                  // bottom 40, the pen 60 under it
        h.editor.transact("Add Layer") { transaction in
            transaction.update(pile, as: Pile.self) { $0.props.layers = 5 }       // +60: the pen is 60 under, and carried
            transaction.makeRoom()
            transaction.update(inner, as: Pile.self) { $0.props.layers = 3 }      // +20 inside the pen
        }
        expectEqual(h.y(pen), 160)
        expectEqual(h.y(inner), 176)
        expectEqual(h.y(held), 250, "pushed inside the pen by the pile grown after the pen was carried: 230 + 20")
    },
    test("asked again in the same step, it makes room once; madeRoom says what it moved") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)
        let below = h.box(0, 50)
        var first: [ShapeID: CGPoint] = [:], second: [ShapeID: CGPoint] = [:], made: [ShapeID: CGPoint] = [:]
        h.editor.transact("Add Layer") { transaction in
            transaction.update(pile, as: Pile.self) { $0.props.layers = 3 }
            first = transaction.makeRoom()
            second = transaction.makeRoom()
            made = transaction.madeRoom
        }
        expectEqual(first, [below: CGPoint(x: 0, y: 20)])
        expectEqual(second, [:])
        expectEqual(made, [below: CGPoint(x: 0, y: 20)])
        expectEqual(h.y(below), 70, "and the step's own run found nothing more")
    },
    test("past the most moves a step makes, the rest stay") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)                  // bottom 40
        var column: [ShapeID] = []
        for index in 0..<210 { column.append(h.box(0, 50 + CGFloat(index) * 30, 100, 20)) }   // gaps of 10
        h.editor.setLayers(3, of: pile)
        let pushed = column.filter { h.y($0) != 50 + CGFloat(column.firstIndex(of: $0)!) * 30 }
        expectEqual(pushed.count, 200)
        expectEqual(pushed, Array(column.prefix(200)), "from the top")
    },
    test("a push is the same at any zoom: the reach is in world units, never what the view makes of it") {
        var results: [[CGFloat?]] = []
        for zoom in [1, 0.5, 0.35] as [CGFloat] {
            let h = try roomHarness()
            h.editor.camera.setZoom(zoom, around: .zero)
            let pile = h.pile(0, 0, layers: 2)              // bottom 40
            let near = h.box(0, 60), far = h.box(0, 200)
            h.editor.setLayers(3, of: pile)
            results.append([h.y(near), h.y(far)])
        }
        expectEqual(results, [[80, 200], [80, 200], [80, 200]])
    },
    test("what grows on another board, written in this step, makes room there: one step, one Undo") {
        let pocket = ShapeID(), pile = ShapeID(), under = ShapeID(), aside = ShapeID()
        func shape(_ props: some ShapeProps, _ id: ShapeID) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, props)) }
        let file = CanvasFile(
            root: CanvasDocument(shapes: [shape(Pocket(CGRect(x: 0, y: 0, width: 100, height: 100)), pocket)]),
            children: [pocket: CanvasDocument(shapes: [shape(Pile(CGRect(x: 0, y: 0, width: 100, height: 20), layers: 2), pile),
                                                       shape(Box(CGRect(x: 0, y: 60, width: 100, height: 50)), under),
                                                       shape(Box(CGRect(x: 300, y: 60, width: 100, height: 50)), aside)])])
        let h = try EditorHarness(plugins: [FixturesPlugin(), PocketsPlugin(), PilesPlugin(), FreezingPlugin()], file: file)
        @MainActor func y(_ id: ShapeID) -> CGFloat? { h.file.record(id)?.box?.minY }
        let there = BoardID(owner: pocket)
        let before = (try? BoardCodec(registry: h.editor.registry).encode(h.file)) ?? Data()
        var made: [ShapeID: CGPoint] = [:]
        h.editor.transact("Add Layer") { transaction in
            transaction.update(pile, on: there, as: Pile.self) { $0.props.layers = 3 }   // bottom 60, the box 60 under it
            made = transaction.madeRoom
        }
        expectEqual([y(under), y(aside)], [80, 60])
        expectEqual(made[under], CGPoint(x: 0, y: 20), "the step says what it moved there")
        expectEqual(h.editor.undoHistory.undoName, "Add Layer")
        h.editor.undo()
        expectEqual(y(under), 60)
        expectEqual((try? BoardCodec(registry: h.editor.registry).encode(h.file)) ?? Data(), before, "one Undo, exact")
        h.editor.redo()
        expectEqual(y(under), 80)
        // A pile the step moved there first is where the step meant it, as on the board shown.
        h.editor.undo()
        h.editor.transact("Add Layer") { transaction in
            transaction.translate([pile], by: CGPoint(x: 0, y: 200), on: there)
            transaction.update(pile, on: there, as: Pile.self) { $0.props.layers = 6 }
        }
        expectEqual(y(under), 60, "nothing pushed by a growth that was moved there")
    },
    test("a container made read-only in the step doesn't grow, and what's in it isn't pushed") {
        let h = try roomHarness()
        let pen = h.add(Corral(CGRect(x: 0, y: 0, width: 300, height: 120)))
        let pile = h.pile(16, 16, layers: 2)                // bottom 56
        let held = h.box(16, 80, 100, 20)                   // bottom 100, 20 inside the pen's bottom
        h.editor.put([pile, held], in: pen)
        h.editor.transact("Add Layer") { transaction in
            transaction.update(pile, as: Pile.self) { $0.props.layers = 5 }       // +60: would push the box, and grow the pen
            transaction.update(pen) { $0[Frozen.self] = true }
        }
        expectEqual(h.y(held), 80)
        expectEqual(h.editor.document[pen]?.box?.height, 120)
    },
    test("a kind that makes room when written does it for an agent's write, as a pile does, and for a person's never") {
        let h = try roomHarness()
        let slate = h.slate(0, 0, layers: 2)                // y 0…40
        let near = h.box(0, 60)                             // a gap of 20
        h.editor.setSlateLayers(3, of: slate, byAgent: false)
        expectEqual(h.y(near), 60, "typed by a person: grows over what's below")
        h.editor.setSlateLayers(4, of: slate, byAgent: true)    // bottom 80, from 60: +20
        expectEqual(h.y(near), 80, "written by an agent: pushed by the growth, the gap kept")
        expectEqual(h.editor.undoHistory.undoName, "Add Layer", "one step")
        h.editor.undo()
        expectEqual(h.y(near), 60)
    },
    test("a shape an agent's step placed itself, beside one it grew, isn't pushed, and a container that holds what is pushed grows") {
        let h = try roomHarness()
        let pen = h.add(Corral(CGRect(x: 0, y: 0, width: 300, height: 130)))
        let slate = h.slate(16, 16, layers: 2)              // bottom 56
        let below = h.box(16, 70)                           // 14 under it, bottom 120: 10 inside the pen
        h.editor.put([slate, below], in: pen)
        h.editor.setSlateLayers(5, of: slate, byAgent: true)    // +60
        expectEqual(h.y(below), 130)
        expectEqual(h.editor.document[pen]?.box?.height, 196, "grown to hold it, 16 inside: 180 + 16")
        let placed = h.slate(500, 0, layers: 1)
        let after = h.box(500, 40)
        h.editor.transact("Both") {
            $0.byAgent = true
            $0.update(placed, as: Slate.self) { $0.props.layers = 3 }
            $0.placedAgainstGrowth.insert(after)
        }
        expectEqual(h.y(after), 40, "placed against the growth already: it is where the step put it")
    },
    test("a pile widened by its words pushes what is beside it right by as much, keeping the gap, in the same step") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 1)                  // x 0…100, y 0…20
        let near = h.box(130, 0)                            // a gap of 30
        let above = h.box(130, -200), below = h.box(130, 200), left = h.box(-300, 0)
        h.editor.setWidth(160, of: pile)                    // right edge 160: +60
        expectEqual(h.x(near), 190, "pushed by 60, the gap of 30 kept")
        expectEqual([h.at(above), h.at(below), h.at(left)], [CGPoint(x: 130, y: -200), CGPoint(x: 130, y: 200), CGPoint(x: -300, y: 0)], "what's above, below and to the left stays")
        expectEqual(h.editor.undoHistory.undoName, "Widen", "one step, its name kept")
        h.editor.undo()
        expectEqual(h.x(near), 130)
    },
    test("a row of three moves along together, each pushing the next") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 1)
        let first = h.box(130, 0), second = h.box(280, 10), third = h.box(430, 20)    // gaps of 30 and 50
        let beyond = h.box(900, 0)                          // 470 past the third: not reached
        h.editor.setWidth(160, of: pile)
        expectEqual([h.x(first), h.x(second), h.x(third), h.x(beyond)], [190, 340, 490, 900])
        h.editor.undo()
        expectEqual([h.x(first), h.x(second), h.x(third)], [130, 280, 430], "one Undo takes the widening and the moves")
    },
    test("a gap that stays wide enough is left alone, one that comes too near is pushed whole") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 1)                  // right edge 100
        let roomy = h.box(200, 0)                           // a gap of 100: 40 left after +60, past the reach of 32
        let near = h.box(100, 100)                          // the same row, a gap of 0 a row below: nothing in the way
        h.editor.setWidth(160, of: pile)
        expectEqual(h.x(roomy), 200, "the gap left is more than the reach: not touched")
        expectEqual(h.x(near), 100, "no overlap up and down")
        let tight = h.box(170, 0)                           // a gap of 10 more: 170 is under 160 + 32
        h.editor.setWidth(190, of: pile)                    // +30
        expectEqual(h.x(tight), 200, "the gap of 10 kept")
        expectEqual(h.x(roomy), 230, "and what it reaches in turn: 200 now a gap of 10 under 230 + 32")
    },
    test("a shape that keeps room beside it as it widens leaves at least that much, where the gap was less; where it was more, the gap is kept") {
        let h = try roomHarness()
        let keeper = h.keeper(0, 0, layers: 1)              // right edge 100, keeps 50 beside
        let near = h.box(110, 0)                            // a gap of 10
        let far = h.box(500, 0)                             // far past what it keeps and what the push reaches
        h.editor.setKeeperWidth(130, of: keeper)            // +30: right edge 130
        expectEqual(h.x(near), 130 + Keeper.keptBeside, "a gap of 50 beside the new edge, not the 10 it had")
        expectEqual(h.x(far), 500)
        let pile = h.pile(0, 300, layers: 1)
        let tight = h.box(110, 300)
        h.editor.setWidth(130, of: pile)
        expectEqual(h.x(tight), 140, "a pile keeps none: the gap of 10 as it was")
    },
    test("a card a little lower or higher is pushed by its title's room over it, one clear of that is not") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 3)                  // y 0…60
        let lower = h.box(130, 80)                          // its title's row reaches 32 above it: up to 48, over the pile's rows
        let clearBelow = h.box(130, 140)                    // title up to 108: clear
        let higher = h.box(130, -100, 100, 50)              // bottom -50: the pile's own title's row reaches up to -32... -50 is clear
        let nearHigher = h.box(130, -75, 100, 50)           // bottom -25: inside the pile's title room
        h.editor.setWidth(160, of: pile)
        expectEqual([h.x(lower), h.x(nearHigher)], [190, 190], "a little lower or higher: pushed")
        expectEqual([h.x(clearBelow), h.x(higher)], [130, 130], "clear of the title's room: not")
    },
    test("a container the push takes shapes past the right edge of grows wider, and pushes on the board") {
        let h = try roomHarness()
        let pen = h.add(Corral(CGRect(x: 0, y: 0, width: 300, height: 300)))
        let pile = h.pile(16, 16, layers: 1)                // right edge 116
        let held = h.box(200, 16, 80, 50)                   // right edge 280, 20 inside the pen
        h.editor.put([pile, held], in: pen)
        let next = h.box(330, 100)                          // 30 beside the pen
        let below = h.box(0, 320)
        h.editor.setWidth(220, of: pile)                    // right edge 236: +120, reaches 116 + 120 + 32 = 268
        expectEqual(h.x(held), 320, "pushed in the pen")
        expectEqual(h.editor.document[pen]?.box?.width, 416, "grown to hold it the gap inside: 400 + 16")
        expectEqual(h.editor.document[pen]?.box?.height, 300)
        expectEqual(h.x(next), 446, "pushed by the pen's growth of 116")
        expectEqual(h.at(below), CGPoint(x: 0, y: 320), "below it stays")
        expectEqual(h.editor.holder(of: held), pen)
        h.editor.undo()
        expectEqual([h.x(held), h.x(next)], [200, 330])
        expectEqual(h.editor.document[pen]?.box?.width, 300)
    },
    test("a read-only card stays and stops its row") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 1)
        let frozen = h.box(130, 0)
        let behind = h.box(280, 0)                          // 50 past the frozen one: reached only through it
        let open = h.box(130, 60, 100, 20)                  // beside it, and clear of the frozen one's row
        h.editor.freeze([frozen])
        h.editor.setWidth(160, of: pile)
        expectEqual([h.x(frozen), h.x(behind)], [130, 280], "left overlapping, for the person")
        expectEqual(h.x(open), 130, "its title's room puts the frozen one's row apart from this one's")
    },
    test("a pile that grows both ways pushes down as ever and right, and what both reach goes both ways") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 2)                  // x 0…100, y 0…40
        let under = h.box(0, 50), beside = h.box(130, 0), both = h.box(130, 50)
        let bytes = h.bytes
        h.editor.transact("Both") { transaction in
            transaction.widenedByWords(pile)
            transaction.update(pile, as: Pile.self) { $0.props.layers = 3; $0.props.frame.size.width = 160 }   // +20 down, +60 right
        }
        expectEqual(h.at(under), CGPoint(x: 0, y: 70), "down, as ever")
        expectEqual(h.at(beside), CGPoint(x: 190, y: 0), "right")
        expectEqual(h.at(both), CGPoint(x: 190, y: 70), "both ways")
        h.editor.undo()
        expectEqual(h.bytes, bytes)
    },
    test("a pile that narrows pulls nothing back, and growing again pushes from the gap it has now") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 1, width: 160)
        let beside = h.box(190, 0)
        h.editor.setWidth(100, of: pile)
        expectEqual(h.x(beside), 190)
        h.editor.setWidth(160, of: pile)                    // +60: a gap of 90 now, under 60 + 32 past the old edge
        expectEqual(h.x(beside), 250)
    },
    test("a width a person gives by hand pushes nothing, whatever else the step does") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 1)
        let beside = h.box(130, 0)
        h.editor.setWidth(160, of: pile, byWords: false)
        expectEqual(h.x(beside), 130, "dragged wider: over what's beside it, for the person")
        let other = h.pile(0, 300, layers: 1)
        let under = h.box(0, 330), next = h.box(130, 300)
        h.editor.transact("Resize") { $0.update(other, as: Pile.self) { $0.props.layers = 3; $0.props.frame.size.width = 200 } }
        expectEqual(h.at(next), CGPoint(x: 130, y: 300), "taller as it's dragged, wider by hand: the push is down alone")
        expectEqual(h.y(under), 370)
    },
    test("one Undo is exact, and Redo puts the pushes back, in the board's bytes") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 1)
        _ = h.box(130, 0)
        _ = h.box(280, 0)
        let before = h.bytes
        h.editor.setWidth(200, of: pile)
        let after = h.bytes
        expect(before != after)
        h.editor.undo()
        expectEqual(h.bytes, before)
        h.editor.redo()
        expectEqual(h.bytes, after)
    },
    test("with the editor's index kept, the push right finds what it reaches on the board as without it") {
        for kept in [false, true] {
            let h = try roomHarness()
            let pile = h.pile(0, 0, layers: 1)
            let first = h.box(130, 0), second = h.box(280, 0), aside = h.box(130, 300)
            var crowd: [ShapeID] = []
            for index in 0..<120 { crowd.append(h.box(5000, CGFloat(1000 + index * 120), 100, 50)) }
            if kept { _ = h.editor.paintOrder(in: CGRect(x: -10_000, y: -10_000, width: 40_000, height: 40_000)) }
            var added: ShapeID?
            h.editor.transact("Widen") { transaction in
                transaction.widenedByWords(pile)
                transaction.update(pile, as: Pile.self) { $0.props.frame.size.width = 160 }
                let id = ShapeID()
                transaction.insert(ShapeRecord(id: id, Box(CGRect(x: 430, y: 0, width: 100, height: 50))))
                added = id
            }
            expectEqual([h.x(first), h.x(second), h.x(aside)], [190, 340, 130], kept ? "index kept" : "index cold")
            expectEqual(added.flatMap { h.x($0) }, 490, "the shape put in beside the row, \(kept ? "index kept" : "index cold")")
            expect(crowd.allSatisfy { h.x($0) == 5000 }, "the crowd far away stays")
            h.editor.undo()
            expectEqual([h.x(first), h.x(second)], [130, 280])
        }
    },
    test("past the most moves a step makes, the rest of a row stay, from the nearest") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 1)
        var row: [ShapeID] = []
        for index in 0..<210 { row.append(h.box(110 + CGFloat(index) * 110, 0, 100, 20)) }   // gaps of 10
        h.editor.setWidth(130, of: pile)
        let pushed = row.filter { h.x($0) != 110 + CGFloat(row.firstIndex(of: $0)!) * 110 }
        expectEqual(pushed.count, 200)
        expectEqual(pushed, Array(row.prefix(200)), "from the nearest")
    },
    test("one budget serves both ways, the push down first") {
        let h = try roomHarness()
        let pile = h.pile(0, 0, layers: 1)                  // x 0…100, y 0…20
        var column: [ShapeID] = [], row: [ShapeID] = []
        for index in 0..<150 { column.append(h.box(0, 30 + CGFloat(index) * 30, 100, 20)) }       // gaps of 10 under it
        for index in 0..<150 { row.append(h.box(110 + CGFloat(index) * 110, 0, 100, 20)) }        // gaps of 10 beside it
        let origins = Dictionary(uniqueKeysWithValues: (column + row).map { ($0, h.at($0)!) })
        h.editor.transact("Both") { transaction in
            transaction.widenedByWords(pile)
            transaction.update(pile, as: Pile.self) { $0.props.layers = 2; $0.props.frame.size.width = 130 }   // +20 down, +30 right
        }
        let moved = (column + row).filter { h.at($0) != origins[$0] }
        expectEqual(moved.count, 200, "three hundred are reached, two hundred move")
        expectEqual(column.filter { h.at($0) != origins[$0] }.count, 150, "the push down first")
        expectEqual(row.filter { h.at($0) != origins[$0] }, Array(row.prefix(50)), "then what is left of the budget, from the nearest")
    },
    test("a kind that doesn't make room grows over what's below, as before") {
        let h = try roomHarness()
        let box = h.box(0, 0)
        let below = h.box(0, 60)
        h.editor.transact { $0.update(box) { $0.box?.size.height = 100 } }
        expectEqual(h.y(below), 60)
    },
])
