import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import References
import Selection
import TestKit

// An arrow at a reference's pill, shipped: level whatever its other end (`ShapeGeometry.isMetLevel`), so of a column of pills beside a
// shape each is met at its near side and no arrow runs down behind the others. A pill expanded into its card is met as the card is.

@MainActor private func arrow(_ stage: GalleryStage, at pill: ShapeID) throws -> ShapeRecord<Arrow> {
    let arrows = stage.editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }
    return try require(arrows.first { $0.props.start.binding?.shapeID == pill || $0.props.end.binding?.shapeID == pill }, "no arrow at the pill")
}

/// Moves the pill for `title` to `origin`, and lets its placing settle.
@MainActor private func move(_ stage: GalleryStage, pill: ShapeID, to origin: CGPoint) throws -> CGRect {
    stage.editor.transact("Move") { $0.update(pill, as: Reference.self) { $0.props.frame.origin = origin } }
    stage.settlePills()
    return try require(stage.editor.shapeContext.frame(of: pill))
}

/// A note on "Here", and a pill there for one on "Far", 300 to its right and 500 over it, joined as `edge` says.
@MainActor private func board(_ stage: GalleryStage, edge: String) throws -> (note: CGRect, pill: ShapeID, box: CGRect) {
    try stage.run("""
    subboard "Far" size: 200x100
    subboard "Here" right of "Far" size: 200x100
    """)
    try stage.run(#"sticky-note "Ledger" in "Far" text: "What was paid.""#)
    try stage.show(try stage.board(of: "Here"))
    try stage.run(#"sticky-note "Refunds" text: "What went back.""#)
    if !edge.isEmpty { try stage.run(edge) }
    let editor = stage.editor, note = try require(editor.shapeContext.frame(of: try stage.shape("Refunds")))
    if edge.isEmpty {
        var made = Reference(frame: CGRect(origin: .zero, size: Reference.defaultSize))
        ReferenceEdits.pick(&made, ReferenceTarget(id: try stage.shape("Ledger"), label: "Ledger"))
        editor.add(made)
    }
    let pill = try stage.pill(for: "Ledger")
    return (note, pill, try move(stage, pill: pill, to: CGPoint(x: note.maxX + 300, y: note.minY - 500)))
}

@MainActor let pillArrowTests = Suite("Arrows at a reference's pill, shipped", [
    test("an arrow between a note and a pill is level, at the pill's near side, whichever way it goes; at the pill's card, expanded, it is straight") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1200, height: 900)) { stage in
            let (note, pill, box) = try board(stage, edge: #"edge "Refunds" -> "Ledger" via: reference"#), editor = stage.editor, id = try arrow(stage, at: pill).id
            for end in [ArrowEnd.end, .start] {
                let geometry = try require(editor.arrowGeometry(of: id))
                expect(geometry.isLevel, "\(end): \(geometry.path)")
                // A head's gap off the pill, along the curve.
                expectClose(geometry.inward(at: end), CGPoint(x: -1, y: 0), within: 0.05)
                expectClose((end == .end ? geometry.end : geometry.start).y, box.midY, within: 0.5)
                expectClose((end == .end ? geometry.start : geometry.end).x, note.midX, within: 0.5)
                editor.transact("Turn Around") { $0.update(id, as: Arrow.self) { (record: inout ShapeRecord<Arrow>) in
                    (record.props.start, record.props.end) = (record.props.end, record.props.start)
                } }
            }
            try stage.expand(["Ledger"])
            expect(!(try require(editor.arrowGeometry(of: id))).isLevel, "the card is met as a note is")
        }
    },
    test("an arrow a person draws onto a pill is at the pill, however slowly it comes and wherever on it, and stays there as the arrow is dragged by itself") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1400, height: 1000)) { stage in
            let (note, pill, box) = try board(stage, edge: ""), editor = stage.editor
            stage.look(at: CGPoint(x: note.minX - 60, y: box.minY - 60))
            var time: TimeInterval = 10
            @MainActor func drag(_ from: CGPoint, _ to: CGPoint) {
                @MainActor func event(_ point: CGPoint, clicks: Int = 1) -> PointerEvent {
                    time += 0.5
                    return PointerEvent(location: editor.camera.toView(point), timestamp: time, clickCount: clicks)
                }
                editor.pointerMoved(event(from, clicks: 0))
                editor.pointerDown(event(from))
                for step in 1...20 { editor.pointerDragged(event(CGPoint(x: from.x + (to.x - from.x) * CGFloat(step) / 20, y: from.y + (to.y - from.y) * CGFloat(step) / 20))) }
                for _ in 1...3 { editor.pointerDragged(event(to)) }
                editor.pointerUp(event(to))
                editor.menuDidPopUp()
                stage.settlePills()
            }
            editor.pointerMoved(PointerEvent(location: editor.camera.toView(CGPoint(x: note.midX, y: note.midY)), timestamp: 1, clickCount: 0))
            drag(CGPoint(x: note.maxX + 12, y: note.midY), CGPoint(x: box.maxX - 12, y: box.midY + 4))
            var made = try arrow(stage, at: pill)
            expectEqual(made.props.end.binding?.isPrecise, false, "at the pill, not at the spot")
            expect(try require(editor.arrowGeometry(of: made.id)).isLevel)
            // The next is drawn from the pill's dot the first one ends at, and leaves the first as it was: it lies over the dot.
            let first = made, near = CGPoint(x: box.minX - 12, y: box.midY)
            editor.pointerMoved(PointerEvent(location: editor.camera.toView(box.center), timestamp: time + 1, clickCount: 0))
            time += 2
            drag(near, CGPoint(x: note.midX, y: note.midY))
            expectEqual(editor.document.shapes.filter { $0.kind == Arrow.kind }.count, 2, "drawn from its dot")
            expectEqual(editor.document[first.id]?.typed(as: Arrow.self)?.props, first.props)
            editor.undo()
            // Moved by itself: the note's end is aimed where it was and slides along, the pill's stays.
            editor.undoHistory.seal()
            let kept = made.props.end, body = try require(editor.arrowGeometry(of: made.id)).bodyPoints(), on = body[body.count / 2]
            drag(on, CGPoint(x: on.x + 20, y: on.y + 40))
            made = try arrow(stage, at: pill)
            expectEqual(made.props.start.binding?.isPrecise ?? true, true, "it moved")
            expectEqual(made.props.end, kept, "still at the pill")
            expect(try require(editor.arrowGeometry(of: made.id)).isLevel)
        }
    },
    test("an arrow from a card close by to a pill is pressed nearly all along: the pill's dot over it takes the press on its disc alone") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1200, height: 900)) { stage in
            let (note, pill, _) = try board(stage, edge: #"edge "Refunds" -> "Ledger" via: reference"#), editor = stage.editor, id = try arrow(stage, at: pill).id
            var time: TimeInterval = 10
            for gap in [CGFloat(24), 60] {
                let height = try require(editor.shapeContext.frame(of: pill)).height
                let box = try move(stage, pill: pill, to: CGPoint(x: note.maxX + gap, y: note.midY - height / 2)), dot = box.minX - 12
                stage.look(at: CGPoint(x: note.minX - 60, y: note.minY - 60))
                /// Whether a click there, having come to it over the pill, selects the arrow.
                @MainActor func selects(_ x: CGFloat) -> Bool {
                    editor.selection = nil
                    let at = editor.camera.toView(CGPoint(x: x, y: note.midY))
                    for point in [editor.camera.toView(box.center), at] {
                        time += 1
                        editor.pointerMoved(PointerEvent(location: point, timestamp: time, clickCount: 0))
                    }
                    editor.pointerDown(PointerEvent(location: at, timestamp: time + 0.1, clickCount: 1))
                    editor.pointerUp(PointerEvent(location: at, timestamp: time + 0.2, clickCount: 1))
                    return editor.selection == id
                }
                for off in [CGFloat(-10), -8, -6] { expect(selects(dot + off), "\(off) from the dot, the pill \(gap) off") }
                expect(!selects(dot), "the dot itself")
            }
        }
    },
    test("with the keys an end at a pill stays there, the arrow as it was, and ⌥⌘ with an arrow takes it to the shape that way") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1200, height: 900)) { stage in
            let (note, pill, box) = try board(stage, edge: #"edge "Refunds" -> "Ledger" via: reference"#), editor = stage.editor, id = try arrow(stage, at: pill).id
            try stage.run(#"sticky-note "Audit" text: "Who looked.""#)
            let audit = try stage.shape("Audit"), size = try require(editor.shapeContext.frame(of: audit)).size
            editor.transact("Move") { $0.translate([audit], by: CGPoint(x: box.maxX + 200, y: box.midY - size.height / 2) - (editor.shapeContext.frame(of: audit)?.origin ?? .zero)) }
            expect(note.maxX < box.minX)
            let before = try arrow(stage, at: pill).props
            @MainActor func press(_ step: PartStep) throws -> Bool {
                try require(editor.shapeParts(of: id).first { $0.title == "End" }, "its end").adjust?(editor, step) ?? false
            }
            for direction in [CGPoint(x: 1, y: 0), CGPoint(x: -1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 0, y: -1)] {
                for isLarge in [false, true] { expect(try press(PartStep(direction: direction, isLarge: isLarge)), "taken, so it nudges nothing") }
                expectEqual(try arrow(stage, at: pill).props, before, "\(direction)")
            }
            expect(try require(editor.arrowGeometry(of: id)).isLevel)
            expect(try press(PartStep(direction: CGPoint(x: 1, y: 0), toNearest: true)))
            expectEqual(editor.document[id]?.typed(as: Arrow.self)?.props.end.binding?.shapeID, audit)
        }
    },
    test("a relationship's two halves are one line through its type, though what one of them runs to is on another board, by its pill") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1400, height: 1000)) { stage in
            try stage.run("""
            subboard "Far" size: 200x100
            subboard "Here" right of "Far" size: 200x100
            """)
            try stage.run(#"sticky-note "Layer" in "Far" schema: "{\"type\": \"object\"}" text: "A layer.""#)
            try stage.show(try stage.board(of: "Here"))
            try stage.run(#"""
            sticky-note "Feature" schema: "{\"type\": \"object\"}" text: "What it does."
            sticky-note "In layer" right of "Feature" relationship: true schema: "{\"type\": \"object\"}" text: "Where it lives."
            """#)
            // Once they are on the board shown, so the edge out of it goes by a pill there.
            try stage.run(#"""
            edge "Feature" -> "In layer"
            edge "In layer" -> "Layer" via: reference
            """#)
            let editor = stage.editor, hub = try stage.shape("In layer"), type = try require(editor.shapeContext.frame(of: hub))
            let pill = try stage.pill(for: "Layer")
            for origin in [CGPoint(x: type.maxX + 150, y: type.maxY + 300), CGPoint(x: type.maxX + 150, y: type.minY - 300)] {
                _ = try move(stage, pill: pill, to: origin)
                let arrows = editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }
                let into = try require(arrows.first { $0.props.end.binding?.shapeID == hub }), out = try require(arrows.first { $0.props.start.binding?.shapeID == hub })
                expectEqual(out.props.end.binding?.shapeID, pill)
                let arriving = try require(editor.arrowGeometry(of: into.id)), leaving = try require(editor.arrowGeometry(of: out.id))
                expect(!arriving.isLevel && !leaving.isLevel, "\(origin): \(leaving.path)")
                let corner = (arriving.directionFromHandle(at: .end) + leaving.directionFromHandle(at: .start)).length
                expect(corner < 1e-6, "\(origin): no corner at the type: \(corner)")
            }
        }
    },
])
