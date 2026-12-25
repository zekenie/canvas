@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Keyboard
import Selection
import TestKit

// What is drawn for several shapes (`MergedShapes`: a line for twelve arrows, seen from afar), to the select tool: one thing, under every
// shape, that is hovered and clicked for all of them. A shape left out is pressed, and taken by a marquee, only as that.

/// A line across the view at y 300 for three boxes along it (`ids`, left to right, at x 100, 300 and 500), a box left out that nothing
/// stands for (`lone`), and two that are themselves: `card`, over the line's right end, and `below`.
@MainActor private struct MergedRow {
    let merges = Merges(), groups = GroupsFixture(), h: EditorHarness
    let ids: [ShapeID], lone: ShapeID, card: ShapeID, below: ShapeID
    /// On the line, between two of its boxes; in the first box; and on the card.
    let onLine = CGPoint(x: 220, y: 302), inFirst = CGPoint(x: 120, y: 300), onCard = CGPoint(x: 720, y: 300)

    init() throws {
        h = try groupsHarness(groups, [MergesPlugin(merges)])
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        let h = h
        ids = [100, 300, 500].map { h.add(Box(CGRect(x: $0, y: 280, width: 40, height: 40))) }
        lone = h.add(Box(CGRect(x: 200, y: 80, width: 40, height: 40)))
        card = h.add(Box(CGRect(x: 700, y: 260, width: 80, height: 80)))
        below = h.add(Box(CGRect(x: 100, y: 500, width: 80, height: 80)))
        merges.merge([Merges.Line(ids, from: CGPoint(x: 60, y: 300), to: CGPoint(x: 760, y: 300))])
        merges.leftOut.insert(lone)
    }

    func box(_ id: ShapeID) -> CGRect? { h.editor.document[id]?.box }
    /// Lets the keys held go, and waits out the moment they count as held after (`Style.modifierReleaseDelay`).
    func letGo() {
        h.hold([])
        h.wait(200)
    }
    /// Where the board's shapes are, to see that nothing moved.
    var boxes: [CGRect?] { (ids + [lone, card, below]).map(box) }
}

