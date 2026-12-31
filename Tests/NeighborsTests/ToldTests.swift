import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Neighbors
import Selection
import TestKit
import Topology

// The told light (`ReachState.reach(of:downstream:upstream:)`, then `light`): the hover's light for shapes a caller names, so many steps
// each way, on the reach's chain (A to F, and U to V apart).

private let empty = CGPoint(x: 700, y: 400)

private extension EditorHarness {
    func ask(_ subjects: [PartAddress], down: Int? = nil, up: Int? = nil, file: StaticString = #fileID, line: UInt = #line) throws -> ToldReach {
        let state = reach
        return try awaitResult(file: file, line: line) { try await state.reach(of: subjects, downstream: down, upstream: up) }
    }

    /// Asks and lights, and lets it come in whole.
    @discardableResult
    func tell(_ subjects: [ShapeID], down: Int? = nil, up: Int? = nil, file: StaticString = #fileID, line: UInt = #line) throws -> ToldReach {
        let told = try ask(subjects.map { PartAddress($0) }, down: down, up: up, file: file, line: line)
        reach.light(told)
        settle(file: file, line: line)
        wait(300)
        return told
    }

    func lit(_ light: Light) -> Set<ShapeID> { Set(rings.filter { $0.light == light }.flatMap(\.shapes)) }
}

@MainActor private func chainHarness(_ chain: Chain, pulse: Bool = false) throws -> EditorHarness {
    let h = try neighborHarness(chain.file(), lights: keyedLights(), settings: reachSettings(pulse: pulse))
    h.editor.viewportDidResize(to: CGSize(width: 1300, height: 700))
    return h
}

/// X on a board under the root points to B there, and to Y beside it. The root has X's card and a pill for X; X's board a pill for B.
private struct Apart {
    let b = ShapeID(), p = ShapeID(), forX = ShapeID(), x = ShapeID(), y = ShapeID(), forB = ShapeID(), l = ShapeID(), l2 = ShapeID()

    var file: CanvasFile {
        CanvasFile(root: board(box(b, at: CGPoint(x: 400, y: 100)), pocket(p, at: CGPoint(x: 900, y: 100)),
                               pill(forX, standingFor: [x], at: CGPoint(x: 400, y: 500)), link(l, x, b)),
                   children: [p: board(box(x), box(y, at: CGPoint(x: 300, y: 0)), pill(forB, standingFor: [b], at: CGPoint(x: 0, y: 200)), link(l2, x, y))])
    }
}

