import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import Connections
import Engineering
import LineRows
import Selection
import TestKit
import Titles
import Topology

// Marks set by hand, whole cards that are marked, and what's marked made so or taken back: Mark as ▸ in the menu of rows, cards and
// connections; a marked card's name; a connection's mark from what it's at, as VoiceOver says it; and Apply Changes and Discard Changes.
// Straps (CanvasTesting's) are the connector, as an arrow is when the kit ships: how an arrow shows a mark is CompositionTests'.

extension KitBench {
    /// A class whose methods are a diff's lines.
    func marked(_ name: String, _ lines: String, at origin: CGPoint = CGPoint(x: 100, y: 100), width: CGFloat = 420) -> ShapeID {
        put(CodeClass(frame: CGRect(origin: origin, size: CGSize(width: width, height: 100)), methods: MethodGrammar.read(lines: lines)), name)
    }

    func markedAPI(_ name: String, _ lines: String, at origin: CGPoint = CGPoint(x: 100, y: 400)) -> ShapeID {
        put(API(frame: CGRect(origin: origin, size: CGSize(width: 520, height: 100)), endpoints: EndpointGrammar.read(lines: lines)), name)
    }

    func markedTable(_ name: String, _ lines: String, rules: [TableRule] = [], at origin: CGPoint = CGPoint(x: 600, y: 100)) -> ShapeID {
        put(DatabaseTable(frame: CGRect(origin: origin, size: CGSize(width: 320, height: 100)), columns: ColumnGrammar.read(lines: lines), rules: rules), name)
    }

    private func put(_ props: some ShapeProps, _ name: String) -> ShapeID {
        let id = h.add(props, titled: name)
        editor.undoHistory.seal()
        return id
    }

    /// A strap between two rows, or cards as wholes, on `channel`.
    @discardableResult
    func strap(_ from: ShapeID, _ fromRow: Int?, _ to: ShapeID, _ toRow: Int?, _ channel: ChannelID? = nil, _ diff: Diff? = nil) -> ShapeID {
        var strap = ShapeRecord(Strap(from: PartAddress(from, part: fromRow.map { row($0, of: from) }), to: PartAddress(to, part: toRow.map { row($0, of: to) })))
        strap[ChannelProperty.self] = channel
        strap[DiffProperty.self] = diff
        editor.transact { $0.insert(strap) }
        editor.undoHistory.seal()
        return strap.id
    }

    func has(_ id: ShapeID) -> Bool { editor.document[id] != nil }
    func cardDiff(_ id: ShapeID) -> Diff? { editor.document[id]?.diff }

    func selectRows(_ rows: [Int], of id: ShapeID) {
        editor.selectedShapeIDs = [id]
        editor.selectItems(rows.map { AnyHashable(row($0, of: id)) }, of: id)
    }

    /// The menu a right-click on row `index` of a card opens, what's selected kept where the click is on it.
    func menu(onRow index: Int, of id: ShapeID) throws -> NSMenu { try require(h.secondaryClick(at: part(index, of: id).rect.center)) }

    /// What VoiceOver says a shape is.
    func said(_ id: ShapeID) -> String { editor.accessibleDescription(of: id)?.label ?? "" }

    /// The pill a card's name is in.
    func pill(_ id: ShapeID) -> AdornmentLabel? { editor.adornmentFrames(of: id).first { $0.label.text != nil }?.label }
}

private let marks = ["Mark as ▸", "  Added", "  Modified", "  Removed", "  —", "  ✓ No Change"]

