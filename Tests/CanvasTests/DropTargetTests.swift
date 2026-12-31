@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import TestKit

// Drop targets (`registrar.dropTarget`): what's dragged over a part of a shape lights it, and let go goes back where it was
// and is taken, as the drag's one step. Drags start with ContainerTests' drag tool.

private let top = PartID()

@MainActor private final class Taken {
    var ids: [[ShapeID]] = []
    var asked: [[ShapeID]] = []
}

/// The top half of any box 100 wide takes what's dragged over it: it grows by a point for each shape taken.
private struct TakesOnTop: CanvasPlugin {
    let taken: Taken
    var kit: (any Kit.Type)?
    var refusing: String?
    var id: PluginID { "takes-on-top" }
    func register(into r: inout PluginRegistrar) {
        if let kit { r.join(kit) }
        let taken = taken, refusing = refusing
        r.dropTarget { editor, ids, pointer in
            taken.asked.append(ids)
            let under = editor.document.shapes.last {
                guard let box = $0.box, box.width >= 100, !ids.contains($0.id) else { return false }
                return box.contains(pointer.world) && pointer.world.y < box.midY
            }
            guard let under, let box = under.box else { return nil }
            if let refusing { return .refusing(under.id, saying: refusing) }
            return DropTarget(under.id, part: top, step: "Fill") { transaction in
                taken.ids.append(ids)
                transaction.moveBox(under.id, to: CGPoint(x: box.minX, y: box.minY - CGFloat(ids.count)))
            }
        }
    }
}

@MainActor private struct Table {
    let h: EditorHarness
    let taken = Taken()
    let target: ShapeID, small: ShapeID

    init(kit: (any Kit.Type)? = nil, refusing: String? = nil, _ more: [any CanvasPlugin] = []) throws {
        h = try EditorHarness(plugins: [FixturesPlugin(), TakesOnTop(taken: taken, kit: kit, refusing: refusing), dragPlugin()] + more)
        h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
        target = h.add(Box(CGRect(x: 200, y: 200, width: 100, height: 100)))
        small = h.add(Box(CGRect(x: 0, y: 0, width: 20, height: 20)))
        h.editor.undoHistory.clear()
    }

    var origin: CGPoint? { h.editor.document[small]?.box?.origin }
    func pick(up: CGPoint = CGPoint(x: 10, y: 10)) { h.press(at: up) }
}

