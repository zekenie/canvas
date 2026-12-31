import AppKit
import Adornments
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import Connections
import Draw
import Engineering
import Geometry
import LanguageModels
import LineRows
import Locking
import Mentions
import Palette
import References
import Selection
import ShippedTesting
import SlashCommands
import TestKit
import TextEditing
import Titles

// Connect an API, shipped (K14): E4's four panels and E7 panels 4 to 7. An endpoint's card writes its connections a line each
// (`writes refunds`, one step each); a drag from an endpoint's row onto a table draws the arrow plain and the one release list
// offers writes and reads, a pick "Change Relation"; ⌘L on an endpoint reaches an endpoint on another board through a pill for
// it, which draws the method's chip; and rows cut on one board and pasted on another bring their arrows back through pills.

@MainActor private func arrows(_ editor: CanvasEditor) -> [ShapeRecord<Arrow>] { editor.document.shapes.compactMap { $0.typed(as: Arrow.self) } }

@MainActor private func shape(_ editor: CanvasEditor, _ title: String) -> AnyShapeRecord? {
    editor.document.shapes.first { $0[TitleProperty.self] == title }
}

@MainActor private func rows(_ editor: CanvasEditor, _ title: String) -> [APIRow] {
    shape(editor, title)?.typed(as: API.self)?.props.endpoints ?? []
}

