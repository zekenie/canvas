import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Keyboard
import Neighbors
import Selection
import TestKit
import Topology

// X keeps what's lit lit (`editor.pin`), and lets go of it: with the keys alone or with the pointer, through what the pointer and the
// camera do meanwhile, and on other boards. On the reach's chain, in a view of 1,300 by 700 with the camera at 100%.

@MainActor func pinHarness(_ file: CanvasFile, more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let h = try neighborHarness(file, lights: keyedLights(), more: [NeighborPinPlugin(), Contributor(id: "pin-keys") { registrar in
        registrar.pinsLights(with: .option, "Pin What Points to It")
        registrar.pinsLights(with: [.control, .option], "Pin Quotes")
    }] + more)
    h.editor.viewportDidResize(to: CGSize(width: 1300, height: 700))
    return h
}

private let empty = CGPoint(x: 700, y: 400)

extension EditorHarness {
    var pin: PinState { editor.pin! }

    /// What wears the pin's ring.
    var pinRing: Set<ShapeID> { Set(editor.outlines.tinted.filter { $0.color == .controlAccentColor }.flatMap(\.shapes)) }
    /// The rows marked as pinned.
    var pinnedRows: Set<PartAddress> { Set(editor.outlines.tinted.filter { $0.color == .controlAccentColor }.flatMap(\.parts)) }
    /// Every shape lit, whichever way.
    var litShapes: Set<ShapeID> { Set(rings.flatMap(\.shapes)) }

    /// The pointer goes to a shape and rests, the whole reach lit.
    func rest(on id: ShapeID) {
        move(to: view(editor.document[id]!.box!.center))
        settle()
        wait(150)
    }

    /// The pointer on nothing, for longer than a hover lasts once left.
    func leave() {
        move(to: empty)
        settle()
        wait(400)
    }

    /// X, with the keys held now; whether it was taken.
    @discardableResult
    func pressX(file: StaticString = #fileID, line: UInt = #line) -> Bool {
        let taken = key("x")
        settle(file: file, line: line)
        return taken
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

@MainActor let pinTests = Suite("Neighbors: X keeps what's lit lit", [
    test("X while a shape's chain is lit keeps it, dim and all, as the pointer leaves and rests on others; X again lets go, and what's hovered then has the lights") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.rest(on: chain.c)
        let lit = h.rings, focus = h.focus
        expectEqual(h.litShapes, [chain.d, chain.e, chain.f, chain.l3, chain.l4, chain.l5])
        expectEqual(h.pinRing, [])
        expect(h.pressX())
        expectEqual(h.pin.pinned, PartAddress(chain.c))
        expectEqual(h.pinRing, [chain.c])
        h.leave()
        expectEqual(h.rings, lit, "off it")
        expectEqual(h.focus, focus)
        let asked = h.reach.asked
        h.rest(on: chain.u)
        expectEqual(h.rings, lit, "on another, which is lit no way of its own")
        expectEqual(h.faint, [chain.u], "but is outlined, as anything under the pointer is")
        expect(h.editor.outlines.outlinesSubject, "faintly, as the lights aren't of it")
        expectEqual(h.reach.asked, asked, "nothing is asked")
        expect(h.pressX())
        expectEqual(h.pin.pinned, nil)
        expectEqual(h.pinRing, [])
        h.wait(150)
        expectEqual(h.litShapes, [chain.v, chain.l6], "what's under the pointer now")
        h.leave()
        expectEqual(h.litShapes, [])
        expectEqual(h.focus, nil)
        expectEqual(h.editor.announcements, ["Pinned box", "Unpinned"])
    },
    test("what's pinned stays lit as something is typed") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.rest(on: chain.b)
        expect(h.pressX())
        let lit = h.litShapes
        h.editor.typing = { true }
        h.editor.transact { $0.update(chain.b) { $0.box?.origin.x += 1 } }
        h.settle()
        h.wait(400)
        expectEqual(h.litShapes, lit)
        expect(!lit.isEmpty)
    },
    test("X as soon as the pointer is on a shape, or just after it leaves, pins that shape; it lights whole as a rest would have it") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.move(to: h.view(CGPoint(x: 450, y: 130)))
        expect(h.key("x"), "before anything was asked")
        h.move(to: empty)
        h.settle()
        expectEqual(h.pin.pinned, PartAddress(chain.c))
        h.wait(150)
        expectEqual(h.litShapes, [chain.d, chain.e, chain.f, chain.l3, chain.l4, chain.l5])
        expect(h.focus != nil)
        h.pressX()
        h.leave()
        h.rest(on: chain.d)
        h.move(to: empty)
        h.wait(50)
        h.pressX()
        h.wait(400)
        expectEqual(h.pin.pinned, PartAddress(chain.d), "its lights were still up")
        expectEqual(h.litShapes, [chain.e, chain.f, chain.l4, chain.l5])
    },
    test("⌥X pins what points to it; ⌥ held on a pin shows that while it's held, and ⌥X then turns the pin to it; X alone lets go of either") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        let down: Set<ShapeID> = [chain.d, chain.e, chain.f, chain.l3, chain.l4, chain.l5], up: Set<ShapeID> = [chain.a, chain.b, chain.l1, chain.l2]
        h.hold(.option)
        h.rest(on: chain.c)
        expect(h.pressX())
        h.hold([])
        h.leave()
        expectEqual(h.litShapes, up, "with the keys let go")
        h.pressX()
        h.wait(400)
        expectEqual(h.litShapes, [])

