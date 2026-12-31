import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Foundation
import Geometry
import Mentions
import References
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles
import Topology

// Mirrors of the engineering kit's kinds: what a mirror of a table does with what the person does to it. A table's rows are
// typed in the line editor, which reaches the board shown only, so a table's mirror is never typed into (Return finds nothing
// to open, a double-click on its body goes to the table); it lends its columns where it draws them, so a key through the pill meets
// the row drawn in the body; it makes room below as it is expanded; a pill for a taken-out endpoint that is put back into its API
// is a pill for the row, not a mirror; and a typed note's mirror raises the mirror, never the note, while it grows.

/// Customers and orders on Policies; a pill for customers on Checkout, beside the ledger table it is joined to.
@MainActor func mirrorTables(_ stage: GalleryStage) throws {
    try stage.run("""
    subboard "Policies" size: 200x100
    subboard "Checkout" right of "Policies" size: 200x100
    """)
    try stage.run(#"table "customers" in "Policies" columns: "id uuid pk\nname text\nemail text""#)
    try stage.run(#"table "orders" in "Policies" below "customers" columns: "id uuid pk\ntotal_cents int""#)
    try stage.show(try stage.board(of: "Checkout"))
    try stage.run(#"table "ledger" columns: "id uuid pk\ncustomer_id uuid""#)
    try stage.run(#"edge "ledger" -> "customers" via: reference"#)
    stage.editor.selection = nil
}

@MainActor let mirrorEngineeringTests = Suite("Mirrors of tables, shipped", [
    test("a table's mirror is never typed into: Return types in no table, a double-click on its body goes to the table and edits nothing, and nothing is left set") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1000, height: 700)) { stage in
            try mirrorTables(stage)
            try stage.expand(["customers"])
            let mirror = try stage.pill(for: "customers"), table = try stage.shape("customers")
            try stage.look(at: "ledger", inset: CGPoint(x: 60, y: 40))
            expect(stage.editor.shown(through: mirror) != nil, "it shows the table")
            stage.editor.selectedShapeIDs = [mirror]
            stage.editor.openSelection([mirror])
            expectEqual(stage.editor.editingStandIn, nil, "Return opens nothing through the mirror")
            expect(stage.editor.editingShapeID != table, "the table isn't what's typed in")
            stage.editor.endEditing()
            let frame = try require(stage.editor.shapeContext.frame(of: mirror))
            stage.doubleClick(atWorld: CGPoint(x: frame.midX, y: frame.maxY - 30))
            expectEqual(stage.editor.editingShapeID, nil, "a double-click on the body edits nothing")
            expectEqual(stage.editor.editingStandIn, nil)
            expectEqual(stage.editor.selectedShapeIDs, [table], "it goes to the table, on its board")
            stage.editor.goBack()
            expect(!stage.editor.beginEditing(table, through: mirror), "and the core doesn't either")
            expect(!isBlank(stage.picture()), "the mirror draws")
        }
    },
    test("a table's mirror lends its columns where it draws them: a key through the pill meets the row drawn in the body, a pill meets the pill") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1000, height: 700)) { stage in
            try mirrorTables(stage)
            let mirror = try stage.pill(for: "customers"), table = try stage.shape("customers")
            let arrow = try require(stage.editor.document.shapes.first { $0.typed(as: Arrow.self) != nil }?.id)
            let columns = try require(stage.editor.registry.parts(of: try require(stage.editor.shape(inFile: table))))
            let name = try require(columns.first { $0.name == "name" }).id
            // The key's end names the column, as KeyArrows binds it through a pill for the table.
            stage.editor.transact("Bind to a column") {
                $0.update(arrow, as: Arrow.self) {
                    guard var binding = $0.props.end.binding else { return }
                    binding.part = name
                    $0.props.end = .bound(binding)
                }
            }
            expect(try require(stage.editor.shapeContext.geometry(of: mirror)).parts.isEmpty, "a pill lists no columns")
            let pillMiddle = try require(stage.editor.arrowGeometry(of: arrow)).endHandle
            let pill = try require(stage.editor.document[mirror]?.box)
            expectEqual(pillMiddle, CGPoint(x: pill.midX, y: pill.midY), "its end meets the pill whole")
            try stage.expand(["customers"])
            let geometry = try require(stage.editor.shapeContext.geometry(of: mirror))
            expectEqual(geometry.parts.frames.count, 3, "the columns, where the mirror draws them")
            let (_, transform) = try require(stage.editor.shown(through: mirror))
            let original = try require(stage.editor.geometry(inFile: table)).parts
            let card = geometry.bounds
            for (shown, was) in zip(geometry.parts.frames, original.frames) {
                let row = was.rect.applying(transform)
                expectEqual(shown.id, was.id)
                expectEqual(shown.rect, CGRect(x: card.minX, y: row.minY, width: card.width, height: row.height), "mapped through the mirror's transform, as wide as its card")
            }
            let row = try require(geometry.parts.frame(name)).rect
            let end = try require(stage.editor.arrowGeometry(of: arrow)).endHandle
            expect(row.minY <= end.y && end.y <= row.maxY, "the end is level with the column's row: \(end) in \(row)")
            expect(end.x == row.minX || end.x == row.maxX, "at the card's side: \(end) in \(row)")
            stage.editor.perform(.collapseReference, on: [mirror])
            stage.settlePills()
            expectEqual(try require(stage.editor.arrowGeometry(of: arrow)).endHandle, pillMiddle, "collapsed, the pill again")
        }
    },
    test("arrows from several endpoints into an expanded reference come in at the card's side, each level with a row of its own drawn there, their heads off the card") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1200, height: 700)) { stage in
            try mirrorTables(stage)
            try stage.run(#"api "API" left of "ledger" (gap: 200) endpoints: "GET /a\nPOST /b\nPUT /c""#)
            let mirror = try stage.pill(for: "customers"), api = try stage.shape("API")
            let endpoints = try require(stage.editor.registry.parts(of: try require(stage.editor.shape(inFile: api))))
            stage.editor.transact("Connect") { tx in
                for endpoint in endpoints {
                    tx.insert(ShapeRecord(Arrow(
                        start: .bound(ArrowBinding(shapeID: api, normalizedAnchor: CGPoint(x: 1, y: 0.5), isPrecise: true, isExact: true, part: endpoint.id)),
                        end: .bound(ArrowBinding(shapeID: mirror, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)))))
                }
            }
            try stage.expand(["customers"])
            let card = try require(stage.editor.shapeContext.geometry(of: mirror)), rows = card.parts.frames.map(\.rect.midY)
            let ends = try stage.editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }.filter { $0.props.start.binding?.shapeID == api }
                .map { try require(stage.editor.arrowGeometry(of: $0.id)).end }
            expectEqual(ends.count, 3)
            expect(Set(ends.map { end in rows.firstIndex { abs($0 - end.y) < 2 } }) == [0, 1, 2], "a row each: \(ends) at \(rows)")
            for end in ends {
                let off = max(card.bounds.minX - end.x, end.x - card.bounds.maxX)
                expect(off > 5 && off < 16, "a head's gap off the card's side: \(end) at \(card.bounds)")
            }
            // A fourth has no row left: they come in down the card's side, none beside the pill above its corner.
            stage.editor.transact("Connect") {
                $0.insert(ShapeRecord(Arrow(
                    start: .bound(ArrowBinding(shapeID: api, normalizedAnchor: CGPoint(x: 1, y: 0.5), isPrecise: true, isExact: true, part: endpoints[0].id)),
                    end: .bound(ArrowBinding(shapeID: mirror, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)))))
            }
            let mat = try require(stage.editor.document[mirror]?.box).midY
            let four = try stage.editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }.filter { $0.props.start.binding?.shapeID == api }
                .map { try require(stage.editor.arrowGeometry(of: $0.id)).end.y }.sorted()
            expectEqual(four.count, 4)
            expect(four[0] > mat + 8, "on the card: \(four) from \(mat)")
            expect(zip(four, four.dropFirst()).allSatisfy { $1 - $0 > 12 }, "apart: \(four)")
        }
    },
    test("a call let go on a class's pill is at the class; on a method the pill, expanded, draws, at the method, a new arrow's end and one dragged there alike") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1200, height: 700)) { stage in
            try mirrorTables(stage)
            stage.editor.showBoard(.root)
            try stage.run(#"class "Ledger" in "Policies" methods: "post(entry)\nbalance(account)""#)
            try stage.show(try stage.board(of: "Checkout"))
            try stage.run(#"""
                class "Refunds" left of "ledger" (gap: 260) methods: "create(order)\ncancel(refund)"
                edge "Refunds".cancel -> "Ledger" via: reference
                """#)
            let editor = stage.editor, pill = try stage.pill(for: "Ledger")
            let refunds = try stage.shape("Refunds"), far = try stage.shape("Ledger")
            let methods = try require(editor.registry.parts(of: try require(editor.shape(inFile: far))))
            let own = try require(editor.shapeContext.frame(of: refunds))
            stage.look(at: CGPoint(x: own.minX - 60, y: own.minY - 120))
            var time: TimeInterval = 10
            @MainActor func drag(_ from: CGPoint, _ to: CGPoint) {
                @MainActor func event(_ point: CGPoint, clicks: Int = 1) -> PointerEvent {
                    time += 0.05
                    return PointerEvent(location: editor.camera.toView(point), timestamp: time, clickCount: clicks)
                }
                editor.pointerMoved(event(from, clicks: 0))
                editor.pointerDown(event(from))
                for step in 1...10 { editor.pointerDragged(event(CGPoint(x: from.x + (to.x - from.x) * CGFloat(step) / 10, y: from.y + (to.y - from.y) * CGFloat(step) / 10))) }
                editor.pointerUp(event(to))
                stage.settlePills()
            }
            @MainActor func arrow(from name: String) throws -> ShapeRecord<Arrow> {
                let record = try require(editor.document[refunds]), rows = editor.registry.parts(of: record) ?? []
                let row = rows.first { $0.name == name }?.id, arrows = editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }
                return try require(arrows.first { $0.props.start.binding?.part == row }, name)
            }
            let create = try require(editor.shapeContext.geometry(of: refunds)?.parts.frames.first?.rect), dot = CGPoint(x: create.maxX + 12, y: create.midY)
            @MainActor func drawn(to point: CGPoint) throws -> PartID? {
                editor.selectedShapeIDs = []
                editor.pointerMoved(PointerEvent(location: editor.camera.toView(CGPoint(x: create.midX, y: create.midY)), timestamp: 1, clickCount: 0))
                drag(dot, point)
                let part = try arrow(from: "create").props.end.binding
                expectEqual(part?.shapeID, pill)
                editor.undo()
                return part?.part
            }
            @MainActor func reaimed(to point: CGPoint) throws -> PartID? {
                let call = try arrow(from: "cancel")
                editor.selection = call.id
                let end = try require(editor.arrowGeometry(of: call.id)).visiblePoint(at: .end)
                drag(end, point)
                let binding = try arrow(from: "cancel").props.end.binding
                expectEqual(binding?.shapeID, pill)
                editor.undo()
                return binding?.part
            }
            let folded = try require(editor.shapeContext.frame(of: pill))
            expectEqual(try drawn(to: folded.center), nil)
            try stage.expand(["Ledger"])
            let rows = try require(editor.shapeContext.geometry(of: pill)).parts.frames
            expectEqual(rows.map(\.id), methods.map(\.id))
            for row in rows {
                expectEqual(try drawn(to: row.rect.center), row.id, "drawn to a method")
                expectEqual(try reaimed(to: row.rect.center), row.id, "dragged to it")
            }
        }
    },
    test("an arrow let go on an endpoint an expanded reference draws is at that endpoint of the API on the other board: its edge and VoiceOver say so; collapsed it meets the pill, still at the endpoint, and expanded it is level with it again; one step") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1000, height: 560)) { stage in
            try mirrorRows(stage)
            let editor = stage.editor, refunds = try stage.shape("Refunds"), mirror = try stage.pill(for: "Orders API"), api = try stage.shape("Orders API")
            let post = try require(editor.registry.parts(of: try require(editor.shape(inFile: api)))?.first { $0.name == "POST /orders" }?.id)
            let cancel = try require(editor.registry.parts(of: try require(editor.document[refunds]))?.last?.id), before = editor.document
            try stage.drawArrow(fromRow: 1, of: refunds, toRow: 1, of: mirror)
            let arrow = try require(editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }.first)
            expectEqual(arrow.props.end.binding?.address, PartAddress(mirror, part: post))
            let edge = try require(editor.topology?.edges(of: api, .incoming, types: .only("calls")).first)
            expectEqual([PartAddress(edge.source, part: edge.sourcePart), PartAddress(edge.target, part: edge.targetPart)], [PartAddress(refunds, part: cancel), PartAddress(api, part: post)])
            let said = editor.accessibleDescription(of: arrow.id)?.label ?? ""
            expect(said.contains("POST /orders"), said)
            /// Where its end is drawn.
            @MainActor func met() throws -> CGPoint {
                let geometry = try require(editor.arrowGeometry(of: arrow.id))
                return geometry.endHandle
            }
            let level = try met(), row = try require(editor.shapeContext.geometry(of: mirror)?.parts.frame(post)?.rect)
            expectClose(level.y, row.midY, within: 0.5)
            editor.undoHistory.seal()
            editor.perform(.collapseReference, on: [mirror])
            stage.settlePills()
            let pill = try require(editor.document[mirror]?.box)
            expectEqual(try met(), CGPoint(x: pill.midX, y: pill.midY), "collapsed, it meets the pill")
            expectEqual(editor.document[arrow.id]?.typed(as: Arrow.self)?.props.end.binding?.part, post, "and is still at the endpoint")
            editor.perform(.expandReference, on: [mirror])
            stage.settlePills()
            expectEqual(try met(), level)
            while editor.document != before, editor.undoHistory.canUndo { editor.undo() }
            expectEqual(editor.document, before)
        }
    },
    test("expanding a pill pushes what is below it down in the same step, and the step undoes whole") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1000, height: 700)) { stage in
            try mirrorTables(stage)
            let mirror = try stage.pill(for: "customers")
            let pill = try require(stage.editor.document[mirror]?.box)
            let below = stage.editor.add(StickyNote(frame: CGRect(x: pill.minX, y: pill.maxY + 20, width: 200, height: 100), text: "Below"))
            let top = try require(stage.editor.document[below]?.box).minY
            try stage.expand(["customers"])
            let grown = try require(stage.editor.shapeContext.frame(of: mirror))
            let moved = try require(stage.editor.document[below]?.box).minY
            expect(moved > top, "the note below moved down: \(top) to \(moved)")
            expect(moved >= grown.maxY, "and clear of the mirror: \(moved) under \(grown.maxY)")
            stage.editor.undo()
            expectEqual(try require(stage.editor.document[below]?.box).minY, top, "one step takes both back")
            expectEqual(stage.editor.document[mirror]?.typed(as: Reference.self)?.props.look, .pill)
        }
    },
    test("a typed note edited through its mirror raises the mirror while it grows, never the note it shows") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1400, height: 800)) { stage in
            try mirrorKinds(stage)
            try stage.expand(["Order #1042"])
            let mirror = try stage.pill(for: "Order #1042"), note = try stage.shape("Order #1042")
            let frame = try require(stage.editor.shapeContext.frame(of: mirror))
            stage.look(at: CGPoint(x: frame.minX - 40, y: frame.minY - 40))
            stage.editor.selectedShapeIDs = [mirror]
            stage.editor.openSelection([mirror])
            stage.window.settle()
            expectEqual(stage.editor.editingStandIn, mirror)
            expect(stage.editor.editedShapeOverflow?.id != note, "the note, on another board, is never what's raised")
            if let overflow = stage.editor.editedShapeOverflow {
                expectEqual(overflow.id, mirror, "what grows is the mirror")
                expect(!overflow.areas.isEmpty)
            }
            stage.editor.endEditing()
            expectEqual(stage.editor.editedShapeOverflow == nil, true, "nothing is raised once editing ends")
        }
    },
])