@MainActor let markTests = Suite("Marking by hand, whole cards, and changes applied and discarded", [
    test("Mark as ▸ on the rows selected: one step for them all, named as a typed sign's is; the mark they share checked; No Change clears it; a locked card's shakes it") {
        let refusals = RefusalLog(), b = try KitBench(straps: true, refusals)
        let code = b.marked("RefundsService", "find(id)\ncreate(order)\nrefundAll(order)")
        b.selectRows([1, 2], of: code)
        let menu = try b.menu(onRow: 2, of: code)
        expect(menu.outline.contains(sequence: marks), "\(menu.outline)")
        try menu.choose("Mark as", "Removed")
        expectEqual(b.diff(code), ["find(id)", "- create(order)", "- refundAll(order)"])
        expectEqual(b.undoName, "Mark as Removed")
        expect(try b.menu(onRow: 2, of: code).outline.contains("  ✓ Removed"))
        b.selectRows([0, 1], of: code)
        expect(try !b.menu(onRow: 1, of: code).outline.contains { $0.contains("✓") }, "they differ")
        try b.menu(onRow: 1, of: code).choose("Mark as", "No Change")
        expectEqual(b.diff(code), ["find(id)", "create(order)", "- refundAll(order)"])
        expectEqual(b.undoName, "Clear Mark")
        b.editor.undo()
        b.editor.undo()
        expectEqual(b.diff(code), ["find(id)", "create(order)", "refundAll(order)"], "a step each")
        b.editor.freeze([code])
        refusals.refusals = []
        b.selectRows([0], of: code)
        try b.menu(onRow: 0, of: code).choose("Mark as", "Added")
        expectEqual(b.diff(code), ["find(id)", "create(order)", "refundAll(order)"])
        expectEqual(refusals.refusals, [[code]])
    },
    test("an endpoint, a path prefix, a column and a rule take it from their menus as a method does; a row marked modified keeps what it says when it's changed after") {
        let b = try KitBench(straps: true)
        let api = b.markedAPI("orders API", "/orders\nGET /{id}"), table = b.markedTable("orders", "id uuid pk\ntotal int", rules: [TableRule(text: "check (total >= 0)")])
        b.selectRows([0, 1], of: api)
        try b.menu(onRow: 1, of: api).choose("Mark as", "Modified")
        expectEqual(b.diff(api), ["~ /orders", "~ GET /{id}"])
        b.selectRows([1, 2], of: table)
        try b.menu(onRow: 1, of: table).choose("Mark as", "Added")
        expectEqual(b.diff(table), ["id uuid pk", "+ total int", "+ check (total >= 0)"])
        b.go(toRow: 1, of: api)
        b.field.setSelectedRange(NSRange(location: 2, length: 3))
        b.type("PUT")
        b.press(.escape)
        expectEqual(b.diff(api), ["~ /orders", "~ PUT /{id} (was GET /{id})"])
    },
    test("Mark as ▸ on cards and connections, one or many, in one step; a card's name shows the sign in the mark's color; VoiceOver says it; a box and a database take none") {
        let b = try KitBench(straps: true)
        let code = b.marked("RefundsService", "find(id)"), table = b.markedTable("refunds", "id uuid pk")
        let strap = b.strap(code, 0, table, nil)
        expectEqual(b.pill(code)?.systemImage, "cube")
        b.editor.selectedShapeIDs = [code, table, strap]
        let menu = try require(b.h.secondaryClick(at: CGPoint(x: 400, y: 108)))
        expect(menu.outline.contains(sequence: marks), "\(menu.outline)")
        try menu.choose("Mark as", "Modified")
        expectEqual([code, table, strap].map(b.cardDiff), [.modified, .modified, .modified])
        expectEqual(b.undoName, "Mark as Modified")
        expectEqual(b.pill(code)?.systemImage, "pencil")
        expectEqual(b.pill(code)?.text, "RefundsService")
        expectEqual([code, table].map(b.said), ["RefundsService, Class, modified", "refunds, Table, modified"])
        expect(b.said(strap).hasSuffix(", modified"), b.said(strap))
        expectEqual(b.diff(code), ["find(id)"], "its rows need nothing")
        b.editor.undo()
        expectEqual([code, table, strap].map(b.cardDiff), [nil, nil, nil])
        expectEqual(b.pill(code)?.systemImage, "cube")
        let database = b.h.add(Database(frame: CGRect(x: 100, y: 500, width: 300, height: 200)), titled: "shop"), box = b.h.add(Box(CGRect(x: 500, y: 500, width: 100, height: 100)), titled: nil)
        for (id, at) in [(database, CGPoint(x: 102, y: 600)), (box, CGPoint(x: 550, y: 550))] {
            b.editor.selectedShapeIDs = [id]
            expect(try !require(b.h.secondaryClick(at: at)).outline.contains("Mark as ▸"))
        }
    },
    test("a connection is new with the row or the card it's at, and goes with it; between two that stay it says its own; at one only modified it's nothing new; marked again as they are") {
        let b = try KitBench(straps: true)
        let code = b.marked("RefundsService", "find(id)\n+ list(page)\n~ create(order)\n- refundAll(order)"), table = b.markedTable("refunds", "id uuid pk\n+ amount int")
        let new = b.marked("RefundPolicy", "check(order)", at: CGPoint(x: 100, y: 500)), gone = b.marked("Legacy", "run()", at: CGPoint(x: 600, y: 500))
        b.editor.mark([new], as: .added)
        b.editor.mark([gone], as: .removed)
        @MainActor func mark(_ strap: ShapeID) -> String { String(b.said(strap).split(separator: ",").last!).trimmingCharacters(in: .whitespaces) }
        let straps = [b.strap(code, 0, table, 0), b.strap(code, 1, table, 0), b.strap(code, 2, table, 0), b.strap(code, 3, table, 0), b.strap(code, 0, table, 1),
                      b.strap(code, 0, new, 0), b.strap(gone, 0, code, 1), b.strap(code, 0, table, 0, nil, .modified), b.strap(code, 3, table, 0, nil, .added), b.strap(new, 0, code, 0, nil, .modified)]
        let said = straps.map(mark)
        expectEqual(said, [said[0], "added", said[0], "removed", "added", "added", "removed", "modified", "removed", "modified"])
        expect(!["added", "modified", "removed"].contains(said[0]), said[0])
        // Its mark is its end's, so there's none of its own to set; one that says its own has the menu.
        b.editor.selectedShapeIDs = [straps[1]]
        expect(b.editor.markable(straps) == [straps[0], straps[2], straps[7], straps[8], straps[9]], "\(b.editor.markable(straps).count)")
        b.selectRows([1, 3], of: code)
        try b.menu(onRow: 1, of: code).choose("Mark as", "No Change")
        expectEqual(straps.map(mark), [said[0], said[0], said[0], said[0], "added", "added", "removed", "modified", "added", "modified"], "as its ends are now")
        b.editor.mark([gone, new], as: nil)
        expectEqual(straps.map(mark), [said[0], said[0], said[0], said[0], "added", said[0], said[0], "modified", "added", "modified"])
    },
    test("Apply Changes on a card: what's to go goes, its connections with it, the marks and what rows were come off; one step, and Undo brings it all back") {
        let b = try KitBench(straps: true)
        let code = b.marked("RefundsService", "find(id)\n+ list(page)\n- create(order)\n+ create(order, reason)\n- refundAll(order)"), table = b.markedTable("refunds", "id uuid pk\n- full bool")
        let kept = b.strap(code, 2, table, 0), gone = b.strap(code, 3, table, 0)
        expectEqual(b.diff(code), ["find(id)", "+ list(page)", "~ create(order, reason) (was create(order))", "- refundAll(order)"])
        b.editor.selectedShapeIDs = [code]
        let menu = try require(b.h.secondaryClick(at: CGPoint(x: 300, y: 108)))
        expect(menu.outline.contains(sequence: ["Apply Changes", "Discard Changes"]), "\(menu.outline)")
        try menu.choose("Apply Changes")
        expectEqual(b.diff(code), ["find(id)", "list(page)", "create(order, reason)"])
        expectEqual([b.has(kept), b.has(gone)], [true, false])
        expectEqual(b.diff(table), ["id uuid pk", "- full bool"], "only the one selected")
        expectEqual(b.undoName, "Apply Changes")
        expect(!b.editor.canPerform(.applyChanges), "nothing of it is marked now")
        expect(try !require(b.h.secondaryClick(at: CGPoint(x: 300, y: 108))).outline.contains("Apply Changes"))
        b.editor.undo()
        expectEqual(b.diff(code), ["find(id)", "+ list(page)", "~ create(order, reason) (was create(order))", "- refundAll(order)"])
        expect(b.has(gone))
    },
    test("Discard Changes on a card: what's new goes, a modified row says what it said, with what only its card says, what was to go stays") {
        let b = try KitBench(straps: true)
        let code = b.marked("RefundsService", "find(id)\n+ list(page)\n- create(order)\n+ create(order, reason)\n- refundAll(order)"), table = b.markedTable("refunds", "id uuid pk")
        b.editor.transact { $0.update(code, as: CodeClass.self) { $0.props.methods[2].summary = "Refunds an order." } }
        let gone = b.strap(code, 1, table, 0), kept = b.strap(code, 3, table, 0), id = b.row(2, of: code)
        b.editor.selectedShapeIDs = [code]
        expect(b.editor.perform(.discardChanges))
        expectEqual(b.diff(code), ["find(id)", "create(order)", "refundAll(order)"])
        expectEqual([b.row(1, of: code) == id, b.methods(code)[1].summary == "Refunds an order.", b.has(gone), b.has(kept)], [true, true, false, true])
        expectEqual(b.undoName, "Discard Changes")
        b.editor.undo()
        expectEqual(b.diff(code), ["find(id)", "+ list(page)", "~ create(order, reason) (was create(order))", "- refundAll(order)"])
    },
    test("with nothing selected they're of the whole board: cards that come and go whole, whatever their rows say, and connections that say their own; in the menu bar and a right-click on the board") {
        for (command, left, rows) in [(CanvasCommand.applyChanges, [true, true, false, true, false], ["find(id)", "list()"]), (.discardChanges, [true, false, true, false, true], ["find(id)"])] {
            let b = try KitBench(straps: true)
            expect(!b.editor.canPerform(command), "nothing is marked")
            let code = b.marked("RefundsService", "find(id)\n+ list()"), new = b.marked("RefundPolicy", "check(order)\n- limit(order)", at: CGPoint(x: 100, y: 400))
            let old = b.marked("Legacy", "run()\n+ stop()", at: CGPoint(x: 600, y: 400))
            b.editor.mark([new], as: .added)
            b.editor.mark([old], as: .removed)
            let coming = b.strap(code, 0, code, 0, nil, .added), going = b.strap(code, 0, code, 0, nil, .removed)
            b.editor.selectedShapeIDs = []
            let menu = try require(b.h.secondaryClick(at: CGPoint(x: 900, y: 700)))
            expect(menu.outline.contains(sequence: ["Apply Changes", "Discard Changes"]), "\(menu.outline)")
            expect(!menu.outline.contains("Mark as ▸"))
            expect(b.editor.perform(command))
            expectEqual([code, new, old, coming, going].map(b.has), left)
            expectEqual([code, new, old, coming, going].compactMap(b.cardDiff), [])
            expectEqual(b.diff(code), rows)
            if b.has(new) { expectEqual(b.diff(new), ["check(order)"], "its own rows' marks with it") }
            if b.has(old) { expectEqual(b.diff(old), ["run()"]) }
            expect(!b.editor.canPerform(command))
            b.editor.undo()
            expectEqual([code, new, old, coming, going].map(b.has), [true, true, true, true, true], "one step")
            expectEqual([code, new, old, coming, going].map(b.cardDiff), [nil, .added, .removed, .added, .removed])
        }
    },
    test("of a database it's what's inside it, and the connections between; of rows selected, those alone; a locked card stays as it is, and shakes") {
        let refusals = RefusalLog(), b = try KitBench(straps: true, refusals)
        let shop = b.h.add(Database(frame: CGRect(x: 60, y: 60, width: 800, height: 400)), titled: "shop")
        let orders = b.markedTable("orders", "id uuid pk\n+ total int", at: CGPoint(x: 100, y: 120)), refunds = b.markedTable("refunds", "id uuid pk\n+ amount int", at: CGPoint(x: 500, y: 120))
        b.editor.transact { $0.setContainer([orders, refunds], to: shop) }
        let code = b.marked("Job", "+ run()", at: CGPoint(x: 100, y: 560))
        let inside = b.strap(orders, 0, refunds, 0, nil, .added), across = b.strap(code, nil, orders, 0, nil, .added)
        b.editor.selectedShapeIDs = [shop]
        expect(b.editor.perform(.applyChanges))
        expectEqual([b.diff(orders), b.diff(refunds), b.diff(code)], [["id uuid pk", "total int"], ["id uuid pk", "amount int"], ["+ run()"]])
        expectEqual([b.cardDiff(inside), b.cardDiff(across)], [nil, .added], "one with an end outside isn't the database's")
        b.editor.undo()
        b.selectRows([1], of: refunds)
        expect(b.editor.perform(.discardChanges))
        expectEqual([b.diff(orders), b.diff(refunds)], [["id uuid pk", "+ total int"], ["id uuid pk"]])
        b.editor.undo()
        b.selectRows([0], of: refunds)
        expect(!b.editor.canPerform(.applyChanges), "that row says nothing")
        b.editor.freeze([orders])
        let key = b.strap(orders, 0, refunds, 0, nil, .added)
        refusals.refusals = []
        b.editor.selectedShapeIDs = []
        expect(b.editor.perform(.applyChanges))
        expectEqual([b.diff(orders), b.diff(refunds), b.diff(code)], [["id uuid pk", "+ total int"], ["id uuid pk", "amount int"], ["run()"]])
        expectEqual(refusals.refusals, [[orders]])
        expectEqual(b.cardDiff(key), .added, "what starts at its row stays with it")
        expect(b.editor.perform(.discardChanges))
        expect(b.has(key), "and isn't taken back")
        b.editor.undoHistory.seal()
        b.editor.transact("Nudge") { $0.update(code, as: CodeClass.self) { $0.props.frame.origin.x += 10 } }
        expect(b.editor.perform(.applyChanges), "there's still something marked, and it's locked")
        expectEqual(b.undoName, "Nudge", "nothing done, so no step")
    },
    test("an API taken back: a path prefix and an endpoint say what they said, the endpoints under it their whole paths") {
        let b = try KitBench(straps: true)
        let api = b.markedAPI("orders API", "/orders\nGET /{id}\nPOST /{id}/refunds (Old) → 201")
        b.go(toRow: 0, of: api)
        b.field.setSelectedRange(NSRange(location: 0, length: 7))
        b.type("~ /purchases")
        b.press(.down)
        b.press(.down)
        b.caret(0)
        b.type("~ ")
        b.field.setSelectedRange(NSRange(location: 2, length: 4))
        b.type("PUT")
        b.press(.escape)
        expectEqual(b.diff(api), ["~ /purchases (was /orders)", "GET /{id}", "~ PUT /{id}/refunds (Old) → 201 (was POST /{id}/refunds (Old) → 201)"])
        b.editor.selectedShapeIDs = [api]
        expect(b.editor.perform(.discardChanges))
        expectEqual(b.diff(api), ["/orders", "GET /{id}", "POST /{id}/refunds (Old) → 201"])
        expectEqual(b.fullNames(api), ["GET /orders/{id}", "POST /orders/{id}/refunds"])
    },
    test("an endpoint standing alone is marked by its row: from its menu, its name and its paper show it; taken back it says what it said; applied, one that's going goes") {
        let b = try KitBench(straps: true)
        let endpoint = b.h.add(StandaloneEndpoint(frame: CGRect(x: 100, y: 100, width: 420, height: 60), endpoint: Endpoint(method: "GET", path: "/orders")), titled: nil)
        b.editor.undoHistory.seal()
        let height = b.editor.shapeContext.geometry(of: endpoint)!.bounds.height
        b.editor.selectedShapeIDs = [endpoint]
        expect(b.editor.mark([endpoint], as: .modified))
        expectEqual(b.cardDiff(endpoint), .modified)
        expectEqual(b.editor.document[endpoint]?.typed(as: StandaloneEndpoint.self)?.props.endpoint.diff, .modified)
        expectEqual(b.pill(endpoint)?.systemImage, "pencil")
        expect(b.said(endpoint).hasSuffix("modified"), b.said(endpoint))
        b.editor.transact { $0.update(endpoint, as: StandaloneEndpoint.self) { $0.props.endpoint.path = "/purchases"; $0.props.endpoint.was = "GET /orders" } }
        expectEqual(b.editor.shapeContext.geometry(of: endpoint)!.bounds.height, height + 20, "room for what it was")
        expect(b.editor.perform(.discardChanges))
        let back = b.editor.document[endpoint]?.typed(as: StandaloneEndpoint.self)?.props.endpoint
        expectEqual([back?.path, back?.was, back?.diff?.rawValue], ["/orders", nil, nil])
        b.editor.mark([endpoint], as: .removed)
        expect(b.editor.perform(.applyChanges))
        expect(!b.has(endpoint))
    },
    test("a rule that's a column's own mark, marked: the column is what's modified, with what it was; one that goes takes the mark off the column") {
        let b = try KitBench()
        let table = b.markedTable("customers", "id uuid pk\nemail text\nphone text unique\norg_id uuid")
        b.begin(table)
        for line in ["+ unique (email)", "- unique (phone)", "+ unique (email, org_id)"] {
            b.type(line)
            b.press(.return)
        }
        b.press(.escape)
        expectEqual(b.diff(table), ["id uuid pk", "~ email text unique (was email text)", "~ phone text (was phone text unique)", "org_id uuid", "+ unique (email, org_id)"])
        b.editor.selectedShapeIDs = [table]
        expect(b.editor.perform(.discardChanges))
        expectEqual(b.diff(table), ["id uuid pk", "email text", "phone text unique", "org_id uuid"])
    },
])

extension Array where Element == String {
    /// Whether it holds `run`, one after another.
    fileprivate func contains(sequence run: [String]) -> Bool { indices.contains { $0 + run.count <= count && Array(self[$0..<($0 + run.count)]) == run } }
}
