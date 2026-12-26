import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Keyboard
import Neighbors
import Selection
import TableOfContents
import TestKit
import Topology

// ⌘ held numbers what's beside the selection, and a digit goes there: walked with the keys alone, on boards whose shapes are named by
// their places (a memo's lead, a captioned box), in a view of 1,000 by 700 with the camera at 100%.

private let view = CGSize(width: 1000, height: 700)

@MainActor private func hopHarness(_ file: CanvasFile, more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let h = try neighborHarness(file, more: more)
    h.editor.viewportDidResize(to: view)
    return h
}

@MainActor private func hopHarness(_ shapes: [AnyShapeRecord], more: [any CanvasPlugin] = []) throws -> EditorHarness {
    try hopHarness(CanvasFile(root: CanvasDocument(shapes: shapes)), more: more)
}

extension EditorHarness {
    var hops: HopState { editor.hops! }

    /// ⌘ goes down, and its answer lands; the numbers aren't due yet.
    func holdCommand() {
        hold(.command)
        land()
    }

    /// ⌘ held until the numbers show.
    func showNumbers() {
        holdCommand()
        wait(250)
    }

    func letGo() {
        hold([])
        wait(0)
    }

    func land(file: StaticString = #fileID, line: UInt = #line) {
        wait(0)
        spinRunLoop(until: { wait(0); return !hops.isAsking }, file: file, line: line)
    }

    /// ⌘ and a digit, ⌘ held already, and what's beside where it goes landed.
    func digit(_ number: Int) {
        expect(key("\(number)"), "⌘\(number) is taken")
        land()
    }

    /// The shapes numbered, by number.
    var numbered: [[ShapeID]] { hops.shown.map(\.shapes) }
}

/// `count` boxes in a row of a grid, each 200 by 150 from the next, `across` to a row.
private func grid(_ ids: [ShapeID], across: Int) -> [AnyShapeRecord] {
    ids.enumerated().map { box($1, at: CGPoint(x: 100 + CGFloat($0 % across) * 200, y: 100 + CGFloat($0 / across) * 150)) }
}

