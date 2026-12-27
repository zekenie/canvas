import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import CoreGraphics
import Neighbors
import References
import Selection
import TestKit
import TextEditing

// X as shipped, in a board's window with real keys and no pointer: what a note leads to kept lit, on its board and on the one its arrow
// goes on to, the menu bar saying so, and typing an x in a note a letter. And what it lights by reference on another board: the pills there
// for an endpoint pinned and for what it writes to, and the endpoint's row in a mirror of its API.

@MainActor let pinShippedTests = Suite("X keeps what's lit lit, as shipped", [
    test("a note selected, X: its arrow's note lit, View › Unpin Connections; ⇧X from another board back to it; Escape") {
        let w = try NestedWindow()
        defer { w.board.close() }
        let (first, second) = w.nest.notes(on: 1), pin = try require(w.editor.pin), reach = try require(w.editor.reach)
        w.window.makeFirstResponder(w.canvas)
        let menus = BoardMenus.make(appName: "Infinite Canvas", registry: w.editor.registry)
        let view = try require(menus.main.item(withTitle: "View")?.submenu), go = try require(menus.main.item(withTitle: "Go")?.submenu)
        let item = try require(view.item(withTitle: "Pin Connections")), back = try require(go.item(withTitle: "Go to Pinned Shape"))
        expect(!w.controller.validateMenuItem(item), "nothing lit and nothing selected")
        w.editor.selection = first
        expect(w.controller.validateMenuItem(item))
        expect(!w.controller.validateMenuItem(back))
        let keys = try w.goKeys()
        keys.send(Chord("x"))
        w.window.spin { reach.hasReach && !reach.isAsking && reach.dims }
        expectEqual(pin.pinned?.shape, first)
        expect(Set(w.editor.outlines.tinted.flatMap(\.shapes)).isSuperset(of: [first, second, w.nest.arrow(on: 1)]))
        expect(w.controller.validateMenuItem(item) && w.controller.validateMenuItem(back))
        expectEqual(item.title, "Unpin Connections")

        // Typing.
        expect(w.editor.beginEditing(second))
        w.window.spin { w.window.firstResponder is EditingTextView }
        keys.send(Chord("x"))
        w.editor.endEditing()
        expectEqual(pin.pinned?.shape, first, "an x in a note is a letter")
        w.window.makeFirstResponder(w.canvas)

        // ⌥X turns it to what points to it: nothing does, so it stays; from the other end it is the note.
        keys.send(Chord("x", .option))
        expectEqual(pin.pinned?.shape, first)
        expect(w.editor.outlines.tinted.flatMap(\.shapes).contains(second))
        w.editor.selection = second
        keys.send(Chord("x"))
        expectEqual(pin.pinned, nil)
        keys.send(Chord("x", .option))
        w.window.spin { reach.hasReach && !reach.isAsking && reach.dims }
        expectEqual(pin.pinned?.shape, second)
        expect(Set(w.editor.outlines.tinted.flatMap(\.shapes)).isSuperset(of: [first, w.nest.arrow(on: 1)]))
        keys.send(Chord("x", .option))
        expectEqual(pin.pinned, nil)
        w.editor.selection = first
        keys.send(Chord("x"))
        w.window.spin { reach.hasReach && !reach.isAsking && reach.dims }

        // Into the subboard, and back.
        w.editor.selection = w.nest.s
        expect(keys.send(Chord(Key.down, .command)).isKeyEquivalent)
        w.window.spin { w.editor.board == w.nest.sBoard }
        w.window.makeFirstResponder(w.canvas)
        w.window.spin { w.editor.camera == w.editor.cameraTarget && !reach.isAsking }
        expectEqual(pin.pinned?.shape, first)
        expect(try require(pin.mark).name.contains(" · "), "with its board's name: \(pin.mark?.name ?? "")")
        keys.send(Chord("X"))
        w.window.spin { w.editor.board == .root }
        expectEqual(w.editor.selectedShapeIDs, [first])
        w.window.makeFirstResponder(w.canvas)
        keys.send(Chord(.escape))
        expectEqual(pin.pinned, nil)
        expectEqual(w.editor.selectedShapeIDs, [first], "the pin, then what's selected")
        expect(w.controller.validateMenuItem(item))
        expectEqual(item.title, "Pin Connections")
    },
    test("an endpoint pinned: on another board its own pill is ringed, a mirror of its API with the row marked, the pill for the table it writes lit, and one for another endpoint is not") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1400, height: 900)) { stage in
            try stage.run("""
            subboard "Services" size: 200x100
            subboard "Billing" right of "Services" size: 200x100
            """)
            try stage.run(#"api "Shop API" in "Services" endpoints: "GET /orders\nPOST /refunds\nGET /health""#)
            try stage.run(#"table "refunds" in "Services" right of "Shop API" (gap: 200) columns: "id uuid pk""#)
            try stage.run(#"edge "Shop API"."POST /refunds" -> "refunds" channel: writes"#)
            try stage.show(try stage.board(of: "Billing"))
            try stage.run(#"sticky-note "Runbook""#)
            for end in [#""refunds""#, #""Shop API"."POST /refunds""#, #""Shop API"."GET /health""#, #""Shop API""#] { try stage.run(#"edge "Runbook" -> \#(end)"#) }
            let editor = stage.editor, api = try stage.shape("Shop API"), refunds = try stage.shape("refunds")
            let pin = try require(editor.pin), reach = try require(editor.reach), parts = try require(editor.file.record(api).flatMap { editor.registry.parts(of: $0) })
            let row = try require(parts.first { $0.name == "POST /refunds" }, "\(parts.map(\.name))").id
            @MainActor func pills(_ target: ShapeID, row: PartID?) -> Set<ShapeID> {
                Set(editor.document.shapes.filter { ($0.props as? Reference)?.target.map { $0.id == target && $0.row == row } == true }.map(\.id))
            }
            let whole = try require(pills(api, row: nil).first), ofRow = pills(api, row: row), table = pills(refunds, row: nil)
            editor.perform(.expandReference, on: [whole])
            stage.settlePills()
            expect(editor.shown(through: whole) != nil)

            try stage.show(try stage.board(of: "Services"))
            editor.selectItems([AnyHashable(row)], of: api)
            pin.press()
            @MainActor func settle() {
                stage.scheduler.advance(by: .zero)
                spinRunLoop(until: { !reach.isAsking })
                stage.scheduler.advance(by: .milliseconds(500))
            }
            settle()
            expectEqual(pin.pinned, PartAddress(api, part: row))
            try stage.show(try stage.board(of: "Billing"))
            settle()
            let ringed = editor.outlines.tinted.filter { $0.color == .controlAccentColor }, lit = editor.outlines.tinted.filter { $0.color != .controlAccentColor }
            expectEqual(ofRow.count, 1)
            expectEqual(Set(ringed.flatMap(\.shapes)), ofRow.union([whole]))
            expect(ringed.flatMap(\.parts).contains(PartAddress(whole, part: row)))
            expect(editor.shapeContext.geometry(of: whole)?.parts.frame(row) != nil, "a row the mirror draws")
            expectEqual(Set(lit.flatMap(\.shapes)), table)
            expectEqual(editor.outlines.dim.map { Set($0.focus.keys) }, ofRow.union([whole]).union(table))
        }
    },
])
