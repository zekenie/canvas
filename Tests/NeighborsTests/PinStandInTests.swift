@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Neighbors
import Selection
import TestKit

// A pin on the boards it wasn't made on (`ReachLanding.subjectPills`): what stands for the shape pinned has its ring there, and what stands
// for a shape it lights is lit as that shape is, so a board that has them only as pills shows them.

/// A leads to B, and B to X, which is on P's board. P's board has pills for A, for B and for U, which nothing leads to, and N, which leads
/// to B's. Q's has one for B, and pocket R, whose board has another; the root has one for X. V's has one for A alone, and W's none.
private struct County {
    let a = ShapeID(), b = ShapeID(), u = ShapeID(), forX = ShapeID(), p = ShapeID(), q = ShapeID(), v = ShapeID(), w = ShapeID(), l = ShapeID(), l2 = ShapeID()
    let x = ShapeID(), n = ShapeID(), forA = ShapeID(), forB = ShapeID(), forU = ShapeID(), l3 = ShapeID()
    let r = ShapeID(), forBOnQ = ShapeID(), forBOnR = ShapeID(), forAOnV = ShapeID(), m = ShapeID(), k = ShapeID()

    var file: CanvasFile {
        CanvasFile(root: board(box(a, at: CGPoint(x: 100, y: 100)), box(b, at: CGPoint(x: 400, y: 100)), box(u, at: CGPoint(x: 100, y: 500)),
                               pill(forX, standingFor: [x], at: CGPoint(x: 400, y: 500)), pocket(p, at: CGPoint(x: 900, y: 100)),
                               pocket(q, at: CGPoint(x: 900, y: 200)), pocket(v, at: CGPoint(x: 900, y: 300)), pocket(w, at: CGPoint(x: 900, y: 500)),
                               link(l, a, b), link(l2, b, x)),
                   children: [p: board(box(x), box(n, at: CGPoint(x: 200, y: 0)), pill(forA, standingFor: [a], at: CGPoint(x: 0, y: 200)),
                                       pill(forB, standingFor: [b], at: CGPoint(x: 200, y: 200)), pill(forU, standingFor: [u], at: CGPoint(x: 400, y: 200)),
                                       link(l3, n, forB)),
                              q: board(pill(forBOnQ, standingFor: [b]), pocket(r, at: CGPoint(x: 300, y: 0))),
                              r: board(pill(forBOnR, standingFor: [b])),
                              v: board(pill(forAOnV, standingFor: [a]), box(m, at: CGPoint(x: 300, y: 0))),
                              w: board(box(k))])
    }

    @MainActor func pinned(on id: ShapeID) throws -> EditorHarness {
        let h = try pinHarness(file)
        h.rest(on: id)
        h.pressX()
        h.leave()
        return h
    }
}

private extension EditorHarness {
    func go(to board: BoardID, file: StaticString = #fileID, line: UInt = #line) {
        expect(editor.showBoard(board), file: file, line: line)
        settle(file: file, line: line)
    }
}