@MainActor let hopTests = Suite("Neighbors: ⌘ and a number hop around the board", [
    test("⌘ held numbers what the selected shape is joined to, both ways, in reading order and in the lights' colors; a digit goes there, and what's beside that is numbered at once") {
        let star = Star()
        let h = try hopHarness(star.file())
        h.editor.selectedShapeIDs = [star.s]
        h.holdCommand()
        expectEqual(h.numbered, [], "not before ⌘ has been held a moment")
        h.wait(249)
        expectEqual(h.numbered, [])
        h.wait(1)
        expectEqual(h.numbered, [[star.b], [star.c]], "B over C, as Tab reads them")
        expectEqual(h.hops.shown.map(\.color), [Light.out.color, Light.into.color])
        expectEqual(h.lit, [Lit(.out, 0, [star.b]), Lit(.out, 0, [star.l1]), Lit(.into, 0, [star.c]), Lit(.into, 0, [star.l2])], "each lit, with what runs between")
        h.digit(1)
        expectEqual(h.editor.selectedShapeIDs, [star.b])
        expectEqual(h.numbered, [[star.u], [star.s]].sorted { $0 == [star.u] && $1 == [star.s] }, "B's own, with ⌘ still held and no wait")
        h.digit(1)
        expectEqual(h.editor.selectedShapeIDs, [star.u])
        h.hold([])
        h.wait(0)
        expectEqual(h.numbered, [], "gone as ⌘ is let go")
        expectEqual(h.lit, [])
        expect(!h.hops.isAsking)
    },
    test("⌘ and a digit pressed quickly go with no number ever shown, and several wait their turn for their answers") {
        let star = Star()
        let h = try hopHarness(star.file())
        h.editor.selectedShapeIDs = [star.s]
        h.hold(.command)
        expect(h.key("1"))                                          // before any answer
        expect(h.key("1"))                                          // from there, to what will be its first
        h.hold([])                                                  // and ⌘ let go
        expectEqual(h.editor.selectedShapeIDs, [star.s], "nothing known yet")
        h.land()
        expectEqual(h.editor.selectedShapeIDs, [star.u], "to B, then on to U")
        expectEqual(h.numbered, [])
        expect(!h.hops.isAsking)
    },
    test("after a digit pressed and let go before its answer, ⌘ held again waits its moment as ever") {
        let star = Star()
        let h = try hopHarness(star.file())
        h.editor.selectedShapeIDs = [star.s]
        h.hold(.command)
        expect(h.key("1"))
        h.hold([])
        h.land()
        expectEqual(h.editor.selectedShapeIDs, [star.b])
        h.holdCommand()
        expectEqual(h.numbered, [], "⌘C would flash them")
        h.wait(250)
        expectEqual(h.numbered.count, 2)
    },
    test("a key pressed right after a digit waits with it: it acts on where the digit goes, in order") {
        let star = Star()
        let h = try hopHarness(star.file())
        h.editor.selectedShapeIDs = [star.s]
        h.hold(.command)
        expect(h.key("1"))                                          // to B, once known
        expect(h.key("["))                                          // back from there
        expect(h.key("]"))                                          // and there again
        expectEqual(h.editor.selectedShapeIDs, [star.s])
        h.land()
        expectEqual(h.editor.selectedShapeIDs, [star.b])
        expect(h.key("["))
        expectEqual(h.editor.selectedShapeIDs, [star.s], "nothing waits now")
    },
    test("each hop is one step back, with every shape in view: ⌘[ goes back one at a time and ⌘] forward, ⌘ still held, each place numbered") {
        let star = Star()
        let h = try hopHarness(star.file())
        h.editor.selectedShapeIDs = [star.s]
        h.showNumbers()
        h.digit(1)
        h.digit(1)
        expectEqual(h.editor.selectedShapeIDs, [star.u])
        expect(h.key("["))
        h.land()
        expectEqual(h.editor.selectedShapeIDs, [star.b])
        expect(h.key("["))
        h.land()
        expectEqual(h.editor.selectedShapeIDs, [star.s])
        expectEqual(h.numbered, [[star.b], [star.c]])
        expect(h.key("]"))
        h.land()
        expectEqual(h.editor.selectedShapeIDs, [star.b])
    },
    test("a hop brings its shape to the middle, in view already or not: at the zoom there is where it reads, closer from too far out, farther out for one too big; ⌘[ gives back the view") {
        let hub = ShapeID(), near = ShapeID(), big = ShapeID()
        let h = try hopHarness([box(hub, at: CGPoint(x: 100, y: 100)), box(near, at: CGPoint(x: 700, y: 100)),
                                AnyShapeRecord(ShapeRecord(id: big, Box(CGRect(x: 100, y: 400, width: 3000, height: 400)))), link(ShapeID(), hub, near), link(ShapeID(), near, big)])
        @MainActor func middle() throws -> CGPoint {
            let shown = h.editor.camera.toView(try require(h.editor.selectionBounds))
            return CGPoint(x: shown.midX.rounded(), y: shown.midY.rounded())
        }
        let center = CGPoint(x: view.width / 2, y: view.height / 2)
        h.editor.selectedShapeIDs = [hub]
        h.showNumbers()
        let before = h.editor.camera
        h.digit(1)
        h.wait(250)
        expectEqual(h.editor.selectedShapeIDs, [near])
        expectEqual(try middle(), center, "in view already, and brought to the middle")
        expectEqual(h.editor.camera.zoom, 1, "by a pan alone")
        expect(h.key("["))
        h.land()
        h.wait(250)
        expectEqual(h.editor.camera, before)
        for (zoom, lands) in [(1.5, 1.5), (0.8, 0.8), (0.2, 1)] as [(CGFloat, CGFloat)] {
            h.letGo()
            h.editor.selectedShapeIDs = [hub]
            h.editor.camera = Camera(origin: .zero, zoom: zoom)
            h.showNumbers()
            h.digit(1)
            h.wait(250)
            expectEqual(try middle(), center, "from \(zoom)")
            expect(abs(h.editor.camera.zoom - lands) < 0.001, "from \(zoom) to \(h.editor.camera.zoom)")
            expectEqual(h.numbered, [[hub], [big]], "a zoom of the hop's own puts no number away")
        }
        h.digit(2)
        h.wait(250)
        expectEqual(h.editor.selectedShapeIDs, [big])
        let shown = h.editor.camera.toView(try require(h.editor.selectionBounds))
        expect(CGRect(origin: .zero, size: view).contains(shown) && h.editor.camera.zoom < 0.4, "all of it: \(shown)")
        // The inspector sliding in fits it again, which is no zoom by hand.
        h.editor.viewportDidResize(to: CGSize(width: 700, height: 700))
        h.land()
        h.wait(250)
        expectEqual(h.numbered, [[near]])
        h.digit(1)
        h.wait(250)
        expectEqual(h.editor.camera.zoom, 1, "and back to where a small one reads")
    },
    test("while the view glides to a hop, the numbers of what's beside it ride with their shapes, and the pills at the edge wait for it to stop") {
        let a = ShapeID(), b = ShapeID(), c = ShapeID(), far = ShapeID()
        let h = try hopHarness([box(a, at: CGPoint(x: 100, y: 300)), box(b, at: CGPoint(x: 600, y: 300)), box(c, at: CGPoint(x: 800, y: 500)),
                                box(far, at: CGPoint(x: 5000, y: 300)), link(ShapeID(), a, b), link(ShapeID(), b, c), link(ShapeID(), b, far)])
        h.editor.selectedShapeIDs = [a]
        h.showNumbers()
        expect(h.key("1"))
        h.land()
        h.wait(50)
        expect(h.editor.camera != h.editor.cameraTarget, "on its way")
        @MainActor func offsets() throws -> [CGPoint] {
            try h.hops.marks.filter { !$0.isDocked }.map { mark in
                let shape = h.editor.camera.toView(try require(h.editor.shapeContext.bounds(of: mark.hop.shapes)))
                return CGPoint(x: (mark.rect.minX - shape.minX).rounded(), y: (mark.rect.minY - shape.minY).rounded())
            }
        }
        let riding = try offsets()
        expectEqual(riding.count, 2)
        expectEqual(h.hops.marks.count, 2, "no pill yet")
        h.wait(250)
        expectEqual(try offsets(), riding, "each where it was on its shape")
        expectEqual(h.hops.marks.filter(\.isDocked).map(\.hop.shapes), [[far]])
    },
    test("a shape joined to nothing has what's nearest: the nearest each way, then the nearest in view, up to nine, and none of what's only quoted") {
        let ids = (0..<12).map { _ in ShapeID() }
        let h = try hopHarness(grid(ids, across: 4))
        h.editor.selectedShapeIDs = [ids[5]]
        h.showNumbers()
        expectEqual(h.numbered.count, 9)
        expect(!h.numbered.contains([ids[5]]), "never the shape itself")
        for way in [1, 4, 6, 9] { expect(h.numbered.contains([ids[way]]), "the nearest that way, \(way)") }
        expect(!h.numbered.contains([ids[3]]) || !h.numbered.contains([ids[11]]), "eleven others, and the farthest left out")
        expectEqual(h.numbered, h.numbered.sorted { ids.firstIndex(of: $0[0])! < ids.firstIndex(of: $1[0])! }, "in reading order")
        expectEqual(h.hops.shown.map(\.color).filter { Light(color: $0) != nil }.count, 0, "in no light's color")
        // What ⌥⌘ and an arrow step to is among them, off screen too.
        let far = ShapeID(), alone = ShapeID()
        let wide = try hopHarness([box(alone, at: CGPoint(x: 100, y: 100)), box(far, at: CGPoint(x: 5000, y: 100))])
        wide.editor.selectedShapeIDs = [alone]
        wide.showNumbers()
        expectEqual(wide.numbered, [[far]])
        wide.digit(1)
        expectEqual(wide.editor.selectedShapeIDs, [far])
        wide.wait(250)
        let shown = wide.editor.camera.toView(try require(wide.editor.selectionBounds))
        expect(CGRect(origin: .zero, size: view).contains(shown), "brought into view: \(shown)")
        expectEqual(wide.editor.camera.zoom, 1, "by a pan alone")
    },
    test("nothing selected: what's in view nearest its middle; with none in view, nearest it") {
        let ids = (0..<20).map { _ in ShapeID() }
        let h = try hopHarness(grid(ids, across: 10))
        h.showNumbers()
        expectEqual(h.numbered.count, 9)
        expect(h.numbered.allSatisfy { ids.firstIndex(of: $0[0])! % 10 < 5 }, "only those in view: \(h.numbered.map { ids.firstIndex(of: $0[0])! })")
        h.digit(1)
        expectEqual(h.editor.selectedShapeIDs.count, 1)
        let away = try hopHarness(grid(ids, across: 10))
        away.editor.camera.origin = CGPoint(x: 20_000, y: 20_000)
        away.showNumbers()
        expectEqual(away.numbered.count, 9, "somewhere to go from nowhere")
    },
    test("more than nine joined: the nearest nine numbered, every one lit") {
        let hub = ShapeID(), spokes = (0..<14).map { _ in ShapeID() }
        let shapes = [box(hub, at: CGPoint(x: 0, y: 300))] + spokes.enumerated().flatMap { index, spoke in
            [box(spoke, at: CGPoint(x: 200 + CGFloat(index) * 150, y: 300)), link(ShapeID(), hub, spoke)]
        }
        let h = try hopHarness(shapes)
        h.editor.selectedShapeIDs = [hub]
        h.showNumbers()
        expectEqual(h.numbered, spokes.prefix(9).map { [$0] })
        expectEqual(h.lit.first, Lit(.out, 0, Set(spokes)))
        h.digit(9)
        expectEqual(h.editor.selectedShapeIDs, [spokes[8]])
    },
    test("a stand-in is where its link goes, once, not what it stands for; what's joined on another board alone comes last, named with its board, and going there is one step back") {
        let s = ShapeID(), p = ShapeID(), original = ShapeID(), other = ShapeID(), pocketID = ShapeID(), stand = ShapeID()
        // On the root S has a link to P, which stands for the original in the pocket, where another has a link to a stand-in for S.
        let file = CanvasFile(root: CanvasDocument(shapes: [box(s, at: CGPoint(x: 100, y: 100)), pill(p, standingFor: [original], at: CGPoint(x: 400, y: 100)),
                                                            pocket(pocketID, at: CGPoint(x: 100, y: 400)), link(ShapeID(), s, p)]),
                              children: [pocketID: CanvasDocument(shapes: [box(original, at: CGPoint(x: 100, y: 100)), box(other, at: CGPoint(x: 400, y: 100)),
                                                                          pill(stand, standingFor: [s], at: CGPoint(x: 400, y: 300)), link(ShapeID(), other, stand)])])
        let h = try hopHarness(file)
        h.editor.selectedShapeIDs = [s]
        h.showNumbers()
        expectEqual(h.numbered, [[p], [other]])
        expectEqual(h.hops.shown.map(\.isElsewhere), [false, true])
        expectEqual(h.hops.shown[1].name, "box · pocket")
        h.digit(2)
        expectEqual(h.editor.board, BoardID(owner: pocketID))
        expectEqual(h.editor.selectedShapeIDs, [other])
        expectEqual(h.numbered.first, [stand], "numbered there, ⌘ still held")
        expect(h.key("["))
        h.land()
        expectEqual(h.editor.board, .root)
        expectEqual(h.editor.selectedShapeIDs, [s])
        // The original, joined only from another board: what's nearest it first, then that.
        h.editor.goTo([original])
        h.land()
        expectEqual(h.numbered, [[other], [stand], [s]])
        expectEqual(h.hops.shown.map(\.isElsewhere), [false, false, true])
    },
    test("in a container what's nearest is what's in it; alone in it, what's beside the container") {
        let pen = ShapeID(), a = ShapeID(), b = ShapeID(), outside = ShapeID()
        let shapes = [corral(pen), held(box(a, at: CGPoint(x: 20, y: 20)), in: pen), box(outside, at: CGPoint(x: 500, y: 20))]
        let h = try hopHarness(shapes + [held(box(b, at: CGPoint(x: 20, y: 200)), in: pen)])
        h.editor.selectedShapeIDs = [a]
        h.showNumbers()
        expectEqual(h.numbered, [[b]])
        let alone = try hopHarness(shapes)
        alone.editor.selectedShapeIDs = [a]
        alone.showNumbers()
        expectEqual(alone.numbered, [[outside]], "never the container it's in, which is ⌘↑'s")
    },
    test("only ⌘ alone, on the canvas, with nothing under way: other keys with it, a press, a zoom by hand and typing show none, until ⌘ is held again") {
        let star = Star()
        let h = try hopHarness(star.file())
        h.editor.selectedShapeIDs = [star.s]
        h.hold([.command, .shift])
        h.land()
        h.wait(400)
        expectEqual(h.numbered, [])
        h.letGo()
        h.showNumbers()
        expectEqual(h.numbered.count, 2)
        h.hold([.command, .option])
        h.wait(0)
        expectEqual(h.numbered, [], "⌥⌘ and an arrow step")
        h.letGo()
        h.showNumbers()
        h.editor.camera.zoom(by: 1.5, around: CGPoint(x: 10, y: 10))
        h.land()
        expectEqual(h.numbered, [], "⌘ and a scroll zooms")
        h.wait(400)
        expectEqual(h.numbered, [])
        h.editor.camera = Camera()
        h.letGo()
        h.showNumbers()
        expectEqual(h.numbered.count, 2, "held again")
        h.press(at: CGPoint(x: 820, y: 320))
        h.land()
        expectEqual(h.numbered, [], "a press, and what it does is a press's with ⌘")
        h.release()
        h.land()
        h.wait(400)
        expectEqual(h.numbered, [])
        h.letGo()
        h.editor.selectedShapeIDs = [star.s]
        h.showNumbers()
        h.editor.keyboardDidChange(hasKeyboard: false)
        expectEqual(h.numbered, [], "a panel's field has the keyboard")
        h.editor.keyboardDidChange(hasKeyboard: true)
        expectEqual(h.numbered.count, 2)
    },
    test("a digit nothing has does nothing and is taken; with a shape edited it isn't") {
        let star = Star()
        let h = try hopHarness(star.file())
        h.editor.selectedShapeIDs = [star.s]
        h.showNumbers()
        h.digit(7)
        expectEqual(h.editor.selectedShapeIDs, [star.s])
        expectEqual(h.numbered.count, 2)
        h.digit(2)
        expectEqual(h.editor.selectedShapeIDs, [star.c], "and the next goes")
        h.hold([])
        if h.editor.beginEditing(star.s) {
            h.hold(.command)
            expect(!h.key("1"), "the text's")
        }
    },
    test("a commit under ⌘ asks again once commits stop: a neighbor deleted goes, one added comes; and one deleted is never gone to") {
        let star = Star()
        let h = try hopHarness(star.file())
        h.editor.selectedShapeIDs = [star.s]
        h.showNumbers()
        h.editor.transact { $0.delete([star.b]) }
        expect(h.key("1"), "B had it")
        expectEqual(h.editor.selectedShapeIDs, [star.s], "gone")
        h.wait(100)
        h.land()
        expectEqual(h.numbered, [[star.c]])
        h.wait(400)
        h.editor.add(Link(from: star.s, to: star.u))
        h.wait(100)
        h.land()
        expectEqual(h.numbered, [[star.u], [star.c]])
    },
    test("the hover's lights and dim give way to the numbers, and come back") {
        let star = Star()
        let h = try hopHarness(star.file())
        h.editor.selectedShapeIDs = [star.s]
        h.editor.hovered = star.m
        h.settle()
        h.wait(200)
        let hover = h.editor.outlines.tinted
        expect(!hover.isEmpty)
        h.showNumbers()
        expectEqual(h.lit.map(\.light), [.out, .out, .into, .into], "the numbers' alone")
        expect(h.editor.outlines.dim == nil, "and the board as bright as it was")
        h.hold([])
        h.wait(0)
        expectEqual(h.editor.outlines.tinted, hover)
    },
    test("VoiceOver hears each number and its name, once as they show and as each hop brings others") {
        let star = Star()
        let h = try hopHarness(star.file())
        h.editor.selectedShapeIDs = [star.s]
        #if DEBUG
        h.showNumbers()
        expectEqual(h.editor.announcements.last, "1 box, 2 box")
        let count = h.editor.announcements.count
        h.editor.transact { $0.translate([star.b], by: CGPoint(x: 1, y: 0)) }
        h.wait(100)
        h.land()
        expectEqual(h.editor.announcements.count, count, "the same again isn't said")
        #endif
    },
    test("the Keyboard Shortcuts window lists the nine keys as one, and ⌘ held as what it does") {
        let star = Star()
        let h = try hopHarness(star.file())
        let rows = h.editor.registry.keyboardHelp
        expectEqual(rows.first { $0.title == "Go to Neighbor" }?.keys, ["⌘1–9"])
        expectEqual(rows.first { $0.title == "Number the Neighbors" }?.keys, ["Hold ⌘"])
    },
    test("⌘ up, a selection asks nothing; ⌘ held on a board of 10,000 has its numbers within a budget") {
        let ids = (0..<10_000).map { _ in ShapeID() }
        let h = try hopHarness(grid(ids, across: 100))
        h.editor.selectedShapeIDs = [ids[205]]
        h.wait(0)
        expect(!h.hops.isAsking)
        h.hold(.command)
        let spent = threadCPUTime { h.land() }
        h.wait(250)
        expectEqual(h.numbered.count, 9)
        expect(spent < .milliseconds(250), "\(spent) of the main thread, debug")
    },
])

