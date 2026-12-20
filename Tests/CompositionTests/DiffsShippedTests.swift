import Adornments
import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import Connections
import Engineering
import Geometry
import LanguageModels
import LineRows
import References
import Selection
import ShippedTesting
import TestKit
import Titles

// A change said on a board before it's made, shipped: the arrows at rows and cards that come and go, drawn by `canvas draw`, each with the
// sign on its pill and a going one faint, worked out again as a mark is set with nothing written to the arrow; through a pill for a card
// on another board; a closed group's drawn as one; a key typed on a column that stays; and the cards of a board, seen from far off.

private let refunds = #"""
    api "orders API" server: "api.shop.dev/v1" endpoints: "GET /orders/{id}\n+ GET /orders/{id}/refunds\n~ POST /orders/{id}/refunds\n- POST /orders/{id}/refund-all"
    class "RefundsService" right of "orders API" (gap: 240) methods: "find(id)\n+ list(order)\n- create(order)\n+ create(order, reason)\n- refundAll(order)"
    class "RefundPolicy" right of "RefundsService" (gap: 240) diff: added methods: "check(order)"
    table "refunds" below "RefundPolicy" (gap: 120) columns: "id uuid pk\namount int"
    edge "orders API"."GET /orders/{id}/refunds" -> "RefundsService".list
    edge "orders API"."POST /orders/{id}/refunds" -> "RefundsService".create
    edge "orders API"."POST /orders/{id}/refund-all" -> "RefundsService".refundAll
    edge "RefundsService".create -> "RefundPolicy" channel: calls
    edge "RefundsService".find -> "refunds" channel: reads
    edge "RefundsService".list -> "refunds" channel: reads
    edge "RefundsService".create -> "refunds" channel: writes diff: modified
    edge "RefundsService".refundAll -> "refunds" channel: writes
    """#

@MainActor private func diffEditor(_ script: String = refunds) throws -> CanvasEditor {
    let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
    editor.viewportDidResize(to: CGSize(width: 1800, height: 1200))
    _ = try drawnInProcess(script, on: editor)
    return editor
}

extension CanvasEditor {
    @MainActor fileprivate func shape(titled title: String) throws -> AnyShapeRecord { try require(document.shapes.first { $0[TitleProperty.self] == title }, title) }
    fileprivate var arrows: [ShapeRecord<Arrow>] { document.shapes.compactMap { $0.typed(as: Arrow.self) } }
    /// What each arrow's pill says, in the order they were drawn, "" for one with none.
    @MainActor fileprivate var arrowPills: [String] { arrows.map { arrow in adornmentFrames(of: arrow.id).first { $0.adornment == .of(ChannelPill.self) }?.label.text ?? "" } }
    @MainActor fileprivate var faint: [Bool] { arrows.map { arrowLook(of: $0.id)?.isFaint == true } }
    /// Marks row `index` of a card on the board shown.
    @MainActor fileprivate func markRow(_ index: Int, of title: String, as diff: Diff?) throws {
        let card = try shape(titled: title)
        markRows([try require(registry.parts(of: card))[index].id], of: card.id, as: diff)
    }
}

/// What `canvas changes` answers, run as the app's server runs it.
@MainActor private func changes(_ params: [String: JSON], on editor: CanvasEditor) throws -> JSON {
    try awaitResult { () async -> Result<JSON, RPCError> in
        do throws(RPCError) {
            return .success(try await editor.registry.hostCommands.run("changes", .object(params), editor))
        } catch {
            return .failure(error)
        }
    }.get()
}

/// A result's rows, a line each: `updated refunds: + amount int`, `deleted writes RefundsService.cancel → refunds`.
private func told(_ answer: JSON) -> [String] {
    answer["changes"]?.arrayValue?.map { row in
        func at(_ end: String) -> String { (row[end]?.stringValue ?? "?") + (row[end + "Row"]?.stringValue.map { "." + $0 } ?? "") }
        let called = row["title"]?.stringValue ?? (row["from"] == nil ? row["kind"]?.stringValue ?? "" : at("from") + " → " + at("to"))
        let rows = row["rows"]?.arrayValue?.compactMap(\.stringValue).joined(separator: "; ")
        return (row["did"]?.stringValue ?? "") + " " + called + (row["on"]?.stringValue.map { " in " + $0 } ?? "") + (rows.map { ": " + $0 } ?? "")
    } ?? []
}

/// A change proposed on two boards: what the skill's page draws, and a table in the subboard it's billed from.
@MainActor private func proposal() throws -> CanvasEditor {
    let editor = try diffEditor(#"""
        class "RefundsService" methods: "find(id)\ncreate(order)\ncancel(refund)"
        class "PaymentsGateway" right of "RefundsService" (gap: 300) methods: "refund(charge)"
        table "refunds" below "PaymentsGateway" (gap: 200) columns: "id uuid pk\namount int\nfull boolean"
        subboard "billing" below "RefundsService" (gap: 300)
        edge "RefundsService".create -> "PaymentsGateway".refund channel: calls
        edge "RefundsService".cancel -> "refunds" channel: writes
        """#)
    _ = try drawnInProcess(#"""
        class "RefundsService" methods: "+ list(order)\n- create(order)\n+ create(order, reason)\n- cancel"
        table "refunds" columns: "+ reason text null\n~ amount bigint\n- full"
        class "RefundPolicy" above "PaymentsGateway" (gap: 200) diff: added methods: "check(order)"
        edge "RefundsService".create -> "RefundPolicy".check channel: calls
        edge "RefundsService".find -> "PaymentsGateway".refund channel: calls diff: added
        """#, on: editor)
    _ = try drawnInProcess(#"table "invoices" in "billing" columns: "id uuid pk\n+ paid boolean""#, on: editor)
    return editor
}

@MainActor let diffsShippedTests = Suite("Changes marked, shipped", [
    test("an arrow at a row or a card that's new is new, and one at a row that's going goes with it: the sign before its channel's word, alone where that goes unsaid; one between two that stay has its own; the line of one that's going is faint") {
        let editor = try diffEditor()
        expectEqual(editor.arrowPills, ["+", "", "\u{2212}", "+", "reads", "+ reads", "~ writes", "\u{2212} writes"])
        expectEqual(editor.faint, [false, false, true, false, false, false, false, true])
        let pills = editor.arrows.map { arrow in editor.adornmentFrames(of: arrow.id).first { $0.adornment == .of(ChannelPill.self) }?.label }
        expect(try require(pills[5]).tint == require(pills[4]).tint, "in its channel's color, as ever")
        expect(try require(pills[0]).tint == require(pills[3]).tint && require(pills[0]).tint != require(pills[2]).tint, "a sign alone in its own")
        expectEqual(pills.map { $0?.opacity ?? 1 }, [1, 1, 0.75, 1, 1, 1, 1, 0.75])
        let again = try drawnInProcess(refunds, on: editor)
        expectEqual(again["changes"]?.arrayValue?.compactMap { $0["did"]?.stringValue }.filter { $0 != "unchanged" } ?? [], [], "the same script says what's there")
        expectEqual(editor.accessibleDescription(of: editor.arrows[7].id)?.label.hasSuffix(", removed"), true)
    },
    test("a mark set or cleared on a row or a card is on the arrows at it at once, with nothing written to them; Undo takes it off them") {
        let editor = try diffEditor()
        let arrows = editor.arrows
        try editor.markRow(0, of: "RefundsService", as: .removed)
        expectEqual(editor.arrowPills[4], "\u{2212} reads")
        expectEqual(editor.faint[4], true)
        try editor.markRow(1, of: "RefundsService", as: nil)
        expectEqual([editor.arrowPills[0], editor.arrowPills[5]], ["+", "reads"], "still new at its other end")
        editor.mark([try editor.shape(titled: "refunds").id], as: .removed)
        expectEqual(editor.arrowPills.suffix(4), ["\u{2212} reads", "\u{2212} reads", "\u{2212} writes", "\u{2212} writes"], "a card that goes takes every arrow at it")
        expectEqual(editor.arrows, arrows, "the arrows as they were")
        editor.undo()
        editor.undo()
        editor.undo()
        expectEqual(editor.arrowPills, ["+", "", "\u{2212}", "+", "reads", "+ reads", "~ writes", "\u{2212} writes"])
        expectEqual(editor.faint, [false, false, true, false, false, false, false, true])
    },
    test("a line that's going is drawn faint, its heads with it, in full and zoomed out, light and dark; the others in ink") {
        let editor = try diffEditor(#"""
            class "A" methods: "stay()\n- go()"
            class "B" right of "A" (gap: 300) methods: "stay()\n- go()"
            edge "A".stay -> "B".stay
            edge "A".go -> "B".go
            """#)
        let frames = try ["A", "B"].map { try require(editor.shapeContext.frame(of: editor.shape(titled: $0).id)) }
        for (zoom, dark) in [(1.0, false), (1.0, true), (0.3, false), (0.3, true)] {
            editor.camera = Camera(origin: CGPoint(x: frames[0].minX - 40, y: frames[0].minY - 40), zoom: zoom)
            let rep = renderBitmap(editor, size: CGSize(width: 1000, height: 300), dark: dark)
            // A third of the way along, clear of the pill on the one that's going.
            let inks = try editor.arrows.map { arrow -> Int in
                let body = try require(editor.arrowGeometry(of: arrow.id)?.levelBody), p = pixel(rep, at: editor.camera.toView(body.point(at: 0.25)))
                return abs(p[0] - (dark ? 30 : 247))
            }
            // A line is under a pixel and a half wide zoomed out.
            expect(inks[0] > (zoom == 1 ? 190 : 90), "\(zoom) \(dark): \(inks)")
            expect(inks[1] > 30 && Double(inks[1]) < Double(inks[0]) * 0.65, "\(zoom) \(dark): \(inks)")
        }
    },
    test("an arrow into a pill for a card on another board says what that card says, or the row of it the arrow goes to, marked there") {
        let editor = try diffEditor(#"subboard "billing""#)
        _ = try drawnInProcess(#"class "Invoices" in "billing" methods: "send()\nvoid()""#, on: editor)
        _ = try drawnInProcess(#"""
            class "Job" right of "billing" (gap: 200) methods: "run()\nstop()"
            edge "Job".run -> "Invoices" channel: calls
            edge "Job".stop -> "Invoices".void channel: calls
            """#, on: editor)
        expectEqual(editor.arrowPills, ["", ""])
        let invoices = try require(editor.file.everyBoard.flatMap { editor.file[$0].shapes }.first { $0[TitleProperty.self] == "Invoices" })
        expect(editor.document[invoices.id] == nil, "on another board")
        editor.mark([invoices.id], as: .added)
        expectEqual(editor.arrowPills, ["+", "+"])
        editor.mark([invoices.id], as: nil)
        expectEqual(editor.arrowPills, ["", ""])
        editor.transact(on: BoardID(owner: try editor.shape(titled: "billing").id)) { transaction in
            transaction.update(invoices.id, as: CodeClass.self) { $0.props.methods[1].diff = .removed }
        }
        expectEqual(editor.arrowPills, ["", "\u{2212}"], "the one at that row")
        expectEqual(editor.faint, [false, true])
        // So far out that no pill is made, and as the card goes: the pill is left, and the arrows at it stay.
        editor.camera.zoom = 0.1
        editor.mark([invoices.id], as: .removed)
        expectEqual(editor.faint, [true, true])
        editor.transact(on: BoardID(owner: try editor.shape(titled: "billing").id)) { $0.delete([invoices.id]) }
        expectEqual(editor.faint, [false, false], "nothing there says they go")
        editor.undo()
        expect(editor.showBoard(.root), "undoing it showed its board")
        expectEqual(editor.faint, [true, true])
    },
    test("a closed group's arrows drawn as one say what they all are, or nothing where they differ, before their count") {
        let editor = try diffEditor(#"""
            api "orders API" endpoints: "/orders\nPOST /orders/new\nPATCH /orders/{id}\nDELETE /orders/{id}\n/payments\nGET /payments/{id}"
            table "orders" right of "orders API" (gap: 260) columns: "id uuid pk"
            edge "orders API"."POST /orders/new" -> "orders" channel: writes via: none
            edge "orders API"."PATCH /orders/{id}" -> "orders" channel: writes via: none
            edge "orders API"."DELETE /orders/{id}" -> "orders" channel: writes via: none
            """#)
        let api = try editor.shape(titled: "orders API").id, arrows = editor.arrows.map(\.id)
        editor.rowFolds?.fold([api])
        @MainActor func pill() -> [String] { editor.arrowPills.filter { !$0.isEmpty } }
        expectEqual(pill(), ["writes · 3"])
        editor.mark(arrows, as: .removed)
        expectEqual(pill(), ["\u{2212} writes · 3"])
        expectEqual(editor.arrows.contains { editor.arrowLook(of: $0.id)?.isFaint == true && editor.connectionBundle(of: $0.id)?.count == 3 }, true, "the one line drawn for them is faint")
        editor.mark([arrows[1]], as: nil)
        expectEqual(pill(), ["writes · 3"], "they differ")
        expect(!editor.arrows.contains { editor.connectionBundle(of: $0.id)?.count == 3 && editor.arrowLook(of: $0.id)?.isFaint == true })
        editor.mark([try editor.shape(titled: "orders").id], as: .added)
        expectEqual(pill(), ["writes · 3"], "two are still to go")
        editor.mark(arrows, as: nil)
        expectEqual(pill(), ["+ writes · 3"], "each new with the table")
    },
    test("a key typed on a column that stays is an arrow that's new; one that goes elsewhere says where it went; discarded, both are as they were") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        try w.turnKitOn()
        try w.draw(#"""
            table "customers" columns: "id uuid pk"
            table "clients" below "customers" (gap: 100) columns: "id uuid pk"
            table "orders" right of "customers" (gap: 300) columns: "id uuid pk\ncustomer_id uuid\nclient_id uuid"
            edge "orders".customer_id -> "customers".id
            """#)
        let editor = w.editor, orders = try editor.shape(titled: "orders")
        var held: [Column] { editor.document[orders.id]?.typed(as: DatabaseTable.self)?.props.columns ?? [] }
        @MainActor func keys() -> [String] {
            editor.arrows.compactMap { arrow in
                guard let column = held.first(where: { $0.id == arrow.props.start.binding?.part }), let to = arrow.props.end.binding?.shapeID else { return nil }
                let mark = arrow[DiffProperty.self].map { " " + $0.rawValue } ?? "", title = editor.document[to]?[TitleProperty.self] ?? ""
                return column.name + " → " + title + mark
            }.sorted()
        }
        @MainActor func columns() -> [String] { held.map { DiffLines.written($0.said, $0.diff) + ($0.was.map { " (was \($0))" } ?? "") } }
        @MainActor func retype(_ row: Int, _ line: String) throws {
            editor.selectedShapeIDs = [orders.id]
            editor.beginEditing(orders.id)
            w.window.settle()
            let view = try require(w.canvas.descendants(LineRowsView.self).first)
            view.go(to: .row(try require(editor.registry.parts(of: orders))[row].id))
            w.window.settle()
            view.field.setSelectedRange(NSRange(location: 0, length: (view.field.string as NSString).length))
            w.window.type(line)
            w.window.settle()
            w.window.press(.escape)
            w.window.settle()
            if editor.editingShapeID != nil { editor.endEditing() }
            w.window.settle()
        }
        try retype(1, "~ customer_id uuid → clients.id")
        expectEqual(keys(), ["customer_id → clients"], "re-aimed: the line under it says where it was")
        expectEqual(columns()[1], "~ customer_id uuid (was customer_id uuid → customers.id)")
        try retype(2, "~ client_id uuid → clients.id")
        expectEqual(keys(), ["client_id → clients added", "customer_id → clients"])
        expectEqual(columns()[2], "~ client_id uuid", "its line says what it did: the arrow is what's new")
        editor.selectedShapeIDs = [orders.id]
        expect(editor.perform(.discardChanges))
        expectEqual(columns(), ["id uuid pk", "customer_id uuid", "client_id uuid"])
        // The new key's arrow is between the two tables: it goes with both chosen, or with nothing selected.
        expectEqual(keys(), ["client_id → clients added", "customer_id → customers"])
        editor.selectedShapeIDs = []
        expect(editor.perform(.discardChanges))
        expectEqual(keys(), ["customer_id → customers"])
    },
    test("seen from far off, the rows and cards that change are still in their colors, where no row is drawn; a board with none draws none") {
        let editor = try diffEditor(#"""
            class "A" methods: "one()\n+ two()\nthree()\n- four()\nfive()"
            class "B" right of "A" (gap: 200) diff: modified methods: "one()\ntwo()"
            table "C" right of "B" (gap: 200) columns: "id uuid pk\n~ total int" rules: "+ check (total > 0)"
            api "D" right of "C" (gap: 200) endpoints: "/orders\nGET /{id}\n+ POST /new"
            class "E" right of "D" (gap: 200) methods: "one()\ntwo()"
            """#)
        let all = editor.document.shapes.compactMap { editor.shapeContext.frame(of: $0) }.reduce(CGRect.null) { $0.union($1) }
        for zoom in [0.15, 0.05] {
            editor.camera = Camera(origin: CGPoint(x: all.minX - 20, y: all.minY - 20), zoom: zoom)
            let rep = renderBitmap(editor, size: CGSize(width: 500, height: 100), scale: 4)
            /// The hues met on a card: how many of its pixels are clearly green, red or amber.
            @MainActor func hues(_ title: String) throws -> [Bool] {
                let frame = editor.camera.toView(try require(editor.shapeContext.frame(of: editor.shape(titled: title).id)))
                var green = 0, red = 0, amber = 0
                for x in stride(from: frame.minX + 1, to: frame.maxX - 1, by: 0.25) {
                    for y in stride(from: frame.minY, to: frame.maxY, by: 0.25) {
                        let p = pixel(rep, at: CGPoint(x: x, y: y), scale: 4)
                        if p[1] > p[0] + 20, p[1] > p[2] + 10 { green += 1 }
                        if p[0] > p[1] + 25, abs(p[1] - p[2]) < 25 { red += 1 }
                        if p[0] > p[2] + 50, p[1] > p[2] + 30 { amber += 1 }
                    }
                }
                return [green, red, amber].map { $0 > 8 }
            }
            expectEqual(try hues("A"), [true, true, false], "\(zoom)")
            expectEqual(try hues("B"), [false, false, true], "\(zoom)")
            expectEqual(try hues("C"), [true, false, true], "\(zoom)")
            expectEqual(try hues("D"), [true, false, false], "\(zoom)")
            expectEqual(try hues("E"), [false, false, false], "\(zoom)")
        }
    },
    test("a script's signed lines are about the rows of their names, as a diff's: a pair is one row modified, a name alone takes one out, a row left out stays, and the same script again changes nothing") {
        let before = #"""
            api "orders API" endpoints: "/orders\nGET /orders/{id} → 200\nPOST /orders/{id}/refunds → 201\nPOST /orders/{id}/refund-all"
            class "RefundsService" below "orders API" (gap: 200) methods: "find(id)\ncreate(order)\nrefundAll(order)"
            table "refunds" below "RefundsService" (gap: 200) columns: "id uuid pk\nstatus text\nfull boolean" rules: "check (status <> '')"
            """#
        let after = #"""
            api "orders API" endpoints: "+ GET /orders/{id}/refunds → 200\n~ POST /orders/{id}/refunds (NewRefund) → 201\n- POST /orders/{id}/refund-all"
            class "RefundsService" methods: "+ list(order)\n- create(order)\n+ create(order, reason)\n- refundAll"
            table "refunds" columns: "+ amount int\n~ status refund_status\n- full" rules: "+ check (amount > 0)\n- check (status <> '')"
            """#
        let editor = try diffEditor(before)
        @MainActor func rows(_ title: String) throws -> [String] {
            func line(_ row: some Diffed) -> String { DiffLines.written(row.said, row.diff) + (row.was.map { " (was \($0))" } ?? "") }
            let record = try editor.shape(titled: title)
            if let code = record.typed(as: CodeClass.self)?.props { return code.methods.map(line) }
            if let api = record.typed(as: API.self)?.props { return api.endpoints.map(line) }
            if let table = record.typed(as: DatabaseTable.self)?.props { return table.columns.map(line) + table.rules.map(line) }
            return []
        }
        for _ in 0..<2 {
            let answer = try drawnInProcess(after, on: editor)
            expectEqual(try rows("orders API"), ["/orders", "GET /{id} → 200", "+ GET /{id}/refunds → 200", "~ POST /{id}/refunds (NewRefund) → 201 (was POST /{id}/refunds → 201)", "- POST /{id}/refund-all"])
            expectEqual(try rows("RefundsService"), ["find(id)", "+ list(order)", "~ create(order, reason) (was create(order))", "- refundAll(order)"])
            expectEqual(try rows("refunds"), ["id uuid pk", "+ amount int", "~ status refund_status (was status text)", "- full boolean", "+ check (amount > 0)", "- check (status <> '')"])
            expectEqual(answer["warnings"]?.arrayValue?.count ?? 0, 0, "\(answer["warnings"] ?? nil)")
        }
        let again = try drawnInProcess(after, on: editor)
        expectEqual(again["changes"]?.arrayValue?.map { $0["did"] }, ["unchanged", "unchanged", "unchanged"])
        // JSON says the same, and a row written again with no sign stays, its mark off.
        _ = try drawnInProcess(#"""
            class "RefundsService" methods: [{"name": "find", "diff": "modified", "was": "get(id)"}, {"name": "list", "diff": null}]
            table "refunds" columns: "amount int"
            """#, on: editor)
        expectEqual(try rows("RefundsService"), ["~ find(id) (was get(id))", "list(order)", "~ create(order, reason) (was create(order))", "- refundAll(order)"])
        expectEqual(try rows("refunds")[1], "amount int")
        // A sign in an item's words is its mark, whichever card it's of.
        _ = try drawnInProcess(#"""
            api "orders API" endpoints: [{"method": "+ PUT", "path": "/orders/{id}"}]
            class "RefundsService" methods: [{"name": "- find"}]
            table "refunds" columns: [{"name": "+ note", "type": "text"}] rules: [{"text": "+ unique (amount, status)"}, "- check (amount > 0)"]
            """#, on: editor)
        let routes = try rows("orders API")
        expect(routes.contains("+ PUT /{id}"), "\(routes)")
        expectEqual(try rows("RefundsService")[0], "- find(id)")
        let signed = try rows("refunds")
        expect(["+ note text", "+ unique (amount, status)", "- check (amount > 0)"].allSatisfy(signed.contains), "\(signed)")
        expect(try refusedInProcess(#"class "RefundsService" diff: gone"#, on: editor).message.contains("diff"))
    },
    test("a script is told of signs it likely didn't mean: one with no space after it, and a row to take out or change that isn't there; once") {
        let editor = try diffEditor(#"""
            api "orders API" endpoints: "/orders\nGET /orders/{id}"
            class "RefundsService" right of "orders API" (gap: 200) methods: "find(id)\ncreate(order)"
            table "refunds" right of "RefundsService" (gap: 200) columns: "id uuid pk\nemail text unique" rules: "check (email <> '')"
            """#)
        @MainActor func said(_ script: String) throws -> [String] {
            try drawnInProcess(script, on: editor)["warnings"]?.arrayValue?.compactMap { $0["message"]?.stringValue }.filter { !$0.contains("over") } ?? []
        }
        expectEqual(try said(#"class "RefundsService" methods: "+audit(order)\n-find""#),
                    [#""RefundsService": methods: "+audit(order)" and "-find" are named sign and all (a space after the sign marks the row: "+ audit(order)")"#])
        expectEqual(try said(#"class "RefundsService" methods: "+audit(order, reason)""#), [], "it's called that now")
        expectEqual(try said(#"class "RefundsService" methods: "- findd""#),
                    [#""RefundsService": methods: there's no "findd" to take out, so it's put in, marked removed (did you mean "find"?)"#])
        expectEqual(try said(#"class "RefundsService" methods: "- findd""#), [])
        expectEqual(try said(#"class "RefundsService" methods: "~ issue(order)\n~ cancel""#),
                    [#""RefundsService": methods: there's no "issue" or "cancel" to change, so they're put in, marked modified"#])
        expectEqual(try said(#"class "RefundsService" methods: "- create\n+ list(order)\n- pay(order)\n+ pay(order, card)""#), [], "a pair says what it was, whether or not it was here")
        expectEqual(try said(#"class "RefundsService" methods: [{"name": "refnd", "diff": "removed"}, {"name": "-sync"}]"#).count, 2)
        expectEqual(try said(#"table "refunds" columns: "-amount int\n- note""#),
                    [#""refunds": columns: "-amount int" is named sign and all (a space after the sign marks the row: "- amount int")"#,
                     #""refunds": columns: there's no "note" to take out, so it's put in, marked removed"#])
        expectEqual(try said(#"table "refunds" rules: "- unique (email)\n- check (email <> '')""#), [], "the first is its column's own mark")
        expectEqual(try said(#"table "refunds" rules: "- check (id <> '')""#), [#""refunds": rules: there's no "check (id <> '')" to take out, so it's put in, marked removed (did you mean "check (email <> '')"?)"#])
        expectEqual(try said(#"api "orders API" endpoints: "+PUT /orders/{id}""#),
                    [#""orders API": endpoints: "+PUT /orders/{id}" isn't read (put a space after its sign: + PUT /orders/{id})"#])
        expectEqual(try said(#"api "orders API" endpoints: "- GET /orders/{id}\n- GET /orders/{id}/lines""#),
                    [#""orders API": endpoints: there's no "GET /orders/{id}/lines" to take out, so it's put in, marked removed (did you mean "GET /orders/{id}"?)"#])
        expectEqual(try said(#"class "Exporter" below "orders API" (gap: 200) methods: "run()\n- stop()""#), [], "a new card's rows may come and go from its first")
        let refused = try refusedInProcess(#"table "refunds" rules: "+unique (id, email)""#, on: editor)
        expect(refused.hint?.contains("+ unique (id, email)") == true, "\(refused)")
    },
    test("canvas changes apply makes what's marked in the file so, on every board, in one step, the window where it was; a dry run says the same and changes nothing; again, there's nothing to do") {
        let editor = try proposal(), board = editor.board, before = editor.file
        let rows = ["updated RefundsService: + list(order); ~ create(order, reason) (was create(order)); - cancel(refund)",
                    "updated refunds: + reason text null; ~ amount bigint (was amount int); - full boolean",
                    "deleted RefundsService.cancel → refunds", "updated RefundPolicy", "updated RefundsService.find → PaymentsGateway.refund",
                    "updated invoices in billing: + paid boolean"]
        let dry = try changes(["outcome": "apply", "dryRun": true], on: editor)
        expectEqual(told(dry), rows)
        expectEqual(dry["dryRun"], true)
        expect(editor.file == before, "nothing changed")
        let answer = try changes(["outcome": "apply"], on: editor)
        expectEqual(told(answer), rows)
        expectEqual(answer["counts"], ["deleted": 1, "updated": 5])
        expectEqual(answer["warnings"], [])
        expectEqual([editor.undoHistory.undoName, editor.board == board ? "same board" : ""], ["Apply Changes", "same board"])
        expect(!editor.showableBoards.contains { editor.file[$0].shapes.contains { $0.diff != nil } })
        let service = try require(editor.shape(titled: "RefundsService").typed(as: CodeClass.self)).props.methods
        expectEqual(service.map { DiffLines.written($0.said, $0.diff) }, ["find(id)", "list(order)", "create(order, reason)"])
        expectEqual(editor.arrowPills.filter { $0.contains("+") || $0.contains("\u{2212}") }, [])
        let again = try changes(["outcome": "apply"], on: editor)
        expectEqual([again["changes"], again["warnings"]], [[], ["nothing in the file is marked"]])
        editor.undo()
        expect(editor.file == before, "one Undo brings it all back, on both boards")
    },
    test("canvas changes discard of shapes it names is of those, what's inside them and the arrows between; a locked card stays and is said; a name that's no shape's is refused") {
        let editor = try proposal()
        expectEqual(told(try changes(["outcome": "discard", "shape": ["billing"]], on: editor)), ["updated invoices in billing: + paid boolean"], "what's inside a subboard")
        expectEqual(told(try changes(["outcome": "discard", "shape": ["RefundsService", "PaymentsGateway"]], on: editor)),
                    ["updated RefundsService: + list(order); ~ create(order, reason) (was create(order)); - cancel(refund)", "deleted RefundsService.find → PaymentsGateway.refund"])
        expectEqual(try require(editor.shape(titled: "RefundsService").typed(as: CodeClass.self)).props.methods.map { DiffLines.written($0.said, $0.diff) },
                    ["find(id)", "create(order)", "cancel(refund)"])
        expectEqual(try changes(["outcome": "discard", "shape": ["RefundsService"]], on: editor)["warnings"], ["nothing of what --shape names is marked"])
        _ = try drawnInProcess(#"table "refunds" locked: true"#, on: editor)
        let answer = try changes(["outcome": "apply"], on: editor)
        expectEqual(told(answer), ["updated RefundPolicy"])
        expectEqual(answer["warnings"], [#""refunds" can't be changed (locked, or in something that is), so what's marked there stays"#])
        _ = try drawnInProcess(#"edge "RefundsService".find -> "PaymentsGateway".refund channel: calls diff: added locked: true"#, on: editor)
        expectEqual(try changes(["outcome": "apply", "shape": ["RefundsService", "PaymentsGateway"]], on: editor)["warnings"],
                    [#"the arrow from "RefundsService" to "PaymentsGateway" can't be changed (locked, or in something that is), so what's marked there stays"#])
        for (params, reason) in [(["outcome": "apply", "shape": ["Refunds Service"]], "unknown_title"), (["outcome": "undo"], "invalid_params"), ([:], "invalid_params")] as [([String: JSON], String)] {
            do {
                _ = try changes(params, on: editor)
                expect(false, "\(params) should be refused")
            } catch let error as RPCError {
                expectEqual(error.data?["reason"]?.stringValue, reason, error.message)
            }
        }
    },
    test("canvas changes of a card being typed in keeps the line typed first; an arrow into a pill is between the cards it joins") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        try w.turnKitOn()
        try w.draw(#"""
            subboard "billing"
            class "RefundsService" right of "billing" (gap: 300) methods: "+ list(order)\nfind(id)"
            """#)
        try w.draw(#"table "invoices" in "billing" columns: "id uuid pk""#)
        try w.draw(#"edge "RefundsService".find -> "invoices" channel: reads diff: added"#)
        let editor = w.editor, service = try editor.shape(titled: "RefundsService")
        editor.beginEditing(service.id)
        w.window.settle()
        let view = try require(w.canvas.descendants(LineRowsView.self).first)
        view.go(to: .row(try require(editor.registry.parts(of: service))[1].id))
        w.window.settle()
        w.window.type("2")
        w.window.settle()
        let answer = try changes(["outcome": "apply", "shape": ["RefundsService", "invoices"]], on: editor)
        expectEqual(told(answer).first, "updated RefundsService: + list(order)")
        expectEqual(told(answer).last, "updated RefundsService.find → invoices")
        let methods = try require(editor.shape(titled: "RefundsService").typed(as: CodeClass.self)).props.methods
        expectEqual(methods.map(\.diff), [nil, nil])
        expect(methods[1].said.contains("2"), "\(methods[1].said)")
    },
    test("a card and an arrow take diff: whole, null takes it off, and what's marked is drawn so whatever it's drawn from") {
        let editor = try diffEditor(#"""
            class "A" diff: added methods: "one()"
            class "B" right of "A" (gap: 300) methods: "one()"
            class "C" right of "B" (gap: 300) methods: "one()"
            edge "A".one -> "B".one
            edge "B".one -> "C".one diff: removed
            """#)
        expectEqual(editor.arrowPills, ["+", "\u{2212}"])
        _ = try drawnInProcess(#"""
            class "A" diff: null
            edge "B".one -> "C".one diff: null
            """#, on: editor)
        expectEqual(editor.arrowPills, ["", ""])
        expectEqual(try editor.shape(titled: "A").diff, nil)
    },
    test("an endpoint taken out of its API, and put back in one, keeps its mark; a script and a query say it of one standing alone as of any card") {
        let editor = try diffEditor(#"api "orders API" endpoints: "GET /orders\n+ POST /orders""#)
        let api = try editor.shape(titled: "orders API").id, row = try require(editor.registry.parts(of: editor.shape(titled: "orders API")))[1].id
        editor.selectedShapeIDs = [api]
        editor.selectItems([AnyHashable(row)], of: api)
        let menu = try require(editor.menuForSelection(omitting: []))
        try menu.choose("Take Out Endpoint")
        let alone = try require(editor.document.shapes.first { $0.kind == StandaloneEndpoint.kind })
        expectEqual([alone.diff, alone.typed(as: StandaloneEndpoint.self)?.props.endpoint.diff], [.added, .added])
        editor.mark([alone.id], as: .removed)
        expectEqual(editor.document[alone.id]?.typed(as: StandaloneEndpoint.self)?.props.endpoint.diff, .removed)
    },
])
