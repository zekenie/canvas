import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Engineering
import Find
import FullPage
import Geometry
import Highlights
import LineRows
import Locking
import Selection
import ShippedTesting
import TestKit
import Titles

// An API's full page in the app's own window, with everything that ships: opened, read, filtered, written in and left by the keys.

/// Two APIs and a type: the orders API's endpoints under three headers, one of them calling the other API.
private let pagesScript = #"""
    sticky-note "Order" schema: "{\"type\":\"object\",\"properties\":{\"id\":{\"type\":\"string\"}}}" size: 200x120
    api "Orders API" right of "Order" (gap: 120) server: "api.shop.dev/v1 bearer" endpoints: [{"header": "/orders"}, {"method": "GET", "path": "/orders", "summary": "Every order, newest first", "responses": [{"status": "200", "type": "Order[]"}]}, {"method": "POST", "path": "/orders", "name": "createOrder", "summary": "Places an order and charges the card", "authScope": "orders:write", "body": "Order", "responses": [{"status": "201", "type": "Order"}, {"status": "402", "type": "Problem"}]}, {"method": "GET", "path": "/orders/{id}", "name": "getOrder", "summary": "One order with its lines", "responses": [{"status": "200", "type": "Order"}, {"status": "404", "type": "Problem"}]}, {"method": "PATCH", "path": "/orders/{id}"}, {"method": "POST", "path": "/orders/{id}/cancel", "name": "cancelOrder"}, {"header": "/customers"}, {"method": "GET", "path": "/customers"}, {"method": "POST", "path": "/customers"}, {"method": "GET", "path": "/customers/{id}"}, {"method": "DELETE", "path": "/customers/{id}"}, {"header": "/refunds"}, {"method": "POST", "path": "/refunds"}, {"method": "GET", "path": "/refunds/{id}"}]
    api "Payments API" right of "Orders API" (gap: 260) server: "pay.shop.dev" endpoints: "POST /charges\nGET /charges/{id}"
    edge "Orders API"."POST /orders" -> "Payments API"."POST /charges" channel: calls
    """#

/// Who a board asked whether its window may close answers.
private final class Asked: NSObject {
    @MainActor static let shared = Asked()
    @objc func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) {}
}

@MainActor
final class PageWindow {
    let w: EmptyBoardWindow
    var editor: CanvasEditor { w.editor }
    var window: NSWindow { w.window }

    /// The app's menus, which have the keys no view takes (⌘[, ⌘F, ⌘Z, ⌘A).
    private(set) lazy var menus = BoardMenus.make(appName: "Infinite Canvas", registry: editor.registry)

    init(_ script: String = pagesScript, size: CGSize = CGSize(width: 1200, height: 800)) throws {
        w = try EmptyBoardWindow()
        window.setContentSize(size)
        try w.turnKitOn()
        try w.draw(script)
        window.settle()
    }

    func shape(_ title: String) throws -> ShapeID { try require(editor.document.shapes.first { $0[TitleProperty.self] == title }).id }

    /// The page's keyboard, where it is.
    func walk() -> KeyWalk { KeyWalk(window, editor: editor) }

    func press(_ chords: Chord...) {
        let driver = KeyDriver(window, menu: menus.main)
        for chord in chords {
            driver.send(chord)
            window.settle()
        }
    }

    func type(_ text: String) { for character in text { press(Chord(character)) } }

    /// What has the keyboard, as VoiceOver says it: "list: GET /orders", "filter: charge", "name: getOrder", "board".
    var at: String {
        if window.firstResponder === w.canvas { return "board" }
        if let list = window.firstResponder as? NSTableView {
            let cell = list.selectedRow < 0 ? nil : list.view(atColumn: 0, row: list.selectedRow, makeIfNecessary: true)
            return "list: \(cell?.accessibilityLabel() ?? "nothing")"
        }
        if let editor = window.firstResponder as? NSTextView, let field = editor.delegate as? NSSearchField { return "filter: \(field.stringValue)" }
        guard let focused = AccessibilityProbe.focused(in: window) else { return "nothing" }
        return [AccessibilityProbe.label(of: focused), AccessibilityProbe.value(of: focused)].compactMap { $0 }.joined(separator: ": ")
    }

    func rows(_ title: String = "Orders API") -> [String] {
        editor.document.shapes.first { $0[TitleProperty.self] == title }?.typed(as: API.self)?.props.endpoints.map {
            $0.header?.prefix ?? "\($0.endpoint?.method ?? "") \($0.endpoint?.path ?? "")"
        } ?? []
    }

    func endpoint(_ index: Int) -> Endpoint? {
        editor.document.shapes.first { $0[TitleProperty.self] == "Orders API" }?.typed(as: API.self)?.props.endpoints[index].endpoint
    }

    var list: NSTableView? { window.contentView?.descendants(NSTableView.self).first { !$0.isHiddenOrHasHiddenAncestor && $0.accessibilityLabel() != nil && editor.page != nil } }

    private func click(_ field: LineField, at character: Int, count clicks: Int) {
        let rect = field.firstRect(forCharacterRange: NSRange(location: character, length: 1), actualRange: nil)
        let point = window.convertPoint(fromScreen: CGPoint(x: rect.midX, y: rect.midY))
        @MainActor func event(_ type: NSEvent.EventType, _ count: Int) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: count, pressure: 1)!
        }
        for count in 1...clicks {
            // The up first, which the down's tracking waits for.
            NSApplication.shared.postEvent(event(.leftMouseUp, count), atStart: true)
            field.mouseDown(with: event(.leftMouseDown, count))
        }
        window.settle()
    }

    /// The form with the keyboard, which has a line of this name.
    func form(with stop: String) -> LineFormView? { forms.first { $0.focusedStop != nil && $0.stopNames.contains(stop) } }
    private var forms: [LineFormView] { window.contentView?.descendants(LineFormView.self) ?? [] }

    /// The forms that lie over one another.
    var overlaps: [(CGRect, CGRect)] {
        let frames = forms.map(\.frame).sorted { $0.minY < $1.minY }
        return zip(frames, frames.dropFirst()).filter { $0.intersection($1).height > 0.5 }.map { ($0, $1) }
    }

    /// A click on a character of a field.
    func click(_ field: LineField, at character: Int) { click(field, at: character, count: 1) }
    func doubleClick(_ field: LineField, at character: Int) { click(field, at: character, count: 2) }

    var undo: String? { undoTitle(window) }

    /// The words of a view of the page with this accessibility label, or this title.
    func button(_ name: String) -> NSButton? {
        window.contentView?.descendants(NSButton.self).first { !$0.isHiddenOrHasHiddenAncestor && ($0.accessibilityLabel() == name || $0.title == name) }
    }

    /// The headings VoiceOver's rotor lists down the contents.
    var headings: [String] {
        guard let root = window.contentView else { return [] }
        func walk(_ element: Any, _ depth: Int = 0) -> [String] {
            guard depth < 24, let element = element as? NSAccessibilityProtocol else { return [] }
            let own = element.accessibilityRole()?.rawValue == "AXHeading" ? [element.accessibilityLabel() ?? ""] : []
            return own + (element.accessibilityChildren() ?? []).flatMap { walk($0, depth + 1) }
        }
        return root.descendants(NSView.self).filter { String(describing: Swift.type(of: $0)) == "LinePageDocument" }.flatMap { walk($0) }
    }

    /// How deep the keyboard is: the board 0, a page's list 1, its contents 2.
    var depth: Int { at == "board" ? 0 : at.hasPrefix("list") || at.hasPrefix("filter") ? 1 : 2 }

    func meaningWalk(_ surface: String) -> KeyWalk {
        let walk = KeyWalk(window, editor: editor, menu: menus.main, readers: [.custom(surface) { [self] window in
            let said = at.split(separator: ": ", maxSplits: 1).map(String.init)
            guard said.count == 2, (said[0] == "list") == (surface == "list"), depth > 0 else { return nil }
            return .of(window, surface: surface, element: surface == "list" ? said[1] : said[0])
        }, .canvas(w.canvas, editor: editor, names: [:])])
        walk.pending = meaningsPending
        return walk
    }

    /// The page opened afresh, everything undone, and `keys` pressed.
    func resetting(to keys: [Chord]) -> @MainActor () -> Void {
        let start = editor.file
        return { [self] in
            while editor.file != start, editor.canUndo { editor.undo() }
            editor.closePage()
            window.settle()
            if let id = try? shape("Orders API") { editor.openPage(id, at: editor.document[id]?.typed(as: API.self).map { AnyHashable($0.props.endpoints[1].id) }) }
            window.settle()
            for key in keys { press(key) }
        }
    }

    /// The quiet rows in view, and each name in them.
    var adds: [NSView] {
        window.contentView?.descendants(NSView.self).filter { String(describing: Swift.type(of: $0)) == "LineFormAdds" && !$0.isHiddenOrHasHiddenAncestor && !$0.visibleRect.isEmpty } ?? []
    }
    var addNames: [(name: String, frame: CGRect)] {
        adds.flatMap { $0.accessibilityChildren() ?? [] }.compactMap { $0 as? NSAccessibilityElement }.map { ($0.accessibilityLabel() ?? "", $0.accessibilityFrame()) }
    }

    func open(_ title: String = "Orders API") throws {
        editor.selectedShapeIDs = [try shape(title)]
        window.settle()
        w.walk().press(Chord(Key.down, .command))
        window.settle()
    }
}

@MainActor private func onPage(_ script: String = pagesScript, size: CGSize = CGSize(width: 1200, height: 800), _ body: (PageWindow) throws -> Void) throws {
    let p = try PageWindow(script, size: size)
    defer { p.w.board.close() }
    try p.open()
    try body(p)
}

@MainActor let fullPageShippedTests = Suite("Full page, shipped", [
    test("⌘↓ on an API selected opens its page: the board covered, the keyboard on the list at its first endpoint, and it's said") {
        try onPage { p in
            expectEqual(p.editor.page, try p.shape("Orders API"))
            expect(p.editor.isBoardCovered)
            expectEqual(p.at, "list: GET /orders")
            expectEqual(p.editor.announcements.last, "Orders API, full page, 11 endpoints")
        }
    },
    test("Escape goes one level at a time, from a field to the list to the board, as it was left") {
        let p = try PageWindow()
        defer { p.w.board.close() }
        p.editor.camera = Camera(origin: CGPoint(x: 40, y: -30), zoom: 0.8)
        let id = try p.shape("Orders API")
        p.editor.selectedShapeIDs = [id]
        p.window.settle()
        let camera = p.editor.camera, revision = p.editor.document
        try p.open()
        p.press(.down, .return)
        expectEqual(p.at, "endpoint: POST /orders")
        p.press(.escape)
        expectEqual(p.at, "list: POST /orders")
        p.press(.escape)
        expectEqual(p.at, "board")
        expect(p.editor.page == nil && !p.editor.isBoardCovered)
        expectEqual(p.editor.camera, camera, "the view where it was")
        expectEqual(p.editor.selectedShapeIDs, [id])
        expect(p.editor.document == revision, "reading writes nothing")
    },
    test("the list's keys: ↑ and ↓ walk endpoints past headers, Return, ⌘↓ and Tab go in, ⌘↑ goes back") {
        try onPage { p in
            p.press(.up)
            expectEqual(p.at, "list: GET /orders", "no further than the first")
            p.press(.down, .down, .down, .down, .down)
            expectEqual(p.at, "list: GET /customers", "past the header")
            for key in [Chord.return, Chord(Key.down, .command), .tab] {
                p.press(key)
                expectEqual(p.at, "endpoint: GET /customers", "\(key)")
                p.press(Chord(Key.up, .command))
                expectEqual(p.at, "list: GET /customers", "⌘↑ after \(key)")
            }
            p.press(Chord(Key.up, .command))
            expectEqual(p.at, "board")
        }
    },
    test("a page's list, from its second endpoint: each key means what it means everywhere") {
        try onPage { p in
            let reset = p.resetting(to: [.down])
            reset()
            p.meaningWalk("list").expectMeanings(of: KeySurface("A page's list", axes: .vertical, isOneStopOfLoop: true), stops: ["list/GET /orders", "list/POST /orders", "list/GET /orders/{id}"], at: 1,
                                                 depth: { _ in p.depth }, reset: reset)
        }
    },
    test("a page's contents, from an endpoint's summary: each key means what it means everywhere, Return done with a line of words") {
        try onPage { p in
            let reset = p.resetting(to: [.down, .return, .down, .down])
            reset()
            expectEqual(p.at, "summary: Places an order and charges the card")
            let surface = KeySurface("A page's contents", axes: .vertical, overrides: [
                .init(.return, [.shallower], exception: "text-return"),
                .init(.optionTab, [.none, .acted], exception: "text-option-tab"), .init(.optionBackTab, [.none, .acted], exception: "text-option-tab"),
            ])
            p.meaningWalk("contents").expectMeanings(of: surface, stops: ["contents/name", "contents/summary", "contents/auth"], at: 1, depth: { _ in p.depth }, reset: reset)
        }
    },
    test("Tab walks every field down the page in reading order, and ⇧Tab walks back the same way") {
        try onPage { p in
            p.press(.return)
            var forward = [p.at]
            for _ in 0..<14 { p.press(.tab); forward.append(p.at) }
            expectEqual(forward, ["endpoint: GET /orders", "summary: Every order, newest first", "responses, 1 of 1: 200 → Order[]", "Add name", "endpoint: POST /orders", "name: createOrder",
                                  "summary: Places an order and charges the card", "auth: orders:write", "body: → Order", "responses, 1 of 2: 201 → Order", "responses, 2 of 2: 402 → Problem",
                                  "relations, 1 of 1: calls Payments API.POST /charges", "Add deprecated", "endpoint: GET /orders/{id}", "name: getOrder"])
            var back = [p.at]
            for _ in 0..<14 { p.press(.backTab); back.append(p.at) }
            expectEqual(back.reversed(), forward)
        }
    },
    test("a field written is one step, named; ⌘Z in the page takes it back with the page still open") {
        try onPage { p in
            p.press(.down, .down, .return, .down)
            expectEqual(p.at, "name: getOrder")
            (p.window.firstResponder as? NSTextView)?.selectAll(nil)
            p.type("fetchOrder")
            p.press(.escape)
            expectEqual(p.endpoint(3)?.name, "fetchOrder")
            expectEqual(p.at, "list: GET /orders/{id}")
            p.window.settle()
            expectEqual(p.undo, "Undo Change Endpoint")
            p.editor.perform(.undo)
            p.window.settle()
            expectEqual(p.endpoint(3)?.name, "getOrder")
            expect(p.editor.page != nil, "still on the page")
        }
    },
    test("words being typed are written however the page is left: Back, the back button, a click on the list, and closing the window") {
        for (index, leave) in ([
            { p in p.press(Chord("[", .command)) },
            { p in try require(p.button("Back to Board") ?? p.window.contentView?.descendants(NSButton.self).first { $0.accessibilityLabel()?.hasPrefix("Back to") == true }).performClick(nil) },
            { p in _ = p.window.makeFirstResponder(try require(p.list)) },
            { p in p.editor.closePage() },
            { p in p.w.board.canClose(withDelegate: Asked.shared, shouldClose: #selector(Asked.document(_:shouldClose:contextInfo:)), contextInfo: nil) },
        ] as [(PageWindow) throws -> Void]).enumerated() {
            try onPage { p in
                p.press(.return, .tab, Chord("a", .command))
                p.type("listAll")
                try leave(p)
                p.window.settle()
                expectEqual(p.endpoint(1)?.summary, "listAll", "way \(index)")
            }
        }
    },
    test("typing in the list filters it, by what an endpoint says inside too; Escape clears the filter before it goes back") {
        try onPage { p in
            p.type("charge")
            expectEqual(p.at, "filter: charge")
            p.press(.down)
            expectEqual(p.at, "list: POST /orders, summary Places an order and charges the card")
            p.press(.escape)
            expectEqual(p.at, "list: POST /orders")
            p.press(.escape)
            expectEqual(p.at, "board")
        }
    },
    test("deleting what the filter found goes to the next it found") {
        try onPage { p in
            p.type("customers")
            p.press(.down)
            expectEqual(p.at, "list: GET /customers")
            p.press(.delete)
            expectEqual(p.at, "list: POST /customers")
            expectEqual(p.rows().count, 13)
            p.press(.down, .down, .delete)
            expectEqual(p.at, "list: GET /customers/{id}", "the last taken out: the one before it")
        }
    },
    test("a heading given another path altogether puts its endpoint where that belongs, one step; a new line's goes there too") {
        try onPage { p in
            let before = p.rows()
            p.press(.return, Chord("a", .command))
            p.type("GET /widgets")
            p.press(.tab)
            expectEqual(Array(p.rows().prefix(3)), ["GET /widgets", "/orders", "POST /"], "under no header")
            expectEqual(p.endpoint(0)?.summary, "Every order, newest first", "the same endpoint")
            p.window.settle()
            expectEqual(p.undo, "Undo Change Endpoint")
            p.editor.perform(.undo)
            p.window.settle()
            expectEqual(p.rows(), before)
        }
        try onPage { p in
            p.press(.return, Chord("a", .command))
            p.type("GET /customers/{id}/cards")
            p.press(.escape)
            expect(p.rows().contains("GET /{id}/cards"), "\(p.rows())")
            expectEqual(p.rows().first, "/orders")
        }
        try onPage { p in
            p.press(Chord(Key.return, .shift))
            p.type("GET /health")
            p.press(.return)
            expectEqual(p.rows().first, "GET /health")
        }
        // Its own path under the same header stays where it is.
        try onPage { p in
            p.press(.return, Chord("a", .command))
            p.type("GET /orders/all")
            p.press(.escape)
            expectEqual(Array(p.rows().prefix(2)), ["/orders", "GET /all"])
        }
    },
    test("words of an endpoint's line that nothing reads are in its heading, and stay as its path is changed") {
        try onPage(#"api "Orders API" endpoints: "GET /orders paginated""#) { p in
            p.press(.return)
            expect(p.at.hasSuffix("GET /orders paginated"), p.at)
            p.press(Chord(Key.left, .command))
            for _ in 0..<11 { p.press(.right) }
            p.type("s")
            p.press(.escape)
            expectEqual(p.endpoint(0)?.path, "/orderss")
            expectEqual(p.endpoint(0)?.unread, "paginated")
        }
    },
    test("a method picked from the heading's chip while its path is being typed keeps the path") {
        try onPage { p in
            p.press(.return, Chord("a", .command))
            p.type("GET /orders/all")
            let form = try require(p.form(with: "endpoint")), field = try require(p.window.firstResponder as? LineField)
            var popped: NSMenu?
            form.menuPresenter = { popped = $0 }
            p.click(field, at: 0)
            let menu = try require(popped), index = try require(menu.items.firstIndex { $0.title == "DELETE" })
            menu.performActionForItem(at: index)
            p.window.settle()
            expectEqual(p.rows()[1], "DELETE /all")
        }
    },
    test("a toggle turned off keeps the keyboard until it's left, and then it's put away") {
        try onPage { p in
            let id = try p.shape("Orders API")
            p.editor.transact("Deprecate") { $0.update(id, as: API.self) { api in
                guard case .endpoint(var line) = api.props.endpoints[1] else { return }
                line.deprecated = true
                api.props.endpoints[1] = .endpoint(line)
            } }
            p.window.settle()
            p.press(.return)
            for _ in 0..<8 where !p.at.hasPrefix("deprecated") { p.press(.tab) }
            expectEqual(p.at, "deprecated: 1")
            p.press(.space)
            expectEqual(p.at, "deprecated: 0")
            expectEqual(p.endpoint(1)?.deprecated, false)
            p.press(Chord(Key.down, .option))
            expectEqual(p.rows()[2], "GET /", "⌥↓ moves the endpoint from here too")
            p.press(.escape)
            expect(p.at.hasPrefix("list"), p.at)
            p.press(.return)
            for _ in 0..<8 {
                p.press(.tab)
                expect(!p.at.hasPrefix("deprecated"), "put away")
            }
        }
    },
    test("a line opened near the foot pushes the forms under it on, none over another") {
        try onPage(size: CGSize(width: 1200, height: 620)) { p in
            for step in 0..<4 {
                p.press(.return, Chord(Key.return, .shift))
                expect(p.overlaps.isEmpty, "at \(step): \(p.overlaps)")
                p.press(.escape, .down)
            }
        }
    },
    test("a new endpoint's line stays after the one it was opened under while an agent adds others above it") {
        try onPage { p in
            let id = try p.shape("Orders API")
            p.press(.down, Chord(Key.return, .shift))
            p.type("GET /orders/late")
            p.editor.transact("Draw") { transaction in
                transaction.byAgent = true
                transaction.update(id, as: API.self) { api in
                    api.props.endpoints.insert(contentsOf: [.endpoint(Endpoint(method: "GET", path: "/a")), .endpoint(Endpoint(method: "GET", path: "/b"))], at: 1)
                }
            }
            p.window.settle()
            p.press(.escape)
            expectEqual(Array(p.rows().prefix(6)), ["/orders", "GET /a", "GET /b", "GET /", "POST /", "GET /late"])
        }
    },
    test("an agent's new path parameter, while a line of that endpoint is typed in: both are kept") {
        try onPage { p in
            let id = try p.shape("Orders API")
            p.press(.return, .tab, Chord("a", .command))
            p.type("mine")
            p.editor.transact("Draw") { transaction in
                transaction.byAgent = true
                transaction.update(id, as: API.self) { api in
                    guard case .endpoint(var line) = api.props.endpoints[1] else { return }
                    line.path = "/{shop}"
                    line.parameters = [PathParameter(name: "shop", type: "uuid")]
                    api.props.endpoints[1] = .endpoint(line)
                }
            }
            p.window.settle()
            expectEqual(p.at, "summary: mine")
            p.press(.escape)
            p.window.settle()
            expectEqual(p.endpoint(1)?.path, "/{shop}")
            expectEqual(p.endpoint(1)?.summary, "mine")
        }
    },
    test("words being typed are written as Back goes to a page on another board") {
        try onPage { p in
            p.editor.closePage()
            try p.w.draw(#"subboard "Depot" below "Orders API" (gap: 200)"#)
            try p.w.draw(#"api "Depot API" in "Depot" endpoints: "GET /stock""#)
            try p.open()
            let depot = try require(p.editor.file[BoardID(owner: try p.shape("Depot"))].shapes.first { $0[TitleProperty.self] == "Depot API" }?.id)
            expect(p.editor.followFromPage(PartAddress(depot)))
            p.window.settle()
            expectEqual(p.editor.page, depot)
            p.press(.return, Chord("a", .command))
            p.type("GET /shelves")
            p.press(Chord("[", .command))
            expectEqual(p.editor.page, try p.shape("Orders API"))
            expectEqual(p.editor.shape(inFile: depot)?.typed(as: API.self)?.props.endpoints.first?.endpoint?.path, "/shelves")
        }
    },
    test("a link to a row of the page is a step back of its own; Escape still goes straight to the board") {
        try onPage { p in
            let id = try p.shape("Orders API"), refund = try require(p.endpoint(13)).id
            p.press(.down)
            expect(p.editor.followFromPage(PartAddress(id, part: refund)))
            p.window.settle()
            expectEqual(p.at, "list: GET /refunds/{id}")
            p.press(Chord("[", .command))
            expectEqual(p.at, "list: POST /orders")
            p.press(Chord("]", .command))
            expectEqual(p.at, "list: GET /refunds/{id}")
            p.press(.escape)
            expectEqual(p.at, "board")
        }
    },
    test("the last endpoint deleted, the keyboard is on the line a first one is typed on") {
        try onPage(#"api "Orders API" endpoints: "GET /orders""#) { p in
            p.press(.delete)
            expectEqual(p.rows(), [])
            p.type("GET /new")
            p.press(.return)
            expectEqual(p.rows(), ["GET /new"])
        }
    },
    test("moving an endpoint while the list is filtered does nothing: it would pass ones that aren't shown") {
        try onPage { p in
            let before = p.rows()
            p.type("summary")
            p.press(.down, Chord(Key.down, .option))
            expectEqual(p.rows(), before)
        }
    },
    test("the Locked chip keeps the keyboard as the file changes under it") {
        let p = try PageWindow()
        defer { p.w.board.close() }
        p.editor.lock([try p.shape("Orders API")])
        try p.open()
        let chip = try require(p.button("Locked"))
        p.window.makeFirstResponder(chip)
        let payments = try p.shape("Payments API")
        p.editor.transact("Rename") { $0.update(payments) { $0[TitleProperty.self] = "Money API" } }
        p.window.settle()
        expect(p.window.firstResponder === chip)
    },
    test("what an agent points out while the page shows waits until they're back on the board; the page stays") {
        try onPage { p in
            p.editor.setOnScreen(true)
            let highlights = try require(p.editor.highlights), page = p.editor.page
            expectEqual(highlights.show(Highlight([HighlightTarget(try p.shape("Payments API"))])), .whenSeen)
            p.window.settle()
            expectEqual(p.editor.page, page)
            expectEqual(highlights.current, nil)
            p.press(.escape)
            p.window.spin { highlights.current != nil }
            expect(highlights.current != nil)
        }
    },
    test("Return on a locked endpoint's line of words is back in the list, as Escape") {
        let p = try PageWindow()
        defer { p.w.board.close() }
        p.editor.lock([try p.shape("Orders API")])
        try p.open()
        p.press(.return, .down, .return)
        expectEqual(p.at, "list: GET /orders")
    },
    test("⌘F in the page is its filter, not the board's find bar") {
        try onPage { p in
            p.editor.perform(.find)
            p.window.settle()
            expectEqual(p.at, "filter: ")
        }
    },
    test("⇧↩ opens a line under the endpoint, which writes nothing until it says something, and goes on into it") {
        try onPage { p in
            let before = p.rows()
            p.press(Chord(Key.return, .shift))
            expectEqual(p.at, "New endpoint: ")
            expectEqual(p.rows(), before)
            p.type("GET /orders/{id}/items")
            p.press(.return)
            expectEqual(p.at, "Add name", "on into what it doesn't say yet")
            expectEqual(p.rows().count, before.count + 1)
            expectEqual(p.rows()[2], "GET /{id}/items", "typed whole, kept under its header")
            p.press(.escape, .escape)
            expectEqual(p.at, "board")
        }
    },
    test("a new line emptied again and left is gone, nothing written: Escape is back in the list, at the endpoint it was under") {
        try onPage { p in
            let before = p.rows(), was = p.at
            p.press(Chord(Key.return, .shift))
            p.type("GET /x")
            p.press(Chord("a", .command), .delete)
            expectEqual(p.at, "New endpoint: ")
            // The methods offered on it close first, a level of their own, as on the board.
            p.press(.escape)
            expectEqual(p.at, "New endpoint: ")
            p.press(.escape)
            expectEqual(p.at, was)
            expectEqual(p.rows(), before)
        }
    },
    test("in a window too narrow for them, the lines an endpoint doesn't say yet go over onto more lines, each within the window") {
        try onPage(size: CGSize(width: 640, height: 700)) { p in
            let adds = p.addNames
            expect(adds.count >= 8)
            let content = try require(p.window.contentView), right = p.window.convertToScreen(content.frame).maxX
            expect(adds.allSatisfy { $0.frame.maxX <= right - 8 }, "\(adds.map(\.frame)) in \(right)")
            expect(Set(adds.map { $0.frame.midY }).count > p.adds.count, "gone over")
        }
    },
    test("⌥↓ and ⌥↑ move an endpoint, and ⌫ deletes it, each a step") {
        try onPage { p in
            let before = p.rows()
            p.press(Chord(Key.down, .option))
            expectEqual(p.at, "list: GET /orders")
            expectEqual(p.rows()[1...2], ["POST /", "GET /"])
            p.press(Chord(Key.up, .option))
            expectEqual(p.rows(), before)
            p.press(.delete)
            expectEqual(p.rows().count, before.count - 1)
            expectEqual(p.at, "list: POST /orders", "the one that took its place")
            p.editor.perform(.undo)
            p.window.settle()
            expectEqual(p.rows(), before)
        }
    },
    test("locked, it is read, walked and filtered, and nothing in it writes") {
        let p = try PageWindow()
        defer { p.w.board.close() }
        p.editor.lock([try p.shape("Orders API")])
        try p.open()
        let before = p.rows()
        expect(p.button("Locked") != nil)
        p.press(.delete, Chord(Key.down, .option), Chord(Key.return, .shift))
        expectEqual(p.rows(), before)
        p.press(.down, .return, .down)
        expectEqual(p.at, "name: createOrder")
        p.type("x")
        p.press(.escape)
        expectEqual(p.endpoint(2)?.name, "createOrder")
        try require(p.button("Locked")).performClick(nil)
        p.window.settle()
        expect(!p.editor.isReadOnly(try p.shape("Orders API")), "the chip unlocks it")
        expect(p.button("Locked") == nil)
    },
    test("deleted while it's open, the page says so: Undo brings it back, Back leaves") {
        try onPage { p in
            let id = try p.shape("Orders API")
            p.editor.transact("Delete") { $0.delete([id]) }
            p.window.settle()
            expectEqual(p.editor.announcements.last, "Orders API was deleted")
            try require(p.button("Undo")).performClick(nil)
            p.window.settle()
            expect(p.editor.document[id] != nil)
            expectEqual(p.at, "list: GET /orders")
        }
    },
    test("undoing something done elsewhere goes back to the board to show it") {
        let p = try PageWindow()
        defer { p.w.board.close() }
        let payments = try p.shape("Payments API")
        p.editor.transact("Rename") { $0.update(payments) { $0[TitleProperty.self] = "Money API" } }
        p.editor.undoHistory.seal()
        try p.open()
        p.editor.perform(.undo)
        p.window.settle()
        expect(p.editor.page == nil)
        expectEqual(p.editor.document[payments]?[TitleProperty.self], "Payments API")
    },
    test("⌥⌘↩ on a call goes to that endpoint's page, and Back comes back to where it was") {
        try onPage { p in
            p.press(.down, .return)
            for _ in 0..<8 where !p.at.hasPrefix("relations") { p.press(.down) }
            p.press(Chord(Key.return, [.option, .command]))
            expectEqual(p.editor.page, try p.shape("Payments API"))
            expectEqual(p.at, "list: POST /charges")
            expect(p.button("Back to Orders API") != nil)
            p.press(Chord("[", .command))
            expectEqual(p.editor.page, try p.shape("Orders API"))
            expectEqual(p.at, "list: POST /orders")
        }
    },
    test("VoiceOver finds every endpoint as a heading, those out of view too") {
        try onPage { p in
            expectEqual(p.headings, ["/orders", "GET /orders", "POST /orders", "GET /orders/{id}", "PATCH /orders/{id}", "POST /orders/{id}/cancel", "/customers", "GET /customers", "POST /customers",
                                     "GET /customers/{id}", "DELETE /customers/{id}", "/refunds", "POST /refunds", "GET /refunds/{id}"])
        }
    },
    test("with a page over it, nothing the canvas has a key for changes the board, and no command runs but those that say they may") {
        try onPage { p in
            let before = p.editor.document
            for key in Chord.inert where key != .delete { p.press(key, .escape) ; if p.editor.page == nil { try p.open() } }
            expect(p.editor.document == before)
            expectEqual(Set(p.editor.registry.commandsWhileCovered), [.undo, .redo, .goBack, .goForward, .find])
        }
    },
    test("F6 goes between the list and the contents, and the window's Sidebar items show, hide and focus the list") {
        try onPage { p in
            p.press(Chord(Key.f6))
            expectEqual(p.at, "endpoint: GET /orders")
            p.press(Chord(Key.f6))
            expectEqual(p.at, "list: GET /orders")
            let controller = try require(p.w.board.windowControllers.first as? BoardWindowController), sidebar = p.w.board.viewState.showsSidebar
            controller.toggleSidebarShown(nil)
            p.window.settle()
            expect(p.list == nil, "hidden")
            expect(p.at != "board" && p.at != "nothing", "the keyboard in the contents: \(p.at)")
            controller.focusSidebar(nil)
            p.window.settle()
            expectEqual(p.at, "list: GET /orders")
            expectEqual(p.w.board.viewState.showsSidebar, sidebar, "the board's own sidebar as it was")
        }
    },
    test("every item of the menus for the board is off while it's covered: what's on acts on the page, the file or the window") {
        try onPage { p in
            let controller = try require(p.w.board.windowControllers.first as? BoardWindowController)
            @MainActor func items(_ menu: NSMenu) -> [NSMenuItem] { menu.items.flatMap { [$0] + ($0.submenu.map(items) ?? []) } }
            let commands = items(p.menus.main).compactMap { item in BoardMenus.command(of: item) }
            expect(commands.count > 40, "\(commands.count)")
            expectEqual(Set(commands.filter { p.editor.canPerform($0) }).subtracting([.undo, .redo, .goBack, .goForward, .find]), [])
            for item in items(p.menus.main) where ["Copy as Image", "Show Inspector", "Hide Inspector", "Focus Inspector", "Show Minimap", "Hide Minimap"].contains(item.title) {
                expect(!controller.validateMenuItem(item), item.title)
            }
        }
    },
    test("an agent's change shows in its line and is said; the place, and words being typed, stay") {
        try onPage { p in
            let id = try p.shape("Orders API")
            p.press(.down, .return, .down, .down)
            p.type(" now")
            let words = p.at
            p.editor.transact("Draw") { transaction in
                transaction.byAgent = true
                transaction.update(id, as: API.self) { api in
                    guard case .endpoint(var line) = api.props.endpoints[3] else { return }
                    line.name = "fetchOrder"
                    api.props.endpoints[3] = .endpoint(line)
                }
            }
            p.window.settle()
            expectEqual(p.at, words)
            expect(words.hasSuffix("card now"), words)
            expectEqual(p.endpoint(3)?.name, "fetchOrder")
            expect(p.editor.announcements.last?.contains("GET /orders/{id}") == true, "\(p.editor.announcements.last ?? "-")")
        }
    },
    test("a double-click on a call goes to it, as ⌥⌘↩ does; on other words it selects one") {
        try onPage { p in
            p.press(.down)
            let field = try require(p.window.contentView?.descendants(LineField.self).first { $0.string == "calls Payments API.POST /charges" })
            let words = try require(p.window.contentView?.descendants(LineField.self).first { $0.string == "createOrder" })
            p.doubleClick(words, at: 4)
            expect(p.editor.page == (try p.shape("Orders API")))
            expectEqual((words.string as NSString).substring(with: words.selectedRange()), "createOrder")
            p.doubleClick(field, at: 20)
            expectEqual(p.editor.page, try p.shape("Payments API"))
        }
    },
    test("in a narrow window the contents have it all: Escape goes back, and the Sidebar button's list slides over") {
        try onPage(size: CGSize(width: 640, height: 700)) { p in
            expect(p.list == nil)
            expectEqual(p.at, "endpoint: GET /orders")
            let controller = try require(p.w.board.windowControllers.first as? BoardWindowController)
            controller.focusSidebar(nil)
            p.window.settle()
            expectEqual(p.at, "list: GET /orders")
            p.press(.down, .return)
            expectEqual(p.at, "endpoint: POST /orders")
            expect(p.list == nil)
            p.press(.escape)
            expectEqual(p.at, "board")
        }
    },
    test("an API with nothing in it opens with the caret on its first line") {
        let script = """
            sticky-note "Near"
            api "Empty API" right of "Near"
            """
        let p = try PageWindow(script)
        defer { p.w.board.close() }
        try p.open("Empty API")
        expectEqual(p.at, "New endpoint: ")
        p.type("GET /orders")
        p.press(.return)
        expectEqual(p.rows("Empty API"), ["GET /orders"])
    },
])

private let pageRenders: URL? = ProcessInfo.processInfo.environment["PAGE_RENDER_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }

@MainActor let fullPageRenderTests = Suite("Full page renders", pageRenders == nil ? [] : [
    test("an API's page") {
        let directory = try require(pageRenders)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for dark in [true, false] {
            NSApplication.shared.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            defer { NSApplication.shared.appearance = nil }
            let p = try PageWindow()
            defer { p.w.board.close() }
            @MainActor func save(_ name: String) throws {
                p.window.settle()
                p.window.spin(until: { true })
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
                let view = try require(p.window.contentView?.superview)
                let rep = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: rep)
                try require(rep.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
            }
            p.editor.selectedShapeIDs = [try p.shape("Orders API")]
            try save("01-board")
            try p.open()
            try save("02-open")
            let walk = p.walk()
            walk.press(.down); walk.press(.down)
            try save("03-scroll")
            walk.press(.return)
            walk.press(.down)
            try save("04-edit")
            walk.press(.escape)
            p.w.type("charge", with: walk)
            try save("05-filter")
            p.press(.escape)
            let orders = try p.shape("Orders API")
            p.editor.followFromPage(PartAddress(try p.shape("Payments API")))
            try save("06-follow")
            p.editor.perform(.goBack)
            p.window.settle()
            p.editor.transact("Draw") { transaction in
                transaction.byAgent = true
                transaction.update(orders, as: API.self) { api in
                    guard case .endpoint(var line) = api.props.endpoints[3] else { return }
                    line.name = "fetchOrder"
                    api.props.endpoints[3] = .endpoint(line)
                }
            }
            try save("08-changed")
            p.press(Chord(Key.return, .shift))
            p.type("GET /x")
            try save("09-new")
            (p.window.firstResponder as? NSTextView)?.selectAll(nil)
            p.press(.delete, .escape)
            p.editor.lock([orders])
            try save("07-locked")
            p.editor.unlock([orders])
            p.window.setContentSize(CGSize(width: 640, height: 700))
            try save("11-narrow")
            (p.w.board.windowControllers.first as? BoardWindowController)?.focusSidebar(nil)
            try save("12-narrowlist")
            p.window.setContentSize(CGSize(width: 1200, height: 800))
            p.window.settle()
            p.editor.transact("Delete") { $0.delete([orders]) }
            try save("10-gone")
        }
    },
])
