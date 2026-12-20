import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import Connections
import Draw
import Engineering
import Find
import Foundation
import LineRows
import Publishing
import Selection
import ShippedTesting
import Subboards
import TestKit
import TextEditing
import Titles

// What a relation's line in a method's card names, typed and picked, in a window as shipped: the nearest of two called alike, each told
// apart in the list, and nothing a line can't reach.

@MainActor private func shape(_ document: CanvasDocument, _ title: String) -> AnyShapeRecord? { document.shapes.first { $0[TitleProperty.self] == title } }

/// A method's card open on the line of what it does, the words typed, and the list it offers.
@MainActor private func relation(_ words: String, of row: PartID, in shape: ShapeID, _ w: EmptyBoardWindow) throws -> (card: LineCardView, walk: KeyWalk, offers: [String]) {
    let walk = w.walk()
    w.editor.selectedShapeIDs = [shape]
    w.editor.beginEditing(shape)
    w.window.settle()
    w.lineRows?.go(to: .row(row))
    w.window.settle()
    walk.press(Chord(Key.down, .command))
    let card = try require(w.canvas.cardView as? LineCardView)
    card.go(to: "relations 1")
    w.window.settle()
    w.type(words, with: walk)
    return (card, walk, try require(card.field(of: "relations 1")).listedOffers)
}