@MainActor let dropTargetTests = Suite("Drop targets", [
    test("dragged over the part, it lights with its shape, and goes dark as the pointer leaves") {
        let t = try Table()
        t.pick()
        t.h.drag(to: CGPoint(x: 250, y: 220))
        expectEqual(t.h.editor.hintedShapeID, t.target)
        expectEqual(t.h.editor.hintedPart, top)
        expectEqual(t.taken.asked.last, [t.small])
        t.h.drag(to: CGPoint(x: 250, y: 280))
        expectEqual(t.h.editor.hintedShapeID, nil)
        expectEqual(t.h.editor.hintedPart, nil)
        t.h.release()
        expectEqual(t.origin, CGPoint(x: 240, y: 270), "let go off it, it's moved")
        expectEqual(t.taken.ids, [])
    },
    test("what's dragged into a shape painted over it is drawn over that one: whole over a container, half there where a part is lit") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), TakesOnTop(taken: Taken()), dragPlugin()]), size = CGSize(width: 800, height: 600)
        h.editor.viewportDidResize(to: size)
        // Boxes are gray, corrals pale.
        let gray = h.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40))), pale = h.add(Corral(CGRect(x: 0, y: 100, width: 40, height: 40)))
        let box = h.add(Box(CGRect(x: 200, y: 200, width: 100, height: 100))), corral = h.add(Corral(CGRect(x: 400, y: 200, width: 100, height: 100)))
        @MainActor func shade(_ x: CGFloat, _ y: CGFloat) -> Int { pixel(renderBitmap(h.editor, size: size), at: CGPoint(x: x, y: y))[0] }
        let grayShade = shade(20, 20), paleShade = shade(20, 120)
        expect(grayShade + 40 < paleShade)

        h.press(at: CGPoint(x: 10, y: 10))
        h.drag(to: CGPoint(x: 440, y: 260))
        expectEqual(h.editor.hintedShapeID, corral)
        expectEqual(shade(450, 270), grayShade, "over the container, whole")
        h.editor.cancel()

        h.press(at: CGPoint(x: 10, y: 110))
        h.drag(to: CGPoint(x: 240, y: 230))
        expectEqual(h.editor.hintedShapeID, box)
        expect((grayShade + 15...paleShade - 15).contains(shade(260, 240)), "over what would take it, half there")
        expectEqual(shade(290, 290), grayShade)
        h.editor.cancel()
        expectEqual(h.editor.document[pale]?.box?.origin, CGPoint(x: 0, y: 100))
        expectEqual(h.editor.document[gray]?.box?.origin, .zero)
        expectEqual(shade(260, 240), grayShade, "nothing's left over it")
    },
    test("let go there, what was dragged goes back and is taken, as one step under its name") {
        let t = try Table()
        t.pick()
        t.h.drag(to: CGPoint(x: 250, y: 220))
        t.h.release()
        expectEqual(t.origin, .zero)
        expectEqual(t.taken.ids, [[t.small]])
        expectEqual(t.h.editor.document[t.target]?.box?.origin, CGPoint(x: 200, y: 199))
        expectEqual(t.h.editor.hintedShapeID, nil)
        expect(t.h.editor.isGliding(t.small))
        expectEqual(t.h.editor.undoHistory.undoName, "Fill")
        t.h.editor.undo()
        expectEqual(t.h.editor.document[t.target]?.box?.origin, CGPoint(x: 200, y: 200))
        expectEqual(t.origin, .zero)
        expect(!t.h.editor.canUndo)
    },
    test("Escape puts it back, taking nothing and leaving no step") {
        let t = try Table()
        t.pick()
        t.h.drag(to: CGPoint(x: 250, y: 220))
        t.h.escape()
        t.h.release()
        expectEqual(t.origin, .zero)
        expectEqual(t.taken.ids, [])
        expectEqual(t.h.editor.hintedShapeID, nil)
        expect(!t.h.editor.canUndo)
    },
    test("a read-only shape isn't lit and takes nothing: what's let go goes back, and it shakes") {
        let log = RefusalLog()
        let t = try Table([FreezingPlugin(log: log)])
        t.h.editor.freeze([t.target])
        t.h.editor.undoHistory.clear()
        t.pick()
        t.h.drag(to: CGPoint(x: 250, y: 220))
        expectEqual(t.h.editor.hintedShapeID, nil)
        t.h.release()
        expectEqual(t.origin, .zero)
        expectEqual(t.taken.ids, [])
        expectEqual(log.refusals, [[t.target]])
        expect(!t.h.editor.canUndo)
    },
    test("a shape that won't have it isn't lit: let go there it goes back and shakes, and why is heard") {
        let log = RefusalLog()
        let t = try Table(refusing: "Not those", [FreezingPlugin(log: log)])
        t.pick()
        t.h.drag(to: CGPoint(x: 250, y: 220))
        expectEqual(t.h.editor.hintedShapeID, nil)
        t.h.release()
        expectEqual(t.origin, .zero)
        expectEqual(log.refusals, [[t.small]])
        expectEqual(t.h.editor.announcements.last, "Not those")
        expect(!t.h.editor.canUndo)
    },
    test("what was lit is gone by the release: nothing takes it, and it's moved") {
        let t = try Table()
        t.pick()
        t.h.drag(to: CGPoint(x: 250, y: 220))
        t.h.editor.transact("Delete") { $0.delete([t.target]) }
        t.h.release()
        expectEqual(t.taken.ids, [])
        expectEqual(t.origin, CGPoint(x: 240, y: 210))
        expectEqual(t.h.editor.hintedShapeID, nil)
    },
    test("only what is still on the board is offered, and with none of it left nothing is asked") {
        let t = try Table()
        let other = t.h.add(Box(CGRect(x: 0, y: 40, width: 20, height: 20)))
        t.h.editor.session = TranslatingSession(ids: [t.small, other], from: CGPoint(x: 10, y: 10), in: t.h.editor)
        t.h.drag(to: CGPoint(x: 250, y: 220))
        expectEqual(t.taken.asked.last, [t.small, other])
        t.h.editor.transact("Delete") { $0.delete([other]) }
        t.h.drag(to: CGPoint(x: 251, y: 220))
        expectEqual(t.taken.asked.last, [t.small])
        t.h.editor.transact("Delete") { $0.delete([t.small]) }
        let asked = t.taken.asked.count
        t.h.release()
        expectEqual(t.taken.asked.count, asked)
        expectEqual(t.taken.ids, [])
    },
    test("a session that takes no drops only moves, and a kit's way is gone while the kit is off") {
        let t = try Table()
        t.h.editor.session = TranslatingSession(ids: [t.small], from: CGPoint(x: 10, y: 10), takesDrops: false, in: t.h.editor)
        t.h.drag(to: CGPoint(x: 250, y: 220))
        expectEqual(t.h.editor.hintedShapeID, nil)
        t.h.release()
        expectEqual(t.origin, CGPoint(x: 240, y: 210))
        let off = try Table(kit: Workshop.self)
        off.pick()
        off.h.drag(to: CGPoint(x: 250, y: 220))
        expectEqual(off.h.editor.hintedShapeID, nil)
        expectEqual(off.taken.asked, [])
    },
])
