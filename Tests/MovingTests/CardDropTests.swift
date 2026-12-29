import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Moving
import Selection
import TableOfContents
import TestKit

// A drag let go over a card that keeps what's dropped on it (`takesDrops()`, here a pocket's): what it moves goes on the card's
// board, and the person stays. And the way back out: moved to the board a card is on, a shape lands beside the card.

/// Pockets take drops.
@MainActor private let pocketsTakeDrops = Contributor(id: "pocket-drops") { $0.takesDrops(Pocket.self) }

@MainActor private func cardHarness(_ file: CanvasFile, log: RefusalLog = RefusalLog(), _ more: [any CanvasPlugin] = []) throws -> EditorHarness {
    try droppingHarness(file, log: log, [pocketsTakeDrops] + more)
}

extension EditorHarness {
    /// Presses the middle of a shape and drags to a point, by way of one short of it.
    fileprivate func pick(_ id: ShapeID, to point: CGPoint) {
        let frame = editor.document[id]?.box ?? .zero, from = CGPoint(x: frame.midX, y: frame.midY)
        press(at: view(from))
        drag(to: view(CGPoint(x: (from.x + point.x) / 2, y: (from.y + point.y) / 2)))
        drag(to: view(point))
    }

    fileprivate func inside(_ card: ShapeID) -> [ShapeID] { file[BoardID(owner: card)].shapes.map(\.id) }
}

