import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import CoreGraphics
import Geometry
import References
import Selection
import StickyNotes
import TestKit

// The heads of arrows that come down onto a shape from above, shipped: seen, whatever stands over the shape's top edge, zoomed in and out.
// What each is on the board of `headsBoard` (`GalleryArrowHeads`), whose pictures are the gallery's `Head-*`.

@MainActor private func arrow(_ stage: GalleryStage, from start: ShapeID, to end: ShapeID) throws -> ShapeRecord<Arrow> {
    let arrows = stage.editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }
    return try require(arrows.first { $0.props.start.binding?.shapeID == start && $0.props.end.binding?.shapeID == end }, "no arrow")
}

/// How much of an arrow's head can be seen: by how much the picture at the middle of the wing that shows less differs from the one with no head.
@MainActor private func seen(_ id: ShapeID, on stage: GalleryStage) throws -> (difference: Int, spread: CGFloat) {
    let editor = stage.editor, geometry = try require(editor.drawnArrowGeometry(of: id)), width: CGFloat = 3.5
    let head = try require(geometry.arrowheads(strokeWidth: width).last)
    editor.camera = Camera(origin: head.tip - CGPoint(x: stage.size.width, y: stage.size.height) / (2 * editor.camera.zoom), zoom: editor.camera.zoom)
    let with = stage.picture()
    editor.transact("Head") { $0.update(id, as: Arrow.self) { $0.props.endArrowhead = false } }
    let without = stage.picture()
    editor.undo()
    let wings = [head.wing, head.otherWing].map { wing in
        let point = editor.camera.toView(head.tip.moved(toward: wing, by: head.tip.distance(to: wing) * 0.7))
        return largestDifference(with, without, in: CGRect(origin: point, size: .zero).insetBy(dx: -0.5, dy: -0.5))
    }
    return (wings.min() ?? 0, head.wing.distance(to: head.otherWing))
}

@MainActor let arrowHeadsShippedTests = Suite("Arrows down onto notes and references, shipped", [
    test("the head of an arrow that comes down onto a note or a reference's card is seen, at every zoom, cards close together too") {
        for isDark in [false, true] {
            try GalleryStage.with(dark: isDark, size: CGSize(width: 240, height: 200)) { stage in
                try headsBoard(stage)
                for zoom: CGFloat in [2, 1, 0.6, 0.35, 0.25] {
                    for (from, to) in headsBoardArrows {
                        stage.look(at: .zero, zoom: zoom)
                        let end = try (to.hasSuffix("rules") ? stage.pill(for: to) : stage.shape(to))
                        let seen = try seen(try arrow(stage, from: try stage.shape(from), to: end).id, on: stage)
                        expect(seen.difference > 60, "\(from) to \(to) at \(zoom), dark \(isDark): \(seen)")
                        expect(seen.spread >= 10, "\(from) to \(to): a head, no nub, \(seen)")
                    }
                }
            }
        }
    },
    test("a level arrow from a reference's pill down onto a note stops over the note's title too") {
        try GalleryStage.with(dark: false, size: CGSize(width: 240, height: 200)) { stage in
            try stage.run("""
            subboard "Far" size: 200x100
            subboard "Here" right of "Far" size: 200x100
            """)
            try stage.run(#"sticky-note "Ledger" in "Far" text: "What was paid.""#)
            try stage.show(try stage.board(of: "Here"))
            try stage.run(#"sticky-note "What went back this month" text: "Refunds." size: 200x100"#)
            try stage.run(#"edge "What went back this month" -> "Ledger" via: reference"#)
            let editor = stage.editor, note = try stage.shape("What went back this month"), pill = try stage.pill(for: "Ledger")
            let id = try arrow(stage, from: note, to: pill).id, frame = try require(editor.shapeContext.frame(of: note))
            editor.transact("Turn Around") { edit in
                edit.update(id, as: Arrow.self) { (record: inout ShapeRecord<Arrow>) in (record.props.start, record.props.end) = (record.props.end, record.props.start) }
                edit.update(pill, as: Reference.self) { $0.props.frame.origin = CGPoint(x: frame.maxX + 200, y: frame.minY - 400) }
            }
            stage.settlePills()
            for zoom: CGFloat in [1, 0.6, 0.35] {
                stage.look(at: .zero, zoom: zoom)
                let kept = try require(editor.arrowGeometry(of: id)), drawn = try require(editor.drawnArrowGeometry(of: id))
                expect(kept.isLevel && drawn.isLevel, "\(kept.path)")
                expect(drawn.end.y < kept.end.y - 15, "at \(zoom): \(drawn.end) \(kept.end)")
                expect(kept.distance(to: drawn.end) < 0.5, "at \(zoom): on the same curve, \(kept.distance(to: drawn.end))")
                let seen = try seen(id, on: stage)
                expect(seen.difference > 60 && seen.spread >= 10, "at \(zoom): \(seen)")
            }
        }
    },
    test("an arrow drawn from a note's dot is taken hold of at its head, over the title, not under it") {
        try GalleryStage.with(dark: false, size: CGSize(width: 900, height: 400)) { stage in
            try headsBoard(stage)
            let editor = stage.editor, cart = try stage.shape("Cart"), id = try arrow(stage, from: cart, to: try stage.shape("Checkout and pay")).id
            editor.transact("From a Dot") { $0.update(id) { $0[ChannelProperty.self] = NoteLink.id } }
            let origin = try require(editor.shapeContext.frame(of: cart)).origin
            stage.look(at: origin - CGPoint(x: 100, y: 100), zoom: 0.6)
            let tip = try require(editor.drawnArrowGeometry(of: id)).end, kept = try require(editor.arrowGeometry(of: id)).end
            expect(kept.y - tip.y > 25, "\(tip) \(kept)")
            editor.selection = id
            expectEqual(editor.handle(atViewPoint: editor.camera.toView(tip)), AnyHashable(ArrowHandle.terminal(.end)))
            let nearest = try require(editor.handleHit(atViewPoint: editor.camera.toView(tip)))
            expectClose(nearest.distance, 0)
        }
    },
])
