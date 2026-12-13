import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Geometry
import TestKit
import Types

// Where the field stands and how large it is: on the words it changes, within the window, and by its list. What is measured is the field as
// the host lays it out, in view points.

private extension WritingRig {
    /// The field on the screen: its box, and the list by it.
    func standing() throws -> CGRect {
        canvas.layoutSubtreeIfNeeded()
        let view = try require(card?.view)
        return view.convert(view.bounds, to: canvas)
    }

    /// The words of the field with the keyboard, on the screen: where its first letter starts, and the line they are on.
    func words() throws -> CGRect {
        canvas.layoutSubtreeIfNeeded()
        let field = try require(field), layout = try require(field.layoutManager), container = try require(field.textContainer)
        layout.ensureLayout(for: container)
        let used = layout.boundingRect(forGlyphRange: NSRange(location: 0, length: 1), in: container)
        return field.convert(used.offsetBy(dx: field.textContainerOrigin.x, dy: field.textContainerOrigin.y), to: canvas)
    }

    /// The list is over the field, not under it.
    func listIsAbove() throws -> Bool {
        let box = try words()
        return try standing().midY < box.midY
    }
}

@MainActor let writingStandingTests = Suite("Where the field stands", [
    test("the words typed stand on the words they are over, at every zoom") {
        for zoom: CGFloat in [0.8, 1, 1.5, 3] {
            let rig = try WritingRig()
            defer { rig.close() }
            let trip = rig.trip()
            rig.editor.camera = Camera(origin: CGPoint(x: 400, y: 280), zoom: zoom)
            let place = rig.editor.camera.toView(try rig.place(FormulaCell(trip.each, "cost")).rect)
            rig.editor.camera = Camera(origin: CGPoint(x: 760, y: 280), zoom: zoom)
            let now = rig.editor.camera.toView(try rig.place(FormulaCell(trip.each, "cost")).rect)
            expectClose(place.minX - now.minX, 360 * zoom)
            expect(rig.open(FormulaCell(trip.each, "cost")))
            let words = try rig.words()
            expectClose(words.minX, now.minX + FormulaMarkLook.padding * zoom, within: 1)
            expectClose(words.midY, now.midY, within: 1.5)
        }
    },
    test("at an edge of the window the whole field stays within it, by 8 points") {
        for corner in [CGPoint(x: -1, y: -1), CGPoint(x: 1, y: -1), CGPoint(x: -1, y: 1), CGPoint(x: 1, y: 1)] {
            let rig = try WritingRig()
            defer { rig.close() }
            let trip = rig.trip(), room = rig.editor.unobscuredViewport
            let place = try rig.place(FormulaCell(trip.total, "cost")).rect
            // Its value is half out of the window at that corner.
            let at = CGPoint(x: corner.x < 0 ? place.midX : place.midX - room.width, y: corner.y < 0 ? place.midY : place.midY - room.height)
            rig.editor.camera = Camera(origin: at, zoom: 1)
            expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
            rig.type(" + sum(incoming.cost)")
            let standing = try rig.standing()
            expect(room.insetBy(dx: 7.9, dy: 7.9).contains(standing), "\(corner): \(standing) in \(room)")
        }
    },
    test("what the window puts over the canvas leaves the field clear of it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip(), place = try rig.place(FormulaCell(trip.total, "cost")).rect
        rig.editor.coveredEdges = CoveredEdges(left: 240, right: 320)
        // The value is at the edge of the panel at the right.
        rig.editor.camera = Camera(origin: CGPoint(x: place.minX - 870, y: place.minY - 300), zoom: 1)
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        let room = rig.editor.unobscuredViewport
        expect(try room.width <= 640 && room.contains(rig.standing()), "\(room)")
    },
    test("a list that has no room under the field goes over it, and the field stays on its words") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints(), room = rig.editor.unobscuredViewport
        let cell = FormulaCell(board.sprint, "", .new), place = try rig.place(cell).rect
        for (y, above) in [(place.midY - 100, false), (place.midY - room.height + 40, true)] {
            rig.editor.camera = Camera(origin: CGPoint(x: 0, y: y), zoom: 1)
            expect(rig.open(cell))
            rig.type("left")
            rig.press(.return)
            expectEqual(rig.rows.count, 6)
            expectEqual(try rig.listIsAbove(), above)
            let at = rig.editor.camera.toView(try rig.place(cell).rect)
            expectClose(try rig.texts.isEmpty ? 0 : rig.standing().minX, at.minX, within: 8)
            expect(room.insetBy(dx: 7.9, dy: 7.9).contains(try rig.standing()))
            rig.press(.escape)
            rig.editor.undo()
            rig.settle()
        }
    },
    test("a value is at least 92 points wide and a formula 176, and what is typed takes it as far as 300, then to another line") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip(), cell = FormulaCell(trip.total, "cost")
        expect(rig.open(cell))
        expectClose(try rig.standing().width, 92, within: 1)
        let line = try rig.standing().height
        rig.type("=")
        rig.press(.escape)
        expect(rig.isOpen && rig.rows.isEmpty, "Escape shuts the list and keeps the field")
        expectClose(try rig.standing().width, 176, within: 1)
        rig.type(String(repeating: "sum(incoming.cost) + ", count: 8) + "1")
        expectClose(try rig.standing().width, 300, within: 1)
        expect(try rig.standing().height > line * 2)
    },
    test("however far in, the field is as large as the words it is over, and stays in the window") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip(), place = try rig.place(FormulaCell(trip.total, "cost")).rect
        rig.editor.camera = Camera(origin: CGPoint(x: place.minX - 10, y: place.minY - 10), zoom: 8)
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        expectClose(try require(rig.field?.font).pointSize, 14 * 8)
        rig.type(" + sum(incoming.cost)")
        expect(rig.editor.unobscuredViewport.contains(try rig.standing()))
    },
])