@MainActor let mergedSelectionTests = Suite("What is drawn for several shapes, hovered and clicked", [
    test("the pointer on a line hovers every shape it is drawn for, outlined as the line is; a shape left out alone is hovered nowhere") {
        let row = try MergedRow(), h = row.h
        h.move(to: row.onLine)
        expectEqual(h.editor.hovered, row.ids[0], "the first of them")
        expectEqual(h.editor.hoveredShapes, row.ids)
        expectEqual(h.editor.outlines.faintMerged.map(\.shapes), [row.ids])
        expectEqual(h.editor.outlines.faintShapes, [], "none of them alone")
        h.move(to: row.onCard)
        expectEqual(h.editor.hoveredShapes, [row.card], "over the line, the card")
        expectEqual(h.editor.outlines.faintMerged, [])
        expectEqual(h.editor.outlines.faintShapes, [row.card])
        h.move(to: CGPoint(x: 220, y: 100))
        expectEqual(h.editor.hoveredShapes, [], "where the one nothing stands for is")
        h.move(to: row.onLine)
        h.editor.transact { $0.delete([row.ids[1]]) }
        expectEqual(h.editor.hoveredShapes, [row.ids[0], row.ids[2]], "one deleted meanwhile")
    },
    test("a click on a line selects them all as it is let go, none as it is pressed; clicked again they stay, and ⇧ adds them and takes them") {
        let row = try MergedRow(), h = row.h
        h.press(at: row.onLine)
        expectEqual(h.editor.selectedShapeIDs, [])
        h.release()
        expectEqual(h.editor.selectedShapeIDs, row.ids)
        expectEqual(h.editor.outlines.faintMerged, [], "their own outlines say so")
        h.click(at: row.onLine)
        expectEqual(h.editor.selectedShapeIDs, row.ids)
        h.click(at: row.onCard)
        expectEqual(h.editor.selectedShapeIDs, [row.card])
        h.hold(.shift)
        h.click(at: row.onLine)
        expectEqual(h.editor.selectedShapeIDs, [row.card] + row.ids)
        h.click(at: row.onLine)
        expectEqual(h.editor.selectedShapeIDs, [row.card])
        row.letGo()
        h.click(at: row.onLine, clickCount: 2)
        expectEqual(h.editor.selectedShapeIDs, row.ids, "a double-click is a click")
        expectEqual(h.editor.editingShapeID, nil)
    },
    test("selected, its shapes are drawn as themselves, and the line is still what the pointer is on along it") {
        let row = try MergedRow(), h = row.h
        h.click(at: row.onLine)
        h.move(to: row.inFirst)
        expectEqual(h.editor.shape(at: row.inFirst), row.ids[0], "the shape there")
        expectEqual(h.editor.hoveredShapes, row.ids)
        h.click(at: row.inFirst)
        expectEqual(h.editor.selectedShapeIDs, row.ids)
    },
    test("a drag from a line brushes, moving nothing; in the box round a selection that holds something else, it moves that") {
        let row = try MergedRow(), h = row.h, before = row.boxes
        h.press(at: row.onLine)
        h.drag(to: CGPoint(x: 300, y: 420))
        expectEqual(h.editor.brush, CGRect(enclosing: [row.onLine, CGPoint(x: 300, y: 420)]))
        h.release()
        expectEqual(row.boxes, before)
        h.click(at: row.onLine)
        h.press(at: row.onLine)
        h.drag(to: CGPoint(x: 300, y: 420))
        expect(h.editor.brush != nil, "nor with its own shapes selected")
        h.release()
        expectEqual(row.boxes, before)
        h.editor.selectedShapeIDs = [row.card, row.below]
        h.press(at: CGPoint(x: 400, y: 300))
        h.drag(to: CGPoint(x: 400, y: 340))
        h.release()
        expectEqual(row.box(row.card), CGRect(x: 700, y: 300, width: 80, height: 80))
        expectEqual(row.box(row.below), CGRect(x: 100, y: 540, width: 80, height: 80))
        expectEqual(row.box(row.ids[0]), before[0])
    },
    test("a marquee takes every shape of a line it crosses, with ⌘ only of one it holds whole, and never a shape left out on its own") {
        let row = try MergedRow(), h = row.h
        h.press(at: CGPoint(x: 210, y: 60))
        h.drag(to: CGPoint(x: 260, y: 200))
        expectEqual(h.editor.selectedShapeIDs, [], "over the one nothing stands for")
        h.drag(to: CGPoint(x: 260, y: 320))
        expectEqual(h.editor.selectedShapeIDs, row.ids)
        h.hold(.command)
        expectEqual(h.editor.selectedShapeIDs, [])
        row.letGo()
        expectEqual(h.editor.selectedShapeIDs, row.ids)
        h.drag(to: CGPoint(x: 330, y: 290))
        expectEqual(h.editor.selectedShapeIDs, [row.ids[1]], "off the line, the one of them it still covers, drawn as itself since it was taken")
        h.drag(to: CGPoint(x: 260, y: 200))
        expectEqual(h.editor.selectedShapeIDs, [])
        h.drag(to: CGPoint(x: 330, y: 290))
        expectEqual(h.editor.selectedShapeIDs, [], "let go of, it is left out again")
        h.release()
        h.hold(.command)
        h.press(at: CGPoint(x: 20, y: 200))
        h.drag(to: CGPoint(x: 790, y: 400))
        expectEqual(Set(h.editor.selectedShapeIDs), Set(row.ids + [row.card]))
        h.release()
    },
    test("what a marquee has taken stays taken while it covers it, left out since or not") {
        let row = try MergedRow(), h = row.h
        h.press(at: CGPoint(x: 60, y: 460))
        h.drag(to: CGPoint(x: 220, y: 620))
        expectEqual(h.editor.selectedShapeIDs, [row.below])
        // As one that leads out of the view is once the view has moved on.
        row.merges.leftOut.insert(row.below)
        h.drag(to: CGPoint(x: 230, y: 630))
        expectEqual(h.editor.selectedShapeIDs, [row.below])
        h.drag(to: CGPoint(x: 90, y: 480))
        expectEqual(h.editor.selectedShapeIDs, [])
        h.drag(to: CGPoint(x: 230, y: 630))
        expectEqual(h.editor.selectedShapeIDs, [], "nor taken afresh")
        h.release()
    },
    test("a shape of a line in a group brings the group, as a click on it would") {
        let row = try MergedRow(), h = row.h
        row.groups.paths = [row.ids[1]: ["g"], row.below: ["g"]]
        h.click(at: row.onLine)
        expectEqual(Set(h.editor.selectedShapeIDs), Set(row.ids + [row.below]))
        expectEqual(Set(h.editor.selectionUnit(at: row.onLine)), Set(row.ids + [row.below]))
        expectEqual(h.editor.selectionUnit(at: row.onCard), [row.card])
        expectEqual(h.editor.selectionUnit(at: CGPoint(x: 900, y: 700)), [])
    },
    test("a smart zoom on a line brings all its shapes into view") {
        let row = try MergedRow(), h = row.h
        h.move(to: row.onLine)
        expect(h.editor.perform(.smartMagnify))
        h.wait(400)
        let shown = h.editor.camera.toWorld(CGRect(x: 0, y: 0, width: 1000, height: 800))
        expect(shown.contains(CGRect(x: 100, y: 280, width: 440, height: 40)), "\(shown)")
    },
])
