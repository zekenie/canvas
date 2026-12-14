@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Keyboard
import Observation
import Selection
import TestKit

// The row of the shape hovered (`editor.hoveredRow`): the one under the pointer, where it stands alone (a docket's, as an API's
// endpoint), and none anywhere else on the shape, whose hover is then the whole of it.

private let rows = ["Morning:", "a", "b", "c"].map { RosterRow(name: $0) }
private let frame = CGRect(x: 100, y: 100, width: 200, height: 110)

/// The middle of row `index` of a docket at `frame`, and of the line of its own.
private func middle(_ index: Int?, in frame: CGRect = frame) -> CGPoint {
    let rect = index.map { Docket.row($0, in: frame) } ?? Docket.line(in: frame)
    return CGPoint(x: rect.midX, y: rect.midY)
}

@MainActor private func harness(more: [any CanvasPlugin] = []) throws -> EditorHarness {
    try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), DocketsPlugin(), RostersPlugin()] + more)
}

/// A face that names another shape.
private struct Naming: Hashable, Sendable {}

@MainActor let hoveredRowTests = Suite("The row hovered", [
    test("the row under the pointer, beside its shape; from row to row it alone changes, and off the rows it is the whole shape") {
        let h = try harness()
        let docket = h.add(Docket(frame, rows: rows))
        h.move(to: CGPoint(x: 50, y: 50))
        expectEqual(h.editor.hoveredRow, nil)
        h.move(to: middle(1))
        expectEqual(h.editor.hovered, docket)
        expectEqual(h.editor.hoveredRow, PartAddress(docket, part: rows[1].id))
        var shape = 0, row = 0
        withObservationTracking { _ = h.editor.hovered } onChange: { MainActor.assumeIsolated { shape += 1 } }
        withObservationTracking { _ = h.editor.hoveredRow } onChange: { MainActor.assumeIsolated { row += 1 } }
        h.move(to: CGPoint(x: 290, y: middle(1).y + 8))
        expectEqual(row, 0, "along the same row nothing is said")
        h.move(to: middle(2))
        expectEqual(h.editor.hoveredRow, PartAddress(docket, part: rows[2].id))
        expectEqual([shape, row], [0, 1], "the shape hovered is as it was")
        h.move(to: middle(nil))
        expectEqual(h.editor.hoveredRow, nil, "the docket's own line is the docket")
        expectEqual(h.editor.hovered, docket)
        h.move(to: middle(0))
        expectEqual(h.editor.hoveredRow, nil, "and so is a row that heads others")
        expectEqual(h.editor.hovered, docket)
    },
    test("none on a row read with its shape, on the line that stands for rows folded away, or on a skeleton") {
        let h = try harness()
        let roster = h.add(Roster(CGRect(x: 400, y: 100, width: 200, height: 90), rows: rows))
        h.move(to: CGPoint(x: 500, y: 140))
        expectEqual(h.editor.hovered, roster)
        expectEqual(h.editor.hoveredRow, nil, "a roster's rows are read with it")
        let docket = h.add(Docket(frame, rows: rows, folded: 2))               // the third line under its own stands for b and c
        h.move(to: middle(1))
        expectEqual(h.editor.hoveredRow, PartAddress(docket, part: rows[1].id))
        h.move(to: middle(2))
        expectEqual(h.editor.hovered, docket)
        expectEqual(h.editor.hoveredRow, nil)
        h.move(to: middle(1))
        h.editor.skeletonZoom = 2                                              // skeletons at 100%
        expectEqual(h.editor.hovered, docket)
        expectEqual(h.editor.hoveredRow, nil, "no row can be aimed at")
        h.editor.skeletonZoom = 0.35
        expectEqual(h.editor.hoveredRow, PartAddress(docket, part: rows[1].id))
    },
    test("none on what's drawn for the shape, or where a face names another shape") {
        let other = ShapeID()
        // A strip drawn over the left end of every docket, and a face across a docket 300 wide.
        let drawn = Contributor(id: "drawn") { r in
            r.decorationHits { editor, point, include in
                editor.document.shapes.first { record in
                    guard record.kind == Docket.kind, include(record), let box = record.box else { return false }
                    return CGRect(x: box.minX, y: box.minY, width: 15, height: box.height).contains(point)
                }?.id
            }
            r.shapeFaces(at: { _, shape, _ -> Naming? in shape.box?.width == 300 ? Naming() : nil }, click: { _, _ in }, hovering: { _, _ in other })
        }
        let h = try harness(more: [drawn])
        let docket = h.add(Docket(frame, rows: rows))
        h.move(to: CGPoint(x: 108, y: middle(1).y))
        expectEqual(h.editor.hovered, docket)
        expectEqual(h.editor.hoveredRow, nil, "on the strip")
        h.move(to: CGPoint(x: 130, y: middle(1).y))
        expectEqual(h.editor.hoveredRow, PartAddress(docket, part: rows[1].id))
        h.add(Box(CGRect(x: 500, y: 500, width: 40, height: 40)), id: other)
        let wide = CGRect(x: 100, y: 300, width: 300, height: 110)
        h.add(Docket(wide, rows: rows))
        h.move(to: middle(1, in: wide))
        expectEqual(h.editor.hovered, other, "the pointer is about another shape")
        expectEqual(h.editor.hoveredRow, nil)
    },
    test("it goes with the hover: the pointer gone, a press, another tool, another board, and a hover some other plugin sets") {
        let h = try harness()
        let docket = h.add(Docket(frame, rows: rows)), row = PartAddress(docket, part: rows[3].id)
        @MainActor func expectGone(_ what: String, _ change: @MainActor () -> Void) {
            h.move(to: middle(3))
            expectEqual(h.editor.hoveredRow, row)
            change()
            expectEqual(h.editor.hoveredRow, nil, what)
        }
        expectGone("the pointer left the canvas") { h.editor.pointerExited() }
        expectGone("a press is the shape's") { h.press() }
        h.release()
        expectGone("the table of contents' hover of the same shape is of all of it") { h.editor.hovered = docket }
        expectEqual(h.editor.hovered, docket)
        expectGone("another tool") { h.editor.setTool(.hand) }
    },
    test("looked for again under a still pointer after a commit, and once its shape is laid out again") {
        let h = try harness()
        let docket = h.add(Docket(frame, rows: rows))
        h.move(to: middle(2))
        expectEqual(h.editor.hoveredRow?.part, rows[2].id)
        h.editor.transact("Reorder") { $0.update(docket, as: Docket.self) { $0.props.rows = [rows[0], rows[2], rows[3], rows[1]] } }
        expectEqual(h.editor.hoveredRow?.part, rows[3].id, "another row is there now")
        h.editor.transact("Fold") { $0.update(docket, as: Docket.self) { $0.props.folded = 2 } }
        expectEqual(h.editor.hoveredRow, nil)
        h.editor.undo()
        expectEqual(h.editor.hoveredRow?.part, rows[3].id)
        h.editor.transact("Delete") { $0.delete([docket]) }
        expectEqual(h.editor.hoveredRow, nil)
        h.editor.undo()
        h.move(to: middle(1))
        // Laid out again with no commit, as a fold is (its rows are its record's here, so the row is the same one found again).
        h.editor.shapesDidChangeLayout([docket])
        expectEqual(h.editor.hoveredRow?.part, rows[2].id)
    },
])