@MainActor let hopLayoutTests = Suite("Neighbors: where the numbers are drawn", [
    test("a number is at its shape's corner, kept in the view; a shape out of view has a pill at the edge it's past, the way to it told, clear of the others and of the minimap") {
        let hub = ShapeID(), inView = ShapeID(), corner = ShapeID(), right = ShapeID(), farther = ShapeID(), above = ShapeID(), left = ShapeID()
        let places: [(ShapeID, CGPoint)] = [(inView, CGPoint(x: 300, y: 200)), (corner, CGPoint(x: 2, y: 2)), (right, CGPoint(x: 1400, y: 300)),
                                            (farther, CGPoint(x: 1500, y: 300)), (above, CGPoint(x: 400, y: -500)), (left, CGPoint(x: -400, y: 640))]
        let elsewhere = ShapeID(), stand = ShapeID(), holder = ShapeID()
        let root = [box(hub, at: CGPoint(x: 500, y: 400)), pocket(holder, at: CGPoint(x: 3000, y: 3000))] + places.flatMap { [box($0, at: $1), link(ShapeID(), hub, $0)] }
        let h = try hopHarness(CanvasFile(root: CanvasDocument(shapes: root), children: [
            holder: CanvasDocument(shapes: [box(elsewhere), pill(stand, standingFor: [hub]), link(ShapeID(), elsewhere, stand)]),
        ]))
        h.editor.coveredCorners.bottomLeft = CGSize(width: 200, height: 150)
        h.editor.selectedShapeIDs = [hub]
        h.showNumbers()
        let marks = Dictionary(uniqueKeysWithValues: h.hops.marks.map { ($0.hop.shapes[0], $0) }), clear = h.editor.clearView
        expectEqual(marks.count, 7)
        expectEqual(marks[inView]?.rect, CGRect(x: 278, y: 188, width: 24, height: 24))
        let docked = try [right, farther, above, left, elsewhere].map { try require(marks[$0]) }
        expect(docked.allSatisfy(\.isDocked))
        expectEqual(marks.values.filter(\.isDocked).count, 5)
        expectEqual(docked[0].rect.maxX, 988)
        expectEqual(docked[1].rect.maxX, 988, "one over the other, at the same edge")
        expectEqual(docked[2].rect.minY, 12)
        expectEqual(docked[3].rect.minX, 12)
        expect(abs(try require(docked[2].angle) + .pi / 2) < 0.2, "up")
        expect(abs(try require(docked[0].angle)) < 0.2, "right")
        expectEqual(docked[4].angle, nil, "no way to another board from here")
        let pills = docked.map(\.rect) + clear.covered
        for (index, one) in pills.enumerated() {
            for other in pills[(index + 1)...] { expect(!one.intersects(other), "\(one) over \(other)") }
        }
        expect(marks.values.allSatisfy { clear.rect.contains($0.rect) }, "\(marks.values.map(\.rect))")
    },
    test("a number whose corner the minimap covers is moved out from under it, and a pill at the edge clear of a number there") {
        let hub = ShapeID(), under = ShapeID(), top = ShapeID(), above = ShapeID()
        let h = try hopHarness([box(hub, at: CGPoint(x: 500, y: 400)), box(under, at: CGPoint(x: 150, y: 600)), box(top, at: CGPoint(x: 460, y: 20)),
                                box(above, at: CGPoint(x: 400, y: -500)), link(ShapeID(), hub, under), link(ShapeID(), hub, top), link(ShapeID(), hub, above)])
        h.editor.coveredCorners.bottomLeft = CGSize(width: 200, height: 150)
        h.editor.selectedShapeIDs = [hub]
        h.showNumbers()
        let marks = Dictionary(uniqueKeysWithValues: h.hops.marks.map { ($0.hop.shapes[0], $0) }), covered = h.editor.clearView.covered[0]
        let badge = try require(marks[under]), number = try require(marks[top]), pill = try require(marks[above])
        expect(!badge.isDocked && !badge.rect.intersects(covered) && badge.rect.minX >= covered.maxX, "\(badge.rect)")
        expect(pill.isDocked && !number.isDocked && !pill.rect.intersects(number.rect), "\(pill.rect) over \(number.rect)")
    },
])