@MainActor let toldTests = Suite("Neighbors: a told light", [
    test("one step, two and all, each way: what was asked and what was found, lit in the hover's colors and strengths") {
        let t = Chain()
        let h = try chainHarness(t)
        let one = try h.tell([t.c], down: 1)
        expectEqual(one.down.shapes, [t.d: 1])
        expectEqual(one.down.arrows, [t.l3: 1])
        expectEqual(one.up.shapes, [:])
        expectEqual(h.rings, [Ring(.out, 0, 1, [t.d, t.l3])])
        let two = try h.tell([t.c], down: 2)
        expectEqual(two.down.shapes, [t.d: 1, t.e: 2])
        expectEqual(h.rings, [Ring(.out, 0, 1, [t.d, t.l3]), Ring(.out, 0, 0.6, [t.e, t.l4])])
        expectEqual(h.reach.toldHops, [t.d: 1, t.l3: 1, t.e: 2, t.l4: 2])
        let all = try h.tell([t.c], down: .max)
        expectEqual(all.down.shapes, [t.d: 1, t.e: 2, t.f: 3])
        let up = try h.tell([t.c], up: 1)
        expectEqual(up.down.shapes, [:])
        expectEqual(up.up.shapes, [t.b: 1])
        expectEqual(h.rings, [Ring(.into, 0, 1, [t.b, t.l2])])
        let both = try h.tell([t.c], down: 1, up: .max)
        expectEqual(both.up.shapes, [t.b: 1, t.a: 2])
        expectEqual(h.lit(.out), [t.d, t.l3])
        expectEqual(h.lit(.into), [t.b, t.l2, t.a, t.l1])
        expectEqual(try h.tell([t.c], down: 0).down.shapes, [:])
        expectEqual(h.rings, [])
    },
    test("it looks as a hover of the same shape does, but for the dim") {
        let t = Chain()
        let h = try chainHarness(t)
        h.rest(on: t.c)
        let hovered = h.rings
        h.leave()
        try h.tell([t.c], down: .max)
        expectEqual(h.rings, hovered)
        h.wait(1000)
        expectEqual(h.focus, nil, "never dims")
    },
    test("it comes in a step at a time from when it is lit, and at once with less motion") {
        let t = Chain()
        let h = try chainHarness(t, pulse: true)
        let told = try h.ask([PartAddress(t.c)], down: .max)
        h.reach.light(told)
        h.settle()
        expectEqual(h.litShapes, [t.d, t.l3])
        expectEqual(Set(h.reach.toldHops.keys), [t.d, t.l3, t.e, t.l4, t.f, t.l5], "all of them, however far it has come")
        h.wait(80)
        expectEqual(h.litShapes, [t.d, t.l3, t.e, t.l4])
        h.wait(80)
        expectEqual(h.litShapes, [t.d, t.l3, t.e, t.l4, t.f, t.l5])
        let still = try chainHarness(t)
        still.reach.light(try still.ask([PartAddress(t.c)], down: .max))
        still.settle()
        expectEqual(still.litShapes, [t.d, t.l3, t.e, t.l4, t.f, t.l5])
    },
    test("a diamond is met at its nearest hop, and a cycle never comes back to its subject; a shape reached both ways has a ring for each") {
        let a = ShapeID(), b = ShapeID(), c = ShapeID(), d = ShapeID()
        let ab = ShapeID(), ac = ShapeID(), bd = ShapeID(), cd = ShapeID()
        let boxes = [a, b, c, d].enumerated().map { box($1, at: CGPoint(x: CGFloat($0) * 200, y: 100)) }
        let diamond = try neighborHarness(CanvasFile(root: CanvasDocument(shapes: boxes + [link(ab, a, b), link(ac, a, c), link(bd, b, d), link(cd, c, d)])))
        expectEqual(try diamond.tell([a], down: .max).down.shapes, [b: 1, c: 1, d: 2])
        expectEqual(try diamond.tell([a], down: 1).down.arrows, [ab: 1, ac: 1])
        let ca = ShapeID()
        let cycle = try neighborHarness(CanvasFile(root: CanvasDocument(shapes: Array(boxes.prefix(3)) + [link(ab, a, b), link(bd, b, c), link(ca, c, a)])))
        let told = try cycle.tell([a], down: .max, up: .max)
        expectEqual(told.down.shapes, [b: 1, c: 2])
        expectEqual(told.up.shapes, [c: 1, b: 2])
        expect(cycle.rings.contains { $0.ring == 1 && $0.shapes.contains(b) }, "\(cycle.rings)")
        expect(!cycle.litShapes.contains(a))
    },
    test("from a row, its own arrows; from its shape, every row's") {
        let r = Request()
        let h = try neighborHarness(r.file(), more: rowWires())
        let row = try h.ask([r.at(r.shop, r.rows[0])], down: 1)
        expectEqual(row.down.shapes, [r.bank: 1, r.refunds: 1])
        expectEqual(row.down.rows, [r.at(r.bank, r.rows[1]): 1])
        h.reach.light(row)
        h.settle()
        expectEqual(h.lit(.out), [r.bank, r.refunds, r.asks, r.fills])
        expectEqual(h.marks, [r.at(r.bank, r.rows[1]): Mark(.out, 1)])
        let whole = try h.ask([r.at(r.shop)], down: 1)
        expectEqual(whole.down.shapes, [r.bank: 1, r.refunds: 1, r.orders: 1])
    },
    test("several subjects: their reaches joined, each shape at its nearest hop, and no subject among them") {
        let t = Chain()
        let h = try chainHarness(t)
        expectEqual(try h.tell([t.a, t.c], down: .max).down.shapes, [t.b: 1, t.d: 1, t.e: 2, t.f: 3])
        expectEqual(h.lit(.out), [t.b, t.d, t.e, t.f, t.l1, t.l3, t.l4, t.l5], "not the arrow into a subject")
        let told = try h.tell([t.a, t.u, t.a], down: 1)
        expectEqual(told.subjects, [PartAddress(t.a), PartAddress(t.u)])
        expectEqual(told.down.shapes, [t.b: 1, t.v: 1])
    },
    test("what stands for a subject on another board is left as it is, for whoever told it to mark, and what it reaches is lit on each board") {
        let t = Apart()
        let h = try neighborHarness(t.file)
        h.editor.viewportDidResize(to: CGSize(width: 1300, height: 700))
        try h.tell([t.x], down: .max)
        expectEqual(h.litShapes, [t.b, t.l], "neither its card nor its pill")
        expectEqual(h.pinRing, [])
        expect(h.editor.showBoard(BoardID(owner: t.p)))
        h.settle()
        expect(h.reach.told != nil)
        expectEqual(h.litShapes, [t.y, t.l2], "a pill for what it reaches is not lit beside it")
        expect(h.editor.showBoard(.root))
        h.settle()
        expectEqual(h.litShapes, [t.b, t.l])
    },
    test("all that was asked for is bright enough to be seen, by its hop alone, where a hover's thins out as it spreads") {
        let hub = ShapeID(), way = ShapeID(), far = (0..<30).map { _ in ShapeID() }
        let boxes = [box(hub, at: .zero), box(way, at: CGPoint(x: 200, y: 0))] + far.enumerated().map { box($1, at: CGPoint(x: 400, y: CGFloat($0) * 100)) }
        let spread = try neighborHarness(CanvasFile(root: CanvasDocument(shapes: boxes + [link(ShapeID(), hub, way)] + far.map { link(ShapeID(), way, $0) })))
        spread.rest(on: hub)
        expect(spread.lit(.out).isDisjoint(with: far), "each a thirtieth of what leads there")
        spread.leave()
        spread.wait(300)
        try spread.tell([hub], down: .max)
        expect(spread.lit(.out).isSuperset(of: far))
        expectEqual(Set(spread.rings.filter { !$0.shapes.isDisjoint(with: far) }.map(\.strength)), [0.6])
        let line = (0..<12).map { _ in ShapeID() }
        let long = try neighborHarness(CanvasFile(root: CanvasDocument(shapes: line.enumerated().map { box($1, at: CGPoint(x: CGFloat($0) * 200, y: 0)) }
            + zip(line, line.dropFirst()).map { link(ShapeID(), $0, $1) })))
        try long.tell([line[0]], down: .max)
        expectEqual(long.rings.first { $0.shapes.contains(line[11]) }?.strength, 0.3)
        expectEqual(long.reach.toldHops[line[11]], 11)
    },
    test("what it goes to by a pill is one thing, found once") {
        let a = ShapeID(), b = ShapeID(), forB = ShapeID(), p = ShapeID(), gone = ShapeID(), l = ShapeID()
        let h = try neighborHarness(CanvasFile(root: board(box(a), pill(forB, standingFor: [b], at: CGPoint(x: 300, y: 0)), pocket(p, at: CGPoint(x: 900, y: 100)), link(l, a, forB)),
                                               children: [p: board(box(b), pill(gone, standingFor: [a], at: CGPoint(x: 0, y: 200)))]))
        let told = try h.ask([PartAddress(a)], down: 1)
        expectEqual(told.down.shapes, [b: 1, forB: 1], "the pill is where the arrow goes")
        expectEqual(told.down.things, [b])
        expectEqual(try h.ask([PartAddress(b)], up: 1).up.things, [a])
    },
    test("on a board with neither, the pills for what was reached are lit") {
        let t = Apart()
        let h = try neighborHarness(t.file)
        try h.tell([t.b], up: .max)
        expect(h.editor.showBoard(BoardID(owner: t.p)))
        h.settle()
        expectEqual(h.litShapes, [t.x], "not the pill for the subject")
    },
    test("it stands over a pin, which comes back as it was once it goes") {
        let t = Chain()
        let h = try pinHarness(t.file())
        h.rest(on: t.c)
        expect(h.pressX())
        h.leave()
        let pinned = h.editor.outlines
        try h.tell([t.u], down: 1)
        expectEqual(h.litShapes, [t.v, t.l6])
        expectEqual(h.pinRing, [])
        expectEqual(h.focus, nil)
        expectEqual(h.pin.pinned, PartAddress(t.c))
        h.rest(on: t.a)
        expectEqual(h.litShapes, [t.v, t.l6], "a hover lights nothing while there is a pin")
        h.leave()
        h.reach.darken()
        expect(h.reach.told == nil)
        expectEqual(h.litShapes, [t.v, t.l6], "going as a hover's lights go")
        h.wait(150)
        expectEqual(h.editor.outlines, pinned)
    },
    test("a hover shows its own light meanwhile, and the told one again as the pointer moves off") {
        let t = Chain()
        let h = try chainHarness(t)
        try h.tell([t.u], down: 1)
        let told = h.rings
        h.rest(on: t.c)
        expectEqual(h.litShapes, [t.d, t.e, t.f, t.l3, t.l4, t.l5])
        expect(h.focus != nil, "dimmed, as ever")
        h.leave()
        expectEqual(h.rings, told)
        expectEqual(h.focus, nil)
        h.rest(on: t.f)
        expectEqual(h.rings, told, "f points to nothing")
    },
    test("it is nobody's selection and no step, and nothing is left once it goes") {
        let t = Chain()
        let h = try chainHarness(t)
        let before = h.editor.outlines, revision = h.editor.revision
        try h.tell([t.a], down: .max)
        expectEqual(h.editor.selectedShapeIDs, [])
        expectEqual(h.editor.revision, revision)
        expect(!h.editor.undoHistory.canUndo)
        h.reach.darken()
        expectEqual(h.reach.toldHops, [:])
        h.wait(150)
        expectEqual(h.editor.outlines, before)
        h.wait(1000)
        expectEqual(h.editor.outlines, before)
    },
    test("an arrow drawn while it is on is followed") {
        let t = Chain(), added = ShapeID()
        let h = try chainHarness(t)
        try h.tell([t.a], down: .max)
        h.editor.transact("Add") { $0.insert(link(added, t.f, t.u)) }
        h.settleCommits()
        expectEqual(h.reach.told?.down.shapes[t.u], 6)
        expectEqual(h.reach.toldHops[t.u], 6)
        expect(h.litShapes.contains(added))
    },
    test("a subject deleted goes from it, and with the last of them it goes, for good") {
        let t = Chain()
        let h = try chainHarness(t)
        try h.tell([t.c, t.u], down: 1)
        h.editor.transact("Delete") { $0.delete([t.c]) }
        h.settleCommits()
        expectEqual(h.reach.told?.subjects, [PartAddress(t.u)])
        expectEqual(h.litShapes, [t.v, t.l6])
        h.editor.transact("Delete") { $0.delete([t.u]) }
        expect(h.reach.told == nil)
        expectEqual(h.rings, [])
        h.editor.undo()
        h.settleCommits()
        expect(h.reach.told == nil)
        expectEqual(h.rings, [])
    },
    test("a file closed while a reach is worked out: the caller is told there is none, and nothing is read of the editor") {
        let t = Chain()
        var h: EditorHarness? = try chainHarness(t)
        weak var closing = h?.editor
        let state = try require(h).reach
        var isAsked = false, answer: Result<ToldReach, any Error>?
        Task { @MainActor in
            isAsked = true
            do { answer = .success(try await state.reach(of: [PartAddress(t.c)], downstream: .max, upstream: nil)) } catch { answer = .failure(error) }
        }
        spinRunLoop(until: { isAsked })
        h = nil
        expect(closing == nil, "the editor went as its file closed")
        spinRunLoop(until: { answer != nil })
        guard case .failure? = answer else { return expect(false, "an answer of a file that's closed: \(String(describing: answer))") }
    },
    // A call that waits holds its service, so what that was to do next would still find it.
    test("a file closed while a told light asks again: what was to be looked at next is let be") {
        let t = Chain()
        var h: EditorHarness? = try autoreleasepool { try chainHarness(t) }
        weak let editor = h?.editor
        let scheduler = try require(h).scheduler
        try h?.tell([t.c], down: .max)
        h?.editor.transact { $0.delete([t.f]) }
        h?.wait(200)
        expect(h?.reach.isAsking == true)
        h?.editor.hovered = t.a
        var isClosed = false
        // Behind the task that asks, which has run as far as its wait.
        Task { @MainActor in
            autoreleasepool { h = nil }
            expect(editor == nil)
            scheduler.advance(by: .seconds(1))
            isClosed = true
        }
        spinRunLoop(until: { isClosed })
        for _ in 0..<20 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002)) }
    },
    test("two lights that serve shapes can't run the same way") {
        let lights = [testLights()[0], testLights()[0]]
        expectThrows(RegistryError.invalid(point: "NeighborLights", reason: "Wired To and Wired To both run downstream")) {
            _ = try neighborHarness(CanvasFile(root: board()), lights: lights)
        }
    },
])