@MainActor let pinStandInTests = Suite("Neighbors: what's pinned, by what stands for it on other boards", [
    test("a pill for the shape pinned is ringed there, one for a shape it lights lit as that shape is, and the rest dims, a pill for anything else too") {
        let t = County()
        let h = try t.pinned(on: t.a)
        h.go(to: BoardID(owner: t.p))
        expectEqual(h.pinRing, [t.forA])
        expectEqual(h.rings, [Ring(.out, 0, 1, [t.forB]), Ring(.out, 0, 0.6, [t.x])], "B's at hop 1, though X itself is at 2; and never N, which only leads to B")
        expectEqual(h.focus, [t.forA: 1, t.forB: 1, t.x: 0.65])
        expect(h.pin.mark != nil, "the way back is still to the shape itself")
        h.go(to: BoardID(owner: t.q))
        expectEqual(h.rings, [Ring(.out, 0, 1, [t.forBOnQ])], "and not R, the card of a board that only has a pill for it")
        expectEqual(h.focus, [t.forBOnQ: 1])
        h.go(to: BoardID(owner: t.r))
        expectEqual(h.litShapes, [t.forBOnR])
        expectEqual(h.reach.landedOnMain, 0)
    },
    test("a board with nothing but its own pill dims round that, and one with nothing of it is as it was") {
        let t = County()
        let h = try t.pinned(on: t.a)
        h.go(to: BoardID(owner: t.v))
        expectEqual(h.rings, [])
        expectEqual(h.pinRing, [t.forAOnV])
        expectEqual(h.focus, [t.forAOnV: 1])
        h.go(to: BoardID(owner: t.w))
        expectEqual(h.pinRing, [])
        expectEqual(h.focus, nil)
        expectEqual(h.pin.pinned, PartAddress(t.a))
    },
    test("the board it was pinned on stays as the hover had it, a pill for a shape lit elsewhere dimmed; so it does come back to") {
        let t = County()
        let h = try pinHarness(t.file)
        h.rest(on: t.a)
        let lit = h.rings, focus = h.focus
        expect(!h.litShapes.contains(t.forX))
        h.pressX()
        h.leave()
        expectEqual(h.rings, lit)
        h.go(to: BoardID(owner: t.p))
        h.go(to: .root)
        expectEqual(h.rings, lit)
        expectEqual(h.focus, focus)
        expectEqual(h.pinRing, [t.a])
    },
    test("a shape on the board shown is lit itself, not its pills beside it; a hover lights none of them, on any board") {
        let t = County(), beside = ShapeID()
        var boards = t.file.children
        boards[t.p] = CanvasDocument(shapes: Array(boards[t.p]!.shapes) + [pill(beside, standingFor: [t.x], at: CGPoint(x: 400, y: 0))])
        let h = try pinHarness(CanvasFile(root: t.file.root, children: boards))
        h.rest(on: t.a)
        h.pressX()
        h.leave()
        h.go(to: BoardID(owner: t.p))
        expectEqual(h.litShapes, [t.x, t.forB])
        h.pressX()
        h.wait(400)
        expectEqual(h.litShapes, [])
        h.rest(on: t.n)
        expectEqual(h.litShapes, [t.l3, t.forB, t.x], "the pill N's wire goes into, and X behind what it stands for: not X's own beside it")
    },
    test("with ⌥ what points to it: from X, B's pill at full and A's fainter, two steps away, each on a board with neither") {
        let t = County()
        let h = try pinHarness(t.file)
        h.go(to: BoardID(owner: t.p))
        h.hold(.option)
        h.rest(on: t.x)
        h.pressX()
        h.hold([])
        h.leave()
        h.go(to: BoardID(owner: t.q))
        expect(h.rings.contains(Ring(.into, 0, 1, [t.forBOnQ])), "\(h.rings)")
        h.go(to: BoardID(owner: t.v))
        expectEqual(h.litShapes, [t.forAOnV])
        expect(h.rings.allSatisfy { $0.light == .into && $0.strength < 0.6 }, "\(h.rings)")
        h.go(to: .root)
        expectEqual(h.pinRing, [t.p, t.forX], "its card, and its pill")
        expect(h.litShapes.isSuperset(of: [t.a, t.b]))
    },
    test("a pill put down there lights, one deleted goes and comes back with its undo, and one that stands for something else goes by that") {
        let t = County(), added = ShapeID()
        let h = try t.pinned(on: t.a)
        h.go(to: BoardID(owner: t.p))
        h.editor.transact("Add") { $0.insert(pill(added, standingFor: [t.b], at: CGPoint(x: 600, y: 200))) }
        h.settleCommits()
        expectEqual(h.litShapes, [t.x, t.forB, added])
        h.editor.transact("Re-point") { $0.update(t.forU, as: Pill.self) { $0.props.stands = [Citation(t.b)] } }
        h.settleCommits()
        expectEqual(h.litShapes, [t.x, t.forB, added, t.forU])
        h.editor.transact("Re-point") { $0.update(t.forB, as: Pill.self) { $0.props.stands = [Citation(t.u)] } }
        h.settleCommits()
        expectEqual(h.litShapes, [t.x, added, t.forU])
        h.editor.transact("Re-point") { $0.update(t.forB, as: Pill.self) { $0.props.stands = [Citation(t.a)] } }
        h.settleCommits()
        expectEqual(h.pinRing, [t.forA, t.forB])
        h.editor.transact("Delete") { $0.delete([t.forA]) }
        h.settleCommits()
        expectEqual(h.pinRing, [t.forB])
        h.editor.undo()
        h.settleCommits()
        expectEqual(h.pinRing, [t.forA, t.forB])
    },
    test("one deleted that alone lit the board lets the dim go with it") {
        let t = County()
        let h = try t.pinned(on: t.a)
        h.go(to: BoardID(owner: t.v))
        h.editor.transact("Delete") { $0.delete([t.forAOnV]) }
        h.settleCommits()
        expectEqual(h.focus, nil)
        expectEqual(h.pin.pinned, PartAddress(t.a))
    },
    test("a row pinned: the pills for that row and for its shape, not for another row; a pill for a row lit where the reach came in there, or to the shape whole") {
        let r = Request(), other = ShapeID()
        let own = ShapeID(), whole = ShapeID(), sibling = ShapeID(), bankB = ShapeID(), bankA = ShapeID(), bank = ShapeID(), refund = ShapeID()
        let row = r.rows.map(\.id)
        let pills = board(pill(own, standingFor: [r.shop], row: row[0]), pill(whole, standingFor: [r.shop]), pill(sibling, standingFor: [r.shop], row: row[1]),
                          pill(bankB, standingFor: [r.bank], row: row[1]), pill(bankA, standingFor: [r.bank], row: row[0]), pill(bank, standingFor: [r.bank]),
                          pill(refund, standingFor: [r.refunds], row: row[2]))
        let h = try pinHarness(r.file(adding: [pocket(other, at: CGPoint(x: 0, y: 300))], boards: [other: pills]), more: rowWires())
        h.move(to: r.point(r.shop, 0))
        h.settle()
        h.wait(150)
        h.pressX()
        h.leave()
        h.go(to: BoardID(owner: other))
        expectEqual(h.pinRing, [own, whole])
        expectEqual(h.litShapes, [bankB, bank, refund])
        expectEqual(h.pinnedRows, [PartAddress(own, part: row[0]), PartAddress(whole, part: row[0])], "drawn where the pill draws the row")
        expectEqual(h.marks, [PartAddress(bank, part: row[1]): Mark(.out, 1)])
        // The whole shape pinned: every row of it is its own.
        h.pressX()
        h.go(to: .root)
        h.move(to: r.point(r.shop, nil))
        h.settle()
        h.wait(150)
        h.pressX()
        h.leave()
        expectEqual(h.pin.pinned, r.at(r.shop))
        h.go(to: BoardID(owner: other))
        expectEqual(h.pinRing, [own, whole, sibling])
        expectEqual(h.pinnedRows, [])
    },
    test("one pinned from its row in a list, on a board that isn't its own: its pills there are ringed at once, and unlit again as it is let go of on the row") {
        let t = County()
        let h = try pinHarness(t.file)
        h.go(to: BoardID(owner: t.p))
        h.editor.hoveredElsewhere = t.a
        h.settle()
        h.wait(1000)
        h.settle()
        expectEqual(h.litShapes, [t.x], "a hover lights no pill")
        h.pressX()
        h.settle()
        expectEqual(h.pinRing, [t.forA])
        expectEqual(h.litShapes, [t.x, t.forB])
        expectEqual(h.focus, [t.forA: 1, t.forB: 1, t.x: 0.65])
        h.pressX()
        h.settle()
        expectEqual(h.pinRing, [])
        expectEqual(h.litShapes, [t.x])
        expectEqual(h.focus, [t.x: 0.65])
    },
    test("a frame pinned as it is seen from afar: its own pill is ringed, and those for what it holds neither ringed, lit nor dimmed") {
        let frame = ShapeID(), a = ShapeID(), x = ShapeID(), other = ShapeID(), forFrame = ShapeID(), forA = ShapeID(), forX = ShapeID(), merges = Merges()
        let there = board(pill(forFrame, standingFor: [frame]), pill(forA, standingFor: [a], at: CGPoint(x: 200, y: 0)), pill(forX, standingFor: [x], at: CGPoint(x: 400, y: 0)))
        let h = try pinHarness(CanvasFile(root: board(corral(frame), held(box(a, at: CGPoint(x: 40, y: 40)), in: frame), box(x, at: CGPoint(x: 600, y: 0)),
                                                      pocket(other, at: CGPoint(x: 600, y: 400)), link(ShapeID(), a, x)), children: [other: there]),
                               more: [MergesPlugin(merges)])
        merges.seenAs = [frame: [a]]
        h.editor.hovered = frame
        h.settle()
        h.wait(1000)
        h.settle()
        h.pressX()
        h.leave()
        h.go(to: BoardID(owner: other))
        expectEqual(h.pinRing, [forFrame])
        expectEqual(h.litShapes, [forX])
        expectEqual(h.focus?.filter { h.editor.document[$0.key] != nil }, [forFrame: 1, forA: 1, forX: 1])
    },
])
