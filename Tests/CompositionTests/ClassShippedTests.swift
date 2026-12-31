import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import Connections
import DetailPanel
import Draw
import Engineering
import Find
import Geometry
import LanguageModels
import LineRows
import Locking
import Mentions
import Neighbors
import Selection
import ShippedTesting
import SlashCommands
import StickyNotes
import TestKit
import TextEditing
import Titles
import Topology

// Classes, shipped: a request written down its whole length by the keys, each thing named before it's there (C2: `RefundsService.create`
// ↩, its arguments, `PaymentsGateway.refund` ↩, `refunds` ↩), one step each; the same with the pointer, a drag let go on empty board
// (C3); a method made in a class that's there, on this board and on another; and what isn't offered.

@MainActor private func arrows(_ editor: CanvasEditor) -> [ShapeRecord<Arrow>] { editor.document.shapes.compactMap { $0.typed(as: Arrow.self) } }

@MainActor private func shape(_ editor: CanvasEditor, _ title: String) -> AnyShapeRecord? {
    editor.document.shapes.first { $0[TitleProperty.self] == title }
}

@MainActor private func methods(_ editor: CanvasEditor, _ title: String) -> [String] {
    editor.file.everyBoard.lazy.compactMap { board in editor.file[board].shapes.first { $0[TitleProperty.self] == title && $0.kind == CodeClass.kind } }.first?
        .typed(as: CodeClass.self)?.props.methods.map(MethodGrammar.print) ?? []
}

/// Each arrow of the board shown as `from.row -> to.row channel`, by the names now, through pills.
@MainActor private func joined(_ editor: CanvasEditor) -> [String] {
    arrows(editor).map { arrow in
        @MainActor func said(_ binding: ArrowBinding?) -> String {
            guard let binding else { return "?" }
            let id = editor.topology?.directTarget(of: binding.shapeID) ?? binding.shapeID
            let record = editor.shape(inFile: id), part = binding.part ?? editor.topology?.directPart(of: binding.shapeID)
            let row = part.flatMap { part in record.flatMap { editor.registry.parts(of: $0)?.first { $0.id == part }?.name } }
            return (record.flatMap { editor.registry.title(of: $0) } ?? "?") + (row.map { ".\($0)" } ?? "")
        }
        return "\(said(arrow.props.start.binding)) -> \(said(arrow.props.end.binding)) \(arrow[ChannelProperty.self]?.rawValue ?? "plain")"
    }.sorted()
}

/// What ⌘L's list says, a line each: its words, and what follows them.
@MainActor private func listed(_ editor: CanvasEditor) -> [String] {
    (editor.connectPicker?.picker?.list.rows ?? []).map { row in
        switch row {
        case .item(let item): item.title + (item.detail.map { " | \($0)" } ?? "")
        case .empty(let words): "(\(words))"
        case .header(let words): "[\(words)]"
        }
    }
}

/// The middle of a row of a shape of the board shown, or of where a connection to the shape as a whole meets it.
@MainActor private func level(_ editor: CanvasEditor, _ title: String, _ row: String? = nil) throws -> CGFloat {
    let record = try require(shape(editor, title)), geometry = try require(editor.shapeContext.geometry(of: record.id))
    guard let row else { return try require(geometry.entries.first).point.y }
    let part = try require(editor.registry.parts(of: record)?.first { $0.name == row }?.id, "\(title).\(row)")
    return try require(geometry.parts.frame(part)).rect.midY
}

