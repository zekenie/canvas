@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import TestKit

// Giving back the room that what opens in place took (`MakesRoomAsItGrows.opened(_:)`, GivingRoom.swift), with CanvasTesting's drawers
// standing in for a file's cards: a drawer is 20 world units a layer, and a fold of it that's open as many layers more as it says.

@MainActor private final class Room {
    let h: EditorHarness
    var editor: CanvasEditor { h.editor }

    init(file: CanvasFile? = nil) throws {
        let plugins: [any CanvasPlugin] = [FixturesPlugin(), CorralsPlugin(), PocketsPlugin(), PilesPlugin(), FreezingPlugin()]
        h = try file.map { try EditorHarness(plugins: plugins, file: $0) } ?? EditorHarness(plugins: plugins)
    }

    func y(_ id: ShapeID) -> CGFloat? { editor.document[id]?.box?.minY }
    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 100, _ height: CGFloat = 20) -> ShapeID { h.add(Box(CGRect(x: x, y: y, width: width, height: height))) }
    func drawer(_ x: CGFloat, _ y: CGFloat, layers: Int = 1, open: [Int] = []) -> ShapeID {
        h.add(Drawer(CGRect(x: x, y: y, width: 100, height: 20), layers: layers, open: open))
    }
    func corral(_ rect: CGRect, holding ids: [ShapeID]) -> ShapeID {
        let corral = h.add(Corral(rect))
        editor.put(ids, in: corral)
        return corral
    }
    func tall(_ id: ShapeID) -> CGFloat? { editor.document[id]?.box?.height }
    func move(_ id: ShapeID, to y: CGFloat) { editor.transact("Move") { $0.update(id) { $0.box?.origin.y = y } } }

    /// Where everything is: the shapes alone, in the bytes a board has them in.
    var shapes: Data { (try? BoardCodec(registry: editor.registry).encode(editor.document)) ?? Data() }
    /// The whole file, with what it keeps of what's open.
    var bytes: Data { (try? BoardCodec(registry: editor.registry).encode(h.file)) ?? Data() }

    /// Whether the file keeps anything of what's open.
    var keepsAny: Bool { String(decoding: bytes, as: UTF8.self).contains("room-taken") }

    /// Two shapes at one level that lie over each other, neither in the other; "" for none.
    var overlaps: String {
        let shapes = editor.document.shapes.filter { $0.box != nil }.map { ($0, editor.shapeContext.frame(of: $0)!) }
        for (index, a) in shapes.enumerated() {
            for b in shapes.dropFirst(index + 1) where editor.holder(of: a.0.id) == editor.holder(of: b.0.id) {
                let over = a.1.intersection(b.1)
                if !over.isNull, over.width > 0.01, over.height > 0.01 { return "\(a.0.kind) \(a.1) over \(b.0.kind) \(b.1)" }
            }
        }
        return ""
    }

    /// The same file, saved and opened again.
    func reopened() throws -> Room { try Room(file: BoardCodec(registry: editor.registry).decode(bytes).file) }
}

private struct Dice: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// A corral with a column of drawers, 10 apart, a wide box under the column, and two boxes on the board under the corral.
@MainActor private struct Column {
    let room: Room, corral: ShapeID, drawers: [ShapeID], foot: ShapeID, under: [ShapeID], start: Data

    init(slack: CGFloat = 16) throws {
        room = try Room()
        drawers = (0..<4).map { [room] in room.drawer(20, 20 + CGFloat($0) * 30) }
        foot = room.box(20, 140, 200)
        corral = room.corral(CGRect(x: 0, y: 0, width: 260, height: 160 + slack), holding: drawers + [foot])
        under = [room.box(0, 200 + slack), room.box(120, 240 + slack)]
        start = room.shapes
    }
    var editor: CanvasEditor { room.editor }
    func turn(_ index: Int, _ fold: Int = 10) { editor.turn(fold, of: drawers[index]) }
}