@MainActor let cardDropTests = Suite("Dropping onto a card", [
    test("let go over the card it goes on the card's board, the person staying with the card selected; one step, Move, that undo and redo take whole") {
        let p = ShapeID(), s = ShapeID(), t = ShapeID()
        let h = try cardHarness(CanvasFile(root: board(pocket(p, 400, 0), box(s, 0, 0), box(t, 0, 300)), children: [p: board()]))
        let before = h.file
        h.pick(s, to: CGPoint(x: 500, y: 80))
        expectEqual(h.editor.dropTargetID, p)
        h.release()
        expectEqual(h.inside(p), [s])
        expectEqual(h.editor.board, .root)
        expectEqual(h.editor.selectedShapeIDs, [p])
        expectEqual(h.editor.dropTargetID, nil)
        expectEqual(h.editor.undoHistory.undoName, "Move")
        let after = h.file
        // And the next, at once.
        h.pick(t, to: CGPoint(x: 500, y: 80))
        h.release()
        expectEqual(Set(h.inside(p)), [s, t])
        h.editor.undo()
        try expectFile(h, after, "the second back where it was")
        h.editor.undo()
        try expectFile(h, before, "and the first")
        h.editor.redo()
        try expectFile(h, after, "and in the card again")
    },
    test("only a kind that opts in takes drops, and only one that owns boards can") {
        let p = ShapeID(), s = ShapeID()
        let h = try droppingHarness(CanvasFile(root: board(pocket(p, 400, 0), box(s, 0, 0)), children: [p: board()]))
        h.pick(s, to: CGPoint(x: 500, y: 80))
        expectEqual(h.editor.dropTargetID, nil)
        h.release()
        expectEqual(h.inside(p), [])
        expectEqual(h.frame(of: s), at(450, 30), "laid over it")
        expectThrows(RegistryError.invalid(point: "DropTakingKinds", reason: "boxes has box take drops, whose definition isn't BoardOwning")) {
            _ = try Registry(plugins: [SelectionPlugin()] + movingPlugins(log: RefusalLog(), [Contributor(id: "boxes") { $0.takesDrops(Box.self) }]))
        }
        let report = try Registry(plugins: [SelectionPlugin()] + movingPlugins(log: RefusalLog(), [pocketsTakeDrops])).report
        expect(report.contains("takes drops → pocket"), report)
    },
    test("everything dragged goes, as it lay: a corral with what it holds, another pocket with its board; what's read-only stays") {
        let p = ShapeID(), f = ShapeID(), b = ShapeID(), q = ShapeID(), inner = ShapeID(), s = ShapeID(), stays = ShapeID()
        let h = try cardHarness(CanvasFile(root: board(pocket(p, 2000, 0), corral(f, at(0, 0, 400, 300)), box(b, 40, 40, in: f), pocket(q, 500, 0),
                                                       box(s, 500, 300), box(stays, 700, 300)),
                                           children: [p: board(), q: board(box(inner, 0, 0))]))
        h.freeze([stays])
        h.editor.selectedShapeIDs = [f, q, s, stays]
        h.pick(s, to: CGPoint(x: 2100, y: 80))
        expectEqual(h.editor.dropTargetID, p)
        h.release()
        expectEqual(Set(h.inside(p)), [f, b, q, s])
        expectEqual(h.editor.document.shapes.map(\.id), [p, stays])
        expectEqual(h.frame(of: stays), at(700, 300))
        expectEqual(h.container(of: b), f)
        expectEqual(h.inside(q), [inner])
        let corner = try require(h.frame(of: f)?.origin)
        for (id, x, y) in [(b, 40.0, 40.0), (q, 500, 0), (s, 500, 300)] {
            expectEqual(h.frame(of: id)?.origin, CGPoint(x: corner.x + x, y: corner.y + y))
        }
        expectEqual(h.editor.selectedShapeIDs, [p])
    },
    test("a card that would refuse them isn't lit, and they're laid over it: one that's read-only, one whose board refuses them, a corral holding something read-only") {
        let p = ShapeID(), s = ShapeID(), f = ShapeID(), b = ShapeID()
        let picky = Picky()
        let h = try cardHarness(CanvasFile(root: board(pocket(p, 800, 0), box(s, 0, 0), corral(f, at(0, 300, 300, 300)), box(b, 40, 340, in: f)),
                                           children: [p: board()]), [picky.plugin])
        h.freeze([p])
        h.pick(s, to: CGPoint(x: 900, y: 80))
        expectEqual(h.editor.dropTargetID, nil)
        h.release()
        expectEqual(h.frame(of: s), at(850, 30))
        h.editor.undo()
        h.freeze([p], false)
        picky.places = [.board(BoardID(owner: p))]
        h.pick(s, to: CGPoint(x: 900, y: 80))
        expectEqual(h.editor.dropTargetID, nil)
        h.release()
        expectEqual(h.inside(p), [])
        h.editor.undo()
        picky.places = []
        h.freeze([b])
        h.editor.selectedShapeIDs = [f]
        h.press(at: CGPoint(x: 200, y: 550))
        h.drag(to: CGPoint(x: 900, y: 80))
        expectEqual(h.editor.dropTargetID, nil)
        h.release()
        expectEqual(h.inside(p), [])
    },
    test("whether a card takes them is asked once while the pointer is over it; one that refuses at the last leaves them where they were, and no step") {
        let p = ShapeID(), s = ShapeID()
        var asked = 0, refuses = false
        let judge = Contributor(id: "judge") { registrar in
            registrar.admission { admission in
                if admission.arrivals.contains(where: { $0.to == .board(BoardID(owner: p)) }) { asked += 1 }
                return refuses ? .refuses(shaking: [], saying: "No.") : .admits
            }
        }
        let h = try cardHarness(CanvasFile(root: board(pocket(p, 400, 0), box(s, 0, 0)), children: [p: board()]), [judge])
        h.freeze([])
        let before = h.file, undo = h.editor.undoHistory.undoName
        h.pick(s, to: CGPoint(x: 500, y: 80))
        for x in 0..<20 { h.drag(to: CGPoint(x: 500 + CGFloat(x), y: 80)) }
        expectEqual(asked, 1)
        h.drag(to: CGPoint(x: 700, y: 80))
        h.drag(to: CGPoint(x: 500, y: 80))
        expectEqual(asked, 1, "the last answer stands for the same card")
        refuses = true
        h.release()
        expectEqual(h.editor.dropTargetID, nil)
        try expectFile(h, before, "where it was")
        expectEqual(h.editor.undoHistory.undoName, undo)
        expect(h.editor.isGliding(s))
    },
    test("with ⌥ held it's the copy that goes; one refused at the last goes away, the shape it was of as it was and selected, and no step") {
        let p = ShapeID(), s = ShapeID()
        var refuses = false
        let judge = Contributor(id: "judge") { $0.admission { _ in refuses ? .refuses(shaking: [], saying: "No.") : .admits } }
        // As the clipboard makes them: put down in place, and dragged.
        let copies = Contributor(id: "copies") { registrar in
            registrar.copiesOnDrag { editor, ids in
                let made = ids.compactMap { editor.document[$0]?.copy() }
                editor.transact("Copy") { transaction in made.forEach { transaction.insert($0) } }
                return made.map(\.id)
            }
        }
        let h = try cardHarness(CanvasFile(root: board(pocket(p, 400, 0), box(s, 0, 0)), children: [p: board()]), [judge, copies])
        let before = h.file, undo = h.editor.undoHistory.undoName
        h.hold(.option)
        h.pick(s, to: CGPoint(x: 500, y: 80))
        expectEqual(h.editor.dropTargetID, p)
        expectEqual(h.editor.document.shapes.count, 3, "the copy, still on the board")
        refuses = true
        h.release()
        try expectFile(h, before, "no copy left, here or there")
        expectEqual(h.editor.selectedShapeIDs, [s])
        expectEqual(h.editor.undoHistory.undoName, undo)
        expectEqual(h.editor.dropTargetID, nil)
        refuses = false
        h.pick(s, to: CGPoint(x: 500, y: 80))
        h.release()
        expectEqual(h.inside(p).count, 1)
        expect(!h.inside(p).contains(s))
        expectEqual(h.frame(of: s), at(0, 0))
    },
    test("⌘ or ⌃ held lays them down over the card, let go of files them, without the pointer moving") {
        let p = ShapeID(), s = ShapeID()
        let h = try cardHarness(CanvasFile(root: board(pocket(p, 400, 0), box(s, 0, 0)), children: [p: board()]))
        h.pick(s, to: CGPoint(x: 500, y: 80))
        for key in [Modifiers.command, .control] {
            h.hold(key)
            expectEqual(h.editor.dropTargetID, nil)
            h.hold([])
            h.wait(150)
            expectEqual(h.editor.dropTargetID, p)
        }
        h.hold(.command)
        h.release()
        expectEqual(h.inside(p), [])
        expectEqual(h.frame(of: s), at(450, 30))
        expectEqual(h.editor.selectedShapeIDs, [s])
    },
    test("a card that something else moves or puts down in the middle of a drag is where it is now, and where it was takes nothing") {
        let p = ShapeID(), q = ShapeID(), s = ShapeID()
        let h = try cardHarness(CanvasFile(root: board(pocket(p, 400, 0), box(s, 0, 0)), children: [p: board()]))
        h.pick(s, to: CGPoint(x: 300, y: 300))
        h.editor.transact("Shift") { $0.translate([p], by: CGPoint(x: 0, y: 500)) }
        h.drag(to: CGPoint(x: 500, y: 80))
        expectEqual(h.editor.dropTargetID, nil)
        h.drag(to: CGPoint(x: 500, y: 580))
        expectEqual(h.editor.dropTargetID, p)
        h.editor.transact("Add") { $0.insert(pocket(q, 400, 0)) }
        h.drag(to: CGPoint(x: 500, y: 80))
        expectEqual(h.editor.dropTargetID, q)
        h.release()
        expectEqual(h.inside(q), [s])
    },
    test("a card under the pointer at the press doesn't count until the pointer has been off it") {
        let p = ShapeID(), s = ShapeID()
        let h = try cardHarness(CanvasFile(root: board(pocket(p, 400, 0), box(s, 420, 20)), children: [p: board()]))
        h.press(at: CGPoint(x: 470, y: 70))
        h.drag(to: CGPoint(x: 560, y: 90))
        expectEqual(h.editor.dropTargetID, nil, "a shape lying on the card, tidied there")
        h.drag(to: CGPoint(x: 560, y: 300))
        expectEqual(h.editor.dropTargetID, nil)
        h.drag(to: CGPoint(x: 560, y: 90))
        expectEqual(h.editor.dropTargetID, p)
        h.release()
        expectEqual(h.inside(p), [s])
    },
    test("the front-most shape with a box that stays is asked, so a box lying on the card takes the drop from it") {
        let p = ShapeID(), over = ShapeID(), s = ShapeID()
        let h = try cardHarness(CanvasFile(root: board(pocket(p, 400, 0), box(over, 420, 20), box(s, 0, 0)), children: [p: board()]))
        h.pick(s, to: CGPoint(x: 470, y: 70))
        expectEqual(h.editor.dropTargetID, nil)
        h.drag(to: CGPoint(x: 600, y: 70))
        expectEqual(h.editor.dropTargetID, p)
        h.escape()
        h.release()
        expectEqual(h.frame(of: s), at(0, 0))
        expectEqual(h.inside(p), [])
    },
    test("on a card in a corral, from the corral or not, and from a corral onto a card on the board") {
        let f = ShapeID(), p = ShapeID(), s = ShapeID(), t = ShapeID(), q = ShapeID()
        let h = try cardHarness(CanvasFile(root: board(corral(f, at(0, 0, 700, 400)), pocket(p, 400, 40, in: f), box(s, 40, 40, in: f), box(t, 900, 0), pocket(q, 1100, 300)),
                                           children: [p: board(), q: board()]))
        h.pick(s, to: CGPoint(x: 500, y: 100))
        expectEqual(h.editor.dropTargetID, p)
        expectEqual(h.editor.hintedShapeID, nil)
        h.release()
        h.pick(t, to: CGPoint(x: 500, y: 100))
        h.release()
        expectEqual(Set(h.inside(p)), [s, t])
        h.editor.undo()
        h.editor.undo()
        h.pick(s, to: CGPoint(x: 1200, y: 380))
        h.release()
        expectEqual(h.inside(q), [s])
        expectEqual(h.container(of: s), nil)
    },
])

