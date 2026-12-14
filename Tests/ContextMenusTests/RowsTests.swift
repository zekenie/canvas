@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import CoreGraphics
import Selection
import TestKit

// A secondary click on a row (an item) of a shape: a fixture gives every box four rows, 20 apart from its top, the last a
// "+N ›" line that is no row of its own, and logs what its Delete is handed.

@MainActor private final class RowLog {
    var deleted: [[String]] = []
}

@MainActor private func rows(_ log: RowLog) -> Contributor {
    Contributor(id: "rows") { registrar in
        registrar.forShapes(adopting: .box) { box in
            box.shapeItems(named: "rows", { _, shape in
                guard let f = shape.box else { return [] }
                return (0..<4).map { index in
                    let rect = CGRect(x: f.minX, y: f.minY + CGFloat(index) * 20, width: f.width, height: 20)
                    return ShapeItem(id: "r\(index)", title: "Row \(index)", rect: rect, isRow: index < 3)
                }
            }, at: { _, shape, point in
                guard let f = shape.box, point.x >= f.minX, point.x < f.maxX, point.y >= f.minY, point.y < f.minY + 80 else { return nil }
                return AnyHashable("r\(Int((point.y - f.minY) / 20))")
            }, actions: ShapeItemActions(
                delete: { _, _, ids in log.deleted.append(ids.map { "\($0)" }) },
                move: { _, _, _, _ in },
                open: { _, _, _, _ in },
                noun: { _, _, _ in ItemNoun("Row", plural: "Rows") }))
        }
    }
}

/// The point on row `index` of the box in slot `slot`, and the box's band below its rows.
private func onRow(_ index: Int, slot: Int = 0) -> CGPoint { CGPoint(x: middle(slot).x, y: CGFloat(index) * 20 + 10) }
private let below = CGPoint(x: middle(0).x, y: 90)

private func ids(_ names: String...) -> [AnyHashable] { names.map { AnyHashable($0) } }

@MainActor let rowMenuTests = Suite("Context menus on rows", [
    test("on a row of a shape not selected: the shape and that row alone are selected, the menu is the row's, named by the kind") {
        let log = RowLog()
        let h = try harness([rows(log)])
        let box = h.add(Box(slot(0)))
        let menu = try require(h.secondaryClick(at: onRow(2)))
        expectEqual(h.editor.selectedShapeIDs, [box])
        expectEqual(h.editor.selectedItems?.ids, ids("r2"))
        expect(menu.outline.contains("Delete Row"), "\(menu.outline)")
        try menu.choose("Delete Row")
        expectEqual(log.deleted, [["r2"]], "the row under the pointer")
    },
    test("on another row than the one selected, that row is selected alone and the menu is for it") {
        let log = RowLog()
        let h = try harness([rows(log)])
        let box = h.add(Box(slot(0)))
        h.editor.selectItems(ids("r0"), of: box)
        let menu = try require(h.secondaryClick(at: onRow(2)))
        expectEqual(h.editor.selectedItems?.ids, ids("r2"))
        try menu.choose("Delete Row")
        expectEqual(log.deleted, [["r2"]])
    },
    test("on one of the rows selected, the menu is all of theirs, counted") {
        let log = RowLog()
        let h = try harness([rows(log)])
        let box = h.add(Box(slot(0)))
        h.editor.selectItems(ids("r0", "r1", "r2"), of: box)
        let menu = try require(h.secondaryClick(at: onRow(1)))
        expectEqual(h.editor.selectedItems?.ids, ids("r0", "r1", "r2"), "still the three")
        expect(menu.outline.contains("Delete 3 Rows"), "\(menu.outline)")
        try menu.choose("Delete 3 Rows")
        expectEqual(log.deleted, [["r0", "r1", "r2"]])
    },
    test("on the shape where no row is (its band below the rows, the \"+N ›\" line), the menu is the shape's, its rows let go, its items as they were") {
        let log = RowLog()
        let h = try harness([rows(log)])
        let box = h.add(Box(slot(0)))
        for point in [below, onRow(3)] {
            h.editor.selectItems(ids("r0"), of: box)
            let menu = try require(h.secondaryClick(at: point))
            expect(h.editor.selectedItems == nil, "its rows let go at \(point)")
            expectEqual(h.editor.selectedShapeIDs, [box])
            expect(menu.outline.contains("Delete"), "\(menu.outline)")
            expect(!menu.outline.contains { $0.hasPrefix("Delete ") }, "\(menu.outline)")
        }
        try require(h.secondaryClick(at: below)).choose("Delete")
        expectEqual(log.deleted, [], "the shape, not a row")
        expect(h.editor.document[box] == nil)
    },
    test("several shapes selected: a right-click on a row of one is the selection's, as it was") {
        let log = RowLog()
        let h = try harness([rows(log)])
        let a = h.add(Box(slot(0))), b = h.add(Box(slot(1)))
        h.editor.selectedShapeIDs = [a, b]
        let menu = try require(h.secondaryClick(at: onRow(1)))
        expectEqual(h.editor.selectedShapeIDs, [a, b])
        expect(h.editor.selectedItems == nil)
        expect(menu.outline.contains("Delete"), "\(menu.outline)")
        try menu.choose("Delete")
        expect(h.editor.document[a] == nil && h.editor.document[b] == nil)
    },
    test("the selection's menu, which a menu bar and a key open, names the rows selected as the right-click does; a shape's own items keep their words") {
        let log = RowLog()
        let h = try harness([rows(log)])
        let box = h.add(Box(slot(0)))
        h.editor.selectItems(ids("r0", "r1"), of: box)
        let menu = try require(h.editor.menuForSelection(omitting: []))
        expect(menu.outline.contains("Delete 2 Rows"), "\(menu.outline)")
        h.editor.selectItems([], of: box)
        let whole = try require(h.editor.menuForSelection(omitting: []))
        expect(whole.outline.contains("Delete"), "\(whole.outline)")
    },
])
