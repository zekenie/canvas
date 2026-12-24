import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Engineering
import Geometry
import LineRows
import Locking
import Selection
import ShippedTesting
import TestKit
import Titles

// The pointer acts on what it's on, through a real window: a right-click on a row of an engineering card is about that row, named
// in the menu by what the kind calls it, and about the card where no row is; a double-click on the card's name edits the name, and
// a click on it while the card is edited puts the caret there, whatever the card is (a class, a table, an API).

/// The time of the last mouse event, each well after the last so no two are a double-click.
@MainActor private var pointerTime: TimeInterval = 5000

/// One kind of card: how it's drawn with four rows, what its rows are called in a menu, and its row names.
private struct Card {
    let kind: String
    let draw: String
    let noun: String
    let title: String
    let rename: String
}

private let cards = [
    Card(kind: "class", draw: #"class "Ledger" methods: "one\ntwo\nthree\nfour""#, noun: "Method", title: "Ledger", rename: "Books"),
    Card(kind: "table", draw: #"table "ledger" columns: "one int\ntwo int\nthree int\nfour int""#, noun: "Column", title: "ledger", rename: "books"),
    Card(kind: "api", draw: #"api "ledger" endpoints: "GET /one\nGET /two\nGET /three\nGET /four""#, noun: "Endpoint", title: "ledger", rename: "books"),
    Card(kind: "data-type", draw: #"data-type "Ledger" fields: "one int\ntwo int\nthree int\nfour int""#, noun: "Field", title: "Ledger", rename: "Books"),
]

extension EmptyBoardWindow {
    /// A mouse event at a world point, as AppKit hands the window one.
    fileprivate func pointerEvent(_ type: NSEvent.EventType, at point: CGPoint, clicks: Int = 1, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        let location = canvas.convert(editor.camera.toView(point), to: nil)
        return NSEvent.mouseEvent(with: type, location: location, modifierFlags: modifiers, timestamp: pointerTime, windowNumber: window.windowNumber,
                                  context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }

    /// The view AppKit gives a press at a world point.
    fileprivate func viewUnder(_ point: CGPoint) -> NSView? {
        guard let content = window.contentView, let frame = content.superview else { return nil }
        return content.hitTest(frame.convert(canvas.convert(editor.camera.toView(point), to: nil), from: nil))
    }

    /// A click at a world point, `clicks` for a double-click: the canvas's mouse down and up where the canvas is under it, else
    /// the view that is (the name's field, while the card is edited) pressed.
    @discardableResult
    fileprivate func pointerClick(at point: CGPoint, clicks: Int = 1, modifiers: NSEvent.ModifierFlags = []) -> NSView? {
        pointerTime += 5
        let under = viewUnder(point)
        guard under === canvas else {
            // A view of its own tracks the mouse itself, until the button comes up: the release is already queued.
            let down = pointerEvent(.leftMouseDown, at: point, clicks: 1, modifiers: modifiers)
            NSApp.sendEvent(down)   // what watches presses (a field that ends when pressed beside)
            NSApp.postEvent(pointerEvent(.leftMouseUp, at: point, clicks: 1, modifiers: modifiers), atStart: true)
            // A text view takes the keyboard on a press in a key window, which an unshown one is never.
            if let text = under as? NSTextView { window.makeFirstResponder(text) }
            under?.mouseDown(with: down)
            window.settle()
            return under
        }
        for n in 1...clicks {
            canvas.mouseDown(with: pointerEvent(.leftMouseDown, at: point, clicks: n, modifiers: modifiers))
            pointerTime += 0.05
            canvas.mouseUp(with: pointerEvent(.leftMouseUp, at: point, clicks: n, modifiers: modifiers))
            pointerTime += 0.05
        }
        window.settle()
        return under
    }

    /// The menu a right click at a world point asks for (a Control-click, with `control`), as AppKit asks: the view under it, then each
    /// it's in, until one has a menu (while a card is edited, its editing view is over the canvas).
    fileprivate func rightClick(at point: CGPoint, control: Bool = false) -> NSMenu? {
        pointerTime += 5
        let event = pointerEvent(control ? .leftMouseDown : .rightMouseDown, at: point, modifiers: control ? .control : [])
        var view = viewUnder(point)
        while let asked = view {
            if let menu = asked.menu(for: event) { return menu }
            view = asked.superview
        }
        return nil
    }

    fileprivate func card(_ title: String) throws -> AnyShapeRecord {
        try require(editor.document.shapes.first { $0[TitleProperty.self] == title })
    }

    /// Each row's name, top to bottom.
    fileprivate func rowNames(_ id: ShapeID) -> [String] {
        editor.document[id].flatMap { editor.registry.parts(of: $0)?.map(\.name) } ?? []
    }

    fileprivate func rowCenter(_ index: Int, of id: ShapeID) throws -> CGPoint {
        let rect = try rowRect(index, of: id)
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    fileprivate func pillCenter(of id: ShapeID) throws -> CGPoint {
        let rect = try require(editor.titlePillRect(of: id))
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    fileprivate func undoOnce() { (window as! BoardWindow).undo(nil) }

    fileprivate func scene(_ card: Card) throws -> ShapeID {
        try turnKitOn()
        try draw(card.draw)
        let id = try self.card(card.title).id
        editor.selectedShapeIDs = []
        return id
    }
}

@MainActor let pointerOnRowsShippedTests = Suite("The pointer on rows and names, shipped", cards.flatMap { card -> [TestCase] in [
    test("a right-click on a row of a \(card.kind) is about that row: with another row selected, it's selected alone and Delete \(card.noun) takes it, one Undo back") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let id = try w.scene(card)
        let names = w.rowNames(id)
        expectEqual(names.count, 4)
        w.pointerClick(at: try w.rowCenter(0, of: id))
        w.pointerClick(at: try w.rowCenter(0, of: id))
        expectEqual(w.editor.selectedItems?.ids.count, 1, "the first row is selected")
        let menu = try require(w.rightClick(at: try w.rowCenter(2, of: id)))
        expectEqual(w.editor.selectedItems?.ids.count, 1, "one row selected")
        expect(menu.outline.contains("Delete \(card.noun)"), "\(menu.outline)")
        try menu.choose("Delete \(card.noun)")
        expectEqual(w.rowNames(id), [names[0], names[1], names[3]], "the row under the pointer went")
        w.undoOnce()
        expectEqual(w.rowNames(id), names, "one Undo brings it back")
    },
    test("with no row selected, a right-click on a row of a \(card.kind) selects it and Delete \(card.noun) takes only it") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let id = try w.scene(card)
        let names = w.rowNames(id)
        let menu = try require(w.rightClick(at: try w.rowCenter(1, of: id)))
        expectEqual(w.editor.selectedShapeIDs, [id], "the card is selected")
        expect(w.editor.selectedItems?.ids.count == 1, "and the row")
        try menu.choose("Delete \(card.noun)")
        expectEqual(w.rowNames(id), [names[0], names[2], names[3]])
        w.undoOnce()
        expectEqual(w.rowNames(id), names)
        w.editor.selectedShapeIDs = [id]
        let again = try require(w.rightClick(at: try w.rowCenter(3, of: id)))
        try again.choose("Delete \(card.noun)")
        expectEqual(w.rowNames(id), Array(names[0..<3]), "the card selected whole, a row right-clicked: the row")
    },
    test("a right-click on the name of a \(card.kind), or on it with a row selected, is about the card: its rows let go, Delete takes the card") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let id = try w.scene(card)
        w.pointerClick(at: try w.rowCenter(0, of: id))
        w.pointerClick(at: try w.rowCenter(0, of: id))
        expectEqual(w.editor.selectedItems?.ids.count, 1)
        let menu = try require(w.rightClick(at: try w.pillCenter(of: id)))
        expect(w.editor.selectedItems == nil, "its rows let go")
        expect(menu.outline.contains("Delete"), "\(menu.outline)")
        try menu.choose("Delete")
        expectEqual(w.editor.document[id] == nil, true, "the card went")
        w.undoOnce()
        expectEqual(w.editor.document[id] != nil, true, "one Undo brings it back")
    },
    test("with three rows of a \(card.kind) selected, a right-click on one of them is about all three: Delete 3 \(card.noun)s takes them") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let id = try w.scene(card)
        let names = w.rowNames(id)
        let record = try require(w.editor.document[id])
        let parts = try require(w.editor.registry.parts(of: record)).map(\.id)
        w.editor.selectItems(Array(parts[0..<3]).map { AnyHashable($0) }, of: id)
        let menu = try require(w.rightClick(at: try w.rowCenter(1, of: id)))
        expectEqual(w.editor.selectedItems?.ids.count, 3, "still the three")
        expect(menu.outline.contains("Delete 3 \(card.noun)s"), "\(menu.outline)")
        try menu.choose("Delete 3 \(card.noun)s")
        expectEqual(w.rowNames(id), [names[3]])
        w.undoOnce()
        expectEqual(w.rowNames(id), names)
    },
    test("a double-click on the name of a \(card.kind) edits the name: typed over and ended with Return, one step, and no row is added") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let id = try w.scene(card)
        let names = w.rowNames(id)
        let walk = w.walk()
        w.pointerClick(at: try w.pillCenter(of: id))
        w.pointerClick(at: try w.pillCenter(of: id), clicks: 2)
        expectEqual(w.editor.editingShapeID, id, "edited")
        expectEqual(w.lineRows?.focus, .title, "the caret is in the name")
        w.type(card.rename, with: walk)
        walk.press(.return)
        expectEqual(w.editor.document[id]?[TitleProperty.self], card.rename)
        expectEqual(w.rowNames(id), names, "no new row")
        expectEqual(w.editor.undoHistory.undoName.map { $0.isEmpty }, false)
        w.undoOnce()
        expectEqual(w.editor.document[id]?[TitleProperty.self], card.title, "one Undo takes the name back")
        expectEqual(w.rowNames(id), names)
    },
    test("while a \(card.kind) is edited, a click on its name moves the caret there, what was typed in a row kept") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let id = try w.scene(card)
        w.editor.selectedShapeIDs = [id]
        let walk = w.walk()
        walk.press(.return)
        expectEqual(w.editor.editingShapeID, id)
        w.type(card.kind == "api" ? "GET /zz" : card.kind == "table" ? "zz int" : "zz", with: walk)
        let pill = try require(w.editor.titlePillRect(of: id))
        w.pointerClick(at: CGPoint(x: pill.minX + 3, y: pill.midY))
        expectEqual(w.lineRows?.focus, .title, "a press on the pill's symbol moves the caret to the name")
        w.pointerClick(at: try w.rowCenter(0, of: id))
        expectEqual(w.lineRows?.focus, .row(try require(w.editor.registry.parts(of: try require(w.editor.document[id]))?.first?.id)), "back on a row")
        let under = w.pointerClick(at: try w.pillCenter(of: id))
        expectEqual(w.lineRows?.focus, .title, "the caret moved to the name: \(String(describing: w.window.firstResponder)), under the press \(String(describing: under))")
        expect(w.editor.editingShapeID == id, "still edited")
        w.type("!", with: walk)
        walk.press(.escape)
        expectEqual(w.editor.document[id]?[TitleProperty.self]?.contains("!"), true, "typed into the name, where the caret was put")
        expect(w.rowNames(id).contains { $0.contains("zz") }, "what was typed in the row is kept: \(w.rowNames(id))")
    },
    test("while a \(card.kind) is edited, a right-click on another row is about that row, where it's drawn then: the typing is kept, Delete \(card.noun) takes it") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let id = try w.scene(card)
        let names = w.rowNames(id)
        w.editor.selectedShapeIDs = [id]
        let walk = w.walk()
        walk.press(.return)
        expectEqual(w.editor.editingShapeID, id)
        w.type(card.kind == "api" ? "GET /zz" : card.kind == "table" ? "zz int" : "zz", with: walk)
        let menu = try require(w.rightClick(at: try w.rowCenter(1, of: id)))
        expectEqual(w.editor.editingShapeID, nil, "editing ends")
        expectEqual(w.rowNames(id).count, 5, "what was typed is kept: \(w.rowNames(id))")
        expectEqual(w.editor.selectedItems?.ids.count, 1, "the row is selected")
        try menu.choose("Delete \(card.noun)")
        expect(!w.rowNames(id).contains(names[1]), "the row under the pointer went: \(w.rowNames(id))")
        expectEqual(w.rowNames(id).count, 4)
        expect(w.editor.document[id] != nil)
    },
    test("a Control-click on a row of a \(card.kind) is a right-click on it; locked, its row is named and nothing is taken") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let id = try w.scene(card)
        let names = w.rowNames(id)
        let menu = try require(w.rightClick(at: try w.rowCenter(2, of: id), control: true))
        expectEqual(w.editor.selectedItems?.ids.count, 1)
        expect(menu.outline.contains("Delete \(card.noun)"), "\(menu.outline)")
        w.editor.selectedShapeIDs = []
        w.editor.transact { $0.update(id) { $0[LockedProperty.self] = true } }
        let locked = try require(w.rightClick(at: try w.rowCenter(2, of: id)))
        for title in ["Delete \(card.noun)", "Cut \(card.noun)"] {
            let index = locked.indexOfItem(withTitle: title)
            if index >= 0, locked.item(at: index)?.isEnabled == true { locked.performActionForItem(at: index) }
            expectEqual(w.rowNames(id), names, "\(title) on a locked card takes nothing")
            expect(w.editor.document[id] != nil, "nor the card")
        }
    },
] } + [
    test("a right-click on an API's path heading names it for what it is, Delete Path Prefix, and takes it alone; with its endpoints selected too, they're endpoints") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        try w.turnKitOn()
        try w.draw(#"api "Shop" endpoints: "/orders\nGET /orders/{id}\nPOST /orders\n/refunds\nGET /refunds""#)
        let id = try w.card("Shop").id
        let names = w.rowNames(id)
        let menu = try require(w.rightClick(at: try w.rowCenter(0, of: id)))
        expect(menu.outline.contains("Delete Path Prefix") && menu.outline.contains("Cut Path Prefix") && menu.outline.contains("Copy Path Prefix"), "\(menu.outline)")
        try menu.choose("Delete Path Prefix")
        expectEqual(w.rowNames(id).count, names.count - 1)
        expectEqual(undoTitle(w.window), "Undo Delete Path Prefix", "the step is called what the item is")
        w.undoOnce()
        let parts = try require(w.editor.registry.parts(of: try require(w.editor.document[id]))).map(\.id)
        w.editor.selectItems([parts[0], parts[3]].map { AnyHashable($0) }, of: id)
        expect(try require(w.rightClick(at: try w.rowCenter(3, of: id))).outline.contains("Delete 2 Path Prefixes"))
        w.editor.selectItems([parts[0], parts[1]].map { AnyHashable($0) }, of: id)
        expect(try require(w.rightClick(at: try w.rowCenter(1, of: id))).outline.contains("Delete 2 Endpoints"))
    },
    test("an endpoint of its own is its row: a right-click on it says Delete Endpoint, which takes the card, and Duplicate copies the card") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        try w.turnKitOn()
        let id = w.editor.add(StandaloneEndpoint(frame: CGRect(x: 0, y: 0, width: 420, height: 44), endpoint: Endpoint(method: "GET", path: "/orders")))
        w.window.settle()
        let menu = try require(w.rightClick(at: try w.rowCenter(0, of: id)))
        expect(menu.outline.contains("Delete Endpoint"), "\(menu.outline)")
        try menu.choose("Duplicate")
        expectEqual(w.editor.document.shapes.filter { $0.kind == StandaloneEndpoint.kind }.count, 2, "Duplicate is the card's")
        w.undoOnce()
        try require(w.rightClick(at: try w.rowCenter(0, of: id))).choose("Delete Endpoint")
        expect(w.editor.document[id] == nil, "its row gone, it goes")
        w.undoOnce()
        expect(w.editor.document[id] != nil)
    },
])