        h.rest(on: chain.c)
        h.pressX()
        h.leave()
        expectEqual(h.litShapes, down)
        h.hold(.option)
        h.settle()
        h.wait(150)
        expectEqual(h.litShapes, up)
        expectEqual(h.pinRing, [chain.c])
        h.hold([])
        h.settle()
        h.wait(150)
        expectEqual(h.litShapes, down, "back")
        h.hold([.option, .command])
        h.settle()
        expectEqual(h.litShapes, down, "⌥⌘ are the arrow keys' own")
        h.hold(.option)
        h.settle()
        h.pressX()
        h.hold([])
        h.settle()
        h.wait(150)
        expectEqual(h.litShapes, up, "turned")
        h.hold([.option, .control])
        h.settle()
        h.pressX()
        h.hold([])
        h.settle()
        h.wait(150)
        expectEqual(h.litShapes, up, "it's in no quote: nothing to turn to")
        h.hold(.option)
        h.settle()
        h.pressX()
        expectEqual(h.pin.pinned, nil, "the same keys again")
    },
    test("what leads nowhere isn't pinned: X on it takes the selection, and with nothing selected does nothing") {
        let chain = Chain(), lone = ShapeID()
        let h = try pinHarness(chain.file(adding: [box(lone, at: CGPoint(x: 600, y: 500))]))
        h.rest(on: lone)
        expect(!h.pressX(), "the key goes on")
        expectEqual(h.pin.pinned, nil)
        h.editor.selectedShapeIDs = [chain.d]
        h.pressX()
        h.wait(150)
        expectEqual(h.pin.pinned, PartAddress(chain.d))
        h.pressX()
        h.leave()
        // Nothing hovered and a selection that leads nowhere: pinned until its answer says so.
        h.editor.selectedShapeIDs = [lone]
        h.pressX()
        expectEqual(h.pin.pinned, nil)
        expectEqual(h.editor.announcements.last, "No Connections")
        h.rest(on: chain.a)
        expect(h.litShapes.contains(chain.b), "and hovering lights as ever")
    },
    test("with the keys alone: Tab to a shape, X, ⌘ and a number on to what it leads to with the lights staying, ⇧X back, Escape") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.key("\t")
        h.key("\t")
        expectEqual(h.editor.selectedShapeIDs, [chain.b])
        expect(h.pressX())
        h.wait(150)
        let lit = h.litShapes
        expectEqual(lit, [chain.c, chain.d, chain.e, chain.f, chain.l2, chain.l3, chain.l4, chain.l5])
        h.showNumbers()
        expectEqual(h.numbered, [[chain.a], [chain.c]])
        expectEqual(h.litShapes, lit, "the numbers are over the lights, not in their place")
        h.digit(2)
        h.wait(500)
        h.letGo()
        expectEqual(h.editor.selectedShapeIDs, [chain.c])
        expectEqual(h.litShapes, lit)
        h.hold(.shift)
        expect(h.key("x"))
        h.hold([])
        h.wait(500)
        expectEqual(h.editor.selectedShapeIDs, [chain.b])
        h.key("\u{1b}")
        expectEqual(h.pin.pinned, nil, "the pin first")
        expectEqual(h.editor.selectedShapeIDs, [chain.b])
        h.key("\u{1b}")
        expectEqual(h.editor.selectedShapeIDs, [], "then the selection")
    },
    test("⌥X pins the end of a chain, which leads nowhere itself, by what points to it; X there goes on") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.rest(on: chain.f)
        expect(!h.pressX())
        h.hold(.option)
        h.settle()
        expect(h.pressX(), "nothing selected, and nothing downstream")
        h.hold([])
        h.leave()
        expectEqual(h.pin.pinned, PartAddress(chain.f))
        expect(h.litShapes.isSuperset(of: [chain.e, chain.l5]), "\(h.litShapes)")
    },
    test("⌥X right after X, before any answer: with nothing that points to it the pin goes back to what it leads to") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.editor.selectedShapeIDs = [chain.a]
        expect(h.key("x"))
        h.hold(.option)
        expect(h.key("x"))
        h.hold([])
        h.settle()
        h.wait(400)
        expectEqual(h.pin.pinned, PartAddress(chain.a))
        expect(h.litShapes.isSuperset(of: [chain.b, chain.l1]), "\(h.litShapes)")
        expectEqual(h.editor.announcements, ["Pinned box"])
    },
    test("one of several pinned as one deleted, the first or another, leaves the rest pinned; the last lets go") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.editor.selectedShapeIDs = [chain.a, chain.d, chain.u]
        h.pressX()
        h.wait(150)
        expectEqual(h.pinRing, [chain.a, chain.d, chain.u])
        h.editor.transact { $0.delete([chain.a]) }
        h.settleCommits()
        h.wait(400)
        expectEqual(h.pinRing, [chain.d, chain.u])
        expectEqual(h.litShapes, [chain.e, chain.f, chain.l4, chain.l5, chain.v, chain.l6])
        h.editor.transact { $0.delete([chain.u]) }
        h.settleCommits()
        h.wait(400)
        expectEqual(h.pin.pinned, PartAddress(chain.d))
        expectEqual(h.litShapes, [chain.e, chain.f, chain.l4, chain.l5])
        h.editor.camera.origin.x += 5000
        expectEqual(h.pin.mark?.name, "box", "with no more counted")
        h.editor.transact { $0.delete([chain.d]) }
        expectEqual(h.pin.pinned, nil)
    },
    test("several selected, or hovered as one, are pinned as one") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.editor.selectedShapeIDs = [chain.d, chain.u]
        h.pressX()
        h.wait(150)
        expectEqual(h.pinRing, [chain.d, chain.u])
        expectEqual(h.litShapes, [chain.e, chain.f, chain.l4, chain.l5, chain.v, chain.l6])
    },
    test("a press, a marquee, a pan and another tool leave it lit; a shape dragged or edited waits only the dim, which comes back") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.rest(on: chain.c)
        h.pressX()
        h.leave()
        let lit = h.litShapes
        h.press(at: h.view(CGPoint(x: 50, y: 530)))
        expectEqual(h.litShapes, lit, "pressed")
        expect(h.focus != nil)
        h.drag(to: CGPoint(x: 80, y: 560))
        h.drag(to: CGPoint(x: 90, y: 600))
        expectEqual(h.litShapes, lit, "dragged")
        expectEqual(h.focus, nil, "what's dragged, and what it's dropped on, are seen as they are")
        h.release()
        expect(h.focus != nil)
        h.press(at: empty)
        h.drag(to: CGPoint(x: 800, y: 500))
        expect(h.editor.session != nil)
        expectEqual(h.litShapes, lit, "a marquee")
        expect(h.focus != nil)
        h.release()
        h.editor.camera.origin = CGPoint(x: 300, y: 0)
        expectEqual(h.litShapes, lit)
        h.editor.setTool(.hand)
        expectEqual(h.litShapes, lit)
        h.press(at: empty)
        h.drag(to: CGPoint(x: 600, y: 300))
        expectEqual(h.litShapes, lit, "the hand")
        h.release()
        h.editor.setTool(.select)
        expectEqual(h.pin.pinned, PartAddress(chain.c))
    },
    test("Escape is a press's, a tool's, and only then the pin's") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.rest(on: chain.c)
        h.pressX()
        h.editor.setTool(.hand)
        h.escape()
        expectEqual(h.editor.currentToolID, .select)
        expectEqual(h.pin.pinned, PartAddress(chain.c))
        h.press(at: h.view(CGPoint(x: 50, y: 530)))
        h.drag(to: CGPoint(x: 80, y: 560))
        h.escape()
        h.release()
        expectEqual(h.pin.pinned, PartAddress(chain.c))
        h.escape()
        expectEqual(h.pin.pinned, nil)
    },
    test("an edge added or taken shows on what's pinned; the last one taken, or the shape deleted, lets go") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.rest(on: chain.e)
        h.pressX()
        h.leave()
        expectEqual(h.litShapes, [chain.f, chain.l5])
        let l7 = ShapeID()
        h.editor.transact { $0.insert(link(l7, chain.e, chain.u)) }
        h.settleCommits()
        expectEqual(h.litShapes, [chain.f, chain.l5, chain.u, l7, chain.v, chain.l6])
        h.editor.transact { $0.delete([l7]) }
        h.editor.transact { $0.delete([chain.l5]) }
        h.settleCommits()
        expectEqual(h.pin.pinned, nil, "a pin that lights nothing would only stop hovering")
        h.wait(400)
        expectEqual(h.litShapes, [])

        h.rest(on: chain.c)
        h.pressX()
        h.leave()
        h.editor.transact { $0.delete([chain.c]) }
        expectEqual(h.pin.pinned, nil)
        h.wait(400)
        expectEqual(h.pinRing, [])
        expectEqual(h.litShapes, [])
        expectEqual(h.editor.announcements.last, "Unpinned")
    },
    test("a row pinned is that row's own chain, the row marked and its shape ringed") {
        let r = Request()
        let h = try pinHarness(r.file(), more: rowWires())
        let row = try require(r.rows.first)
        h.move(to: r.point(r.shop, 0))
        h.settle()
        h.wait(150)
        h.pressX()
        h.leave()
        expectEqual(h.pin.pinned, r.at(r.shop, row))
        expectEqual(h.pinRing, [r.shop])
        expectEqual(h.pinnedRows, [r.at(r.shop, row)])
        expect(h.litShapes.isSuperset(of: [r.bank, r.refunds]))
        expect(!h.litShapes.contains(r.page))
        // Another row of the same shape, hovered, changes nothing.
        let lit = h.rings
        h.move(to: r.point(r.shop, 1))
        h.settle()
        h.wait(150)
        expectEqual(h.rings, lit)
    },
])