@MainActor let classShippedTests = Suite("Classes, shipped", [
    test("a request named before it's there, by the keys (C2): from an endpoint RefundsService.create ↩ makes the class, its method and the call, the caret on the method; then PaymentsGateway.refund, then refunds, each one step") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        var popped: [(menu: NSMenu, point: CGPoint)] = []
        w.canvas.menuPresenter = { menu, point, _ in popped.append((menu, point)) }
        try w.turnKitOn()
        let walk = w.walk()
        walk.press(Chord("/"))
        w.type("api orders", with: walk)
        walk.press(.return)
        w.type("POST /orders/{id}/refunds", with: walk)
        // ⌘L on the row as it's typed: nothing is called so yet, so the one line is what a Return would make.
        walk.press(Chord("l", .command))
        expectEqual(listed(editor), ["New class", "New table", "New API"], "nothing on the board: what could be next, unnamed")
        w.type("RefundsService.create", with: walk)
        expectEqual(listed(editor), ["New class RefundsService | with create"])
        walk.press(.return)
        w.window.settle()
        expectEqual(undoTitle(w.window), "Undo New Class")
        expectEqual(joined(editor), ["orders.POST /orders/{id}/refunds -> RefundsService.create calls"])
        let service = try require(shape(editor, "RefundsService"))
        expectEqual(editor.editingShapeID, service.id, "the class is edited")
        expectEqual(w.line?.string, "create", "at its method")
        expectEqual(w.line?.selectedRange(), NSRange(location: 6, length: 0), "the caret at its end")
        expect(abs(try level(editor, "orders", "POST /orders/{id}/refunds") - level(editor, "RefundsService", "create")) < 0.5, "level with the endpoint")
        expect(popped.isEmpty, "a call is a call: nothing to ask")
        // On with what it takes, and the next thing it calls.
        w.type("(order, amount) -> Refund", with: walk)
        walk.press(Chord("l", .command))
        expectEqual(methods(editor, "RefundsService"), ["create(order, amount) → Refund"], "⌘L writes the line first")
        w.type("PaymentsGateway.refund(charge)", with: walk)
        expectEqual(listed(editor), ["New class PaymentsGateway | with refund"])
        walk.press(.return)
        w.window.settle()
        expectEqual(w.line?.string, "refund(charge)")
        expect(abs(try level(editor, "RefundsService", "create") - level(editor, "PaymentsGateway", "refund")) < 0.5, "the chain runs level")
        let gateway = try require(editor.shapeContext.frame(of: try require(shape(editor, "PaymentsGateway")).id))
        expect(gateway.minX > (editor.shapeContext.frame(of: service.id)?.maxX ?? .infinity), "to the right of what calls it")
        expect(editor.clearView.contains(editor.cameraTarget.toView(gateway)), "in view")
        // Back on create, the table it writes: made below the gateway, on one edge with it, and the caret is back on create.
        try w.editMethod("RefundsService", "create")
        walk.press(Chord("l", .command))
        w.type("refunds", with: walk)
        let offered = listed(editor)
        expectEqual(offered.filter { $0.hasPrefix("New") }, ["New table refunds", "New class refunds", "New API refunds", "New database refunds"], "a plural: a table first")
        expectEqual(offered.first, "New table refunds", "the whole of what's typed, before what has the word")
        expectEqual(offered.dropFirst().first, "POST /orders/{id}/refunds | orders")
        walk.press(.return)
        w.window.settle()
        expectEqual(undoTitle(w.window), "Undo New Table")
        let table = try require(editor.shapeContext.frame(of: try require(shape(editor, "refunds")).id))
        expectEqual(table.minX, gateway.minX, "on one edge with the gateway")
        expect(table.minY > gateway.maxY + 60, "under it: \(table) \(gateway)")
        let list = try require(popped.last, "a table is written or read")
        expectEqual(list.menu.items.map { $0.isSeparatorItem ? "" : $0.title }, ["writes", "reads", "", "Plain arrow"])
        let written = try require(arrows(editor).first { $0[ChannelProperty.self] == nil }?.id)
        let line = try require(editor.shapeContext.geometry(of: written)?.bounds)
        expectEqual(editor.camera, editor.cameraTarget, "the board at rest under the list, where it was headed")
        expect(editor.camera.toView(line).insetBy(dx: -2, dy: -2).contains(list.point), "the list hangs from the arrow: \(list.point)")
        expect(editor.clearView.contains(editor.camera.toView(table)), "with the table in view")
        expectEqual(w.line?.string, "create(order, amount) → Refund", "the caret back on the method, for what it does next")
        expectEqual(joined(editor), ["RefundsService.create -> PaymentsGateway.refund calls", "RefundsService.create -> refunds plain",
                                     "orders.POST /orders/{id}/refunds -> RefundsService.create calls"])
        // Each thing made was one step.
        walk.press(.escape)
        editor.undo()
        expectEqual(shape(editor, "refunds")?.id, nil, "one Undo: the table and its arrow")
        expectEqual(arrows(editor).count, 2)
        editor.undo()
        expectEqual(shape(editor, "PaymentsGateway")?.id, nil)
        editor.undo()
        expectEqual(methods(editor, "RefundsService"), ["create"], "its arguments")
        editor.undo()
        expectEqual(shape(editor, "RefundsService")?.id, nil)
        expect(arrows(editor).isEmpty)
    },
    test("the same with the pointer (C3): a drag from a method's dot let go on empty board opens the list there, the arrow still drawn; SendReceiptJob.perform ↩ puts the job where it was let go, one step; Escape leaves the board as it was") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(services)
        let walk = w.walk(), start = editor.document, service = try require(shape(editor, "RefundsService"))
        let row = try w.rowRect(0, of: service.id), dot = CGPoint(x: row.maxX + 12, y: row.midY), point = CGPoint(x: row.maxX + 180, y: row.midY + 190)
        @MainActor func letGo(at end: CGPoint) {
            w.move(to: editor.camera.toView(CGPoint(x: row.midX, y: row.midY)))
            w.mouseDrag(from: dot, to: end)
        }
        letGo(at: point)
        let picker = try require(editor.connectPicker)
        expect(picker.isOpen, "the list opens where it was let go")
        expectEqual(listed(editor).prefix(3).map { $0 }, ["New class", "New table", "New API"], "what's next first, more likely new than there")
        expectEqual(editor.document, start, "nothing on the board yet")
        let ghost = try require(editor.card?.ghosts().first?.typed(as: Arrow.self))
        expectEqual(ghost.props.start.binding?.part, editor.registry.parts(of: service)?.first?.id, "the arrow still drawn from the method")
        let anchor = try require(editor.card?.anchor)
        expect(anchor.contains(point), "the list hangs under the arrow's head: \(anchor)")
        // Drawn: ink along the arrow, over empty board.
        let rep = renderBitmap(editor, size: CGSize(width: 1400, height: 900), afterSettling: w)
        expect(hasInk(rep, near: CGPoint(x: point.x - 4, y: point.y), camera: editor.camera), "ink at its head")
        walk.press(.escape)
        expect(!picker.isOpen && editor.card == nil)
        expectEqual(editor.document, start, "Escape: as it was")
        letGo(at: point)
        w.type("SendReceiptJob.perform", with: walk)
        expectEqual(listed(editor), ["New class SendReceiptJob | with perform"])
        walk.press(.return)
        w.window.settle()
        expectEqual(undoTitle(w.window), "Undo New Class")
        expectEqual(joined(editor), ["RefundsService.create -> SendReceiptJob.perform calls"])
        let job = try require(editor.shapeContext.frame(of: try require(shape(editor, "SendReceiptJob")).id))
        expect(abs(job.minX - point.x) < 1, "its near side where the arrow was let go: \(job)")
        expect(abs(try level(editor, "SendReceiptJob", "perform") - point.y) < 1, "its method level with it")
        expectEqual(w.line?.string, "perform")
        walk.press(.escape)
        editor.undo()
        expectEqual(editor.document, start, "one Undo")
        // Escape while the arrow is dragged, then let go: given up too.
        w.move(to: editor.camera.toView(CGPoint(x: row.midX, y: row.midY)))
        w.mouseDrag(from: dot, to: point, releasing: false)
        walk.press(.escape)
        w.mouseUp(at: point)
        expect(!picker.isOpen && editor.document == start, "Escape in the drag, then the release: nothing")
        // Given up: let go by the dot, or on the class itself.
        for end in [CGPoint(x: dot.x + 20, y: dot.y + 6), CGPoint(x: row.midX, y: row.maxY + 6)] {
            letGo(at: end)
            expect(!picker.isOpen, "a drag let go at \(end) is one given up")
            expectEqual(editor.document, start)
        }
    },
    test("a class that's there takes the method: New method cancel in RefundsService, one step with its arrow; on another board through a pill for it, the caret staying where it was") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(services)
        try w.draw(#"class "Ledger" in "billing" methods: "balance""#)
        let walk = w.walk(), start = editor.file
        try w.editEndpoint("orders API", "POST /orders/{id}/cancel")
        walk.press(Chord("l", .command))
        w.type("RefundsService.cancel", with: walk)
        expectEqual(listed(editor), ["New method cancel | in RefundsService"])
        walk.press(.return)
        w.window.settle()
        expectEqual(undoTitle(w.window), "Undo New Method")
        expectEqual(methods(editor, "RefundsService"), ["create(order, amount) → Refund", "cancel"])
        expectEqual(joined(editor), ["orders API.POST /orders/{id}/cancel -> RefundsService.cancel calls"])
        expectEqual(w.line?.string, "cancel", "its line, for what it takes")
        // What is there by that name is what's listed, and nothing more is offered for it.
        walk.press(Chord("l", .command))
        w.type("RefundsService.create", with: walk)
        expectEqual(listed(editor), ["create | RefundsService"])
        walk.press(.escape)
        w.type("(refund)", with: walk)
        walk.press(Chord("l", .command))
        // On another board: the method is put in the class there, and the call goes to it through a pill here.
        w.type("Ledger.post(entry)", with: walk)
        expectEqual(listed(editor), ["New method post | in Ledger"])
        walk.press(.return)
        w.window.settle()
        expectEqual(methods(editor, "Ledger"), ["balance", "post(entry)"])
        expect(joined(editor).contains("RefundsService.cancel -> Ledger.post calls"), "\(joined(editor))")
        expectEqual(w.line?.string, "cancel(refund)", "still on cancel: Ledger is on another board")
        walk.press(.escape)
        editor.undo()
        expectEqual(methods(editor, "Ledger"), ["balance"], "one Undo takes the method there with the arrow here")
        expectEqual(arrows(editor).count, 1)
        editor.undo()
        editor.undo()
        expectEqual(editor.file, start)
    },
    test("an API or an endpoint of one is named the same way; what is there, locked or a table's isn't offered again; with the kit off, and from a note, nothing is") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(services + "\n" + #"""
            table "orders" below "RefundsService" (gap: 160) columns: "id uuid pk\ntotal int"
            sticky-note "Plan" left of "orders API" text: "Refunds"
            """#)
        @MainActor func offered(_ words: String, from title: String, _ row: String? = nil) throws -> [String] {
            let record = try require(shape(editor, title))
            let part = try row.map { row in try require(editor.registry.parts(of: record)?.first { $0.name == row }?.id) }
            let picker = try require(ConnectPicker(editor: editor, source: ConnectEnd(record.id, part: part)))
            picker.setQuery(words)
            return picker.list.rows.compactMap(\.item).filter(\.isAction).map { $0.title + ($0.detail.map { " | \($0)" } ?? "") }
        }
        expectEqual(try offered("Stripe API.POST /v1/refunds", from: "RefundsService", "create"), ["New API Stripe API | with POST /v1/refunds"])
        expectEqual(try offered("orders API.get /orders", from: "RefundsService", "create"), ["New endpoint GET /orders | in orders API"])
        expectEqual(try offered("orders API.POST /orders/{id}/refunds", from: "RefundsService", "create"), [], "it's there")
        expectEqual(try offered("Stripe API", from: "RefundsService", "create"), ["New API Stripe API", "New class Stripe API", "New table Stripe API", "New database Stripe API"])
        expectEqual(try offered("validate(order)", from: "RefundsService", "create"), ["New method validate | in RefundsService"], "a call with no name before it: its own class's")
        expectEqual(try offered("orders.total", from: "RefundsService", "create"), [], "a table's column, no class's method")
        expectEqual(try offered("orders", from: "RefundsService", "create"), ["New class orders", "New database orders"], "the table is there")
        expectEqual(try offered("customers", from: "orders", "id"), ["New table customers", "New class customers", "New API customers", "New database customers"], "from a table, a table")
        expectEqual(try offered("RefundsService.create", from: "orders API", "POST /orders/{id}/cancel"), [])
        expectEqual(try offered("Anything", from: "Plan"), [], "a note's list says what's there")
        editor.lock([try require(shape(editor, "RefundsService")).id])
        expectEqual(try offered("RefundsService.cancel", from: "orders API", "POST /orders/{id}/cancel"), [], "locked: it takes no method")
        editor.turn(EngineeringKit.self, on: false)
        expectEqual(try offered("PaymentsGateway", from: "orders API", "POST /orders/{id}/cancel"), [], "the kit off")
        // A note's drag let go on nothing is as it was: nothing.
        let note = try require(editor.shapeContext.frame(of: try require(shape(editor, "Plan")).id))
        editor.turn(EngineeringKit.self, on: true)
        let before = editor.document
        w.move(to: editor.camera.toView(CGPoint(x: note.midX, y: note.midY)))
        w.mouseDrag(from: CGPoint(x: note.midX, y: note.maxY + 12), to: CGPoint(x: note.midX, y: note.maxY + 200))
        expect(editor.connectPicker?.isOpen == false)
        expectEqual(editor.document, before)
    },
    test("the list's order: what says each word typed, then what could be made, set off by lines, then what has only the letters; the highlight stays on its line as the board changes") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(services + "\n" + #"class "ReportFunnelData" below "RefundsService" (gap: 160) methods: "load""#)
        let walk = w.walk()
        try w.editEndpoint("orders API", "POST /orders/{id}/cancel")
        walk.press(Chord("l", .command))
        w.type("refund", with: walk)
        let order = listed(editor)
        expectEqual(order, ["RefundsService", "POST /orders/{id}/refunds | orders API", "New class refund", "New table refund", "New API refund", "New database refund", "ReportFunnelData"])
        let lines = try require(editor.connectPicker?.picker?.list.rows.compactMap(\.item))
        expectEqual(lines.filter(\.separated).map(\.title), ["New class refund", "ReportFunnelData"], "a line over each run")
        // A commit from elsewhere (an agent's) lists again: the highlight stays on what it was on.
        for _ in 0..<2 { walk.press(.down) }
        _ = try drawnInProcess(#"class "RefundPolicy" above "RefundsService" (gap: 200)"#, on: editor)
        w.window.settle()
        let list = try require(editor.connectPicker?.picker?.list)
        expect(listed(editor).contains("RefundPolicy"))
        expectEqual(list.highlighted.flatMap { list.rows[$0].item?.title }, "New class refund")
        walk.press(.return)
        w.window.settle()
        expectEqual(undoTitle(w.window), "Undo New Class")
        expectEqual(joined(editor), ["orders API.POST /orders/{id}/cancel -> refund calls"])
    },
    test("a class's other names find it in the command bar whole, begun or with a typo, and not by a word that is only like one") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        try w.turnKitOn()
        let editor = w.editor
        editor.selection = editor.add(StickyNote(frame: CGRect(x: 0, y: 0, width: 200, height: 200), text: ""))
        @MainActor func listed(_ typed: String) -> [String] {
            w.window.makeFirstResponder(w.canvas)
            w.window.type("/" + typed)
            defer { w.window.pressEscape(); w.window.pressEscape() }
            return editor.slashBar?.typing?.picker?.listed.map(\.name) ?? []
        }
        for typed in ["serv", "controller", "controler", "modle", "jobs"] { expectEqual(listed(typed), ["class"], typed) }
        expectEqual(listed("move"), ["move-to", "move-near"])
        for typed in ["word", "core"] { expect(!listed(typed).contains("class"), typed) }
    },
    test("what's typed whole comes before what only begins with it: a call is of the thing called exactly so, a model's name isn't its controller's, and a word that is only a fragment is a search") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(shop)
        @MainActor func rows(_ words: String, from title: String = "Orders::Place", _ row: String? = "call") throws -> [String] { try listedRows(editor, words, from: title, row) }
        for (words, made, with, next) in [("Order.create", "New class Order", "create", "create | OrdersController"), ("Order.find", "New class Order", "find", "find | OrdersController"),
                                          ("Refund.create!", "New class Refund", "create!", "create | RefundsController")] {
            let list = try rows(words)
            expectEqual(list.first, "\(made) | with \(with)", words)
            expectEqual(list.dropFirst().first, next, words)
        }
        for words in ["OrdersController.create", "OrdersController.cre", "orderscontroller.create", "OrdersController::create(x)"] {
            expectEqual(try rows(words).first, "create | OrdersController", words)
        }
        expectEqual(try rows("OrdersController.create(").first, "create | OrdersController")
        expectEqual(try rows("OrdersController.cre(x)").first, "New method cre | in OrdersController", "a finished call: only a row called so is of it")
        expectEqual(try rows("OrdersController.destroy").first, "New method destroy | in OrdersController")
        expectEqual(try rows("Order").first, "New class Order")
        expectEqual(try rows("Refund").first, "New class Refund")
        expectEqual(try rows("orders").first, "New table orders")
        expectEqual(try rows("refunds").first, "New table refunds")
        expectEqual(try rows("Order").dropFirst().first, "OrdersController", "what is there follows")
        for words in ["ord", "Ord", "ref", "pay", "Pay", "order"] {
            let list = try rows(words)
            expect(list.first?.hasPrefix("New") == false, "\(words) is a search: \(list)")
        }
        expectEqual(try rows("Stripe").first, "Stripe API")
        expectEqual(try rows("Stripe.POST /v1/refunds").first, "POST /v1/refunds | Stripe API")
        expectEqual(try rows("create()").first, "New method create | in Orders::Place", "a call of its own is of the class it's typed in")
        expectEqual(try rows("create()", from: "OrdersController", "find").first, "create | OrdersController")
        for words in ["OrdersCon.create", "Pay.charge"] {
            let list = try rows(words)
            expect(list.first?.hasPrefix("New") == false, "\(words) is a search: \(list)")
        }
        expectEqual(try rows("create(order)", from: "Shop", "POST /orders").first?.hasPrefix("create | "), true, "a call on nothing named, from an endpoint: what's there called so")
        // One word that only begins as the name does is no reason to take the name for a search, where another has it whole.
        try w.draw(#"""
            class "UsersController" below "PaymentsGateway" (gap: 160) methods: "create"
            class "Accounts" right of "UsersController" (gap: 160) methods: "username"
            class "Pay" below "UsersController" (gap: 160)
            """#)
        expectEqual(try rows("User").first, "New class User")
        expectEqual(try rows("Pay.charge").first, "New method charge | in Pay", "Pay is there, so the call is its")
    },
    test("with a class Order there, Order is it and Order.fi its find; with nothing like them there a name's look says what it is, and a database is offered last, or first where the name says so") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(shop + "\n" + #"class "Order" below "Orders::Place" (gap: 160) methods: "find""#)
        @MainActor func rows(_ words: String, from title: String = "Orders::Place", _ row: String? = "call") throws -> [String] { try listedRows(editor, words, from: title, row) }
        expectEqual(try rows("Order").first, "Order")
        expectEqual(try rows("Order.create").first, "New method create | in Order")
        expectEqual(try rows("Order.fi").first, "find | Method · Order")
        expectEqual(try rows("Order.fi(x)").first, "New method fi | in Order")
        expectEqual(try rows("Order.find").first, "find | Method · Order")
        let w2 = try EmptyBoardWindow()
        defer { w2.board.close() }
        try w2.turnKitOn()
        try w2.draw(#"class "Caller" methods: "call""#)
        @MainActor func bare(_ words: String) throws -> [String] { try listedRows(w2.editor, words, from: "Caller", "call") }
        for words in ["stripe", "queue"] { expectEqual(try bare(words).first, "New class \(words)", words) }
        for words in ["order_items", "users"] { expectEqual(try bare(words).first, "New table \(words)", words) }
        for words in ["Postgres", "orders db"] { expectEqual(try bare(words).first, "New database \(words)", words) }
        expectEqual(try bare("OrdersDashboard"), ["New class OrdersDashboard", "New table OrdersDashboard", "New API OrdersDashboard", "New database OrdersDashboard"])
        expectEqual(try bare("").count, 3, "nothing typed: no database")
    },
    test("Order.create ↩ from a method makes the class and joins it, one Undo; orders ↩ makes the table; orders db ↩ a database, by a plain arrow") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        var popped: [NSMenu] = []
        w.canvas.menuPresenter = { menu, _, _ in popped.append(menu) }
        try w.turnKitOn()
        try w.draw(shop)
        let walk = w.walk()
        for (words, title, step) in [("Order.create", "Order", "Undo New Class"), ("orders", "orders", "Undo New Table"), ("orders db", "orders db", "Undo New Database")] {
            try w.editMethod("Orders::Place", "call")
            walk.press(Chord("l", .command))
            w.type(words, with: walk)
            walk.press(.return)
            w.window.settle()
            expectEqual(undoTitle(w.window), step, words)
            expect(shape(editor, title) != nil, "\(title) is made")
            expect(joined(editor).contains { $0.hasPrefix("Orders::Place.call -> ") && $0.contains(title) }, "\(words): \(joined(editor))")
            walk.press(.escape)
            if words == "orders db" { expect(popped.count <= 1, "a database is joined plainly, nothing to ask") }
            editor.undo()
            expectEqual(shape(editor, title)?.id, nil, "one Undo takes it and its arrow")
        }
    },
    test("with nothing typed, New table ↩ puts one down with the caret in its name, the list of what the arrow means done with first; New class the same") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        w.canvas.menuPresenter = { menu, _, _ in menu.performActionForItem(at: 0) }
        try w.turnKitOn()
        try w.draw(services)
        let walk = w.walk(), api = try require(shape(editor, "orders API")).id, row = try w.rowRect(0, of: api)
        try w.editMethod("RefundsService", "create")
        // The pointer left on a shape, which lights what it leads to, until the keyboard goes on to what's made.
        w.move(to: editor.camera.toView(CGPoint(x: row.midX, y: row.midY)))
        expectEqual(editor.hovered, api)
        walk.press(Chord("l", .command))
        expectEqual(editor.connectPicker?.picker?.list.metrics.width, 360, "room for a name of a person's own")
        expectEqual(listed(editor).suffix(3).map { $0 }, ["New class", "New table", "New API"], "after what is there")
        walk.press(.up)
        walk.press(.up)
        walk.press(.return)
        w.window.settle()
        expectEqual(editor.hovered, nil)
        w.type("refunds", with: walk)
        walk.press(.return)
        expectEqual(w.lineRows?.focus, .waiting, "named, then its first column")
        expectEqual(joined(editor), ["RefundsService.create -> refunds writes"])
        walk.press(.escape)
        expectEqual(editor.hovered, nil, "still, whatever was typed")
        let service = try require(shape(editor, "RefundsService")).id, method = try w.rowRect(0, of: service)
        w.move(to: editor.camera.toView(CGPoint(x: method.midX, y: method.midY)))
        expectEqual(editor.hovered, service, "moved, it is on what it is over")
        // From the canvas, with the API selected: the class's name, then its first method.
        editor.selectedShapeIDs = [try require(shape(editor, "orders API")).id]
        walk.press(Chord("l", .command))
        for _ in 0..<listed(editor).firstIndex(of: "New class")! { walk.press(.down) }
        walk.press(.return)
        w.window.settle()
        w.type("OrdersController", with: walk)
        walk.press(.return)
        w.type("show(id)", with: walk)
        walk.press(.escape)
        expectEqual(methods(editor, "OrdersController"), ["show(id)"])
        expect(joined(editor).contains("orders API -> OrdersController plain"), "\(joined(editor))")
    },
    test("in a frame the next thing is made in it, with ⌘L and where a drag lets go; where its column has no room there, wholly past its edge") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"frame "Refunds" size: 900x520"#)
        try w.draw(#"class "RefundsService" in "Refunds" methods: "create(order) → Refund""#)
        let frame = try require(shape(editor, "Refunds")).id, walk = w.walk()
        @MainActor func holder(_ title: String) throws -> ShapeID? { editor.shapeContext.container(of: try require(shape(editor, title), title).id) }
        expectEqual(try holder("RefundsService"), frame)
        try w.editMethod("RefundsService", "create")
        walk.press(Chord("l", .command))
        w.type("PaymentsGateway.refund", with: walk)
        walk.press(.return)
        w.window.settle()
        expectEqual(try holder("PaymentsGateway"), frame, "beside it, in the frame")
        expectEqual(w.line?.string, "refund")
        // The next column would cross the frame's edge: past it.
        walk.press(Chord("l", .command))
        w.type("StripeClient.post", with: walk)
        walk.press(.return)
        w.window.settle()
        expectEqual(try holder("StripeClient"), nil)
        let box = try require(editor.shapeContext.frame(of: frame)), client = try require(editor.shapeContext.frame(of: try require(shape(editor, "StripeClient")).id))
        expect(!box.intersects(client), "wholly past its edge: \(client) \(box)")
        walk.press(.escape)
        walk.press(.escape)
        // Let go in the frame's empty inside: there's nothing to end on there (it holds the class), so the list opens, and what's made is in it.
        editor.animateCamera(to: Camera(origin: CGPoint(x: box.minX - 20, y: box.minY - 60), zoom: 1), duration: .zero)
        let row = try w.rowRect(0, of: try require(shape(editor, "RefundsService")).id)
        w.move(to: editor.camera.toView(CGPoint(x: row.midX, y: row.midY)))
        w.mouseDrag(from: CGPoint(x: row.maxX + 12, y: row.midY), to: CGPoint(x: row.maxX + 80, y: row.midY + 200))
        w.type("AuditLog.record", with: walk)
        walk.press(.return)
        w.window.settle()
        expectEqual(try holder("AuditLog"), frame)
    },
    test("a method's card says what it does and what it calls, a line each: a class's method, an API's endpoint, a class as a whole, a table written; each line left is its arrow, one emptied takes it") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        try w.draw(#"""
            class "RefundsService" methods: "create(order)"
            class "PaymentsGateway" right of "RefundsService" (gap: 200) methods: "refund(charge)"
            class "Audit" below "PaymentsGateway" (gap: 90)
            api "Stripe API" below "Audit" (gap: 90) endpoints: "POST /v1/refunds"
            table "refunds" below "Stripe API" (gap: 90) columns: "id uuid pk"
            """#)
        let service = try require(shape(editor, "RefundsService")).id, create = try require(shape(editor, "RefundsService")?.typed(as: CodeClass.self)?.props.methods.first).id
        let walk = w.walk()
        editor.selectedShapeIDs = [service]
        editor.beginEditing(service)
        w.window.settle()
        w.lineRows?.go(to: .row(create))
        w.window.settle()
        @MainActor func line(_ name: String, _ words: String) throws -> [String]? {
            // Return is done with a line, and the row has the keyboard back.
            if w.canvas.cardView == nil { walk.press(Chord(Key.down, .command)) }
            w.window.settle()
            let card = try require(w.canvas.cardView as? LineFormView, name)
            // Return in the list opens the next line, which has the keyboard already.
            if card.focusedStop != name { card.go(to: name) }
            w.window.settle()
            try require(card.field(of: name), "\(name) of \(card.stopNames)").selectAll(nil)
            w.type(words, with: walk)
            let listed = card.field(of: name)?.listedOffers
            walk.press(.return)
            return listed
        }
        expectEqual(try line("summary", "Gives money back, once."), [])
        expectEqual(editor.document[service]?.typed(as: CodeClass.self)?.props.methods.first?.summary, "Gives money back, once.")
        expectEqual(undoTitle(w.window), "Undo Change Method")
        let refund = try require(shape(editor, "PaymentsGateway")).id
        for (index, words) in ["calls PaymentsGateway.refund", "calls Audit", "calls Stripe API.POST /v1/refunds", "writes refunds"].enumerated() {
            _ = try line("relations \(index + 1)", words)
            expectEqual(arrows(editor).count, index + 1, words)
            expectEqual(undoTitle(w.window), "Undo Connect", words)
        }
        let made = arrows(editor)
        expectEqual(made.map { $0[ChannelProperty.self]?.rawValue }, ["calls", "calls", "calls", "writes"])
        expectEqual(made.map { $0.props.end.binding?.shapeID }, try [refund] + ["Audit", "Stripe API", "refunds"].map { try require(shape(editor, $0)).id })
        expectEqual(made.map { $0.props.end.binding?.part != nil }, [true, false, true, false], "a class as a whole, as a table is")
        expect(made.allSatisfy { $0.props.start.binding?.part == create })
    },
    test("a fold keeps the way through: a class's methods and an API's endpoints that have arrows, drawn or deleted at once; a method made in a folded class shows in the step that makes it, and pushes what is below") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            api "orders API" endpoints: "GET /orders\nGET /orders/{id}\nPOST /orders\nPOST /orders/{id}/refunds"
            class "RefundsService" right of "orders API" (gap: 160) methods: "find(id)\ncreate(order) → Refund\nvalidate(order)\ncancel(refund)\nexpire"
            class "Ledger" below "RefundsService" (gap: 100) methods: "post"
            edge "orders API"."POST /orders/{id}/refunds" -> "RefundsService".create
            edge "RefundsService".cancel -> "Ledger".post
            """#)
        let api = try require(shape(editor, "orders API")).id, service = try require(shape(editor, "RefundsService")).id, ledger = try require(shape(editor, "Ledger")).id
        @MainActor func lines(_ id: ShapeID) throws -> [RowsShown.Line]? { editor.shapeContext.layoutInput(LineRowsLayout.shown, of: try require(editor.document[id]))?.lines }
        editor.rowFolds?.fold([api, service])
        expectEqual(try lines(service), [.row(1), .row(3), .more(3)], "create, called, and cancel, which calls")
        expectEqual(try lines(api), [.row(3), .more(3)])
        // An arrow deleted, and brought back: at once.
        let call = try require(arrows(editor).first { $0.props.end.binding?.shapeID == ledger }?.id)
        editor.transact("Delete") { $0.delete([call]) }
        expectEqual(try lines(service), [.row(1), .more(4)])
        editor.undo()
        expectEqual(try lines(service), [.row(1), .row(3), .more(3)])
        // With no arrow at it, its first two.
        let alone = try require(shape(editor, "Ledger")).id
        editor.rowFolds?.fold([alone])
        expectEqual(try lines(alone), nil, "one method: nothing to fold")
        // Ledger close under the folded class; a method made in it from the API is a row more of it, shown at once.
        let folded = try require(editor.shapeContext.frame(of: service))
        editor.transact("Move") { $0.update(ledger) { $0.box?.origin.y = folded.maxY + 60 } }
        let before = try require(editor.shapeContext.frame(of: ledger)), start = editor.document, walk = w.walk()
        try w.editEndpoint("orders API", "GET /orders")
        walk.press(Chord("l", .command))
        w.type("RefundsService.list", with: walk)
        expectEqual(listed(editor), ["New method list | in RefundsService"])
        walk.press(.return)
        w.window.settle()
        walk.press(.escape)
        expectEqual(try lines(service), [.row(1), .row(3), .row(5), .more(3)])
        expect(try require(editor.shapeContext.frame(of: ledger)).minY >= before.minY + 24, "pushed by the row")
        editor.undo()
        expectEqual(editor.document, start, "one step")
    },
    test("Find finds a method by its name, what it takes and the type it gives back as that is called now, each hit drawn on its row; a folded class shows the method found") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            sticky-note "Refund" schema: "{\"type\": \"object\", \"properties\": {\"amount\": {\"type\": \"integer\"}}}"
            class "RefundsService" right of "Refund" (gap: 160) methods: "find(id)\ncreate(order, dto: NewRefund) → Promise<Refund>\nvalidate(order)\ncancel(refund): void"
            """#)
        let service = try require(shape(editor, "RefundsService")).id, type = try require(shape(editor, "Refund")).id
        let find = try require(editor.find)
        find.open()
        @MainActor func search(_ words: String) throws {
            find.query = words
            spinRunLoop(until: { !find.isIndexing })
            _ = try awaitResult { await find.settled() }
        }
        try search("dto")
        expectEqual(find.texts(of: service).filter { $0.contains("(") }, ["find(id)", "create(order, dto: NewRefund) → Promise<Refund>", "validate(order)", "cancel(refund) → void"])
        let methods = try require(shape(editor, "RefundsService")?.typed(as: CodeClass.self)?.props.methods)
        expectEqual(find.fieldsHit(of: service), [methods[1].id.description])
        @MainActor func marks(_ words: String) throws -> [CGRect] {
            try search(words)
            return find.rects(of: try require(find.results.first { $0.id == service }?.first), in: service)
        }
        let row = try w.rowRect(1, of: service)
        for words in ["create", "dto: NewRefund", "Promise<Refund"] {
            let rects = try marks(words)
            expect(!rects.isEmpty && rects.allSatisfy { row.insetBy(dx: -1, dy: -1).contains($0) }, "\(words): \(rects) on \(row)")
        }
        expect(try require(try marks("create").first).maxX < (try require(try marks("dto").first)).minX, "each where it's drawn")
        // Folded to its first two, the one found last shows.
        editor.rowFolds?.fold([service])
        try search("void")
        expectEqual(editor.shapeContext.layoutInput(LineRowsLayout.shown, of: try require(editor.document[service]))?.lines, [.row(0), .row(1), .row(3), .more(1)])
        // The type renamed is found by its name now, with nothing written to the class.
        editor.transact("Rename") { $0.update(type) { $0[TitleProperty.self] = "Repayment" } }
        try search("Repayment")
        expect(find.texts(of: service).contains("create(order, dto: NewRefund) → Promise<Repayment>"), "\(find.texts(of: service))")
        expectEqual(find.fieldsHit(of: service), [methods[1].id.description])
        find.close()
    },
    test("a type that comes after the method that names it, in the same script or by hand, takes its pill's room from nothing the method says") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        // A short name, whose pill is wider than its letters in the row.
        let method = "reconcile(charge_id, amount_cents) → Job", note = #"sticky-note "Job" below "RefundsService" (gap: 300) schema: "{\"type\": \"object\"}""#
        try w.draw(#"class "RefundsService" methods: "\#(method)""#)
        let service = try require(shape(editor, "RefundsService")).id, row = try w.rowRect(0, of: service), size = CGSize(width: 700, height: 200)
        @MainActor func look() { editor.camera = Camera(origin: CGPoint(x: row.minX - 20, y: row.minY - 60), zoom: 1) }
        look()
        let words = renderBitmap(editor, size: size, afterSettling: w)
        try w.draw(note)
        look()
        let pill = renderBitmap(editor, size: size, afterSettling: w)
        // All it says up to its arrow, "reconcile(charge_id, amount_cents)", is as it was; what it gives back is in its pill.
        let said = CGRect(x: 20, y: 60, width: 14 + 34 * 8.65, height: row.height), given = CGRect(x: said.maxX, y: 60, width: 20 + row.width - said.maxX, height: row.height)
        expectEqual(changedPixels(words, pill, in: said), 0)
        expect(changedPixels(words, pill, in: given) > 100)
        expect(given.width < 110, "and no wider for it than the pill: \(row.width)")
    },
    test("a type is found by its words as they stand, then by the name in them: one called Refund? isn't taken for a Refund that may be none") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        let schema = #"schema: "{\"type\": \"object\", \"properties\": {\"amount\": {\"type\": \"integer\"}}}""#
        try w.draw(#"""
            sticky-note "Refund" \#(schema)
            sticky-note "Refund?" below "Refund" (gap: 120) \#(schema)
            sticky-note "Page [v2]" below "Refund?" (gap: 120) \#(schema)
            class "RefundsService" right of "Refund" (gap: 160) methods: "find(id) → Refund?\ncreate(order) → Refund\nlist() → Refund[]\npage(at) → Page [v2]\nlast() → Promise<Refund?>"
            """#)
        @MainActor func given() -> [String] {
            (shape(editor, "RefundsService")?.typed(as: CodeClass.self)?.props.methods ?? []).map { method in
                method.returns?.shape.flatMap { editor.document[$0] }?[TitleProperty.self] ?? "none"
            }
        }
        expectEqual(given(), ["Refund?", "Refund", "Refund", "Page [v2]", "Refund"], "drawn")
        // The same typed, a method a line.
        let service = try require(shape(editor, "RefundsService")).id
        let last = try require(editor.registry.parts(of: try require(editor.document[service]))?.last?.id)
        expect(try require(editor.service(LineRowsService.self)).edit(last, of: service, at: nil))
        w.window.pressReturn()
        w.window.type("next() → Refund?")
        w.window.pressEscape()
        w.window.pressEscape()
        expectEqual(given().last, "Refund?", "typed: \(methods(editor, "RefundsService"))")
        editor.endEditing()
    },
    test("a method is a row to select, mention and stand for: its panel is Method then Connections, each way a list; a mention and a pill elsewhere say it with its class, and follow a rename of either") {
        let w = try InspectorWindow()
        let editor = w.editor
        _ = try drawnInProcess(#"""
            api "orders API" endpoints: "POST /orders/{id}/refunds"
            class "RefundsService" right of "orders API" (gap: 160) methods: "create(order) → Refund\ncancel"
            class "PaymentsGateway" right of "RefundsService" (gap: 160) methods: "refund(charge)"
            table "refunds" below "PaymentsGateway" (gap: 90) columns: "id uuid pk"
            edge "orders API"."POST /orders/{id}/refunds" -> "RefundsService".create
            edge "RefundsService".create -> "PaymentsGateway".refund
            edge "RefundsService".create -> "refunds" channel: writes
            subboard "ops" below "orders API" (gap: 200)
            """#, on: editor)
        let service = try require(shape(editor, "RefundsService")).id
        let create = try require(editor.registry.parts(of: try require(editor.document[service]))?.first { $0.name == "create" }?.id), row = PartAddress(service, part: create)
        let note = ShapeRecord(StickyNote(frame: CGRect(x: 300, y: 900, width: 240, height: 120), text: MentionText([.text("Ask finance before "), .mention(row, label: "create")])))
        editor.transact("Add Note") { $0.insert(note) }
        editor.selectedShapeIDs = [service]
        editor.selectItems([AnyHashable(create)], of: service)
        expectEqual(editor.detailRow, row)
        let state = try require(editor.detailPanel), layout = try require(state.rowLayout(for: try require(editor.document[service]), part: create))
        expectEqual(layout.tabs.map(\.title), ["Method", "Connections"])
        expectEqual(layout.header(as: DetailRowHeader.self)?.title, "create")
        let list = try require(editor.neighborList)
        state.choose(.of(NeighborsTab.self), for: ShapeKind(rawValue: CodeClass.kind.rawValue + "#row"))
        w.window.spin { list.subject == row && list.hasLanded && !list.isAsking }
        let lists = list.settled()
        expectEqual(lists.map(\.title), ["Calls It", "Calls", "Writes", "Mentioned By"])
        expectEqual(lists.map { $0.rows.map { $0.name + ($0.caption.map { " | \($0)" } ?? "") } }, [["orders API | POST /orders/{id}/refunds"], ["PaymentsGateway | refund"], ["refunds"],
                                                                                                   ["Ask finance before @RefundsService.create | …finance before @RefundsService.create"]])
        // Away from its class it is said with it, as the class is called now.
        let mentions = try require(editor.mentions)
        expectEqual(mentions.resolve(row).appearance?.label, "RefundsService.create")
        editor.transact("Rename") { $0.update(service) { $0[TitleProperty.self] = "Refunds" } }
        expectEqual(mentions.plainText(note.props.text), "Ask finance before @Refunds.create")
        let call = try require(arrows(editor).first { $0.props.end.binding?.part == create })
        expectEqual(editor.accessibleDescription(of: call.id)?.label, "Arrow, from POST /orders/{id}/refunds to create in Refunds, calls")
    },
    test("a table named from a column is keyed to it, and from a table gives it its key column, in the one step") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"table "orders" columns: "id uuid pk\ncustomer_id uuid""#)
        let walk = w.walk(), start = editor.document
        editor.selectedShapeIDs = [try require(shape(editor, "orders")).id]
        walk.press(Chord("l", .command))
        w.type("shipments", with: walk)
        walk.press(.return)
        w.window.settle()
        expectEqual(undoTitle(w.window), "Undo New Table")
        expectEqual(joined(editor), ["orders.shipment_id -> shipments.id foreign-key"])
        editor.undo()
        expectEqual(editor.document, start)
        try w.edit("orders", row: "customer_id")
        walk.press(Chord("l", .command))
        w.type("customers", with: walk)
        walk.press(.return)
        w.window.settle()
        expectEqual(joined(editor), ["orders.customer_id -> customers.id foreign-key"])
        expectEqual(w.line?.string, "customer_id uuid → customers.id", "the line says its key, the caret still in it")
        walk.press(.escape)
        editor.undo()
        expectEqual(editor.document, start)
        // Not named yet, its column is called a key's; naming it there calls the column by its name, as one made for it named is, in
        // the naming's step. A name given later leaves what the column is called alone.
        @MainActor func columns(_ title: String) -> [String] { shape(editor, title)?.typed(as: DatabaseTable.self)?.props.columns.map(\.name) ?? [] }
        editor.selectedShapeIDs = [try require(shape(editor, "orders")).id]
        walk.press(Chord("l", .command))
        walk.press(.return)
        w.window.settle()
        expectEqual(columns("orders"), ["id", "key_id", "customer_id"])
        w.type("ware", with: walk)
        expectEqual(columns("orders"), ["id", "ware_id", "customer_id"], "a letter at a time")
        w.type("houses", with: walk)
        walk.press(.escape)
        w.window.settle()
        expectEqual(columns("orders"), ["id", "warehouse_id", "customer_id"])
        expectEqual(joined(editor), ["orders.warehouse_id -> warehouses.id foreign-key"])
        expectEqual(undoTitle(w.window), "Undo Rename Table")
        editor.undo()
        expectEqual(columns("orders"), ["id", "key_id", "customer_id"])
        editor.redo()
        editor.selectedShapeIDs = [try require(shape(editor, "warehouses")).id]
        editor.transact("Rename") { $0.update(shape(editor, "warehouses")!.id) { $0[TitleProperty.self] = "depots" } }
        expectEqual(columns("orders"), ["id", "warehouse_id", "customer_id"])
    },
    test("a call written out finds the method it calls, however it's said, and is never offered as another: overloads, a type in it, PHP's arrow, self") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            sticky-note "Order" schema: "{\"type\": \"object\", \"properties\": {\"id\": {\"type\": \"string\"}}}"
            api "orders API" right of "Order" (gap: 160) endpoints: "POST /orders/{id}/refunds"
            class "RefundsService" right of "orders API" (gap: 160) methods: "create(order: Order, amount) → Refund\nvalidate(order)\nnotify"
            """#)
        let walk = w.walk()
        @MainActor func offered(_ words: String, from title: String, _ row: String) throws -> [String] {
            try w.editMethod(title, row)
            walk.press(Chord("l", .command))
            w.type(words, with: walk)
            let lines = listed(editor)
            if !lines[0].hasPrefix("(") { expectEqual(editor.connectPicker?.picker?.list.highlighted, 0, words) }
            walk.press(.escape)
            return lines
        }
        for call in ["RefundsService.create()", "RefundsService.create(order: Order, amount)", "RefundsService.create(order) -> Refund", "RefundsService->create(order)",
                     "RefundsService::create", "RefundsService#create(order", "refundsservice.create(order)"] {
            expectEqual(try offered(call, from: "orders API", "POST /orders/{id}/refunds").first, "create | RefundsService", call)
            expect(try offered(call, from: "orders API", "POST /orders/{id}/refunds").allSatisfy { !$0.hasPrefix("New") }, call)
        }
        // From a method of it, its own: by `self`, by `this`, or by nothing.
        for call in ["self.validate(order)", "this.validate(order)", "$this->validate(order)", "validate(order)", "RefundsService.validate(order)"] {
            expectEqual(try offered(call, from: "RefundsService", "create").first, "validate | RefundsService", call)
            expect(try offered(call, from: "RefundsService", "create").allSatisfy { !$0.hasPrefix("New") }, call)
        }
        expectEqual(try offered("self.audit(order)", from: "RefundsService", "create"), ["New method audit | in RefundsService"])
        expectEqual(try offered("self.audit(order)", from: "orders API", "POST /orders/{id}/refunds"), ["(No matches)"], "an endpoint is no class")
        // An endpoint by its API's name and its own.
        expectEqual(try offered("orders API.POST /orders/{id}/refunds", from: "RefundsService", "create").first, "POST /orders/{id}/refunds | orders API")
    },
    test("a shape as a whole is offered no row of its own, and no row is joined to the shape it's of: not by ⌘L, its card, draw or an end dragged to it") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            api "orders API" endpoints: "POST /orders"
            class "RefundsService" right of "orders API" (gap: 160) methods: "create(order)\nvalidate(order)"
            edge "RefundsService".create -> "RefundsService".validate
            """#)
        let walk = w.walk(), start = editor.document, service = try require(shape(editor, "RefundsService")).id
        for (title, words) in [("orders API", "POST /v1/refunds"), ("orders API", "orders API.POST /v1/refunds"), ("RefundsService", "audit(order)"), ("RefundsService", "RefundsService.audit")] {
            editor.selectedShapeIDs = [try require(shape(editor, title)).id]
            walk.press(Chord("l", .command))
            w.type(words, with: walk)
            expect(listed(editor).allSatisfy { !$0.contains("in \(title)") }, "\(words): \(listed(editor))")
            walk.press(.escape)
        }
        expectEqual(editor.document, start)
        // Drawn: on no channel, said as for an API's endpoint and its API.
        for edge in [#"edge "RefundsService".create -> "RefundsService""#, #"edge "RefundsService" -> "RefundsService".create channel: calls"#] {
            let error = try refusedInProcess(edge, on: editor)
            expectEqual(error.reason, "no_channel", edge)
            expect(error.message.contains(#""RefundsService"."create" is a row of "RefundsService""#), error.message)
            expectEqual(error.hint, "channel: none draws a plain arrow between them anyway", edge)
        }
        // An end dragged onto the strip over its methods is at the nearest of them, as a new arrow's is.
        let arrow = try require(arrows(editor).first), frame = try require(editor.shapeContext.frame(of: service)), create = try w.rowRect(0, of: service)
        editor.selection = arrow.id
        let end = try require(editor.shapeContext.geometry(of: arrow.id)?.outline.last)
        w.mouseDrag(from: end, to: CGPoint(x: frame.midX, y: frame.minY + 8))
        expect(joined(editor).allSatisfy { $0 != "RefundsService.create -> RefundsService calls" }, "\(joined(editor)) \(create)")
        editor.undo()
        editor.selectedShapeIDs = []
        expectEqual(editor.document, start)
        // Its card offers its class's other methods and not the class; one typed anyway writes nothing.
        try w.editMethod("RefundsService", "validate")
        walk.press(Chord(Key.down, .command))
        w.window.settle()
        let card = try require(w.canvas.cardView as? LineFormView)
        card.go(to: "relations 1")
        w.window.settle()
        w.type("calls Refunds", with: walk)
        expectEqual(card.field(of: "relations 1")?.listedOffers, ["RefundsService.create"])
        w.type("Service", with: walk)
        walk.press(.return)
        w.window.settle()
        expectEqual(joined(editor), ["RefundsService.create -> RefundsService.validate calls"])
    },
    test("a private class elsewhere is there: its method is offered in it, saying it'll be public, and the pick makes it so in the one step") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(services)
        try w.draw(#"class "Ledger" in "billing" methods: "balance(account)" private: true"#)
        let walk = w.walk(), start = editor.file
        try w.editMethod("RefundsService", "create")
        walk.press(Chord("l", .command))
        w.type("Ledger.post(entry)", with: walk)
        expectEqual(listed(editor), ["New method post | in Ledger · will be made public"])
        walk.press(.return)
        w.window.settle()
        expectEqual(methods(editor, "Ledger"), ["balance(account)", "post(entry)"])
        expectEqual(joined(editor).filter { $0.contains("Ledger") }, ["RefundsService.create -> Ledger.post calls"])
        expectEqual(undoTitle(w.window), "Undo New Method")
        walk.press(.escape)
        editor.undo()
        expectEqual(editor.file, start)
    },
    test("the list closes as what it was opened on goes: a method an agent's draw takes out leaves no arrow from nothing") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(services)
        let walk = w.walk(), service = try require(shape(editor, "RefundsService")).id, row = try w.rowRect(0, of: service)
        editor.animateCamera(to: Camera(origin: CGPoint(x: row.minX - 300, y: row.minY - 200), zoom: 1), duration: .zero)
        w.move(to: editor.camera.toView(CGPoint(x: row.midX, y: row.midY)))
        w.mouseDrag(from: CGPoint(x: row.maxX + 12, y: row.midY), to: CGPoint(x: row.maxX + 130, y: row.midY + 120))
        expect(editor.connectPicker?.isOpen == true)
        _ = try drawnInProcess(#"class "RefundsService" methods: "cancel(refund)""#, on: editor)
        expect(editor.connectPicker?.isOpen == true, "another method leaves it as it was")
        _ = try drawnInProcess(#"delete "RefundsService".create"#, on: editor)
        expectEqual(editor.connectPicker?.isOpen, false)
        walk.press(.return)
        w.window.settle()
        expectEqual(joined(editor), [])
    },
    test("a class is found by the words for what it draws (service, controller, job …): /serv lists class, once; /service RefundsService ↩ is /class RefundsService, one step") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        let walk = w.walk()
        walk.press(Chord("/"))
        w.type("serv", with: walk)
        expectEqual(editor.slashBar?.typing?.picker?.listed.map(\.name), ["class"], "listed once, by its own name")
        walk.press(.escape)
        walk.press(.escape)
        walk.press(Chord("/"))
        w.type("service RefundsService", with: walk)
        walk.press(.return)
        w.window.settle()
        let made = try require(shape(editor, "RefundsService"))
        expectEqual(made.kind, CodeClass.kind)
        expectEqual(editor.document.shapes.count, 1)
        expectEqual(undoTitle(w.window), "Undo Add Class")
        editor.undo()
        expectEqual(editor.document.shapes.count, 0, "one Undo")
    },
    test("a selected arrow's head and tail come before the dots beside them: dragged from a method's row, or an endpoint's, to a method of another class, the one arrow moves, one Undo; the dot a little farther out still draws an arrow") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            api "orders API" endpoints: "POST /orders"
            class "Checkout" right of "orders API" (gap: 160) methods: "pay"
            class "V1" right of "Checkout" (gap: 160) methods: "charge"
            class "V2" below "V1" (gap: 160) methods: "charge"
            edge "Checkout".pay -> "V1".charge
            edge "orders API"."POST /orders" -> "V1".charge
            """#)
        let v1 = try require(shape(editor, "V1")).id, v2 = try require(shape(editor, "V2")).id
        let frames = editor.document.shapes.compactMap { editor.shapeContext.frame(of: $0.id) }
        editor.camera = Camera(origin: CGPoint(x: (frames.map(\.minX).min() ?? 0) - 60, y: (frames.map(\.minY).min() ?? 0) - 60), zoom: 0.6)
        let arrowsAtV1 = arrows(editor)
        expectEqual(arrowsAtV1.count, 2)
        for (index, line) in ["Checkout.pay -> V2.charge calls", "orders API.POST /orders -> V2.charge calls"].enumerated() {
            let arrow = arrowsAtV1[index], before = editor.document
            editor.selection = arrow.id
            let head = try require(editor.arrowGeometry(of: arrow.id)).visiblePoint(at: .end)
            let target = try w.rowRect(0, of: v2)
            w.move(to: CGPoint(x: target.midX, y: target.midY))
            w.move(to: editor.camera.toView(head))
            expect(editor.hoveredButton == nil, "no dot under the handle")
            expectEqual(editor.hoveredHandle, AnyHashable(ArrowHandle.terminal(.end)), "the handle is hovered")
            w.mouseDrag(from: head, to: CGPoint(x: target.midX, y: target.midY))
            expectEqual(arrows(editor).count, 2, "no arrow more")
            expect(joined(editor).contains(line), "\(joined(editor))")
            editor.undo()
            expectEqual(editor.document, before, "one Undo")
        }
        // The tail of an endpoint's arrow, to the class's method.
        let endpointArrow = arrowsAtV1[1], endpointBefore = editor.document
        editor.selection = endpointArrow.id
        let endpointTail = try require(editor.arrowGeometry(of: endpointArrow.id)).visiblePoint(at: .start)
        let aim = try w.rowRect(0, of: v2)
        w.move(to: editor.camera.toView(endpointTail))
        w.mouseDrag(from: endpointTail, to: CGPoint(x: aim.midX, y: aim.midY))
        expectEqual(arrows(editor).count, 2)
        expect(joined(editor).contains("V2.charge -> V1.charge calls"), "\(joined(editor))")
        editor.undo()
        expectEqual(editor.document, endpointBefore, "one Undo")
        // The tail of the class's arrow, to the other class's method.
        let arrow = arrowsAtV1[0]
        editor.selection = arrow.id
        let tail = try require(editor.arrowGeometry(of: arrow.id)).visiblePoint(at: .start)
        let target = try w.rowRect(0, of: v2)
        w.move(to: editor.camera.toView(tail))
        w.mouseDrag(from: tail, to: CGPoint(x: target.midX, y: target.midY))
        expectEqual(arrows(editor).count, 2)
        expect(joined(editor).contains("V2.charge -> V1.charge calls"), "\(joined(editor))")
        editor.undo()
        // The dot a little farther out than the handle, with the arrow selected, draws one.
        editor.selection = arrow.id
        let row = try w.rowRect(0, of: v1), out = CGPoint(x: row.minX - 20 / editor.camera.zoom, y: row.midY)
        w.move(to: CGPoint(x: row.midX, y: row.midY))
        w.move(to: editor.camera.toView(out))
        expect(editor.hoveredButton != nil, "the dot beside the handle is hovered")
        w.mouseDrag(from: out, to: CGPoint(x: target.midX, y: target.midY))
        expectEqual(arrows(editor).count, 3, "an arrow more")
    },
    test("another arrow is drawn from a method's dot, or an endpoint's, while the first from it is still selected: two arrows, each its own Undo") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            api "orders API" endpoints: "POST /orders"
            class "Checkout" right of "orders API" (gap: 160) methods: "pay"
            class "V1" right of "Checkout" (gap: 160) methods: "charge"
            class "V2" below "V1" (gap: 160) methods: "charge"
            """#)
        let frames = editor.document.shapes.compactMap { editor.shapeContext.frame(of: $0.id) }
        editor.camera = Camera(origin: CGPoint(x: (frames.map(\.minX).min() ?? 0) - 60, y: (frames.map(\.minY).min() ?? 0) - 60), zoom: 0.6)
        let one = try w.rowRect(0, of: try require(shape(editor, "V1")).id), two = try w.rowRect(0, of: try require(shape(editor, "V2")).id)
        for (title, line) in [("Checkout", "Checkout.pay"), ("orders API", "orders API.POST /orders")] {
            let from = try w.rowRect(0, of: try require(shape(editor, title)).id), before = editor.document
            let dot = CGPoint(x: from.maxX + 12 / editor.camera.zoom, y: from.midY)
            editor.selection = nil
            w.move(to: editor.camera.toView(CGPoint(x: from.midX, y: from.midY)))
            w.mouseDrag(from: dot, to: CGPoint(x: one.midX, y: one.midY))
            expectEqual(arrows(editor).count, 1, "\(title): the first")
            editor.selection = try require(arrows(editor).first).id
            w.move(to: editor.camera.toView(CGPoint(x: from.midX, y: from.midY)))
            w.move(to: editor.camera.toView(dot))
            w.mouseDrag(from: dot, to: CGPoint(x: two.midX, y: two.midY))
            expectEqual(joined(editor), ["\(line) -> V1.charge calls", "\(line) -> V2.charge calls"], "\(title): two arrows from the one dot")
            editor.undo()
            expectEqual(arrows(editor).count, 1, "\(title): its own Undo")
            editor.undo()
            expectEqual(editor.document, before, "\(title): and the first's")
        }
    },
])

/// An API, a service right of it, and a board of its own for billing.
private let shop = #"""
    api "Shop" endpoints: "POST /orders\nPOST /refunds"
    class "OrdersController" right of "Shop" (gap: 160) methods: "create\nfind"
    class "RefundsController" right of "OrdersController" (gap: 160) methods: "create"
    class "Orders::Place" below "Shop" (gap: 160) methods: "call"
    class "PaymentsGateway" right of "Orders::Place" (gap: 160) methods: "charge"
    api "Stripe API" below "Orders::Place" (gap: 160) endpoints: "POST /v1/refunds"
    """#

/// Every row ⌘L's list gives for `words` from a row of a shape, as the list says them: a title, and after " | " its detail.
@MainActor private func listedRows(_ editor: CanvasEditor, _ words: String, from title: String, _ row: String?) throws -> [String] {
    let record = try require(shape(editor, title))
    let part = try row.map { row in try require(editor.registry.parts(of: record)?.first { $0.name == row }?.id) }
    let picker = try require(ConnectPicker(editor: editor, source: ConnectEnd(record.id, part: part)))
    picker.setQuery(words)
    return picker.list.rows.compactMap(\.item).map { $0.title + ($0.detail.map { " | \($0)" } ?? "") }
}

private let services = #"""
    api "orders API" endpoints: "POST /orders/{id}/refunds\nPOST /orders/{id}/cancel"
    class "RefundsService" right of "orders API" (gap: 160) methods: "create(order, amount) → Refund"
    subboard "billing" below "orders API" (gap: 260)
    """#

/// The canvas drawn on its own, with the arrow a card shows.
@MainActor private func renderBitmap(_ editor: CanvasEditor, size: CGSize, afterSettling w: EmptyBoardWindow) -> NSBitmapImageRep {
    w.window.settle()
    return CanvasTesting.renderBitmap(editor, size: size)
}

/// Whether anything lighter or darker than the canvas's ground is within a few points of a world point.
@MainActor private func hasInk(_ rep: NSBitmapImageRep, near point: CGPoint, camera: Camera) -> Bool {
    let at = camera.toView(point), ground = pixel(rep, at: CGPoint(x: at.x + 60, y: at.y + 3))
    return (-6...6).contains { dx in (-6...6).contains { dy in pixel(rep, at: CGPoint(x: at.x + CGFloat(dx), y: at.y + CGFloat(dy))) != ground } }
}

extension EmptyBoardWindow {
    /// Edits `title`'s endpoint `name`, the caret at the end of its line.
    func editEndpoint(_ title: String, _ name: String) throws { try editMethod(title, name) }

    /// Edits `title`'s method `name`, the caret at the end of its line.
    func editMethod(_ title: String, _ name: String) throws {
        let record = try require(editor.document.shapes.first { $0[TitleProperty.self] == title })
        let row = try require(editor.registry.parts(of: record)?.first { $0.name == name }?.id, "\(title).\(name)")
        expect(try require(editor.service(LineRowsService.self)).edit(row, of: record.id, at: nil))
        window.settle()
    }
}
