import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Engineering
import Geometry
import Keyboard
import LineRows
import Selection
import TestKit

// The kit's kinds make room as their rows grow (`MakesRoomAsItGrows`, the core's push): a table, a class and an API that
// gain rows in a database push what's below them in it down, keep their gaps, and the database grows to hold what the
// push takes past its bottom, pushing what's below it on the board.

@MainActor private func column(_ line: String) -> Column { ColumnGrammar.read(line)! }

extension EditorHarness {
    fileprivate func frame(_ id: ShapeID) -> CGRect? { editor.shapeContext.frame(of: id) }
}

@MainActor let roomTests = Suite("Making room", [
    test("a table given a column in a database pushes the table below it down by its line, in the step; Undo takes both") {
        let h = try kitHarness()
        let shop = h.add(Database(frame: CGRect(x: 100, y: 100, width: 800, height: 600)), titled: "shop")
        let customers = h.add(DatabaseTable(frame: CGRect(x: 132, y: 132, width: 260, height: 0), columns: [column("id uuid pk"), column("email text")]),
                              titled: "customers")
        let top = try require(h.frame(customers))
        let products = h.add(DatabaseTable(frame: CGRect(x: 132, y: top.maxY + 40, width: 260, height: 0), columns: [column("id uuid pk")]),
                             titled: "products")
        let beside = h.add(DatabaseTable(frame: CGRect(x: 500, y: top.maxY + 10, width: 260, height: 0), columns: [column("id uuid pk")]),
                           titled: "orders")
        h.editor.put([customers, products, beside], in: shop)
        h.editor.undoHistory.seal()
        let was = try require(h.frame(products)).minY
        h.editor.transact("Add Column") { $0.update(customers, as: DatabaseTable.self) { $0.props.columns.append(column("name text")) } }
        let grown = try require(h.frame(customers)).maxY - top.maxY
        expect(grown > 0, "a line taller")
        expectEqual(h.frame(products)?.minY, top.maxY + grown + max(40, KitStyle.roomKeptBelow), "the gap of 40 kept, at least the room it keeps below (a waiting line and a pill)")
        expectEqual(h.frame(beside)?.minY, top.maxY + 10, "not under it")
        expectEqual(h.editor.holder(of: products), shop)
        expectEqual(h.editor.undoHistory.undoName, "Add Column")
        h.editor.undo()
        expectEqual(h.frame(products)?.minY, was)
        expectEqual(h.frame(customers)?.maxY, top.maxY)
    },
    test("a table dragged narrower until its rule goes over, and back, in one drag leaves the table below it where it was; let go narrow, the one below is clear of it") {
        let h = try kitHarness()
        let rule = TableRule(text: "check (status in ('pending', 'paid', 'shipped', 'void'))")
        let orders = h.add(DatabaseTable(frame: CGRect(x: 100, y: 100, width: 460, height: 0), columns: [column("id uuid pk")], rules: [rule]), titled: "orders")
        let top = try require(h.frame(orders))
        let items = h.add(DatabaseTable(frame: CGRect(x: 100, y: top.maxY + 80, width: 260, height: 0), columns: [column("id uuid pk")]), titled: "items")
        let was = try require(h.frame(items))
        h.editor.selection = orders
        h.editor.undoHistory.seal()
        let corner = CGPoint(x: top.maxX, y: top.maxY)
        h.move(to: corner)
        h.press(at: corner)
        h.drag(to: corner + CGPoint(x: -100, y: 0))
        h.drag(to: corner + CGPoint(x: -200, y: 0))
        expect(try require(h.frame(orders)).height > top.height, "the rule on more lines")
        h.drag(to: corner)
        h.release()
        expectEqual(h.frame(orders), top)
        expectEqual(h.frame(items), was, "pushed by a width passed through")
        h.press(at: corner)
        h.drag(to: corner + CGPoint(x: -100, y: 0))
        h.drag(to: corner + CGPoint(x: -200, y: 0))
        h.release()
        expect(try require(h.frame(items)).minY > require(h.frame(orders)).maxY, "clear of it")
        h.editor.undo()
        expectEqual(h.frame(orders), top)
        expectEqual(h.frame(items), was)
    },
    test("a class given methods pushes the table below it; an API given endpoints pushes the table below it and the database grows") {
        let h = try kitHarness()
        let shop = h.add(Database(frame: CGRect(x: 100, y: 100, width: 900, height: 400)), titled: "shop")
        let service = h.add(CodeClass(frame: CGRect(x: 132, y: 132, width: 260, height: 0), methods: [MethodGrammar.read("create")!]), titled: "RefundsService")
        let serviceBottom = try require(h.frame(service)).maxY
        let refunds = h.add(DatabaseTable(frame: CGRect(x: 132, y: serviceBottom + 30, width: 260, height: 0), columns: [column("id uuid pk")]),
                            titled: "refunds")
        let api = h.add(API(frame: CGRect(x: 500, y: 132, width: 380, height: 100), endpoints: [EndpointGrammar.read("GET /orders")!]), titled: "orders api")
        let apiBottom = try require(h.frame(api)).maxY
        let payments = h.add(DatabaseTable(frame: CGRect(x: 500, y: apiBottom + 20, width: 260, height: 0), columns: [column("id uuid pk")]),
                             titled: "payments")
        h.editor.put([service, refunds, api, payments], in: shop)
        let outside = h.add(Box(CGRect(x: 100, y: 520, width: 900, height: 40)))   // 20 under the database
        h.editor.undoHistory.seal()

        let refundsWas = try require(h.frame(refunds)).minY
        h.editor.transact("Add Method") { $0.update(service, as: CodeClass.self) { $0.props.methods.append(MethodGrammar.read("cancel")!) } }
        let serviceGrowth = try require(h.frame(service)).maxY - serviceBottom
        expect(serviceGrowth > 0)
        expectEqual(h.frame(refunds)?.minY, serviceBottom + serviceGrowth + max(30, KitStyle.roomKeptBelow), "the gap of 30 kept, at least the room it keeps below")
        expect(refundsWas < serviceBottom + KitStyle.roomKeptBelow, "a gap short of that room: made up")

        let paymentsWas = try require(h.frame(payments)).minY
        let lines = ["POST /orders", "GET /orders/{id}", "DELETE /orders/{id}", "GET /refunds", "POST /refunds", "GET /payments",
                     "GET /customers", "POST /customers", "GET /products", "POST /products"]
        h.editor.transact("Paste Endpoints") { $0.update(api, as: API.self) { $0.props.endpoints += lines.compactMap { EndpointGrammar.read($0) } } }
        let apiGrowth = try require(h.frame(api)).maxY - apiBottom
        let moved = try require(h.frame(payments))
        expectEqual(moved.minY, apiBottom + apiGrowth + max(20, KitStyle.roomKeptBelow), "the gap of 20 made up to the room an API keeps below it (UX walk 3 apis-1)")
        expect(moved.minY > paymentsWas + apiGrowth)
        let edge = try require(h.editor.document[shop]?.box)
        expect(moved.maxY > 500 - Settlement.gap, "the push took it past the database's bottom: \(moved.maxY)")
        expectEqual(edge.maxY, moved.maxY + Settlement.gap, "the database grows to hold it the gap inside")
        expectEqual(h.editor.holder(of: payments), shop)
        expectEqual(h.editor.document[outside]?.box?.minY, 520 + (edge.maxY - 500), "the box under the database pushed by its growth")
        h.editor.undo()
        expectEqual(h.editor.document[shop]?.box?.height, 400)
        expectEqual(h.frame(payments)?.minY, paymentsWas)
        expectEqual(h.editor.document[outside]?.box?.minY, 520)
    },
    test("a locked table under a table that grows stays, overlapped, and so does what's under it") {
        let refusals = RefusalLog()
        let h = try kitHarness(refusals)
        let customers = h.add(DatabaseTable(frame: CGRect(x: 100, y: 100, width: 260, height: 0), columns: [column("id uuid pk")]), titled: "customers")
        let bottom = try require(h.frame(customers)).maxY
        let locked = h.add(DatabaseTable(frame: CGRect(x: 100, y: bottom + 10, width: 260, height: 0), columns: [column("id uuid pk")]), titled: "products")
        h.editor.freeze([locked])
        h.editor.transact("Add Column") { $0.update(customers, as: DatabaseTable.self) { $0.props.columns += [column("a text"), column("b text")] } }
        expectEqual(h.frame(locked)?.minY, bottom + 10)
        expectEqual(refusals.refusals, [], "nothing refused: the push left it be")
    },
    test("a column cut from one table and pasted into another, or dragged there, pushes what's under the one it lands in, in the move's step; the table it left pulls nothing up") {
        let ordersLines = ["id uuid pk", "customer_id uuid", "status order_status", "total_cents int"]
        let itemsLines = ["id uuid pk", "order_id uuid", "qty int"]
        for dragged in [false, true] {
            let b = try KitBench()
            let orders = b.table("orders", ordersLines)
            let items = b.table("order_items", itemsLines, at: CGPoint(x: 520, y: 100))
            let itemsBottom = try require(b.h.frame(items)).maxY
            let refunds = b.table("refunds", ["id uuid pk"], at: CGPoint(x: 520, y: itemsBottom + 20))
            let under = b.table("payments", ["id uuid pk"], at: CGPoint(x: 100, y: try require(b.h.frame(orders)).maxY + 20))
            let ordersBottom = try require(b.h.frame(orders)).maxY
            let underAt = try require(b.h.frame(under)).minY
            let how = dragged ? "dragged" : "cut and pasted"
            if dragged {
                let status = b.middle(ofRow: 2, in: orders)
                b.click(at: status)
                b.click(at: status)
                b.drag(from: status, to: CGPoint(x: b.rect(ofRow: 2, in: items).midX, y: b.rect(ofRow: 2, in: items).minY + 3))
                b.h.release()
            } else {
                b.window.makeFirstResponder(b.canvas)
                b.editor.selectedShapeIDs = [orders]
                b.editor.selectItems([AnyHashable(b.columns(orders)[2].id)], of: orders)
                b.press(Chord("x", .command))
                b.editor.selectedShapeIDs = [items]
                b.editor.selectItems([AnyHashable(b.columns(items)[2].id)], of: items)
                b.press(Chord("v", .command))
            }
            expectEqual(b.columnNames(items).count, 4, "the column landed, \(how)")
            let growth = try require(b.h.frame(items)).maxY - itemsBottom
            expect(growth > 0, "the table it landed in is a line taller, \(how)")
            expectEqual(b.h.frame(refunds)?.minY, itemsBottom + growth + max(20, KitStyle.roomKeptBelow), "pushed by the line, the gap of 20 made up to the room it keeps below, \(how)")
            expect(try require(b.h.frame(orders)).maxY < ordersBottom, "the table it left is a line shorter, \(how)")
            expectEqual(b.h.frame(under)?.minY, underAt, "and pulls nothing up, \(how)")
            expectEqual(b.undoName, dragged ? "Move Column" : "Paste Column", "one step, as Edit says it")
            b.editor.undo()
            expectEqual(b.h.frame(refunds)?.minY, itemsBottom + 20, "one Undo puts the move and the push back, \(how)")
            expectEqual(b.columnNames(items), ["id", "order_id", "qty"])
        }
    },
    test("a column dragged into a table folded to its marks pushes what's under it for every row the table shows once it unfolds, not only the one it lands (review R9)") {
        let b = try KitBench()
        let orders = b.table("orders", ["id uuid pk", "customer_id uuid", "status text", "total_cents int"])
        let items = b.table("order_items", ["id uuid pk", "order_id uuid", "qty int", "note text", "a text", "b text", "c text", "d text", "e text"],
                            at: CGPoint(x: 520, y: 100))
        b.editor.rowFolds?.fold([items])
        b.window.settle()
        let folded = try require(b.h.frame(items))
        let refunds = b.table("refunds", ["id uuid pk"], at: CGPoint(x: 520, y: folded.maxY + 20))
        let refundsAt = try require(b.h.frame(refunds)).minY
        let status = b.middle(ofRow: 2, in: orders)
        b.click(at: status)
        b.click(at: status)
        b.drag(from: status, to: CGPoint(x: b.rect(ofRow: 0, in: items).midX, y: b.rect(ofRow: 0, in: items).maxY - 3))
        b.h.release()
        expectEqual(b.columnNames(items).count, 10, "the column landed")
        expectEqual(b.undoName, "Move Column")
        expectEqual(b.editor.rowFolds?.isFolded(items), false, "unfolded once it landed")
        let pushed = try require(b.h.frame(refunds)).minY, unfolded = try require(b.h.frame(items))
        expect(unfolded.maxY - folded.maxY > 5 * KitStyle.rowHeight, "the table unfolded shows rows the fold hid")
        expect(pushed >= unfolded.maxY + 20 - 0.5, "what's under it clears the unfolded table, the gap of 20 kept: \(refundsAt) → \(pushed), table to \(unfolded.maxY)")
        b.editor.undo()
        expectEqual(b.h.frame(refunds)?.minY, refundsAt, "one Undo puts it back")
    },
])