/// E4: an orders API, refunds and payments right of it.
private let e4 = #"""
    api "orders API" server: "api.shop.dev/v1 bearer" endpoints: "GET /orders/{id}\nPOST /orders/{id}/refunds\nPOST /orders"
    table "refunds" right of "orders API" (gap: 140) columns: "id uuid pk\namount_cents int"
    table "payments" below "refunds" (gap: 40) columns: "id uuid pk\namount_cents int"
    """#

/// E4 panel 4: and the Stripe API, on a board of its own.
private let stripe = #"""
    subboard "payments service" below "orders API" (gap: 200)
    """#

/// The Stripe API, put in the subboard a script before drew.
private let stripeAPI = #"""
    api "Stripe API" in "payments service" endpoints: "POST /v1/refunds\nGET /v1/charges"
    """#

/// The canvas drawn as `renderBitmap` draws it, in the dark appearance.
@MainActor private func renderDark(_ editor: CanvasEditor, size: CGSize) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let cg = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    cg.translateBy(x: 0, y: size.height)
    cg.scaleBy(x: 1, y: -1)
    NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        let bounds = CGRect(origin: .zero, size: size)
        editor.draw(in: cg, bounds: bounds, dirtyRect: bounds)
        NSGraphicsContext.restoreGraphicsState()
    }
    return rep
}

/// How many pixels of `rect` (view points, at scale 1) are within a few steps of `color`.
@MainActor private func count(_ color: RGB, in rect: CGRect, of rep: NSBitmapImageRep) -> Int {
    let target = [color.red, color.green, color.blue].map { Int(($0 * 255).rounded()) }
    var found = 0
    for y in Int(rect.minY)..<Int(rect.maxY) {
        for x in Int(rect.minX)..<Int(rect.maxX) {
            let p = pixel(rep, at: CGPoint(x: x, y: y))
            if zip(p, target).allSatisfy({ abs($0 - $1) <= 6 }) { found += 1 }
        }
    }
    return found
}

/// connect 24, wave 8: a far pill an arrow from a row reaches lands where the arrow reads clean: below the shape it leaves (the
/// line meeting the pill's top), else level with the row (the pill's middle at the row's middle, the line meeting its near side);
/// the straight line from the row to where it meets the pill crosses no other shape, and the pill is in the clear view.
/// `lastRow`: the row is the shape's last, the room under it the waiting line's while the shape is edited (a straight line down is then
/// right).
@MainActor func expectClean(_ arrowID: ShapeID, from near: ShapeID, row: PartID, in editor: CanvasEditor, view: Bool = true, lastRow: Bool = false,
                                    _ what: String) throws {
    let arrow = try require(editor.document[arrowID]?.typed(as: Arrow.self))
    let pillID = try require(arrow.props.end.binding?.shapeID)
    let pill = try require(editor.shapeContext.geometry(of: pillID)?.bounds), shape = try require(editor.shapeContext.geometry(of: near)?.bounds)
    let line = try require(editor.shapeContext.geometry(of: near)?.parts.frame(row)?.rect)
    let geometry = try require(editor.arrowGeometry(of: arrowID))
    // Where the level line leaves the row and meets the pill (a key's marked end has no head to trim, and its stub runs to it).
    let body = try require(geometry.levelBody, "a level arrow, from a row: \(what)")
    let level: Cubic? = if case .level(let cubic, _, _) = geometry.path { cubic } else { nil }
    let cubic = try require(level)
    // Before a head's gap is trimmed off: a marked end's stub runs to it, else the curve's own end.
    let pieces = body.pieces
    let start = pieces.count > 1 && pieces[0].isStraight ? body.start : cubic.start
    var end = pieces.count > 1 && pieces[pieces.count - 1].isStraight ? body.end : cubic.end
    // A head at a pill runs straight in (`isMetLevel`), its gap trimmed off that run: on along it to where it meets.
    if geometry.arrowheads(strokeWidth: 3.5).contains(where: { $0.tip == geometry.end }), end == body.end, pieces.count > 1 {
        let way = (body.end - cubic.end).normalized
        end = body.end + way * (ArrowGeometry.boundGap + 1.75)
    }
    if pill.minY >= shape.maxY {
        expect(abs(end.y - pill.minY) < 1.5, "\(what): below the shape, the line meets the pill's top: \(end) \(pill)")
    } else {
        expect(abs(pill.midY - line.midY) < 1, "\(what): level with the row: \(pill.midY) \(line.midY)")
        expect(abs(end.x - (pill.minX > shape.maxX ? pill.minX : pill.maxX)) < 1.5, "\(what): the line meets the pill's near side: \(end) \(pill)")
    }
    // The line leaves the shape it starts from by its side: it never cuts across the rows under the one it leaves.
    let rest = CGRect(x: shape.minX, y: line.maxY, width: shape.width, height: max(0, shape.maxY - line.maxY)).insetBy(dx: 1, dy: 1)
    if !rest.isNull, !rest.isEmpty {
        let cuts = (1...64).contains { step in
            let t = CGFloat(step) / 64
            return rest.contains(CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
        }
        expect(!cuts, "\(what): the line from the row cuts across the rows under it")
        // Nor runs down the shape's own side where rows are under it: the pill is wholly beside the row's end, or level with the row.
        let alongSide = !lastRow && shape.maxY - line.maxY > line.height / 2 && abs(end.x - start.x) < 1 && start.x >= shape.minX - 1 && start.x <= shape.maxX + 1
            && abs(end.y - start.y) > 1
        expect(!alongSide, "\(what): the line from the row runs along the shape's side, over the rows under it: \(start) \(end)")
    }
    for record in editor.document.shapes where ![near, pillID, arrowID].contains(record.id) && record.kind != Arrow.kind {
        guard let bounds = editor.shapeContext.geometry(of: record.id)?.bounds, !bounds.contains(shape) else { continue }
        let inner = bounds.insetBy(dx: 1, dy: 1)
        let crosses = (0...64).contains { step in
            let t = CGFloat(step) / 64
            return inner.contains(CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
        }
        expect(!crosses, "\(what): the line from the row crosses \(record[TitleProperty.self] ?? record.kind.rawValue)")
    }
    if view { expect(editor.cameraTarget.toWorld(editor.unobscuredViewport).contains(pill), "\(what): the pill in the clear view") }
}

@MainActor let apiConnectShippedTests = Suite("Connect an API, shipped", [
    test("E4 panels 2 and 3, by the pointer through the app's canvas view: a drag from an endpoint row's dot onto payments draws the arrow plain from the row, and the list offers writes, reads, a rule, Plain arrow; ↓ reads ↩ is Change Relation; one Undo plain, two none") {
        let w = try KeyDragWindow(e4)
        let editor = w.editor
        let row = try w.row("orders API", 1), payments = try require(shape(editor, "payments"))
        let refundsRow = try require(rows(editor, "orders API").dropFirst().first?.id)
        let start = editor.document
        w.move(to: CGPoint(x: row.midX, y: row.midY))
        w.move(to: CGPoint(x: row.maxX + 12, y: row.midY))
        w.press()
        let target = try require(editor.shapeContext.geometry(of: payments.id)?.bounds)
        w.drag(to: editor.camera.toView(CGPoint(x: target.midX, y: target.midY)))
        expectEqual(editor.hintedShapeID, payments.id, "payments lit as the end")
        w.release()
        let arrow = try require(arrows(editor).last)
        expectEqual(editor.selectedShapeIDs, [arrow.id], "a pointer drag selects the arrow it drew, the list under it")
        expectEqual(arrow.props.start.binding?.part, refundsRow, "from the row")
        expectEqual(arrow.props.end.binding?.shapeID, payments.id)
        expectEqual(arrow.props.end.binding?.part, nil, "to the table as a whole")
        expectEqual(arrow[ChannelProperty.self], nil, "plain until a pick")
        expectEqual(editor.undoHistory.undoName, "Add Arrow")
        let (menu, _) = try require(editor.menuToPopUp)
        expectEqual(menu.items.map { $0.isSeparatorItem ? "" : $0.title }, ["writes", "reads", "", "Plain arrow"])
        expect(editor.menuItemToHighlight === menu.items.first, "writes highlighted")
        // ↓ to reads, then Return: the menu's own keys pick its second row.
        menu.performActionForItem(at: 1)
        expectEqual(editor.document[arrow.id]?[ChannelProperty.self], Reads.id)
        expectEqual(editor.undoHistory.undoName, "Change Relation")
        expectEqual(editor.adornmentFrames(of: arrow.id).map(\.label.text), ["reads"], "its pill on the line, in reads' green")
        expectEqual(editor.adornmentFrames(of: arrow.id).first?.label.tint?.color, NSColor(KitStyle.readsTint))
        editor.undo()
        expectEqual(editor.document[arrow.id]?[ChannelProperty.self], nil, "one Undo: the plain arrow")
        editor.undo()
        expectEqual(editor.document, start, "two: none")
    },
    test("E4 panel 1: the card's relations, a line each: writes ref offers refunds, picked and left it's the arrow (Connect); reads in its place keeps the arrow (Change Relation); emptied it goes (Delete Arrow)") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        // The list the release queues is read off the editor; the window never pops it (its tracking would wait for a person).
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        try w.draw(e4)
        let api = try require(shape(editor, "orders API")).id, refunds = try require(shape(editor, "refunds")).id
        let row = try require(rows(editor, "orders API").dropFirst().first?.id)
        let walk = w.walk()
        editor.selectedShapeIDs = [api]
        editor.beginEditing(api)
        w.window.settle()
        w.lineRows?.go(to: .row(row))
        w.window.settle()
        walk.press(Chord(Key.down, .command))
        let card = try require(w.canvas.cardView as? LineFormView)
        card.go(to: "relations 1")
        w.window.settle()
        w.type("writes ref", with: walk)
        let field = try require(card.field(of: "relations 1"))
        expectEqual(field.listedOffers, ["refunds"], "the file's tables after writes (E4 panel 1)")
        walk.press(.tab)
        expectEqual(field.string, "writes refunds")
        walk.press(.return)
        let arrow = try require(arrows(editor).first)
        expectEqual(arrow[ChannelProperty.self], Writes.id)
        expectEqual(arrow.props.start.binding?.part, row)
        expectEqual(arrow.props.end.binding?.shapeID, refunds)
        expectEqual(undoTitle(w.window), "Undo Connect")
        expectEqual(card.value(of: "relations 1"), "writes refunds", "the line reads the arrow")
        // Reads in its place: the same arrow, its relation changed.
        card.go(to: "relations 1")
        w.window.settle()
        let line = try require(card.field(of: "relations 1"))
        line.selectAll(nil)
        w.type("reads refunds", with: walk)
        walk.press(.up)
        expectEqual(arrows(editor).map(\.id), [arrow.id], "the arrow kept")
        expectEqual(editor.document[arrow.id]?[ChannelProperty.self], Reads.id)
        expectEqual(undoTitle(w.window), "Undo Change Relation")
        // Emptied: it goes.
        card.go(to: "relations 1")
        w.window.settle()
        let emptied = try require(card.field(of: "relations 1"))
        emptied.selectAll(nil)
        walk.press(.delete)
        walk.press(.return)
        expectEqual(arrows(editor).count, 0)
        expectEqual(undoTitle(w.window), "Undo Delete Arrow")
        for _ in 0..<3 where editor.editingShapeID != nil { walk.press(.escape) }
        editor.undo()
        expectEqual(editor.document[arrow.id]?[ChannelProperty.self], Reads.id, "one Undo brings it back")
    },
    test("E4 panel 4: ⌘L on an endpoint, stripe ref finds Stripe API's POST /v1/refunds on another board; Return puts a pill for that endpoint beside the API and the calls arrow to it, one step, Connect") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        // The list the release queues is read off the editor; the window never pops it (its tracking would wait for a person).
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        try w.draw(e4)
        try w.draw(stripe)
        try w.draw(stripeAPI)
        let api = try require(shape(editor, "orders API")).id
        let row = try require(rows(editor, "orders API").dropFirst().first?.id)
        let board = BoardID(owner: try require(shape(editor, "payments service")).id)
        let far = try require(editor.contents(of: board).shapes.first { $0[TitleProperty.self] == "Stripe API" }?.typed(as: API.self))
        let farRow = try require(far.props.endpoints.first?.id)
        let walk = w.walk()
        editor.undoHistory.seal()
        let start = editor.document
        editor.selectedShapeIDs = [api]
        editor.beginEditing(api)
        w.window.settle()
        w.lineRows?.go(to: .row(row))
        w.window.settle()
        walk.press(Chord("l", .command))
        let picker = try require(editor.connectPicker)
        w.type("stripe ref", with: walk)
        let listed = (picker.picker?.list.rows ?? []).compactMap(\.item)
        expectEqual(listed.first?.title, "POST /v1/refunds", "found by its path through its API: \(listed.map(\.title))")
        walk.press(.return)
        let arrow = try require(arrows(editor).first)
        expectEqual(arrow[ChannelProperty.self], Calls.id, "one relation fits: calls, at once")
        expect(editor.menuToPopUp == nil, "no list")
        expectEqual(arrow.props.start.binding?.part, row)
        let pill = try require(editor.document[try require(arrow.props.end.binding?.shapeID)]?.typed(as: Reference.self))
        expectEqual(pill.props.target?.id, far.id)
        expectEqual(pill.props.target?.row, farRow, "a pill for the endpoint itself")
        expectEqual(arrow.props.end.binding?.part, farRow)
        expectEqual(undoTitle(w.window), "Undo Connect")
        try expectClean(arrow.id, from: api, row: row, in: editor, "⌘L's far pick")
        // connect 19 to 21: the card is at least as wide as the row it hangs from (U8, connect 8, tables 7), so the calls line
        // that ran past a card of its own width reads whole, the endpoint called not cut off.
        walk.press(Chord(Key.down, .command))
        let card = try require(w.canvas.cardView as? LineFormView)
        w.window.settle()
        card.layoutSubtreeIfNeeded()
        expectEqual(card.value(of: "relations 1"), "calls Stripe API.POST /v1/refunds", "its words whole")
        expect(!card.isCut("relations 1"), "whole in a card the row's width")
        expect(!card.isCut("name"), "a line that fits isn't")
        card.go(to: "relations 1")
        w.window.settle()
        card.layoutSubtreeIfNeeded()
        expect(!card.isCut("relations 1"), "with the keyboard, shown whole, slid to its caret")
        walk.press(.escape)
        walk.press(.escape)
        walk.press(.escape)
        // The pill draws the method's chip as the row does, light and dark.
        let frame = editor.camera.toView(pill.props.frame)
        let size = CGSize(width: max(800, frame.maxX + 20), height: max(600, frame.maxY + 20))
        let post = Swatch.reading(RGB(hex: 0x2C72DB), against: [.white], atLeast: Swatch.textContrast)
        expect(count(post, in: frame, of: renderBitmap(editor, size: size)) > 40, "the POST chip in its blue, light")
        expect(count(post, in: frame, of: renderDark(editor, size: size)) > 40, "and dark")
        editor.undo()
        expectEqual(editor.document, start, "one Undo: the arrow and the pill")
    },
    test("a calls line typed in the card to an endpoint on another board puts its pill where the line from the row is clean (connect 24)") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        try w.draw(e4)
        try w.draw(stripe)
        try w.draw(stripeAPI)
        let api = try require(shape(editor, "orders API")).id
        let row = try require(rows(editor, "orders API").dropFirst().first?.id)
        let walk = w.walk()
        editor.selectedShapeIDs = [api]
        editor.beginEditing(api)
        w.window.settle()
        w.lineRows?.go(to: .row(row))
        w.window.settle()
        walk.press(Chord(Key.down, .command))
        let card = try require(w.canvas.cardView as? LineFormView)
        card.go(to: "relations 1")
        w.window.settle()
        w.type("calls Stripe API.POST /v1/refunds", with: walk)
        walk.press(.return)
        let arrow = try require(arrows(editor).first, "the typed line drew its arrow")
        try expectClean(arrow.id, from: api, row: row, in: editor, "a typed calls line")
    },
    test("the card keeps an arrow through what its line can't say: a typo in a line keeps the arrow and the typed words, a line changed to another table re-aims the same arrow (its id and bend kept, Change Connection), two lines alike make one") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        try w.draw(e4)
        try w.draw(#"edge "orders API"."POST /orders/{id}/refunds" -> "refunds" channel: writes"#)
        let api = try require(shape(editor, "orders API")).id, payments = try require(shape(editor, "payments")).id
        let row = try require(rows(editor, "orders API").dropFirst().first?.id)
        let arrow = try require(arrows(editor).first).id
        editor.transact("Bend") { $0.update(arrow, as: Arrow.self) { $0.props.bend = 24 } }
        let walk = w.walk()
        editor.selectedShapeIDs = [api]
        editor.beginEditing(api)
        w.window.settle()
        w.lineRows?.go(to: .row(row))
        w.window.settle()
        walk.press(Chord(Key.down, .command))
        let card = try require(w.canvas.cardView as? LineFormView)
        card.go(to: "relations 1")
        w.window.settle()
        expectEqual(card.value(of: "relations 1"), "writes refunds", "the line reads the arrow")
        // A name mistyped: the arrow stays, and so do the words, for the person to mend.
        let line = try require(card.field(of: "relations 1"))
        line.selectAll(nil)
        w.type("writes refundz", with: walk)
        walk.press(.up)
        expectEqual(arrows(editor).map(\.id), [arrow], "the arrow kept")
        expectEqual(editor.document[arrow]?[ChannelProperty.self], Writes.id)
        expectEqual(card.field(of: "relations 1")?.string, "writes refundz", "what was typed stays")
        // Mended to another table: the same arrow, re-aimed.
        let mended = try require(card.field(of: "relations 1"))
        mended.selectAll(nil)
        w.type("writes payments", with: walk)
        walk.press(.up)
        let moved = try require(arrows(editor).first)
        expectEqual(arrows(editor).map(\.id), [arrow], "the arrow kept, re-aimed")
        expectEqual(moved.props.end.binding?.shapeID, payments)
        expectEqual(moved.props.start.binding?.part, row)
        expectEqual(moved.props.bend, 24, "its bend kept")
        expectEqual(moved[ChannelProperty.self], Writes.id)
        expectEqual(undoTitle(w.window), "Undo Change Connection")
        editor.undo()
        expectEqual(arrows(editor).first?.props.end.binding?.shapeID, try require(shape(editor, "refunds")).id, "one Undo re-aims it back")
    },
    test("the card lists only the arrows it can change: one leaving a pill of the endpoint on another board is not its line, and its words don't take it out") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        try w.draw(e4)
        try w.draw(stripe)
        let api = try require(shape(editor, "orders API")).id
        let row = try require(rows(editor, "orders API").dropFirst().first?.id)
        let board = BoardID(owner: try require(shape(editor, "payments service")).id)
        // A table on the subboard's board, written by the endpoint on the root: the arrow is there, from a pill for the endpoint.
        _ = try drawnInProcess(#"""
            table "audit" in "payments service" columns: "id uuid pk"
            edge "orders API"."POST /orders/{id}/refunds" -> "audit" channel: writes
            """#, on: editor)
        let far = try require(editor.contents(of: board).shapes.compactMap { $0.typed(as: Arrow.self) }.first, "an arrow on the payments service board, from a pill of the endpoint")
        expectEqual(far[ChannelProperty.self], Writes.id)
        let walk = w.walk()
        editor.selectedShapeIDs = [api]
        editor.beginEditing(api)
        w.window.settle()
        w.lineRows?.go(to: .row(row))
        w.window.settle()
        walk.press(Chord(Key.down, .command))
        let card = try require(w.canvas.cardView as? LineFormView)
        card.go(to: "relations 1")
        w.window.settle()
        expectEqual(card.value(of: "relations 1") ?? "", "", "an arrow on another board is that board's")
        // Writing a line here leaves it be.
        w.type("writes refunds", with: walk)
        walk.press(.up)
        expectEqual(arrows(editor).count, 1, "one arrow on this board, the far one still on its own")
        expect(editor.contents(of: board).shapes.contains { $0.id == far.id }, "the far arrow still there")
    },
    test("calls end on an endpoint's row alone: an edge to a subboard, and an edge from or to a path prefix's header, are refused; ⌘L on a header shakes and opens nothing") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        try w.draw(e4)
        try w.draw(#"""
            api "grouped API" below "orders API" (gap: 80) endpoints: "/v1\nGET /v1/orders"
            subboard "web" right of "grouped API" (gap: 80)
            """#)
        _ = try refusedInProcess(#"edge "orders API"."POST /orders" -> "web" channel: calls"#, on: editor)
        _ = try refusedInProcess(#"edge "grouped API"."/v1" -> "refunds" channel: writes"#, on: editor)
        _ = try refusedInProcess(#"edge "grouped API"."GET /v1/orders" -> "orders API"."/orders" channel: calls"#, on: editor)
        // A subboard calls an endpoint, as any shape with dots does; nothing is called at the subboard.
        _ = try drawnInProcess(#"edge "web" -> "grouped API"."GET /v1/orders" channel: calls"#, on: editor)
        expectEqual(arrows(editor).first?[ChannelProperty.self], Calls.id)
        let grouped = try require(shape(editor, "grouped API"))
        let header = try require(rows(editor, "grouped API").first?.id)
        expect(ConnectPicker(editor: editor, source: ConnectEnd(grouped.id, part: header)) == nil, "a header has nothing to pick for")
        let walk = w.walk()
        editor.selectedShapeIDs = [grouped.id]
        editor.selectItems([AnyHashable(header)], of: grouped.id)
        walk.press(Chord("l", .command))
        expect(editor.connectPicker?.isOpen != true, "no picker opens on a header")
        expect(editor.service(RefusalShake.self)?.isShaking == true, "the shape shakes, as one with nothing to pick for does")
    },
    test("wave 8 and connect 24: draw's calls edge to an endpoint on another board puts its pill where the line from the row is clean, below the API or level with the row, never with the arrow under the pill") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            database "shop" size: 1400x900
            subboard "payments provider" right of "shop"
            """#)
        try w.draw(#"""
            table "orders" in "shop" columns: "id uuid pk\ntotal_cents int"
            table "refunds" in "shop" right of "orders" top level with "orders" columns: "id uuid pk\norder_id uuid → orders.id\namount_cents int"
            api "orders API" in "shop" below "orders" (gap: wide) server: "api.shop.dev/v1 bearer" endpoints: "/orders\nGET /orders/{id}\nPOST /orders/{id}/refunds → 201"
            """#)
        try w.draw(#"api "Stripe API" in "payments provider" server: "api.stripe.com bearer" endpoints: "POST /v1/refunds → 200""#)
        try w.draw(#"edge "orders API"."POST /orders/{id}/refunds" -> "refunds" channel: writes"#)
        try w.draw(#"edge "orders API"."POST /orders/{id}/refunds" -> "Stripe API"."POST /v1/refunds" channel: calls"#)
        let api = try require(shape(editor, "orders API")).id
        let row = try require(rows(editor, "orders API").last?.id)
        let calls = try require(arrows(editor).first { $0[ChannelProperty.self] == Calls.id })
        try expectClean(calls.id, from: api, row: row, in: editor, view: false, "draw's edge")
        // connect new-4: the calls line runs under no label another arrow at the API carries (the writes pill), or it reads as labeled by it.
        if case .level(let cubic, _, _) = try require(editor.arrowGeometry(of: calls.id)).path {
            for other in arrows(editor) where other.id != calls.id {
                guard let label = editor.shapeContext.geometry(of: other.id)?.label else { continue }
                expect(!cubic.flattened().contains { label.insetBy(dx: 1, dy: 1).contains($0) }, "the calls line under another arrow's label \(label)")
            }
        }
        let ids = Set(editor.document.shapes.map(\.id))
        try w.draw(#"edge "orders API"."POST /orders/{id}/refunds" -> "Stripe API"."POST /v1/refunds" channel: calls"#)
        expectEqual(Set(editor.document.shapes.map(\.id)), ids, "drawn again: nothing twice")
    },
    test("connect new-3: the API moved to storefront, the pills standing for refunds and payments land far enough out that each line shows either side of its channel's label, and the labels of the stacked lines don't touch") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"""
            api "orders API" server: "api.shop.dev/v1 bearer" endpoints: "GET /orders/{id}\nPOST /orders/{id}/refunds"
            table "refunds" right of "orders API" (gap: 140) columns: "id uuid pk\namount_cents int"
            table "payments" below "refunds" (gap: 40) columns: "id uuid pk\namount_cents int"
            subboard "storefront" below "orders API" (gap: 120)
            edge "orders API"."POST /orders/{id}/refunds" -> "refunds" channel: writes
            edge "orders API"."POST /orders/{id}/refunds" -> "payments" channel: reads
            """#, on: editor)
        let api = try require(shape(editor, "orders API")), storefront = try require(shape(editor, "storefront"))
        expect(editor.slashCommands?.run("move-to", on: api.id, with: SlashArguments([.shape(storefront.id, label: "storefront")])) ?? false)
        let board = try require(editor.file.board(containing: api.id))
        expect(board != .root, "the API is on storefront's board")
        expect(editor.showBoard(board))
        let start = try require(editor.shapeContext.geometry(of: api.id)?.bounds)
        let channeled = arrows(editor).filter { $0[ChannelProperty.self] != nil }
        expectEqual(channeled.count, 2, "writes and reads kept")
        var labels: [CGRect] = []
        for arrow in channeled {
            let label = try require(editor.shapeContext.geometry(of: arrow.id)?.label, "the channel's pill")
            let pill = try require(editor.shapeContext.geometry(of: try require(arrow.props.end.binding?.shapeID))?.bounds)
            expect(pill.minX - start.maxX >= label.width + 2 * PlacingStyle.labelEndRoom - 1, "room for the label and a line either side: \(pill.minX - start.maxX) for \(label.width)")
            labels.append(label)
        }
        labels.sort { $0.minY < $1.minY }
        // The pills are spaced so the labels halfway along the lines are `labelSpacing` apart; the lines' ends are not exactly at the
        // pills' middles, so a little less: never touching, which the first walk's picture had them.
        expect(labels[1].minY - labels[0].maxY >= PlacingStyle.labelSpacing / 2, "the stacked labels apart: \(labels)")
    },
    test("a side named on a row's end is where its reference goes, whether or not the channel is written: reads from: right, a key's to: left, far or near") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"""
            api "C" endpoints: "GET /a\nGET /b"
            table "t" right of "C" (gap: 200) columns: "id uuid pk"
            table "u" below "t" (gap: 100) columns: "id uuid pk\nt_id uuid"
            subboard "vault" below "C" (gap: 200)
            """#, on: editor)
        _ = try drawnInProcess(#"table "far" in "vault" columns: "id uuid pk""#, on: editor)
        @MainActor func statuses(_ script: String) throws -> [String] {
            ((try drawnInProcess(script, on: editor))["changes"]?.arrayValue ?? []).compactMap { $0["did"]?.stringValue }
        }
        expectEqual(try statuses(#"edge "C"."GET /a" -> "t" channel: reads from: right"#), ["connected"], "on a row, the channel written")
        expectEqual(try statuses(#"edge "C"."GET /b" -> "far" channel: reads from: right via: reference"#), ["created", "connected"], "through a reference")
        expectEqual(try statuses(#"edge "u".t_id -> "t".id channel: foreign-key to: left"#), ["connected"], "a column to a column")
        expectEqual(arrows(editor).compactMap { $0[ChannelProperty.self]?.rawValue }.sorted(), ["foreign-key", "reads", "reads"])
    },
    test("share: names the edge's own start when another arrow of it already goes into a reference for that end: the second row's arrow goes into the first's, and a run again says the same") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"""
            api "C" endpoints: "GET /a\nGET /b"
            table "t" below "C" columns: "id uuid pk"
            """#, on: editor)
        let first = #"edge "C"."GET /a" -> "t" channel: reads via: reference"#, second = #"edge "C"."GET /b" -> "t" channel: reads via: reference share: "C""#
        let none = try refusedInProcess(second, on: editor)
        expectEqual(none.reason, "invalid_value")
        expect(none.message.contains(#""C" has no reference to "t" beside it"#), none.message)
        _ = try drawnInProcess(first, on: editor)
        let ran = try drawnInProcess(second, on: editor)
        let arrow = try require((ran["changes"]?.arrayValue ?? []).first { $0["did"]?.stringValue == "connected" })
        expectEqual(arrow["shared"], true)
        expectEqual(arrow["sharedWith"], "C")
        let pills = editor.document.shapes.filter { $0.kind == Reference.kind }
        expectEqual(pills.count, 1, "one reference")
        expectEqual(arrows(editor).filter { $0.props.end.binding?.shapeID == pills.first?.id }.count, 2, "two arrows into it")
        let again = try drawnInProcess(first + "\n" + second, on: editor)
        let rows = (again["changes"]?.arrayValue ?? []).filter { $0["kind"]?.stringValue == "arrow" }
        expectEqual(rows.compactMap { $0["did"]?.stringValue }, ["unchanged", "unchanged"])
        expectEqual(rows.last?["shared"], true, "a run again says what the first did")
        expectEqual(rows.last?["sharedWith"], "C")
    },
    test("an edge written again with a place moves the reference its own row's arrow runs into, not the other row's; a locked one is refused") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"""
            table "goals" columns: "id uuid pk"
            api "A" right of "goals" (gap: 600) endpoints: "GET /a\nGET /b"
            edge "A"."GET /a" -> "goals" channel: reads via: reference
            edge "A"."GET /b" -> "goals" channel: reads via: reference share: none
            """#, on: editor)
        @MainActor func reference(of row: String) throws -> AnyShapeRecord {
            let api = try require(editor.document.shapes.first { $0.kind == API.kind })
            let part = try require(editor.registry.parts(of: api)?.first { $0.name == row }?.id)
            let arrow = try require(arrows(editor).first { $0.props.start.binding?.part == part })
            return try require(editor.document[try require(arrow.props.end.binding?.shapeID)])
        }
        let first = try reference(of: "GET /a"), other = try reference(of: "GET /b")
        let again = #"edge "A"."GET /a" -> "goals" channel: reads left of "A" (gap: 300)"#
        let rows = (try drawnInProcess(again, on: editor))["changes"]?.arrayValue ?? []
        expectEqual(rows.compactMap { $0["did"]?.stringValue }, ["moved", "unchanged"])
        let api = try require(editor.document.shapes.first { $0.kind == API.kind }?.box), moved = try reference(of: "GET /a")
        expectEqual(moved.id, first.id)
        expectEqual(moved.box?.maxX, api.minX - 300)
        expectEqual(try reference(of: "GET /b"), other)
        editor.transact { $0.update(first.id) { $0[LockedProperty.self] = true } }
        expectEqual(try refusedInProcess(again.replacingOccurrences(of: "300", with: "200"), on: editor).reason, "read_only")
    },
    test("a row deleted takes the reference its arrow was the last into, here and on another board, and says so; one another row's arrow runs into stays; undo brings all back") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"""
            table "orders" columns: "id uuid pk"
            api "C" right of "orders" (gap: 300) endpoints: "GET /old\nGET /keep\nGET /more"
            edge "C"."GET /old" -> "orders" channel: reads via: reference
            edge "C"."GET /keep" -> "orders" channel: reads via: reference share: none
            edge "C"."GET /more" -> "orders" channel: reads via: reference share: "C"
            subboard "Data" below "C"
            """#, on: editor)
        _ = try drawnInProcess(#"""
            table "lines" in "Data" columns: "id uuid pk\norder uuid"
            edge "lines"."order" -> "orders"."id" channel: foreign-key
            """#, on: editor)
        @MainActor func gone(_ script: String) throws -> [String] {
            ((try drawnInProcess(script, on: editor))["changes"]?.arrayValue ?? []).filter { $0["did"]?.stringValue == "deleted" }.compactMap { $0["kind"]?.stringValue }.sorted()
        }
        @MainActor func references() -> Int { ([editor.file.root] + editor.file.children.values).reduce(0) { $0 + $1.shapes.filter { $0.kind == Reference.kind }.count } }
        expectEqual(references(), 3)
        let shared = try require(editor.document.shapes.last { $0.kind == Reference.kind })
        // Two arrows run into one of them: it stays until both rows are gone.
        let rows = arrows(editor).filter { $0.props.end.binding?.shapeID == shared.id }.count == 2 ? ["GET /more", "GET /keep", "GET /old"] : ["GET /more", "GET /old", "GET /keep"]
        expectEqual(try gone("delete \"C\".\"\(rows[0])\""), ["arrow"])
        expectEqual(try gone("delete \"C\".\"\(rows[1])\""), ["arrow", "reference"])
        expectEqual(try gone("delete \"C\".\"\(rows[2])\""), ["arrow", "reference"])
        expectEqual(references(), 1)
        let before = editor.file
        expectEqual(try gone(#"delete "orders"."id""#), ["arrow", "reference"], "the key on Data's board, and its reference there")
        expectEqual(references(), 0)
        editor.undo()
        expectEqual(editor.file, before)
    },
    test("a row deleted takes the arrow that reached it through a reference, with the reference, and leaves none loose; written again on its line, its key goes through one again") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"""
            table "jobs" columns: "id uuid pk"
            table "a" below "jobs" columns: "id uuid pk\njob_id uuid"
            edge "a".job_id -> "jobs".id via: reference
            """#, on: editor)
        let before = editor.file
        @MainActor func gone(_ answer: JSON) -> [String] {
            (answer["changes"]?.arrayValue ?? []).filter { $0["did"]?.stringValue == "deleted" }.compactMap { $0["kind"]?.stringValue }.sorted()
        }
        @MainActor func count(_ kind: ShapeKind) -> Int { editor.document.shapes.filter { $0.kind == kind }.count }
        expectEqual(gone(try drawnInProcess(#"delete "jobs".id"#, on: editor)), ["arrow", "reference"])
        expectEqual(count(Arrow.kind), 0, "no arrow left with a loose end")
        expectEqual(count(Reference.kind), 0)
        editor.undo()
        expectEqual(editor.file, before)
        let again = #"delete "a".job_id\#ntable "a" columns: "job_id bigint → jobs.id""#
        expectEqual(gone(try drawnInProcess(again, on: editor, dryRun: true)), ["arrow", "reference"])
        expectEqual(editor.file, before)
        expectEqual(gone(try drawnInProcess(again, on: editor)), ["arrow", "reference"])
        let key = try require(arrows(editor).first)
        expectEqual(count(Arrow.kind), 1)
        expectEqual(count(Reference.kind), 1)
        expectEqual(editor.document.shapes.first { $0.id == key.props.end.binding?.shapeID }?.kind, Reference.kind)
        editor.undo()
        expectEqual(editor.file, before, "one step")
    },
    test("a row deleted on a board not shown says the arrows on the board shown that reached it through a reference, which the run can't take") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"subboard "Data""#, on: editor)
        _ = try drawnInProcess(#"table "jobs" in "Data" columns: "id uuid pk\nname text""#, on: editor)
        _ = try drawnInProcess(#"table "a" below "Data" columns: "job_id uuid → jobs.id""#, on: editor)
        @MainActor func said(_ script: String) throws -> [String] {
            ((try drawnInProcess(script, on: editor))["warnings"]?.arrayValue ?? []).compactMap { $0["message"]?.stringValue }
        }
        expectEqual(try said(#"delete "jobs".name"#), [])
        expectEqual(try said(#"delete "jobs".id"#), [#"1 arrow at "jobs".id stays, at no row now: it is on the board the window shows, which a run on another board can't change"#])
        expectEqual(arrows(editor).count, 1)
    },
    test("a shape deleted takes the arrows that reach it through references on its board, as it takes lines, with the references that leaves empty; a reference no arrow went into stays, and those on other boards, and the run says how many, of what, and the query that finds them; each is deleted by its id") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        // A line, and two references, one of them shared, and one draw puts there by itself for an end far off.
        _ = try drawnInProcess(#"""
            table "orders" columns: "id uuid pk"
            api "C" right of "orders" (gap: 300) endpoints: "GET /old\nPOST /old"
            api "D" below "C" (gap: 1500) endpoints: "GET /far"
            table "other" below "orders" (gap: 200) columns: "id uuid pk"
            edge "C"."GET /old" -> "orders" channel: reads via: reference
            edge "C"."POST /old" -> "orders" channel: writes via: reference share: true
            edge "D"."GET /far" -> "orders" channel: reads
            edge "C"."GET /old" -> "other" channel: reads
            edge "other" -> "orders"
            subboard "Data" below "C"
            """#, on: editor)
        _ = try drawnInProcess(#"""
            table "lines" in "Data" columns: "id uuid pk\norder uuid"
            edge "lines"."order" -> "orders"."id" channel: foreign-key
            """#, on: editor)
        let orders = try require(shape(editor, "orders")), data = try require(shape(editor, "Data").flatMap { editor.file.subtree(ownedBy: [$0.id]).first })
        func pills(_ document: CanvasDocument) -> [ShapeID] { document.shapes.filter { $0.kind == Reference.kind }.map(\.id) }
        expectEqual(pills(editor.document).count, 2)
        let pointer = editor.add(Reference(frame: CGRect(x: -900, y: 0, width: 160, height: 32), target: ReferenceTarget(id: orders.id, label: "orders")))
        let held = try refusedInProcess("delete #\(pointer)", on: editor)
        expectEqual(held.reason, "invalid_value", "one that stands for a shape is named by that shape")
        let before = editor.document
        let answer = try drawnInProcess(#"delete "orders""#, on: editor)
        let rows = answer["changes"]?.arrayValue ?? [], said = (answer["warnings"]?.arrayValue ?? []).compactMap { $0["message"]?.stringValue }
        expectEqual(rows.filter { $0["did"]?.stringValue == "deleted" && $0["kind"]?.stringValue == "arrow" }.compactMap { $0["via"]?.stringValue }, ["reference", "reference", "reference"])
        expectEqual(arrows(editor).count, 1, "the arrow to another table stays")
        expectEqual(pills(editor.document), [pointer])
        expectEqual(pills(editor.file[data]).count, 1)
        expectEqual(editor.file[data].shapes.filter { $0.kind == Arrow.kind }.count, 1, "and the other board's arrow with its reference")
        expectEqual(said.count, 1)
        expect(said[0].hasPrefix(#"2 references to "orders" now stand for nothing and stay — "#), said[0])
        expect(said[0].contains("query 'reference:not(:edge-to(*, stands-for))' finds them, and delete #<id> takes one"), said[0])
        editor.undo()
        expectEqual(editor.document, before, "one step")
        editor.redo()
        _ = try drawnInProcess("delete #\(pointer)", on: editor)
        expectEqual(pills(editor.document), [])
    },
    test("an endpoint that reads and writes one table has two arrows, each unchanged written again, one named by its channel to delete; through a reference, one reference serves both") {
        @MainActor func board() throws -> CanvasEditor {
            let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
            editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
            _ = try drawnInProcess(#"""
                table "flags"
                api "A" right of "flags" (gap: 300) endpoints: "DELETE /students/{id}"
                subboard "vault" below "A" (gap: 200)
                """#, on: editor)
            _ = try drawnInProcess(#"table "ledger" in "vault""#, on: editor)
            return editor
        }
        let row = #""A"."DELETE /students/{id}""#
        let reads = "edge \(row) -> \"flags\" channel: reads", writes = "edge \(row) -> \"flags\" channel: writes"
        let editor = try board()
        _ = try drawnInProcess(reads, on: editor)
        let ran = try drawnInProcess(writes, on: editor)
        expectEqual((ran["changes"]?.arrayValue ?? []).compactMap { $0["did"]?.stringValue }, ["connected"])
        expectEqual(arrows(editor).compactMap { $0[ChannelProperty.self]?.rawValue }.sorted(), ["reads", "writes"])
        let again = try drawnInProcess(reads + "\n" + writes, on: editor)
        expectEqual((again["changes"]?.arrayValue ?? []).compactMap { $0["did"]?.stringValue }, ["unchanged", "unchanged"])
        let bare = try refusedInProcess("edge \(row) -> \"flags\"", on: editor)
        expectEqual(bare.reason, "ambiguous_edge")
        expect(bare.hint?.contains("channel:") == true, "\(bare.hint ?? "")")
        expectEqual(try refusedInProcess("edge \(row) -> \"flags\" channel: none", on: editor).hint, "write delete edge \(row) -> \"flags\" above this line to replace them",
                    "what it writes already isn't asked of it")
        _ = try drawnInProcess("delete edge \(row) -> \"flags\" channel: reads", on: editor)
        expectEqual(arrows(editor).compactMap { $0[ChannelProperty.self]?.rawValue }, ["writes"])
        // Far, through a reference: reads then writes in two runs, and in one, are two arrows into one reference.
        let far = "edge \(row) -> \"ledger\" channel: reads via: reference", farWrites = "edge \(row) -> \"ledger\" channel: writes via: reference"
        for runs in [[far, farWrites], [far + "\n" + farWrites]] {
            let editor = try board()
            for script in runs { _ = try drawnInProcess(script, on: editor) }
            expectEqual(editor.document.shapes.filter { $0.kind == Reference.kind }.count, 1, "one reference for both: \(runs.count) runs")
            expectEqual(arrows(editor).compactMap { $0[ChannelProperty.self]?.rawValue }.sorted(), ["reads", "writes"])
            let rows = (try drawnInProcess(far + "\n" + farWrites, on: editor)["changes"]?.arrayValue ?? []).compactMap { $0["did"]?.stringValue }
            expectEqual(rows, ["unchanged", "unchanged"], "a run again")
        }
    },
    test("a second channel of a row goes into the first's reference with no via: written, in a run or a later one; where the first is drawn straight it is drawn straight; a run again finds each, its share: said too") {
        @MainActor func board() throws -> CanvasEditor {
            let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
            editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
            _ = try drawnInProcess(#"""
                api "A" endpoints: "PUT /x\nPUT /y"
                table "t" right of "A" (gap: 300) columns: "id uuid pk"
                """#, on: editor)
            return editor
        }
        @MainActor func rows(_ script: String, _ editor: CanvasEditor) throws -> [JSONValue] {
            (try drawnInProcess(script, on: editor)["changes"]?.arrayValue ?? []).filter { $0["kind"]?.stringValue == "arrow" }
        }
        let reads = #"edge "A"."PUT /x" -> "t" channel: reads via: reference"#, writes = #"edge "A"."PUT /x" -> "t" channel: writes"#
        for runs in [[reads, writes], [reads + "\n" + writes]] {
            let editor = try board()
            let second = try require(try runs.map { try rows($0, editor) }.last?.last)
            expectEqual(second["via"], "reference")
            expectEqual(second["shared"], true)
            expectEqual(editor.document.shapes.filter { $0.kind == Reference.kind }.count, 1, "\(runs.count) runs")
            expectEqual(try rows(reads + "\n" + writes, editor).compactMap { $0["did"]?.stringValue }, ["unchanged", "unchanged"])
            expectEqual(try rows(writes + #" share: "A""#, editor).compactMap { $0["did"]?.stringValue }, ["unchanged"], "drawn through one already")
        }
        let editor = try board()
        _ = try rows(#"edge "A"."PUT /y" -> "t" channel: reads"#, editor)
        expectEqual(try rows(#"edge "A"."PUT /y" -> "t" channel: writes"#, editor).last?["via"], nil)
        expectEqual(editor.document.shapes.filter { $0.kind == Reference.kind }.count, 0)
    },
    test("a hint that says to delete an edge between rows names the rows, so it takes no other row's arrow") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"""
            api "A" endpoints: "PUT /x\nPUT /y"
            table "t" right of "A" (gap: 300) columns: "id uuid pk"
            edge "A"."PUT /x" -> "t" channel: reads
            edge "A"."PUT /x" -> "t" channel: writes
            edge "A"."PUT /y" -> "t" channel: reads
            """#, on: editor)
        let pair = #"delete edge "A"."PUT /y" -> "t" above this line"#
        expectEqual(try refusedInProcess(#"edge "A"."PUT /y" -> "t" channel: none"#, on: editor).hint, pair + " to draw it plain, on no channel")
        expectEqual(try refusedInProcess(#"edge "A"."PUT /y" -> "t" via: reference"#, on: editor).hint, "write " + pair + " to draw it through a reference")
        expectEqual(try refusedInProcess(#"edge "A"."PUT /x" -> "t" channel: writes via: reference"#, on: editor).hint,
                    #"write delete edge "A"."PUT /x" -> "t" channel: writes above this line to draw it through a reference"#, "nor the row's reads")
        expectEqual(try refusedInProcess(#"edge "A"."PUT /x" -> "t""#, on: editor).hint,
                    #"write channel: to say which, or delete edge "A"."PUT /x" -> "t" above this line to replace them"#)
        let whole = try refusedInProcess(#"edge "A" -> "t" channel: reads"#, on: editor)
        expect(whole.message.contains("an api has calls ports on its rows"), whole.message)
    },
    test("connect 24: in one script, a clean pill is in the way of a later pill, and of a note the script restates taller afterwards: neither lands on it") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            database "shop" size: 1600x1800
            subboard "payments provider" right of "shop"
            """#)
        try w.draw(#"""
            table "orders" in "shop" columns: "id uuid pk\ntotal_cents int"
            sticky-note "ledger" in "shop" right of "orders" (gap: wide) top level with "orders" size: 260x40
            api "orders API" in "shop" right of "ledger" (gap: 20) top level with "orders" server: "api.shop.dev/v1 bearer" endpoints: "/orders\nGET /orders/{id}\nPOST /orders/{id}/refunds → 201"
            """#)
        try w.draw(#"api "Stripe API" in "payments provider" server: "api.stripe.com bearer" endpoints: "POST /v1/refunds → 200""#)
        try w.draw(#"""
            edge "orders API"."POST /orders/{id}/refunds" -> "Stripe API"."POST /v1/refunds" channel: calls
            edge "orders API" -> "Stripe API"
            sticky-note "ledger" size: 260x900
            """#)
        let pillsOnBoard = editor.document.shapes.filter { $0.kind == Reference.kind }
        expect(pillsOnBoard.count >= 1, "pills were made")
        let shop = try require(shape(editor, "shop")).id
        for record in pillsOnBoard {
            let frame = try require(editor.shapeContext.geometry(of: record.id)?.bounds)
            for other in editor.document.shapes where other.id != record.id && other.id != shop && other.kind != Arrow.kind {
                guard let bounds = editor.shapeContext.geometry(of: other.id)?.bounds else { continue }
                expect(!bounds.intersects(frame), "a pill at \(frame) is on \(other.kind) at \(bounds)")
            }
        }
    },
    test("E7 panels 4 to 7, by the keys: ↑ to the refunds row, ⌘L, ref, ↩ picks refunds, ↩ takes writes, Escape; one Undo the plain arrow, two none") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        // The list the release queues is read off the editor; the window never pops it (its tracking would wait for a person).
        var popped: [(menu: NSMenu, highlighted: NSMenuItem?)] = []
        w.canvas.menuPresenter = { menu, _, highlighted in popped.append((menu, highlighted)) }
        try w.turnKitOn()
        try w.draw(#"""
            api "orders API" endpoints: "GET /orders/{id}\nPOST /orders\nPOST /orders/{id}/refunds"
            table "refunds" right of "orders API" (gap: 140) columns: "id uuid pk\namount_cents int"
            table "orders" below "refunds" (gap: 40) columns: "id uuid pk"
            """#)
        let api = try require(shape(editor, "orders API")).id, refunds = try require(shape(editor, "refunds")).id
        let last = try require(rows(editor, "orders API").last?.id)
        editor.undoHistory.seal()
        let start = editor.document
        let walk = w.walk()
        editor.selectedShapeIDs = [api]
        editor.beginEditing(api)
        w.window.settle()
        w.lineRows?.go(to: .waiting)
        w.window.settle()
        walk.press(.up)
        expectEqual(w.lineRows?.focus, .row(last), "↑: the refunds row")
        walk.press(Chord("l", .command))
        let picker = try require(editor.connectPicker)
        w.type("ref", with: walk)
        let listed = (picker.picker?.list.rows ?? []).compactMap(\.item).map(\.title)
        expectEqual(listed.first, "refunds", "the table first (E7 panel 3): \(listed)")
        expect(!listed.contains("id"), "never a table's column from an endpoint")
        walk.press(.return)
        let arrow = try require(arrows(editor).first)
        expectEqual(arrow.props.end.binding?.shapeID, refunds)
        expectEqual(arrow[ChannelProperty.self], nil, "plain until a pick")
        w.window.settle()
        // connect 13: the list hangs from the arrow, which isn't selected: the API, edited, stays the one selected.
        expectEqual(editor.selectedShapeIDs, [api], "the API still selected (E7 panel 4)")
        expectEqual(editor.editingShapeID, api)
        expectEqual(w.lineRows?.focus, .row(last), "the caret still in the refunds row")
        let (menu, highlighted) = try require(popped.last, "the list popped at the arrow")
        expectEqual(menu.items.map { $0.isSeparatorItem ? "" : $0.title }, ["writes", "reads", "", "Plain arrow"])
        expectEqual(undoTitle(w.window), "Undo Connect")
        // ↩ in the list: the highlighted row, writes.
        expect(highlighted === menu.items.first, "writes highlighted")
        menu.performActionForItem(at: menu.index(of: try require(highlighted)))
        expectEqual(editor.document[arrow.id]?[ChannelProperty.self], Writes.id)
        expectEqual(undoTitle(w.window), "Undo Change Relation")
        expectEqual(editor.selectedShapeIDs, [api], "a pick leaves the selection on the API")
        for _ in 0..<3 where editor.editingShapeID != nil { walk.press(.escape) }
        expectEqual(editor.editingShapeID, nil, "Escape: out of the API")
        expectEqual(editor.selectedShapeIDs, [api], "connect 15: Escape is back on the API, never the arrow (E7 panel 4)")
        expectEqual(editor.adornmentFrames(of: arrow.id).map(\.label.text), ["writes"], "the writes pill on its line (E7 panel 4)")
        editor.undo()
        expectEqual(editor.document[arrow.id]?[ChannelProperty.self], nil, "one Undo: the plain arrow")
        editor.undo()
        expectEqual(editor.document, start, "two: none")
    },
    test("⌘L lists an endpoint taken out of its API by its name and by its method and path, from an API's endpoint row and from a subboard: its row, which is what calls end on (the @ picker lists it once, ⌘L's list its row)") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            api "orders API" endpoints: "GET /orders"
            subboard "web" below "orders API" (gap: 120)
            """#)
        let named = editor.add(StandaloneEndpoint(frame: CGRect(x: 600, y: 0, width: 420, height: 44),
                                                  endpoint: Endpoint(method: "POST", path: "/orders/{id}/refunds", name: "createRefund")))
        let row = try require(editor.document[named]?.typed(as: StandaloneEndpoint.self)?.props.endpoint.id)
        let orders = try require(shape(editor, "orders API")), web = try require(shape(editor, "web"))
        let ends = [("an endpoint row", ConnectEnd(orders.id, part: try require(rows(editor, "orders API").first?.id))), ("a subboard", ConnectEnd(web.id))]
        for (what, source) in ends {
            let picker = try require(ConnectPicker(editor: editor, source: source), what)
            for query in ["createRefund", "POST /orders/{id}/refunds"] {
                picker.setQuery(query)
                let found = picker.rows.compactMap { row -> PartAddress? in if case .shape(let choice, _) = row { return choice.candidate.address } else { return nil } }
                expectEqual(found, [PartAddress(named, part: row)], "\(what): \(query) lists the endpoint's row, once")
            }
        }
    },
    test("the @ picker lists an API's only endpoint beside the API when both match: an endpoint of an API is not an endpoint of its own") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            api "orders API" endpoints: "GET /orders"
            """#)
        let api = try require(shape(editor, "orders API")).id
        let only = try require(rows(editor, "orders API").first?.id)
        let mentions = try require(editor.mentions)
        let listed = mentions.candidates(matching: "orders", in: AnyMentionable.self, for: nil, listingParts: { _ in true }, ownRows: .row).matches.map(\.address)
        expect(listed.contains(PartAddress(api)), "the API: \(listed)")
        expect(listed.contains(PartAddress(api, part: only)), "and its endpoint: \(listed)")
    },
    test("a column cut on the root and pasted into a table on another board brings its key back through a pill for the table it references, the column on the binding") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        // The list the release queues is read off the editor; the window never pops it (its tracking would wait for a person).
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        _ = try drawnInProcess(#"""
            table "customers" columns: "id uuid pk\nemail text unique"
            table "orders" right of "customers" (gap: 140) columns: "id uuid pk\ncustomer_id uuid → customers.id"
            subboard "billing" below "customers" (gap: 200)
            """#, on: editor)
        _ = try drawnInProcess(#"table "invoices" in "billing" columns: "id uuid pk""#, on: editor)
        let customers = try require(shape(editor, "customers")?.typed(as: DatabaseTable.self))
        let orders = try require(shape(editor, "orders")?.typed(as: DatabaseTable.self))
        let billing = BoardID(owner: try require(shape(editor, "billing")).id)
        editor.undoHistory.seal()
        let walk = w.walk()
        editor.selectedShapeIDs = [orders.id]
        editor.selectItems([AnyHashable(orders.props.columns[1].id)], of: orders.id)
        walk.press(Chord("x", .command))
        expectEqual(undoTitle(w.window), "Undo Cut Column and 1 Arrow")
        expect(editor.showBoard(billing))
        w.window.makeFirstResponder(w.canvas)
        let invoices = try require(editor.document.shapes.first { $0[TitleProperty.self] == "invoices" }?.typed(as: DatabaseTable.self))
        editor.selectedShapeIDs = [invoices.id]
        editor.selectItems([AnyHashable(invoices.props.columns[0].id)], of: invoices.id)
        walk.press(Chord("v", .command))
        expectEqual(editor.document[invoices.id]?.typed(as: DatabaseTable.self)?.props.columns.map(\.name), ["id", "customer_id"])
        let key = try require(arrows(editor).first { $0[ChannelProperty.self] == ForeignKey.id }, "the key came back")
        let pill = try require(editor.document[try require(key.props.end.binding?.shapeID)]?.typed(as: Reference.self))
        expectEqual(pill.props.target?.id, customers.id, "through a pill for customers")
        expectEqual(key.props.end.binding?.part, customers.props.columns[0].id, "on customers.id")
        expectEqual(undoTitle(w.window), "Undo Paste Column")
        // The column is new in the step that puts its pill down: the pill is landed by the row as the step leaves it.
        let pasted = try require(editor.document[invoices.id]?.typed(as: DatabaseTable.self)?.props.columns.last?.id)
        try expectClean(key.id, from: invoices.id, row: pasted, in: editor, "rows pasted on another board")
    },
    test("an endpoint cut on the root and pasted into an API on another board brings its calls arrow back through a pill for the endpoint it calls") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        // The list the release queues is read off the editor; the window never pops it (its tracking would wait for a person).
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        _ = try drawnInProcess(#"""
            api "orders API" endpoints: "POST /orders"
            api "storefront API" right of "orders API" (gap: 140) endpoints: "GET /checkout\nGET /cart"
            edge "storefront API"."GET /checkout" -> "orders API"."POST /orders" channel: calls
            subboard "web" below "orders API" (gap: 200)
            """#, on: editor)
        _ = try drawnInProcess(#"api "web API" in "web" endpoints: "GET /home""#, on: editor)
        let orders = try require(shape(editor, "orders API")?.typed(as: API.self))
        let storefront = try require(shape(editor, "storefront API")?.typed(as: API.self))
        let web = BoardID(owner: try require(shape(editor, "web")).id)
        expectEqual(arrows(editor).first?[ChannelProperty.self], Calls.id, "drawn on calls")
        editor.undoHistory.seal()
        let walk = w.walk()
        editor.selectedShapeIDs = [storefront.id]
        editor.selectItems([AnyHashable(storefront.props.endpoints[0].id)], of: storefront.id)
        walk.press(Chord("x", .command))
        expect(editor.showBoard(web))
        w.window.makeFirstResponder(w.canvas)
        let target = try require(editor.document.shapes.first { $0[TitleProperty.self] == "web API" }?.typed(as: API.self))
        editor.selectedShapeIDs = [target.id]
        editor.selectItems([AnyHashable(target.props.endpoints[0].id)], of: target.id)
        walk.press(Chord("v", .command))
        let call = try require(arrows(editor).first { $0[ChannelProperty.self] == Calls.id }, "the call came back")
        let pill = try require(editor.document[try require(call.props.end.binding?.shapeID)]?.typed(as: Reference.self))
        expectEqual(pill.props.target?.id, orders.id)
        expectEqual(pill.props.target?.row, orders.props.endpoints[0].id, "a pill for POST /orders itself")
        expect(!undoTitle(w.window).contains("left out"))
        let pasted = try require(editor.document[target.id]?.typed(as: API.self)?.props.endpoints.last?.id)
        try expectClean(call.id, from: target.id, row: pasted, in: editor, "an endpoint pasted on another board")
    },
    test("an endpoint cut on the root and pasted on its own (nothing selected) on another board stands alone there (K16: an endpoint of its own) with its calls arrow through a pill, nothing left out") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        _ = try drawnInProcess(#"""
            api "orders API" endpoints: "POST /orders"
            api "storefront API" right of "orders API" (gap: 140) endpoints: "GET /checkout\nGET /cart"
            edge "storefront API"."GET /checkout" -> "orders API"."POST /orders" channel: calls
            subboard "web" below "orders API" (gap: 200)
            """#, on: editor)
        let orders = try require(shape(editor, "orders API")?.typed(as: API.self))
        let storefront = try require(shape(editor, "storefront API")?.typed(as: API.self))
        let web = BoardID(owner: try require(shape(editor, "web")).id)
        editor.undoHistory.seal()
        let walk = w.walk()
        editor.selectedShapeIDs = [storefront.id]
        editor.selectItems([AnyHashable(storefront.props.endpoints[0].id)], of: storefront.id)
        walk.press(Chord("x", .command))
        expect(editor.showBoard(web))
        w.window.makeFirstResponder(w.canvas)
        editor.selectedShapeIDs = []
        walk.press(Chord("v", .command))
        let made = try require(editor.document.shapes.first { $0.typed(as: StandaloneEndpoint.self) != nil }, "the endpoint landed as an endpoint of its own")
        expectEqual(undoTitle(w.window), "Undo Take Out Endpoint")
        let call = try require(arrows(editor).first { $0[ChannelProperty.self] == Calls.id }, "the call came back")
        expectEqual(call.props.start.binding?.shapeID, made.id)
        let pill = try require(editor.document[try require(call.props.end.binding?.shapeID)]?.typed(as: Reference.self))
        expectEqual(pill.props.target?.id, orders.id)
        expectEqual(pill.props.target?.row, orders.props.endpoints[0].id, "a pill for POST /orders itself")
        expect(!undoTitle(w.window).contains("left out"), "nothing left out: \(undoTitle(w.window))")
    },
])