@MainActor let pinPillTests = Suite("Neighbors: the way back to what's pinned", [
    test("nothing while the shape is in view; past an edge, a pill there that names it and points to it, clear of what covers the view; a click on it goes back, and ⌘[ comes away again") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.editor.coveredCorners.bottomLeft = CGSize(width: 200, height: 150)
        h.rest(on: chain.c)
        h.pressX()
        h.leave()
        expectEqual(h.pin.mark, nil)
        h.editor.camera.origin = CGPoint(x: 471, y: 0)
        expect(try require(h.pin.mark, "29 points of it left").rect.minX == 12)
        h.editor.camera.origin = CGPoint(x: 469, y: 0)
        expectEqual(h.pin.mark, nil, "31 points of it")
        h.editor.camera.origin = CGPoint(x: 700, y: -500)
        let mark = try require(h.pin.mark)
        expectEqual(mark.name, "box")
        expect(!mark.rect.intersects(h.editor.clearView.covered[0]), "\(mark.rect)")
        expect(h.editor.clearView.rect.contains(mark.rect))
        expect(abs(abs(try require(mark.angle)) - .pi) < 0.8, "to the left")
        h.editor.camera.origin = CGPoint(x: 400, y: 900)
        expectEqual(try require(h.pin.mark).rect.minY, 12, "over the top")
        expect(abs(try require(h.pin.mark?.angle) + .pi / 2) < 0.9)

        // The pill is a button: the hand over it, its help, and a click that goes.
        let pill = try require(h.pin.mark).rect
        h.move(to: CGPoint(x: pill.midX, y: pill.midY))
        expectEqual(h.editor.cursor, .pointingHand)
        expectEqual(h.editor.hoveredButtonHelp, "Go to Pinned Shape (⇧X)")
        h.click()
        h.wait(500)
        expectEqual(h.editor.selectedShapeIDs, [chain.c])
        expectEqual(h.pin.mark, nil)
        expect(h.editor.clearView.rect.contains(h.view(CGPoint(x: 450, y: 130))))
        expectEqual(h.pin.pinned, PartAddress(chain.c), "still pinned")
        h.editor.goBack()
        h.wait(500)
        expectEqual(h.editor.camera.origin, CGPoint(x: 400, y: 900))
        expect(h.pin.mark != nil)
        h.pressX()
        expectEqual(h.pin.mark, nil, "gone with the pin")
        h.leave()
        h.hold(.shift)
        expect(!h.key("x"), "and nowhere to go")
    },
    test("the lights come along to another board, whole at once; there the pill says the board, and goes back to it") {
        let nest = Nest()
        let h = try pinHarness(nest.file)
        h.rest(on: nest.s)
        h.pressX()
        h.leave()
        expectEqual(h.litShapes, [nest.p, nest.l, nest.l2])
        expect(h.enter(nest.p))
        expectEqual(h.litShapes, [], "none of the last board's")
        h.settle()
        expectEqual(h.litShapes, [nest.x, nest.q, nest.z, nest.l3], "what it leads to here, and the card of what's below")
        expect(h.focus != nil)
        expectEqual(h.pinRing, [])
        let mark = try require(h.pin.mark)
        expectEqual(mark.name, "box · Board")
        expectEqual(mark.angle, nil)
        expect(abs(mark.rect.midX - 650) < 1 && mark.rect.maxY == 688, "\(mark.rect)")
        expect(h.enter(nest.q))
        h.settle()
        expectEqual(h.litShapes, [nest.y])
        h.hold(.shift)
        expect(h.key("x"))
        h.hold([])
        h.wait(500)
        h.settle()
        expectEqual(h.editor.board, .root)
        expectEqual(h.editor.selectedShapeIDs, [nest.s])
        expectEqual(h.litShapes, [nest.p, nest.l, nest.l2])
        expectEqual(h.pinRing, [nest.s])
        expectEqual(h.pin.mark, nil)
    },
    test("one on a board under the board shown is its card there: the card ringed, and pointed to once it's out of view") {
        let nest = Nest()
        let h = try pinHarness(nest.file)
        expect(h.enter(nest.p))
        h.hold(.option)
        h.rest(on: nest.x)
        h.pressX()
        h.hold([])
        h.leave()
        expectEqual(h.litShapes, [], "it's led to from the board above alone") // nothing here, and still pinned: it lights something in the file
        expectEqual(h.pin.pinned, PartAddress(nest.x))
        expectEqual(h.focus, nil, "nothing lit here, nothing dimmed")
        expect(h.editor.showBoard(.root))
        h.settle()
        expectEqual(h.litShapes, [nest.s, nest.l])
        expectEqual(h.pinRing, [nest.p])
        expectEqual(h.pin.mark, nil)
        h.editor.camera.origin = CGPoint(x: -1500, y: 0)
        let mark = try require(h.pin.mark)
        expectEqual(mark.name, "box · pocket")
        expect(abs(try require(mark.angle)) < 0.8, "to the right, where its card is")
        expectEqual(mark.rect.maxX, 1288)
    },
    test("⌘'s pills keep clear of it") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        h.rest(on: chain.b)
        h.pressX()
        h.leave()
        h.editor.selectedShapeIDs = [chain.c]
        h.editor.camera.origin = CGPoint(x: 1000, y: 0)
        h.showNumbers()
        let pill = try require(h.pin.mark).rect, docked = h.hops.marks.filter(\.isDocked)
        expectEqual(docked.map(\.hop.shapes), [[chain.b], [chain.d]])
        for mark in docked { expect(!mark.rect.intersects(pill), "\(mark.rect) over \(pill)") }
    },
    test("nothing pinned costs a frame nothing, and pinning writes nothing: no step, no change to the file") {
        let chain = Chain()
        let h = try pinHarness(chain.file())
        let revision = h.editor.revision
        h.rest(on: chain.c)
        h.pressX()
        h.pressX()
        expectEqual(h.editor.revision, revision)
        expect(!h.editor.undoHistory.canUndo)
    },
])