@MainActor let givingRoomTests = Suite("Giving room back", [
    test("opened and closed, one leaves everything as it was: what's under it, what holds it, and what's under that") {
        let c = try Column()
        c.turn(0)
        expectEqual(c.drawers.map { c.room.y($0) }, [20, 250, 280, 310])
        expectEqual([c.room.y(c.foot), c.room.tall(c.corral)], [340, 376])
        expectEqual(c.under.map { c.room.y($0) }, [416, 456], "and on the board")
        c.turn(0)
        expectEqual(c.room.shapes, c.start)
        expectEqual(c.editor.roomTaken(by: c.drawers[0]), nil, "nothing is kept of what's closed")
        expect(!String(decoding: c.room.bytes, as: UTF8.self).contains("room-taken"))
    },
    test("several open close in any order") {
        for order in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
            for slack in [16, 60, 230] as [CGFloat] {
                let c = try Column(slack: slack)
                for index in 0..<3 { c.turn(index) }
                for index in order {
                    c.turn(index)
                    expectEqual(c.room.overlaps, "", "\(order), \(slack)")
                }
                expectEqual(c.room.shapes, c.start, "\(order), \(slack)")
            }
        }
    },
    test("folds of one open and close in any order, and each gives back its own") {
        let c = try Column()
        c.turn(0, 3)
        c.turn(0, 5)
        c.turn(0, 3)
        expectEqual(c.room.y(c.drawers[1]), 150, "the other fold's five layers")
        c.turn(0, 5)
        expectEqual(c.room.shapes, c.start)
    },
    test("only what it pushed goes back: a gap that was there stays") {
        let room = try Room(), drawer = room.drawer(0, 0)
        let near = room.box(0, 300), far = room.box(0, 700), start = room.shapes
        room.editor.turn(5, of: drawer)                                 // foot 120: neither reached
        expectEqual([room.y(near), room.y(far)], [300, 700])
        room.editor.turn(5, of: drawer)
        expectEqual(room.shapes, start)
        room.editor.turn(14, of: drawer)                                // foot 300: the first pushed by all of it, the second by none
        expectEqual([room.y(near), room.y(far)], [580, 700])
        room.editor.turn(14, of: drawer)
        expectEqual(room.shapes, start)
    },
    test("a kind that keeps room under it as it grows gives that back too") {
        let room = try Room(), drawer = room.drawer(0, 0), corral = room.corral(CGRect(x: -20, y: -20, width: 200, height: 60), holding: [drawer])
        let under = room.box(0, 44), start = room.shapes
        room.editor.turn(4, of: drawer)
        expect(room.y(under)! - (room.tall(corral)! - 20) >= 4)
        room.editor.turn(4, of: drawer)
        expectEqual(room.shapes, start)
    },
    test("what was moved by hand while it was open stays, and nothing lands on it") {
        let c = try Column()
        c.turn(0)
        c.room.move(c.drawers[2], to: 300)                              // from 280
        c.turn(0)
        expectEqual(c.drawers.map { c.room.y($0) }, [20, 50, 300, 110])
        expectEqual(c.room.y(c.foot), 140)
        expectEqual(c.room.overlaps, "")
        expectEqual(c.room.tall(c.corral), 336, "tall enough for it, and no more")
    },
    test("dragged together with what it pushed, or with what it's in and what's under that, it still gives back") {
        let room = try Room(), top = room.drawer(0, 0), under = [room.box(0, 40), room.box(0, 80)]
        room.editor.turn(10, of: top)
        room.editor.transact("Move") { $0.translate(Set([top] + under), by: CGPoint(x: 300, y: 50)) }
        room.editor.turn(10, of: top)
        expectEqual(([top] + under).map { room.y($0) }, [50, 90, 130])
        let c = try Column(), all = Set([c.corral] + c.under)
        c.turn(0)
        c.editor.transact("Move") { $0.translate(all, by: CGPoint(x: 300, y: 50)) }
        c.turn(0)
        c.editor.transact("Move") { $0.translate(all, by: CGPoint(x: -300, y: -50)) }
        expectEqual(c.room.shapes, c.start)
    },
    test("picked up and put back in one step, a drag given up or a nudge there and back, one that was pushed was put nowhere") {
        let c = try Column()
        c.turn(0)
        c.editor.undoHistory.group("Move") {
            c.room.move(c.drawers[2], to: 600)
            c.room.move(c.drawers[2], to: 280)
        }
        expect(c.editor.undoHistory.undoName != "Move", "and nothing to undo")
        c.turn(0)
        expectEqual(c.room.shapes, c.start)
        // In two steps it's where it was put.
        c.turn(0)
        c.room.move(c.drawers[2], to: 600)
        c.room.move(c.drawers[2], to: 280)
        c.turn(0)
        expectEqual(c.room.y(c.drawers[2]), 280)
    },
    test("a container drawn round it and what it pushed, or taken away from round them, with nothing moved: it still gives back") {
        for isDrawn in [true, false] {
            let room = try Room(), top = room.drawer(20, 20), under = room.box(20, 60)
            let first = isDrawn ? nil : room.corral(CGRect(x: 0, y: 0, width: 200, height: 100), holding: [top, under])
            room.editor.turn(10, of: top)
            if let first {
                room.editor.transact("Take Out") { $0.setContainer([top, under], to: nil) }
                room.editor.transact("Delete") { $0.delete([first]) }
            } else {
                _ = room.corral(CGRect(x: 0, y: 0, width: 200, height: 300), holding: [top, under])
            }
            expectEqual(room.y(under), 260)
            room.editor.turn(10, of: top)
            expectEqual(room.y(under), 60, "drawn: \(isDrawn)")
        }
    },
    test("what's put where one was goes stops it under it, clear") {
        let room = try Room(), drawer = room.drawer(0, 0), wide = room.box(0, 30, 300), last = room.box(0, 60, 300)
        room.editor.turn(20, of: drawer)
        let put = room.box(150, 40, 100, 100)                           // beside the open drawer, where the wide ones were
        room.editor.turn(20, of: drawer)
        expectEqual(room.y(put), 40)
        expectEqual([room.y(wide), room.y(last)], [172, 202], "under it, each as far from the last as it was")
        expectEqual(room.overlaps, "")
    },
    test("what's deleted while it's open is no matter, nor is what's added under it") {
        let c = try Column()
        c.turn(0)
        c.editor.transact("Delete") { $0.delete([c.drawers[1]]) }
        let added = c.room.box(20, 600)                                 // on the board, over nothing
        c.turn(0)
        expectEqual([c.drawers[2], c.drawers[3], c.foot].map { c.room.y($0) }, [80, 110, 140])
        expectEqual(c.room.tall(c.corral), 176)
        expectEqual(c.room.y(added), 600)
    },
    test("what another one still open is in the way of waits under it, and goes back as that closes") {
        // Two drawers side by side over a wide box: the second opens into the room the first made, and takes none of its own.
        let room = try Room(), left = room.drawer(0, 0), right = room.drawer(150, 0), wide = room.box(0, 40, 250)
        let corral = room.corral(CGRect(x: -20, y: -20, width: 300, height: 100), holding: [left, right, wide]), under = room.box(0, 100), start = room.shapes
        room.editor.turn(20, of: left)
        room.editor.turn(12, of: right)
        let both = room.shapes
        expectEqual(room.y(wide), 440)
        room.editor.turn(20, of: left)
        expectEqual(room.overlaps, "")
        expect(room.y(wide)! > 260 && room.y(wide)! < 440, "\(room.y(wide)!)")
        expect(room.tall(corral)! < 500 && room.y(under)! < 500)
        room.editor.turn(12, of: right)
        expectEqual(room.shapes, start, "the other gives back the rest")
        // Undone one by one, it's as it was open.
        room.editor.undo()
        room.editor.undo()
        expectEqual(room.shapes, both)
    },
    test("a container kept tall by another that's open gives back the rest as that closes") {
        let room = try Room(), left = room.drawer(0, 0), right = room.drawer(150, 0)
        let corral = room.corral(CGRect(x: -20, y: -20, width: 300, height: 60), holding: [left, right]), under = room.box(0, 60), start = room.shapes
        room.editor.turn(20, of: left)
        room.editor.turn(12, of: right)
        room.editor.turn(20, of: left)
        expectEqual(room.tall(corral), 20 + 260 + 16)
        expectEqual(room.y(under), 296)
        room.editor.turn(12, of: right)
        expectEqual(room.shapes, start)
    },
    test("saved and opened again while it's open, it closes the same") {
        let c = try Column()
        c.turn(0)
        c.turn(2)
        let room = try c.room.reopened()
        expectEqual(room.bytes, c.room.bytes)
        room.editor.turn(10, of: c.drawers[0])
        room.editor.turn(10, of: c.drawers[2])
        expectEqual(room.shapes, c.start)
    },
    test("each step is one, undone and done again") {
        let c = try Column()
        c.turn(0)
        let open = c.room.bytes
        c.turn(0)
        let closed = c.room.bytes
        expectEqual(c.editor.undoHistory.undoName, "Close Fold")
        c.editor.undo()
        expectEqual(c.room.bytes, open, "as it was open")
        c.editor.undo()
        expectEqual(c.room.shapes, c.start)
        c.editor.redo()
        expectEqual(c.room.bytes, open)
        c.turn(0)
        expectEqual(c.room.bytes, closed, "closed after a redo")
        c.editor.undo()
        c.editor.redo()
        expectEqual(c.room.bytes, closed)
    },
    test("what's typed in one that's open is taken and given back with the rest, and what it's taller by closed stays taken") {
        let c = try Column()
        c.turn(0, 4)
        for layers in 2...5 { c.editor.setDrawerLayers(layers, of: c.drawers[0]) }
        expectEqual(c.room.y(c.drawers[1]), 50 + 80 + 80)
        c.turn(0, 4)
        expectEqual(c.room.y(c.drawers[1]), 50 + 80, "four layers more than it was, for good")
        expectEqual(c.room.tall(c.corral), 176 + 80)
        c.turn(0, 4)
        c.editor.setDrawerLayers(1, of: c.drawers[0])
        expectEqual(c.room.y(c.drawers[1]), 210, "a line taken out gives nothing back")
        c.turn(0, 4)
        expectEqual(c.room.y(c.drawers[1]), 130)
    },
    test("lines typed, taken out and typed again in one that's open take the room once") {
        let c = try Column()
        c.turn(0)
        c.editor.setDrawerLayers(4, of: c.drawers[0])
        let y = c.room.y(c.drawers[1])
        c.editor.setDrawerLayers(1, of: c.drawers[0])
        c.editor.setDrawerLayers(4, of: c.drawers[0])
        expectEqual(c.room.y(c.drawers[1]), y)
        c.editor.setDrawerLayers(1, of: c.drawers[0])
        c.turn(0)
        expectEqual(c.room.shapes, c.start)
    },
    test("what's kept of one that's open is no more for every line typed after one is taken out") {
        let room = try Room(), top = room.drawer(0, 0)
        _ = room.box(0, 40)
        let start = room.shapes
        room.editor.turn(10, of: top)
        @MainActor func type(_ layers: Int) { room.editor.setDrawerLayers(layers, of: top) }
        for layers in [3, 2, 3] { type(layers) }
        let size = room.bytes.count
        for _ in 0..<20 { type(2); type(3) }
        expectEqual(room.bytes.count, size)
        type(1)
        room.editor.turn(10, of: top)
        expectEqual(room.shapes, start)
    },
    test("room left by lines taken out stays under what's opened and closed after, till the last closes") {
        let c = try Column()
        c.turn(0)
        c.editor.setDrawerLayers(6, of: c.drawers[0])
        c.editor.setDrawerLayers(1, of: c.drawers[0])
        let before = c.room.shapes
        c.turn(0, 3)
        c.turn(0, 3)
        expectEqual(c.room.shapes, before)
        c.turn(0)
        expectEqual(c.room.shapes, c.start)
    },
    test("one that was open from the start moves nothing as it closes, and opens into the room it left") {
        // As a program puts it down: open, with what's below laid out under it.
        let room = try Room(), top = room.h.add(Drawer(CGRect(x: 0, y: 0, width: 100, height: 20), open: [10])), next = room.box(0, 240), last = room.box(0, 270)
        let start = room.shapes
        room.editor.turn(10, of: top)
        expectEqual([room.y(next), room.y(last)], [240, 270])
        let again = try room.reopened()
        again.editor.turn(10, of: top)
        expectEqual(again.shapes, start, "what's under it stays")
        // Opened further, it takes what it needs past that, and gives it back.
        again.editor.turn(12, of: top)
        expectEqual([again.y(next), again.y(last)], [480, 510])
        again.editor.turn(10, of: top)
        expectEqual([again.y(next), again.y(last)], [280, 310], "as far under it as they were")
        again.editor.turn(10, of: top)
        again.editor.turn(12, of: top)
        expectEqual(again.shapes, start)
        // What was put in that room meanwhile is moved as anything is, and back.
        again.editor.turn(10, of: top)
        again.move(next, to: 30)
        let put = again.shapes
        again.editor.turn(10, of: top)
        expectEqual(again.y(next), 230, "as far under it as it was put")
        expectEqual(again.overlaps, "")
        again.editor.turn(10, of: top)
        expectEqual(again.shapes, put)
    },
    test("the room one left as it closed is no longer its own once it's somewhere else: what's under it there is moved as anything is") {
        let room = try Room(), top = room.drawer(0, 0, open: [10]), under = room.box(0, 240), other = room.box(400, 30)
        room.editor.turn(10, of: top)
        room.editor.transact("Move") { $0.update(top) { $0.box?.origin.x = 400 } }
        room.editor.turn(10, of: top)
        expectEqual(room.y(other), 230, "10 under it, as it was")
        room.editor.turn(10, of: top)
        expectEqual([room.y(other), room.y(under)], [30, 240])
    },
    test("one that gets shorter with nothing closed gives nothing back, open or not") {
        let c = try Column()
        c.editor.setDrawerLayers(5, of: c.drawers[0])
        c.editor.setDrawerLayers(1, of: c.drawers[0])
        expectEqual(c.room.y(c.drawers[1]), 130)
    },
    test("what grows between, and what an agent writes, is pushed and stays pushed") {
        let c = try Column()
        c.turn(0)
        c.editor.transact("Draw") {
            $0.byAgent = true
            $0.update(c.drawers[1], as: Drawer.self) { $0.props.layers = 3 }
        }
        c.turn(0)
        expectEqual(c.drawers.map { c.room.y($0) }, [20, 50, 120, 150])
        expectEqual(c.room.y(c.foot), 180)
        expectEqual(c.room.tall(c.corral), 216)
        expectEqual(c.room.overlaps, "")
    },
    test("what comes from outside the file, on this board or another, keeps what's to go back but for what it moved") {
        let c = try Column(), pocket = c.room.h.add(Pocket(CGRect(x: 600, y: 0, width: 100, height: 100)))
        c.turn(0)
        c.editor.transact(on: BoardID(owner: pocket), "Elsewhere") { $0.insert(ShapeRecord(Box(CGRect(x: 0, y: 0, width: 10, height: 10)))) }
        c.editor.fromOutside { c.editor.transact { $0.update(c.drawers[3]) { $0.box?.origin.y = 312 } } }
        c.turn(0)
        expectEqual(c.drawers.map { c.room.y($0) }, [20, 50, 80, 312])
        expectEqual(c.room.y(c.foot), 140)
    },
    test("something from outside while it's open, or once it has closed, leaves each step its own to give back as it's undone and done again") {
        for isClosed in [false, true] {
            let room = try Room(), top = room.drawer(0, 0), gone = room.box(0, 100), under = [room.box(0, 60), room.box(0, 140)]
            @MainActor func places() -> [CGFloat?] { under.map { room.y($0) } }
            let away = isClosed ? room.drawer(300, 0) : top
            if isClosed { room.editor.transact("Aside") { $0.update(gone) { $0.box?.origin.x = 300 } } }
            // Something stays open throughout, so there's always some of it kept.
            room.editor.turn(10, of: away)
            if isClosed { for _ in 0..<2 { room.editor.turn(10, of: top) } }
            room.editor.fromOutside { room.editor.transact { $0.delete([gone]) } }
            room.editor.undo()
            expectEqual(places(), isClosed ? [260, 340] : [60, 140])
            room.editor.turn(10, of: top)
            expectEqual(places(), isClosed ? [60, 140] : [260, 340])
            if !isClosed { room.editor.turn(10, of: top) }
            expectEqual(places(), [60, 140], "closed: \(isClosed)")
        }
    },
    test("closed on a board that isn't shown, or while it's another's transaction, it gives back there") {
        let c = try Column(), pocket = c.room.h.add(Pocket(CGRect(x: 600, y: 0, width: 100, height: 100)))
        c.turn(0)
        expect(c.editor.showBoard(BoardID(owner: pocket)))
        c.editor.transact(on: .root, "Close Fold") { $0.update(c.drawers[0], as: Drawer.self) { $0.props.open = [] } }
        expect(c.editor.showBoard(.root))
        expectEqual(c.drawers.map { c.room.y($0) }, [20, 50, 80, 110])
        expectEqual(c.under.map { c.room.y($0) }, [216, 256])
    },
    test("the container moved, or made taller by hand, takes what's in it along: it still closes") {
        let c = try Column()
        c.turn(0)
        c.editor.transact("Move") { $0.translate([c.corral], by: CGPoint(x: 300, y: 70)) }
        c.editor.transact("Resize") { $0.update(c.corral) { $0.box?.size.height += 24 } }
        c.turn(0)
        expectEqual(c.drawers.map { c.room.y($0) }, [90, 120, 150, 180])
        expectEqual(c.room.tall(c.corral), 200, "the 24 it was given stay")
        expectEqual(c.under.map { c.room.y($0) }, [216, 256], "and what it had pushed goes back")
        c.turn(0)
        c.editor.transact("Resize") { $0.update(c.corral) { $0.box?.origin.y -= 40; $0.box?.size.height += 40 } }
        c.turn(0)
        expectEqual(c.drawers.map { c.room.y($0) }, [90, 120, 150, 180], "from its top, too")
    },
    test("one that's locked stays, and the others go back") {
        let c = try Column()
        c.turn(0)
        c.editor.freeze([c.drawers[2]])
        c.turn(0)
        expectEqual(c.drawers.map { c.room.y($0) }, [20, 50, 280, 110])
        expectEqual(c.room.overlaps, "")
    },
    test("what lay over another before it was pushed lies over it again") {
        let room = try Room(), drawer = room.drawer(0, 0), wide = room.box(0, 40, 300), over = room.box(250, 30, 100, 40), start = room.shapes
        room.editor.turn(20, of: drawer)
        expectEqual([room.y(wide), room.y(over)], [440, 30])
        room.editor.turn(20, of: drawer)
        expectEqual(room.shapes, start)
    },
    test("one deleted while it's open, or taken to another board, leaves the room it took, and nothing of it is kept") {
        let c = try Column()
        c.turn(0)
        let open = c.room.bytes
        c.editor.transact("Delete") { $0.delete([c.drawers[0]]) }
        expectEqual(c.room.y(c.drawers[1]), 250)
        expectEqual(c.editor.roomTaken(by: c.drawers[0]), nil)
        c.editor.undo()
        expectEqual(c.room.bytes, open)
        c.turn(0)
        expectEqual(c.room.shapes, c.start)
    },
    test("a board deleted with one open on it takes what was kept of it along") {
        let room = try Room(), pocket = room.h.add(Pocket(CGRect(x: 600, y: 0, width: 100, height: 100)))
        expect(room.editor.showBoard(BoardID(owner: pocket)))
        let top = room.drawer(0, 0), _ = room.box(0, 40)
        room.editor.turn(10, of: top)
        expect(room.editor.showBoard(.root) && room.keepsAny)
        room.editor.transact("Delete") { $0.delete([pocket]) }
        expect(!room.keepsAny)
    },
    test("a step that closes one and opens another leaves nothing over anything") {
        let room = try Room(), left = room.drawer(20, 20), right = room.drawer(150, 20), next = room.drawer(20, 40), foot = room.box(20, 80, 230)
        room.editor.turn(15, of: right)
        room.editor.turn(2, of: left)
        room.editor.transact("Both") {
            $0.update(right, as: Drawer.self) { $0.props.open = [] }
            $0.update(next, as: Drawer.self) { $0.props.open = [15] }
        }
        expectEqual(room.overlaps, "")
        room.editor.turn(15, of: next)
        room.editor.turn(2, of: left)
        expectEqual([next, foot].map { room.y($0) }, [40, 80])
    },
    test("several opened in one step close one by one, each giving back its own") {
        let room = try Room(), top = room.drawer(0, 0), next = room.drawer(0, 30), last = room.box(0, 60), start = room.shapes
        room.editor.transact("Open Folds") { for (id, fold) in [(top, 5), (next, 8)] { $0.update(id, as: Drawer.self) { $0.props.open = [fold] } } }
        expectEqual([room.y(next), room.y(last)], [130, 320])
        let open = room.shapes
        room.editor.turn(5, of: top)
        expectEqual([room.y(next), room.y(last)], [30, 220])
        room.editor.undo()
        expectEqual(room.shapes, open)
        room.editor.turn(8, of: next)
        expectEqual([room.y(next), room.y(last)], [130, 160])
        room.editor.turn(5, of: top)
        expectEqual(room.shapes, start)
    },
    test("what several opened in one step grew between them is as it was to the last bit") {
        let room = try Room(), top = room.drawer(20, 50), next = room.drawer(20, 70)
        _ = room.corral(CGRect(x: 0, y: 0, width: 280, height: 210), holding: [top, next])
        let start = room.shapes
        room.editor.transact("Open") { for (id, fold) in [(top, 2), (next, 7)] { $0.update(id, as: Drawer.self) { $0.props.open = [fold] } } }
        room.editor.turn(2, of: top)
        room.editor.turn(7, of: next)
        expectEqual(room.shapes, start)
    },
    test("one that was closed by an app that keeps nothing of what's open, and what's under it put where it was: it opens and closes from there") {
        let room = try Room(), top = room.drawer(0, 0)
        _ = room.box(0, 40)
        let start = room.shapes, shut = room.h.file[.root]
        room.editor.turn(10, of: top)
        var file = room.h.file
        file.set(shut, for: .root)
        let again = try Room(file: file)
        expect(again.keepsAny)
        for _ in 0..<2 { again.editor.turn(10, of: top) }
        expectEqual(again.shapes, start)
        expect(!again.keepsAny)
    },
    test("with the editor's index kept, it goes back as without it") {
        for kept in [false, true] {
            let c = try Column()
            for index in 0..<120 { _ = c.room.box(CGFloat(1000 + index * 120), 5000) }
            let start = c.room.shapes
            if kept { _ = c.editor.paintOrder(in: CGRect(x: -10_000, y: -10_000, width: 40_000, height: 40_000)) }
            for index in [0, 2, 0, 1, 2, 1] { c.turn(index) }
            expectEqual(c.room.shapes, start, kept ? "index kept" : "index cold")
        }
    },
    test("opened, closed, undone and saved at random: nothing comes to lie over anything, and all closed is as it was") {
        for seed in 1...40 as ClosedRange<UInt64> {
            var random = Dice(seed: seed)
            var room = try Room()
            // Two columns in a corral, over a wide foot, and a row under it, one of them put there open in every other.
            var drawers: [ShapeID] = []
            let opened = Int.random(in: 0..<6, using: &random), wasOpen = seed % 2 == 0 ? [1] : []
            for x in [20, 150] as [CGFloat] {
                for row in 0..<3 {
                    let isUnder = !wasOpen.isEmpty && drawers.count > opened && drawers.count / 3 == opened / 3
                    let y = 20 + CGFloat(row) * CGFloat(Int.random(in: 45...60, using: &random)) + (isUnder ? Pile.layer : 0)
                    drawers.append(room.drawer(x, y, open: drawers.count == opened ? wasOpen : []))
                }
            }
            let first = drawers[opened]
            let foot = room.box(20, 200, 230)
            _ = room.corral(CGRect(x: 0, y: 0, width: 280, height: CGFloat(Int.random(in: 236...400, using: &random))), holding: drawers + [foot])
            for x in [0, 130] as [CGFloat] { _ = room.box(x, 460) }
            guard room.overlaps.isEmpty else { continue }
            // With none of that to undo.
            room = try room.reopened()
            let start = room.shapes
            @MainActor func open(_ id: ShapeID) -> [Int] { room.editor.document[id]?.typed(as: Drawer.self)?.props.open ?? [] }
            for _ in 0..<30 {
                let id = drawers.randomElement(using: &random)!
                switch Int.random(in: 0..<10, using: &random) {
                case 0: room.editor.undo()
                case 1: room.editor.redo()
                case 2: room = try room.reopened()
                default: room.editor.turn([1, 2, 7, 15].randomElement(using: &random)!, of: id)
                }
                expectEqual(room.overlaps, "", "seed \(seed)")
            }
            for id in drawers.shuffled(using: &random) {
                for fold in open(id).shuffled(using: &random) where id != first || !wasOpen.contains(fold) { room.editor.turn(fold, of: id) }
                expectEqual(room.overlaps, "", "seed \(seed), closing")
            }
            if open(first) != wasOpen { room.editor.turn(1, of: first) }
            expectEqual(room.shapes, start, "seed \(seed)")
        }
    },
    test("typed in and moved besides: nothing comes to lie over anything, and whatever the board is by then, open and close leaves it so") {
        for seed in 1...30 as ClosedRange<UInt64> {
            var random = Dice(seed: seed)
            let room = try Room()
            var drawers: [ShapeID] = []
            for x in [20, 150] as [CGFloat] { for row in 0..<3 { drawers.append(room.drawer(x, 20 + CGFloat(row) * 40)) } }
            let foot = room.box(20, 200, 230)
            let corral = room.corral(CGRect(x: 0, y: 0, width: 280, height: 260), holding: drawers + [foot])
            for x in [0, 130] as [CGFloat] { _ = room.box(x, 300) }
            for step in 0..<30 {
                let any = drawers.randomElement(using: &random)!, before = room.shapes
                room.editor.turn(9, of: any)
                room.editor.turn(9, of: any)
                expectEqual(room.shapes, before, "opened and closed: seed \(seed), step \(step)")
                let id = drawers.randomElement(using: &random)!
                var put: (id: ShapeID, y: CGFloat)?
                let isClosing: Bool
                switch Int.random(in: 0..<10, using: &random) {
                case 0...1:
                    isClosing = false
                    room.editor.setDrawerLayers(Int.random(in: 1...6, using: &random), of: id)
                case 2...3:
                    // Put where there's room for it, as a person does, in the corral or under it on the board.
                    isClosing = false
                    let moved = Bool.random(using: &random) ? id : foot
                    let frame = room.editor.shapeContext.frame(of: moved)!, edge = room.editor.document[corral]!.box!
                    let y = CGFloat(Int.random(in: Int(edge.minY)...Int(edge.maxY - frame.height), using: &random))
                    let spot = CGRect(x: frame.minX, y: y, width: frame.width, height: frame.height)
                    if !(drawers + [foot]).contains(where: { $0 != moved && room.editor.shapeContext.frame(of: $0)!.insetBy(dx: 0, dy: -4).intersects(spot) }) { room.move(moved, to: y) }
                default:
                    let fold = [2, 7, 15].randomElement(using: &random)!
                    isClosing = room.editor.document[id]?.typed(as: Drawer.self)?.props.open.contains(fold) == true
                    if isClosing { put = (id, room.y(id)!) }
                    room.editor.turn(fold, of: id)
                }
                if let put { expect(room.y(put.id)! <= put.y, "closing pushes nothing: seed \(seed)") }
                expectEqual(room.overlaps, "", "seed \(seed), step \(step)\(isClosing ? ", closing" : "")")
                let edge = room.editor.document[corral]!.box!
                for id in drawers + [foot] { expect(room.editor.shapeContext.frame(of: id)!.maxY <= edge.maxY, "hangs out: seed \(seed), step \(step)") }
            }
        }
    },
])
