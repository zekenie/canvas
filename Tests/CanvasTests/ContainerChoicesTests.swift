import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import TestKit

// What a kind says of its own shapes as they're put down and deleted: a container that takes in nothing it lands
// on, and one that keeps its contents out of part of its box (`ShapeContaining`), a shape kept when it's deleted
// alone (`registrar.keepsOnDelete`), and a placement with no tool (`placedWithoutTool`). The pen is 400 × 300 at
// (100, 100), as SettlingTests'.

private let pen = CGRect(x: 100, y: 100, width: 400, height: 300)

/// A container that takes in nothing it lands on.
private struct Shed: BoxShapeProps {
    static let kind: ShapeKind = "shed"
    static let properties = Properties<Shed> { Property("frame", \.frame).required() }
    var frame = CGRect.zero
}

private struct ShedDefinition {}

extension ShedDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Shed>, in context: RenderContext) {}
}

extension ShedDefinition: ShapeContaining {
    var takesInWhatItLandsOn: Bool { false }
}

/// A shape no tool places, which gives a placement of its own.
private struct Leaf: BoxShapeProps {
    static let kind: ShapeKind = "leaf"
    static let properties = Properties<Leaf> { Property("frame", \.frame).required() }
    var frame = CGRect.zero
}

private struct LeafDefinition {}

extension LeafDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Leaf>, in context: RenderContext) {}
}

private let containers = Contributor(id: "containers") { r in
    r.shape(ShedDefinition())
}

@MainActor private let leaves = Contributor(id: "leaves") { r in
    r.shape(LeafDefinition()) { leaf in
        leaf.label("Leaf", systemImage: "leaf")
        leaf.placedWithoutTool(leaf.placement(size: CGSize(width: 40, height: 40)) { Leaf() })
    }
}

/// Keeps a box that's in a container.
private let keeping = Contributor(id: "keeping") { r in
    r.keepsOnDelete(Box.self) { box, transaction in
        transaction.document.shapes.contains { $0.id == box.id && $0.container != nil } ? "Box stays" : nil
    }
}

@MainActor private func harness(_ more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), TraysPlugin(), RacksPlugin(), containers] + more)
    h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    return h
}

@MainActor private func square(_ h: EditorHarness, x: CGFloat, y: CGFloat) -> ShapeID {
    h.add(Box(CGRect(x: x, y: y, width: 50, height: 50)))
}