@MainActor let movingOutTests = Suite("Moving out of a card", [
    test("to the board the card is on, from the list, Move To ▸ and /move-to alike: beside the card, and followed there") {
        let p = ShapeID(), s = ShapeID(), x = ShapeID(), far = ShapeID()
        let file = CanvasFile(root: board(pocket(p, 4000, 2000), box(x, 0, 0), box(far, 9000, 0)), children: [p: board(box(s, 0, 0))])
        let beside = at(4000 + 240 + 80, 2000 + 30)
        let list = try cardHarness(file)
        list.editor.tableOfContents?.open([p])
        expect(list.drop([s], on: x, .above))
        expectEqual(list.frame(of: s), beside)
        let menu = try cardHarness(file)
        expect(menu.editor.showBoard(BoardID(owner: p)))
        menu.editor.selectedShapeIDs = [s]
        let items = try require(menu.secondaryClick(at: menu.view(CGPoint(x: 50, y: 50))))
        let title = try require(items.item(withTitle: "Move To")?.submenu?.items.first?.title)
        try items.choose("Move To", title)
        expectEqual(menu.frame(of: s), beside)
        expectEqual(menu.editor.board, .root)
        expectEqual(menu.editor.selectedShapeIDs, [s])
    },
    test("out of a board under the card's too: beside the card there it was somewhere in; and beside the corral the card is in, or in that corral beside the card") {
        let p = ShapeID(), q = ShapeID(), s = ShapeID(), x = ShapeID(), f = ShapeID(), c = ShapeID()
        let h = try cardHarness(CanvasFile(root: board(pocket(p, 4000, 2000), box(x, 0, 0)), children: [p: board(pocket(q, 0, 0)), q: board(box(s, 0, 0))]))
        h.editor.tableOfContents?.open([p])
        h.editor.tableOfContents?.open([q])
        expect(h.drop([s], on: x, .above))
        expectEqual(h.frame(of: s), at(4320, 2030))
        let held = try cardHarness(CanvasFile(root: board(corral(f, at(1000, 1000, 1200, 600)), pocket(c, 1100, 1100, in: f), box(x, 0, 0)), children: [c: board(box(s, 0, 0))]))
        held.editor.tableOfContents?.open([c])
        expect(held.drop([s], on: x, .above))
        expectEqual(held.container(of: s), nil)
        expectEqual(held.frame(of: s), at(2280, 1250), "beside the corral")
        held.editor.undo()
        expect(held.drop([s], on: f, .on))
        expectEqual(held.container(of: s), f)
        expectEqual(held.frame(of: s), at(1420, 1130), "in it, beside the card")
    },
    test("never on what the board has on its floor: right of a card on it, past what's beside it; clear of the whole of it otherwise") {
        let p = ShapeID(), s = ShapeID(), x = ShapeID(), n = ShapeID()
        let floor = Contributor(id: "floor") { $0.boardArea { board, _ in board.isRoot ? CGRect(x: 1000, y: 0, width: 900, height: 2000) : nil } }
        let on = try cardHarness(CanvasFile(root: board(pocket(p, 1100, 500), box(n, 1360, 530), box(x, 0, 0)), children: [p: board(box(s, 0, 0))]), [floor])
        on.editor.tableOfContents?.open([p])
        expect(on.drop([s], on: x, .above))
        let right = try require(on.frame(of: s))
        expect(right.minX > 1460 && right.minX < 1560, "\(right)")
        expectEqual(right.midY, 580)
        let off = try cardHarness(CanvasFile(root: board(pocket(p, 700, 500), box(x, 0, 0)), children: [p: board(box(s, 0, 0))]), [floor])
        off.editor.tableOfContents?.open([p])
        expect(off.drop([s], on: x, .above))
        let clear = try require(off.frame(of: s))
        expect(!clear.intersects(CGRect(x: 1000, y: 0, width: 900, height: 2000)), "\(clear)")
        expect(clear.insetBy(dx: -120, dy: -120).intersects(CGRect(x: 700, y: 500, width: 240, height: 160)), "\(clear)")
    },
])