extension KitBench {
    /// The caret at the end of the line it is on, then a new line typed and committed: what a person does to give a card a longer row.
    func append(_ line: String) {
        field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0))
        press(.return)
        type(line)
        press(.return)
    }

    /// Three cards of a kind stand 120 apart in a row, as made in a row with ⌘L: each's frame, left to right.
    func frames(_ ids: [ShapeID]) throws -> [CGRect] { try ids.map { try require(h.frame($0)) } }
}

@MainActor let roomBesideTests = Suite("Making room beside", [
    test("a class given a method that reads longer widens and pushes the classes beside it right, the gaps kept, in the method's step; Undo takes all") {
        let b = try KitBench()
        let first = b.code("OrdersService", ["list"], at: CGPoint(x: 100, y: 100)), middle = b.code("RefundsService", ["create"], at: CGPoint(x: 480, y: 100))
        let last = b.code("PaymentsService", ["charge"], at: CGPoint(x: 860, y: 100))
        let was = try b.frames([first, middle, last])
        expectEqual(was[1].minX - was[0].maxX, 120)
        expectEqual(was[2].minX - was[1].maxX, 120)
        b.begin(middle)
        b.view?.go(to: .row(b.methods(middle)[0].id))
        b.append("reconcile(charge_id, amount_cents, currency, idempotency_key) → ReconciledRefund")
        b.press(.escape)
        let now = try b.frames([first, middle, last])
        let growth = now[1].maxX - was[1].maxX
        expect(growth > 100, "the class reads whole: \(growth) wider")
        expectEqual(now[0], was[0], "what is to its left stays")
        expectEqual(now[2].minX - now[1].maxX, 120, "the gap it had is kept")
        expect(now[1].minX - now[0].maxX >= KitStyle.roomKeptBeside && now[2].minX - now[1].maxX >= KitStyle.roomKeptBeside, "room for an arrow to leave one and come in at the next")
        expectEqual(now[2].minX - was[2].minX, growth)
        expectEqual(b.undoName, "Add Method")
        b.editor.undo()
        expectEqual(try b.frames([first, middle, last]), was, "one Undo takes the widening and the push")
        b.editor.redo()
        expectEqual(try b.frames([first, middle, last]), now)
    },
    test("a table given a column that reads longer, and an API given an endpoint that does, push what is beside them right") {
        let b = try KitBench()
        let orders = b.table("orders", ["id uuid pk"], at: CGPoint(x: 100, y: 100)), refunds = b.table("refunds", ["id uuid pk"], at: CGPoint(x: 520, y: 100))
        let before = try require(b.h.frame(refunds)).minX
        let gap = before - (try require(b.h.frame(orders)).maxX)
        try b.go(to: orders, column: "id")
        b.append("billing_address_line_one character varying(255) not null")
        b.press(.escape)
        let ordersNow = try require(b.h.frame(orders)), refundsNow = try require(b.h.frame(refunds))
        expect(ordersNow.width > 300, "the table reads whole: \(ordersNow.width)")
        expectEqual(refundsNow.minX - ordersNow.maxX, gap, "the gap of \(gap) kept")
        let shop = b.api("shop api", ["GET /orders"], at: CGPoint(x: 100, y: 500)), billing = b.api("billing api", ["GET /invoices"], at: CGPoint(x: 700, y: 500))
        let apiGap = try require(b.h.frame(billing)).minX - (try require(b.h.frame(shop)).maxX)
        b.begin(shop)
        b.view?.go(to: .row(b.rows(shop)[0].id))
        b.append("GET /orders/{order_id}/line_items/{line_item_id}/refunds/{refund_id}/events/{event_id}")
        b.press(.escape)
        let shopNow = try require(b.h.frame(shop)), billingNow = try require(b.h.frame(billing))
        expect(shopNow.width > 520, "the API reads whole: \(shopNow.width)")
        expectEqual(billingNow.minX - shopNow.maxX, apiGap, "the gap of \(apiGap) kept")
    },
    test("a width given by hand, a resize, moves nothing beside it") {
        let b = try KitBench()
        let first = b.code("OrdersService", ["list"], at: CGPoint(x: 100, y: 100)), second = b.code("RefundsService", ["create"], at: CGPoint(x: 480, y: 100))
        let was = try require(b.h.frame(second))
        b.editor.transact("Resize") { $0.update(first, as: CodeClass.self) { $0.props.frame.size.width = 500 } }
        expectEqual(b.h.frame(second), was, "over what is beside it, for the person")
    },
])