@MainActor let engineeringNamesShippedTests = Suite("Names in a relation's line, shipped", [
    test("two databases each with an orders table and an OrdersService: a pick goes where its line of the list says, and a name typed to the nearest") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        try w.draw(#"""
            database "shop" size: 700x420
            class "OrdersService" in "shop" methods: "create"
            table "orders" in "shop" columns: "id uuid pk"
            database "depot" right of "shop" (gap: 160) size: 900x420
            class "OrdersService" in "depot" methods: "create"
            table "orders" in "depot" columns: "id uuid pk"
            class "Job" in "depot" methods: "run"
            """#)
        let shop = try require(shape(editor.document, "shop")).id, job = try require(shape(editor.document, "Job")?.typed(as: CodeClass.self))
        let run = try require(job.props.methods.first).id, kinds = editor.registry.containingKinds
        /// The database the arrow the line makes ends in; nil for none made.
        @MainActor func home(_ words: String, pick: Int?) throws -> String? {
            let before = Set(editor.document.shapes.map(\.id))
            let (_, walk, _) = try relation(words, of: run, in: job.id, w)
            if let pick {
                for _ in 0..<pick { walk.press(Chord(Key.down)) }
                walk.press(.tab)
            } else {
                walk.press(.escape)
            }
            walk.press(.return)
            w.window.settle()
            let made = editor.document.shapes.filter { !before.contains($0.id) }.compactMap { $0.typed(as: Arrow.self) }
            for _ in 0..<4 { walk.press(.escape) }
            if !made.isEmpty { editor.transact("Clear") { for arrow in made { $0.delete([arrow.id]) } } }
            return made.first?.props.end.binding.map { editor.document.containers(of: $0.shapeID, containingKinds: kinds).contains(shop) ? "shop" : "depot" }
        }
        expectEqual(try home("writes orders", pick: nil), "depot", "typed: its own database's")
        expectEqual(try home("calls OrdersService.create", pick: nil), "depot", "typed: its own database's")
        for words in ["writes ord", "calls OrdersService.c"] {
            expectEqual(Set(try [0, 1].map { try home(words, pick: $0) }), ["shop", "depot"], "\(words): each of the two can be picked")
        }
    },
    test("a private table and a private class on another board aren't offered after writes and calls, where a public one is") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        try w.draw(#"""
            class "Job" methods: "run"
            subboard "billing" below "Job" (gap: 200)
            """#)
        _ = try drawnInProcess(#"""
            table "vault" in "billing" columns: "id uuid pk"
            table "invoices" below "vault" (gap: 100) in "billing" columns: "id uuid pk"
            class "Hidden" below "invoices" (gap: 100) in "billing" methods: "seize"
            class "Open" below "Hidden" (gap: 100) in "billing" methods: "send"
            """#, on: editor)
        let billing = BoardID(owner: try require(shape(editor.document, "billing")).id)
        let hidden = try ["vault", "Hidden"].map { try require(shape(editor.contents(of: billing), $0)).id }
        editor.transact(on: billing, "Make Private") { for id in hidden { $0.update(id) { $0[PrivateProperty.self] = true } } }
        editor.undoHistory.seal()
        let job = try require(shape(editor.document, "Job")?.typed(as: CodeClass.self)), run = try require(job.props.methods.first).id
        for (words, has, hasNot) in [("writes ", "invoices", "vault"), ("calls ", "Open.send", "Hidden.seize")] {
            let (_, walk, offers) = try relation(words, of: run, in: job.id, w)
            expect(offers.contains(has), "\(words): \(offers)")
            expect(!offers.contains(hasNot), "\(words): \(offers)")
            for _ in 0..<4 { walk.press(.escape) }
        }
    },
    test("a controller's create types `calls create`: the arrow goes to the service's create, the one the list offers, not to itself") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        w.canvas.menuPresenter = { _, _, _ in }
        try w.turnKitOn()
        try w.draw(#"""
            class "OrdersService" methods: "create"
            frame "web" right of "OrdersService" (gap: 160) size: 600x420
            class "OrdersController" in "web" methods: "create"
            """#)
        let service = try require(shape(editor.document, "OrdersService")).id
        let controller = try require(shape(editor.document, "OrdersController")?.typed(as: CodeClass.self))
        let (card, walk, offers) = try relation("calls create", of: controller.props.methods[0].id, in: controller.id, w)
        expectEqual(offers, ["OrdersService.create"])
        walk.press(.return)
        w.window.settle()
        expectEqual(editor.document.shapes.compactMap { $0.typed(as: Arrow.self)?.props.end.binding?.shapeID }, [service])
        expectEqual(card.field(of: "relations 1")?.string, "calls OrdersService.create")
    },
    test("two classes of one name on another board, one of them private: a call typed goes to the one that can be reached, whichever comes first") {
        for hiddenFirst in [false, true] {
            let w = try EmptyBoardWindow()
            defer { w.board.close() }
            let editor = w.editor
            w.canvas.menuPresenter = { _, _, _ in }
            try w.turnKitOn()
            try w.draw(#"""
                class "Job" methods: "run"
                subboard "billing" below "Job" (gap: 200)
                """#)
            let billing = BoardID(owner: try require(shape(editor.document, "billing")).id)
            for (id, y, hidden) in [("F0000000-0000-4000-8000-000000000000", 0.0, hiddenFirst), ("10000000-0000-4000-8000-000000000000", 300.0, !hiddenFirst)] {
                var code = ShapeRecord(id: ShapeID(try require(UUID(uuidString: id))),
                                       CodeClass(frame: CGRect(x: 0, y: y, width: 220, height: 54), methods: [try require(MethodGrammar.read("send"))]))
                code[TitleProperty.self] = "RefundsService"
                if hidden { code[PrivateProperty.self] = true }
                editor.transact(on: billing, "Add Class") { $0.insert(code) }
            }
            editor.undoHistory.seal()
            let job = try require(shape(editor.document, "Job")?.typed(as: CodeClass.self))
            let (card, walk, _) = try relation("calls RefundsService.send", of: job.props.methods[0].id, in: job.id, w)
            walk.press(.return)
            w.window.settle()
            expectEqual(editor.document.shapes.filter { $0.kind == Arrow.kind }.count, 1, "the private one first: \(hiddenFirst), \(card.field(of: "relations 1")?.string ?? "gone")")
        }
    },
    test("Find finds an endpoint standing alone by its method and path once, whether it has a name or is called by them") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        for (index, name) in ["", "createRefund"].enumerated() {
            editor.transact {
                $0.insert(ShapeRecord(StandaloneEndpoint(frame: CGRect(x: 100, y: 100 + CGFloat(index) * 300, width: 420, height: 44),
                                                         endpoint: Endpoint(method: "POST", path: "/orders/{id}/refunds", name: name))))
            }
        }
        let find = try require(editor.find)
        find.open()
        find.query = "refunds"
        w.window.spin { !find.isIndexing && find.isSettled }
        expectEqual(find.results.count, 2)
        expectEqual(find.total, 2, "a hit each: \((0..<find.results.count).map(find.rowLabel(of:)))")
        find.close()
    },
    test("a line that names only what it can't go to, a private class or table on another board or the row itself, is refused: its words stay, and the class shakes") {
        for words in ["calls Hidden.only", "calls Job.run", "calls run", "writes vault"] {
            let w = try EmptyBoardWindow()
            defer { w.board.close() }
            let editor = w.editor
            w.canvas.menuPresenter = { _, _, _ in }
            try w.turnKitOn()
            try w.draw(#"""
                class "Job" methods: "run"
                subboard "billing" below "Job" (gap: 200)
                """#)
            _ = try drawnInProcess(#"""
                class "Hidden" in "billing" methods: "only"
                table "vault" below "Hidden" (gap: 100) in "billing" columns: "id uuid pk"
                """#, on: editor)
            let billing = BoardID(owner: try require(shape(editor.document, "billing")).id)
            let hidden = try ["Hidden", "vault"].map { try require(shape(editor.contents(of: billing), $0)).id }
            editor.transact(on: billing, "Make Private") { for id in hidden { $0.update(id) { $0[PrivateProperty.self] = true } } }
            let job = try require(shape(editor.document, "Job")?.typed(as: CodeClass.self))
            let (card, walk, _) = try relation(words, of: job.props.methods[0].id, in: job.id, w)
            walk.press(.return)
            w.window.settle()
            expectEqual(card.field(of: "relations 1")?.string, words, "its words stay")
            expectEqual(editor.service(RefusalShake.self)?.isShaking, true, words)
            expectEqual(editor.document.shapes.filter { $0.kind == Arrow.kind }.count, 0, words)
        }
    },
])