@MainActor let containerChoicesTests = Suite("Container choices, keep on delete, placed without a tool", [
    test("a container that takes nothing in leaves what it lands on where it is, put down or resized, and keeps what's in it in") {
        let h = try harness()
        let under = square(h, x: 150, y: 150)
        let across = square(h, x: 470, y: 150)
        let shed = h.add(Shed(frame: pen))
        expectEqual(h.editor.transact { $0.settle([shed]) }, .settled(nudges: [:]))
        expectEqual(h.editor.transact { $0.settle(container: shed) }, [:])
        expectEqual(h.editor.holder(of: under), nil)
        expectEqual(h.editor.document[across]?.box?.origin, CGPoint(x: 470, y: 150))
        let held = square(h, x: 460, y: 250)
        h.editor.put([held], in: shed)
        expectEqual(h.editor.transact { $0.settle(container: shed) }, [held: CGPoint(x: -26, y: 0)])
        expectEqual(h.editor.holder(of: held), shed)
        // What's dropped on it still goes in: it's the shape put down that's judged.
        let dropped = square(h, x: 200, y: 200)
        _ = h.editor.transact { $0.settle([dropped]) }
        expectEqual(h.editor.holder(of: dropped), shed)
    },
    test("what's put down in a container comes to rest clear of what it keeps its contents out of") {
        let h = try harness()
        let tray = h.add(Tray(pen))
        let low = square(h, x: 200, y: 320)                 // inside the box, 10 into the foot strip
        expectEqual(h.editor.transact { $0.settle([low]) }, .settled(nudges: [low: CGPoint(x: 0, y: -26)]))
        expectEqual(h.editor.holder(of: low), tray)
        expectEqual(h.editor.document[low]?.box?.maxY, 344, "the gap above the strip")
        let room = h.editor.document[tray].flatMap(h.editor.registry.contentRoom)
        expectEqual(room, CGRect(x: 100, y: 100, width: 400, height: 260))
    },
    test("in a container that keeps what it holds apart, what's put down stays where it's clear and else goes to the nearest place that is") {
        let h = try harness()
        let rack = h.add(Rack(pen)), held = square(h, x: 200, y: 200)
        h.editor.put([held], in: rack)
        let put = square(h, x: 600, y: 0)
        @MainActor func drop(_ x: CGFloat, _ y: CGFloat, apart: Bool = true) -> CGPoint? {
            h.editor.transact { $0.moveBox(put, to: CGPoint(x: x, y: y)) }
            guard case .settled(let nudges) = (h.editor.transact { $0.settle([put], apart: apart) }) else { return nil }
            expectEqual(h.editor.holder(of: put), rack)
            return nudges[put] ?? .zero
        }
        expectEqual(drop(200, 260), .zero, "clear, however near")
        expectEqual(drop(200, 255), CGPoint(x: 0, y: 25), "what stands over it would be on the other")
        expectEqual(drop(230, 210), CGPoint(x: 40, y: 0), "beside it, the shortest way")
        expectEqual(drop(205, 240), CGPoint(x: 0, y: 40), "under it")
        expectEqual(drop(230, 210, apart: false), .zero, "a copy its caller moves next")
        h.editor.transact { $0.moveBox(held, to: CGPoint(x: 400, y: 200)) }
        expectEqual(drop(425, 210), CGPoint(x: 45, y: 0), "past the room's right, where that's the shorter way")
        expectEqual(h.editor.document[rack]?.box, CGRect(x: 100, y: 100, width: 430, height: 300), "and it grows to hold it")
        let more = square(h, x: 600, y: 0)
        h.editor.put([more], in: rack)
        h.editor.transact { transaction in
            transaction.moveBox(put, to: CGPoint(x: 330, y: 120))
            transaction.moveBox(more, to: CGPoint(x: 390, y: 180))
        }
        expectEqual(h.editor.transact { $0.settle([put, more]) }, .settled(nudges: [put: CGPoint(x: -60, y: 0), more: CGPoint(x: -60, y: 0)]), "several go together")
    },
    test("a container that keeps what it holds apart grows for what the short way out takes past it, and for what was let go past its foot clear of all") {
        let h = try harness()
        let rack = h.add(Rack(pen)), held = h.add(Box(CGRect(x: 110, y: 110, width: 380, height: 240)))
        h.editor.put([held], in: rack)
        let put = square(h, x: 200, y: 370)                              // bottom 420, 20 past the foot: kept in, it would be on the other
        expectEqual(h.editor.transact { $0.settle([put]) }, .settled(nudges: [:]))
        expectEqual(h.editor.holder(of: put), rack)
        expectEqual(h.editor.document[rack]?.box?.maxY, 430)
        h.editor.transact { $0.moveBox(put, to: CGPoint(x: 200, y: 250)) }
        let full = h.add(Box(CGRect(x: 110, y: 360, width: 380, height: 60)))
        h.editor.put([full], in: rack)
        expectEqual(h.editor.transact { $0.settle([put]) }, .settled(nudges: [put: CGPoint(x: 0, y: 200)]), "under all of it")
        expectEqual(h.editor.document[rack]?.box?.maxY, 510)
    },
    test("a container that keeps what it holds apart takes what's taller or wider than its room, and grows down and right to hold it") {
        let h = try harness()
        let rack = h.add(Rack(pen))
        @MainActor func drop(_ frame: CGRect) -> (holder: ShapeID?, origin: CGPoint?, rack: CGRect?) {
            let put = h.add(Box(frame))
            _ = h.editor.transact("Put") { $0.settle([put]) }
            let answer = (h.editor.holder(of: put), h.editor.document[put]?.box?.origin, h.editor.document[rack]?.box)
            h.editor.undo()                                              // the drop
            h.editor.undo()                                              // the box
            expectEqual(h.editor.document[rack]?.box, pen, "one step gives the rack back")
            return answer
        }
        let tall = drop(CGRect(x: 200, y: 150, width: 50, height: 400))
        expectEqual(tall.holder, rack)
        expectEqual(tall.origin, CGPoint(x: 200, y: 150), "clear where it was let go")
        expectEqual(tall.rack, CGRect(x: 100, y: 100, width: 400, height: 460))
        let wide = drop(CGRect(x: 150, y: 200, width: 500, height: 50))
        expectEqual(wide.holder, rack)
        expectEqual(wide.rack, CGRect(x: 100, y: 100, width: 560, height: 300))
        let above = drop(CGRect(x: 200, y: 60, width: 50, height: 400))
        expectEqual(above.holder, rack)
        expectEqual(above.origin, CGPoint(x: 200, y: 116), "never past the top: it grows down instead")
        expectEqual(above.rack?.maxY, 526)
        let mostlyOut = drop(CGRect(x: 200, y: 280, width: 50, height: 400))
        expectEqual(mostlyOut.holder, nil, "less than half of what could be on it")
        expectEqual(mostlyOut.rack, pen)
    },
    test("what a container that keeps things apart pushes down as it grows, it keeps as far below itself as one thing under another in it") {
        let h = try harness()
        let rack = h.add(Rack(pen)), below = square(h, x: 200, y: 416)
        let tall = h.add(Box(CGRect(x: 200, y: 150, width: 50, height: 400)))
        _ = h.editor.transact { $0.settle([tall]) }
        expectEqual(h.editor.document[rack]?.box?.maxY, 560)
        expectEqual(h.editor.document[below]?.box?.minY, 590, "its name's room, not the gap they had")
    },
    test("several put down together in one that grows go in as one, and where together they don't, each that's on it by itself") {
        let h = try harness()
        let rack = h.add(Rack(pen))
        let a = h.add(Box(CGRect(x: 120, y: 140, width: 200, height: 200))), b = h.add(Box(CGRect(x: 120, y: 360, width: 200, height: 200)))
        _ = h.editor.transact { $0.settle([a, b]) }
        expectEqual([h.editor.holder(of: a), h.editor.holder(of: b)], [rack, rack])
        expectEqual(h.editor.document[b]?.box?.origin, CGPoint(x: 120, y: 360), "their arrangement holds")
        expectEqual(h.editor.document[rack]?.box?.maxY, 570)
        h.editor.transact { $0.moveBox(a, to: CGPoint(x: 900, y: 900)); $0.moveBox(b, to: CGPoint(x: 900, y: 1200)) }
        _ = h.editor.transact { $0.settle([a, b]) }
        let near = square(h, x: 150, y: 150), far = square(h, x: 1500, y: 150), farther = square(h, x: 1700, y: 150)
        _ = h.editor.transact { $0.settle([near, far, farther]) }
        expectEqual(h.editor.holder(of: near), rack, "what was let go on it goes in")
        expectEqual([h.editor.holder(of: far), h.editor.holder(of: farther)], [nil, nil])
        expectEqual(h.editor.document[far]?.box?.origin, CGPoint(x: 1500, y: 150))
    },
    test("a container grown to hold a rect keeps its strip clear past it") {
        let h = try harness()
        let tray = h.add(Tray(pen))
        let held = h.editor.transact { $0.grow(tray, toHold: CGRect(x: 200, y: 400, width: 50, height: 100), inset: 16) }
        expect(held)
        expectEqual(h.editor.document[tray]?.box?.maxY, 556)
    },
    test("a shape that grows into a container's strip has the container grow to keep it clear") {
        let h = try harness([PilesPlugin()])
        let tray = h.add(Tray(pen))
        let pile = h.add(Pile(CGRect(x: 200, y: 300, width: 100, height: 20), layers: 1))
        h.editor.put([pile], in: tray)
        h.editor.setLayers(3, of: pile)                                   // bottom 360, the gap and the strip under it
        expectEqual(h.editor.document[tray]?.box?.maxY, 416)
    },
    test("a kept shape deleted alone stays, refused with its reason; with its container, or nothing keeping it, it goes") {
        let log = RefusalLog()
        let h = try harness([keeping, FreezingPlugin(log: log)])
        let corral = h.add(Corral(pen))
        let inside = square(h, x: 150, y: 150), outside = square(h, x: 600, y: 100)
        h.editor.put([inside], in: corral)
        h.editor.undoHistory.seal()
        let before = h.editor.undoHistory.undoName
        let notes = h.editor.transact("Delete") { transaction in
            transaction.delete([inside])
            return transaction.refusalNotes
        }
        expectEqual(notes, ["Box stays"])
        expect(h.editor.document[inside] != nil)
        expectEqual(log.refusals, [[inside]])
        expectEqual(h.editor.undoHistory.undoName, before, "no step")
        h.editor.transact("Delete") { $0.delete([inside, outside]) }
        expect(h.editor.document[inside] != nil && h.editor.document[outside] == nil, "the others go")
        h.editor.transact("Delete") { $0.delete([corral, inside]) }
        expect(h.editor.document.shapes.isEmpty, "with what holds it")
    },
    test("a kept shape whose container stays is kept though one farther out goes; one its own step made goes when that is taken back") {
        let h = try harness([keeping])
        let outer = h.add(Corral(CGRect(x: 0, y: 0, width: 700, height: 500))), corral = h.add(Corral(pen)), inside = square(h, x: 150, y: 150)
        h.editor.put([corral], in: outer)
        h.editor.put([inside], in: corral)
        h.editor.transact("Delete") { $0.delete([outer, inside]) }
        expectEqual(Set(h.editor.document.shapes.map(\.id)), [corral, inside], "what holds it is let go of, and holds it still")
        h.editor.transact { $0.takeBack([inside]) }
        expectEqual(h.editor.document.shapes.map(\.id), [corral])
    },
    test("a kind placed without a tool has no button, and ⇧↩ beside one puts one down") {
        let a = ShapeID(), picked = LeafPicked()
        let h = try harness([leaves, Contributor(id: "picked") { r in r.commandShapes { _ in picked.shapes } }])
        h.editor.transact { $0.insert(AnyShapeRecord(ShapeRecord(id: a, Leaf(frame: CGRect(x: 0, y: 0, width: 40, height: 40))))) }
        expectEqual(h.editor.registry.placingTool(for: Leaf.kind), nil)
        expect(h.editor.registry.placement(for: Leaf.kind) != nil && h.editor.registry.placementByHand(for: Leaf.kind) != nil)
        expect(!h.editor.registry.tools.contains { $0.label == "Leaf" })
        picked.shapes = [a]
        expectEqual(h.editor.toolBeside([a]), nil)
        expect(h.editor.canInsertBeside([a]))
        expectEqual(h.editor.menuTitle(of: .insertBeside), "New Leaf Beside")
        expect(h.editor.perform(.insertBeside))
        expectEqual(h.editor.document.shapes.map(\.kind), [Leaf.kind, Leaf.kind])
        expectEqual(h.editor.undoHistory.undoName, "Add Leaf")
        picked.shapes = []
        expect(!h.editor.canInsertBeside([]), "nothing to be beside, and no claim")
    },
    test("a placement only programs make is what makes one for canvas draw, and no key or command of a person's does") {
        let h = try harness([Contributor(id: "programs") { r in
            r.shape(LeafDefinition()) { leaf in leaf.placedWithoutTool(leaf.placement(size: CGSize(width: 40, height: 40)) { Leaf() }.onlyByPrograms()) }
        }])
        let a = h.add(Leaf(frame: CGRect(x: 0, y: 0, width: 40, height: 40)))
        expectEqual(h.editor.registry.placement(for: Leaf.kind)?.kind, Leaf.kind)
        expectEqual(h.editor.registry.placement(for: Leaf.kind)?.sized(CGSize(width: 9, height: 9)).isOnlyByPrograms, true)
        expect(h.editor.registry.placementByHand(for: Leaf.kind) == nil)
        expect(!h.editor.canInsertBeside([a]))
    },
    test("a tool that puts its shape down at once does as it's picked, in the middle of the view, and the tool before it stays; one only people make is no program's") {
        let h = try harness([Contributor(id: "once") { r in
            r.shape(LeafDefinition()) { leaf in
                leaf.tool(label: "Leaf", systemImage: "leaf", image: ToolImage { NSImage(size: NSSize(width: 7, height: 7)) },
                          placing: leaf.placement(size: CGSize(width: 40, height: 40)) { Leaf() }.onlyByHand().atOnce())
            }
        }])
        h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
        let tool = ToolID(placing: Leaf.kind), before = h.editor.currentToolID
        @MainActor func leaves() -> [CGRect] { h.editor.document.shapes.filter { $0.kind == Leaf.kind }.compactMap(\.box) }
        h.editor.setTool(tool)
        expectEqual(h.editor.currentToolID, before)
        expectEqual(leaves().map { h.view(CGPoint(x: $0.midX, y: $0.midY)) }, [CGPoint(x: 400, y: 300)])
        expectEqual(h.editor.undoHistory.undoName, "Add Leaf")
        h.editor.setTool(tool)
        expectEqual(leaves().count, 2)
        expect(h.editor.registry.placement(for: Leaf.kind) == nil, "canvas draw makes none")
        let byHand = try require(h.editor.registry.placementByHand(for: Leaf.kind))
        expect(byHand.sized(CGSize(width: 9, height: 9)).isOnlyByHand && byHand.mapping { $0 }.isAtOnce, "kept by a placement made of it")
        expectEqual(h.editor.registry.tools.first { $0.id == tool }?.picture?.size, NSSize(width: 7, height: 7), "its own picture, not the symbol's")
    },
    test("a kit switches a placement with no tool, and one is refused for a kind a tool places") {
        let kitted = Contributor(id: "kitted") { r in
            r.join(Workshop.self)
            r.shape(LeafDefinition()) { leaf in leaf.placedWithoutTool(leaf.placement(size: CGSize(width: 40, height: 40)) { Leaf() }) }
        }
        let h = try harness([kitted])
        let a = h.add(Leaf(frame: CGRect(x: 0, y: 0, width: 40, height: 40)))
        expect(!h.editor.canInsertBeside([a]), "the kit is off here")
        h.editor.turn(Workshop.self, on: true)
        expect(h.editor.canInsertBeside([a]))
        var refused = false
        do { _ = try Registry(plugins: [Contributor(id: "both") { r in
            r.shape(LeafDefinition()) { leaf in
                let placement = leaf.placement(size: CGSize(width: 40, height: 40)) { Leaf() }
                leaf.tool(label: "Leaf", systemImage: "leaf", placing: placement)
                leaf.placedWithoutTool(placement)
            }
        }]) } catch { refused = true }
        expect(refused)
    },
])

@MainActor private final class LeafPicked {
    var shapes: [ShapeID] = []
}
