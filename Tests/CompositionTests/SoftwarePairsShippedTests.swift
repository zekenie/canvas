import AppKit
import Adornments
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Connections
import Engineering
import Frames
import Geometry
import LineRows
import Mentions
import References
import Selection
import ShippedTesting
import StickyNotes
import Subboards
import TestKit
import TextEditing
import Titles
import Topology

// Any software shape joins anything, either way round, by a drag from a dot and by ⌘L, the two agreeing: where the pair has a
// meaning, on its channel or offered the ones that fit (writes and reads between an endpoint and a table, whichever it's drawn
// from; calls to an endpoint, a method or a class; a key between two tables), else a plain arrow. Held for every pair of the kinds, as a table a person
// can read; then what an offer does, and an API met at its own line.

private let kinds = ["note", "subboard", "frame", "table", "database", "api", "endpoint", "class", "state", "type"]
private let software: Set<String> = ["table", "database", "api", "endpoint", "class", "state", "type"]

@MainActor private func titled(_ record: some ShapeProps, _ title: String) -> AnyShapeRecord {
    var made = ShapeRecord(record)
    made[TitleProperty.self] = title
    return AnyShapeRecord(made)
}

@MainActor private func shape(_ kind: String, _ title: String, at x: CGFloat, _ y: CGFloat = 180) -> AnyShapeRecord {
    switch kind {
    case "note": return titled(StickyNote(frame: CGRect(x: x, y: y, width: 200, height: 200)), title)
    case "subboard": return titled(Subboard(frame: CGRect(x: x, y: y, width: 240, height: 160)), title)
    case "frame": return titled(Frame(frame: CGRect(x: x, y: y, width: 260, height: 200)), title)
    case "table":
        return titled(DatabaseTable(frame: CGRect(x: x, y: y, width: 300, height: 48),
                                    columns: [Column(name: "id", type: "uuid", primaryKey: true), Column(name: "note", type: "text")]), title)
    case "database": return titled(Database(frame: CGRect(x: x, y: y, width: 300, height: 220)), title)
    case "api":
        return titled(API(frame: CGRect(x: x, y: y, width: 340, height: 82), server: APIServer(host: "api.shop.dev/v1"),
                          endpoints: [.endpoint(Endpoint(method: "GET", path: "/orders")), .endpoint(Endpoint(method: "POST", path: "/orders"))]), title)
    case "class":
        return titled(CodeClass(frame: CGRect(x: x, y: y, width: 260, height: 78), methods: [ClassMethod(name: "call", arguments: [MethodArgument("order")]), ClassMethod(name: "call_later")]), title)
    case "state": return titled(MachineState(frame: CGRect(x: x, y: y, width: 100, height: 55), text: "Card charged"), title)
    case "type":
        return titled(TypeCard(frame: CGRect(x: x, y: y, width: 260, height: 78), fields: [TypeField(name: "id"), TypeField(name: "call")]), title)
    default:
        return AnyShapeRecord(ShapeRecord(StandaloneEndpoint(frame: CGRect(x: x, y: y, width: 340, height: 24), endpoint: Endpoint(method: "POST", path: "/refunds", name: title))))
    }
}

@MainActor private extension KeyDragWindow {
    func bounds(_ id: ShapeID) -> CGRect { editor.camera.toView(editor.shapeContext.geometry(of: id)?.bounds ?? .zero) }
    func line(_ id: ShapeID) -> CGRect? { editor.shapeContext.geometry(of: id)?.line.map { editor.camera.toView($0) } }
    func rows(_ id: ShapeID) -> [CGRect] { (editor.shapeContext.geometry(of: id)?.parts.shownFrames ?? []).map { editor.camera.toView($0.rect) } }
    var arrows: [ShapeRecord<Arrow>] { editor.document.shapes.compactMap { $0.typed(as: Arrow.self) } }
    /// The rows of the list a release opened, its rules left out.
    var offered: [String] { editor.menuToPopUp?.menu.items.filter { !$0.isSeparatorItem }.map(\.title) ?? [] }
    func pick(_ title: String) throws {
        let menu = try require(editor.menuToPopUp?.menu)
        editor.menuDidPopUp()
        menu.performActionForItem(at: menu.indexOfItem(withTitle: title))
    }

    /// The pointer over `shown` (so its shape's dots show), then from `dot` to `end` as a hand does, all view points. Answers the row
    /// lit as it's let go.
    @discardableResult
    func drag(showing shown: CGPoint, from dot: CGPoint, to end: CGPoint) -> PartID? {
        move(to: shown)
        move(to: dot)
        press()
        drag(to: end, speed: 2)
        wait(200)
        defer { release() }
        return editor.hintedPart
    }

    /// The window made large enough to have every shape of a test in view.
    func widen(to size: CGSize) {
        window.setContentSize(NSSize(width: size.width, height: size.height))
        canvas.frame = CGRect(origin: .zero, size: size)
        editor.viewportDidResize(to: size)
    }

    /// Where a shape's own dot is, and a point over it that shows it: on its right, at the line of its own where it has one (an
    /// API), but where its rows' dots take that place (a table), below it.
    func ownDot(_ id: ShapeID) -> (shown: CGPoint, dot: CGPoint) {
        let box = bounds(id), kind = editor.document[id]?.kind
        if let line = line(id) { return (CGPoint(x: line.midX, y: line.midY), CGPoint(x: line.maxX + 12, y: line.midY)) }
        if let kind, !editor.registry.partDotChannels(of: kind).isEmpty { return (CGPoint(x: box.midX, y: box.midY), CGPoint(x: box.midX, y: box.maxY + 12)) }
        return (CGPoint(x: box.maxX - 2, y: box.midY), CGPoint(x: box.maxX + 12, y: box.midY))
    }

    func rowDot(_ row: CGRect) -> (shown: CGPoint, dot: CGPoint) { (CGPoint(x: row.midX, y: row.midY), CGPoint(x: row.maxX + 12, y: row.midY)) }

    /// The arrow there is, in words, each end a shape's letter (a row of it `.row`), with what its release offers; and the board put
    /// back as it was.
    func said(since before: CanvasDocument, _ names: [ShapeID: String]) -> String {
        defer {
            editor.menuDidPopUp()
            while editor.document != before, editor.undoHistory.canUndo { editor.undo() }
            editor.selectedShapeIDs = []
        }
        guard let arrow = arrows.first else { return editor.document == before ? "nothing" : "not an arrow" }
        func end(_ end: ArrowTerminal) -> String { end.binding.map { (names[$0.shapeID] ?? "?") + ($0.part == nil ? "" : ".row") } ?? "loose" }
        let offers = offered.filter { $0 != "Plain arrow" }
        return "\(end(arrow.props.start)) -> \(end(arrow.props.end)) \(arrow[ChannelProperty.self]?.rawValue ?? "plain")"
            + (offers.isEmpty ? "" : " or \(offers.joined(separator: ", "))")
    }
}

/// What a pair is joined by: dragged from A's own dot to B's middle, and from A's last row's dot there where that says otherwise,
/// and from A's own dot to the line B has of its own; by ⌘L with both selected, where that says otherwise; and whether ⌘L on A alone
/// lists B as a whole (`B`), by its rows (`B.row`) or both.
@MainActor private func joining(_ from: String, _ to: String) throws -> String {
    let a = shape(from, "A", at: 40), b = shape(to, "B", at: 440)
    let w = KeyDragWindow(shapes: [a, b]), editor = w.editor, before = editor.document, names = [a.id: "A", b.id: "B"]
    let far = w.bounds(b.id), middle = CGPoint(x: far.midX, y: far.midY + 1), own = w.ownDot(a.id)
    func drag(_ from: (shown: CGPoint, dot: CGPoint), to point: CGPoint) -> String {
        w.drag(showing: from.shown, from: from.dot, to: point)
        return w.said(since: before, names)
    }
    let whole = drag(own, to: middle)
    var said = [whole]
    if !editor.registry.partDotChannels(of: a.kind).isEmpty, let row = w.rows(a.id).last {
        let byRow = drag(w.rowDot(row), to: middle)
        if byRow != whole { said.append("row: " + byRow) }
    }
    if let line = w.line(b.id) { said.append("top line: " + drag(own, to: CGPoint(x: line.midX, y: line.midY))) }
    editor.connect([a.id, b.id])
    let byKey = w.said(since: before, names)
    if byKey != whole { said.append("⌘L: " + byKey) }
    let picker = ConnectPicker(editor: editor, source: a.id)
    // Typed as each is called: B, an API's endpoints by their path, and a class's methods.
    var listed: Set<String> = []
    for word in ["B", "orders", "call"] {
        picker?.setQuery(word)
        for index in picker?.rows.indices ?? 0..<0 {
            guard let end = picker?.end(row: index), end.shape == b.id else { continue }
            listed.insert(end.part == nil ? "B" : "B.row")
        }
    }
    said.append("lists \(listed.isEmpty ? "nothing" : listed.sorted().joined(separator: " "))")
    return said.joined(separator: "; ")
}

/// The kinds with rows, which an expanded reference draws.
private let rowKinds = ["table", "api", "endpoint", "class"]

/// A window with some shapes at the left and, at the right, a shape of a kind with rows, or (`expanded`) a reference to one expanded, what
/// it stands for far below.
@MainActor private struct RowsBoard {
    let w: KeyDragWindow
    let others: [ShapeID]
    /// The shape, or the reference to it.
    let target: ShapeID
    /// The rows it shows, top to bottom.
    let parts: [PartID]

    init(_ kind: String, expanded: Bool, beside others: [AnyShapeRecord]) throws {
        let one = shape(kind, "B", at: 900, expanded ? 3000 : 500)
        w = KeyDragWindow(shapes: others + [one])
        self.others = others.map(\.id)
        w.widen(to: CGSize(width: 1300, height: 1200))
        if expanded {
            let reference = AnyShapeRecord(ShapeRecord(Reference(frame: CGRect(x: 900, y: 460, width: 200, height: 40), target: ReferenceTarget(id: one.id, label: "B"))))
            w.editor.transact { $0.insert(reference) }
            w.editor.perform(.expandReference, on: [reference.id])
            w.wait(400)
            target = reference.id
        } else {
            target = one.id
        }
        w.editor.selectedShapeIDs = []
        w.editor.undoHistory.seal()
        parts = try require(w.editor.shapeContext.geometry(of: target)?.parts.shownFrames.map(\.id))
        expectEqual(parts, w.editor.registry.parts(of: one)?.map(\.id), "\(kind): every row is shown")
    }

    /// The middle of a row, where it's shown (view points).
    func middle(_ part: PartID) -> CGPoint {
        let row = w.editor.camera.toView(w.editor.shapeContext.geometry(of: target)?.parts.frame(part)?.rect ?? .zero)
        return CGPoint(x: row.midX, y: row.midY)
    }
}

extension Array {
    /// With one more, where there is one.
    fileprivate func appending(_ element: Element?) -> [Element] { element.map { self + [$0] } ?? self }
}

@MainActor let softwarePairsShippedTests = Suite("Software shapes joined, shipped", [
    test("every pair, either way round, by a drag and by ⌘L") {
        var lines: [String] = []
        for from in kinds {
            for to in kinds where software.contains(from) || software.contains(to) {
                lines.append("\(from) -> \(to): \(try joining(from, to))")
            }
        }
        expectEqual(lines.joined(separator: "\n"), """
        note -> table: A -> B plain; lists B
        note -> database: A -> B plain; lists B
        note -> api: A -> B.row calls; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        note -> endpoint: A -> B.row calls; lists B.row
        note -> class: A -> B.row calls; top line: A -> B calls; ⌘L: A -> B calls; lists B B.row
        note -> state: A -> B plain; lists B
        note -> type: A -> B plain; lists B
        subboard -> table: A -> B plain; lists B
        subboard -> database: A -> B plain; lists B
        subboard -> api: A -> B.row calls; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        subboard -> endpoint: A -> B.row calls; lists B.row
        subboard -> class: A -> B.row calls; top line: A -> B calls; ⌘L: A -> B calls; lists B B.row
        subboard -> state: A -> B plain; lists B
        subboard -> type: A -> B plain; lists B
        frame -> table: A -> B plain; lists B
        frame -> database: A -> B plain; lists B
        frame -> api: A -> B.row calls; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        frame -> endpoint: A -> B.row calls; lists B.row
        frame -> class: A -> B.row calls; top line: A -> B calls; ⌘L: A -> B calls; lists B B.row
        frame -> state: A -> B plain; lists B
        frame -> type: A -> B plain; lists B
        table -> note: A -> B plain; row: A.row -> B plain; lists B
        table -> subboard: A -> B plain; row: A.row -> B plain; lists B
        table -> frame: A -> B plain; row: A.row -> B plain; lists B
        table -> table: A -> B plain or key; row: A.row -> B.row foreign-key; lists B
        table -> database: A -> B plain; row: A.row -> B plain; lists B
        table -> api: A -> B.row plain or writes, reads; row: A.row -> B.row plain or writes, reads; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        table -> endpoint: A -> B.row plain or writes, reads; row: A.row -> B.row plain or writes, reads; lists B.row
        table -> class: A -> B.row plain or writes, reads; row: A.row -> B.row plain or writes, reads; top line: A -> B plain or writes, reads; ⌘L: A -> B plain or writes, reads; lists B B.row
        table -> state: A -> B plain; row: A.row -> B plain; lists B
        table -> type: A -> B plain; row: A.row -> B plain; lists B
        database -> note: A -> B plain; lists B
        database -> subboard: A -> B plain; lists B
        database -> frame: A -> B plain; lists B
        database -> table: A -> B plain; lists B
        database -> database: A -> B plain; lists B
        database -> api: A -> B.row plain; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        database -> endpoint: A -> B.row plain; lists B.row
        database -> class: A -> B.row plain; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        database -> state: A -> B plain; lists B
        database -> type: A -> B plain; lists B
        api -> note: A -> B plain; row: A.row -> B plain; lists B
        api -> subboard: A -> B plain; row: A.row -> B plain; lists B
        api -> frame: A -> B plain; row: A.row -> B plain; lists B
        api -> table: A -> B plain; row: A.row -> B plain or writes, reads; lists B
        api -> database: A -> B plain; row: A.row -> B plain; lists B
        api -> api: A -> B.row plain; row: A.row -> B.row calls; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        api -> endpoint: A -> B.row plain; row: A.row -> B.row calls; lists B.row
        api -> class: A -> B.row plain; row: A.row -> B.row calls; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        api -> state: A -> B plain; row: A.row -> B plain; lists B
        api -> type: A -> B plain; row: A.row -> B plain; lists B
        endpoint -> note: A.row -> B plain; lists B
        endpoint -> subboard: A.row -> B plain; lists B
        endpoint -> frame: A.row -> B plain; lists B
        endpoint -> table: A.row -> B plain or writes, reads; lists B
        endpoint -> database: A.row -> B plain; lists B
        endpoint -> api: A.row -> B.row calls; top line: A.row -> B plain; ⌘L: A.row -> B plain; lists B B.row
        endpoint -> endpoint: A.row -> B.row calls; lists B.row
        endpoint -> class: A.row -> B.row calls; top line: A.row -> B calls; ⌘L: A.row -> B calls; lists B B.row
        endpoint -> state: A.row -> B plain; lists B
        endpoint -> type: A.row -> B plain; lists B
        class -> note: A -> B plain; row: A.row -> B plain; lists B
        class -> subboard: A -> B plain; row: A.row -> B plain; lists B
        class -> frame: A -> B plain; row: A.row -> B plain; lists B
        class -> table: A -> B plain or writes, reads; row: A.row -> B plain or writes, reads; lists B
        class -> database: A -> B plain; row: A.row -> B plain; lists B
        class -> api: A -> B.row calls; row: A.row -> B.row calls; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        class -> endpoint: A -> B.row calls; row: A.row -> B.row calls; lists B.row
        class -> class: A -> B.row calls; row: A.row -> B.row calls; top line: A -> B calls; ⌘L: A -> B calls; lists B B.row
        class -> state: A -> B plain; row: A.row -> B plain; lists B
        class -> type: A -> B plain; row: A.row -> B plain; lists B
        state -> note: A -> B plain; lists B
        state -> subboard: A -> B plain; lists B
        state -> frame: A -> B plain; lists B
        state -> table: A -> B plain; lists B
        state -> database: A -> B plain; lists B
        state -> api: A -> B.row plain; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        state -> endpoint: A -> B.row plain; lists B.row
        state -> class: A -> B.row plain; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        state -> state: A -> B plain; lists B
        state -> type: A -> B plain; lists B
        type -> note: A -> B plain; lists B
        type -> subboard: A -> B plain; lists B
        type -> frame: A -> B plain; lists B
        type -> table: A -> B plain; lists B
        type -> database: A -> B plain; lists B
        type -> api: A -> B.row plain; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        type -> endpoint: A -> B.row plain; lists B.row
        type -> class: A -> B.row plain; top line: A -> B plain; ⌘L: A -> B plain; lists B B.row
        type -> state: A -> B plain; lists B
        type -> type: A -> B plain; lists B
        """)
    },
    test("notes, frames and subboards keep their own rules with each other: a note and a frame share no channel, so no drag joins them, and ⌘L refuses") {
        let plain = ["note", "subboard", "frame"]
        var joined: [String] = []
        for from in plain {
            for to in plain {
                let said = try joining(from, to)
                joined.append("\(from) -> \(to): \(said)")
            }
        }
        expectEqual(joined.joined(separator: "\n"), """
        note -> note: A -> B note-link; lists B
        note -> subboard: A -> B note-link; lists B
        note -> frame: nothing; lists nothing
        subboard -> note: A -> B note-link; lists B
        subboard -> subboard: A -> B subboard-link; lists B
        subboard -> frame: A -> B frame-link; lists B
        frame -> note: nothing; lists nothing
        frame -> subboard: A -> B frame-link; lists B
        frame -> frame: A -> B frame-link; lists B
        """)
    },
    test("a table drawn to an endpoint is offered what the endpoint does to it: writes turns the arrow around where it runs, one step; one Undo the plain arrow, two none") {
        let table = shape("table", "orders", at: 40, 60), api = shape("api", "orders API", at: 440, 260)
        let w = KeyDragWindow(shapes: [table, api]), editor = w.editor, start = editor.document
        let post = try require(api.typed(as: API.self)?.props.endpoints.last?.id), row = try require(w.rows(api.id).last)
        let own = w.ownDot(table.id)
        w.drag(showing: own.shown, from: own.dot, to: CGPoint(x: row.midX, y: row.midY))
        let drawn = try require(w.arrows.first)
        expectEqual([drawn.props.start.binding?.address, drawn.props.end.binding?.address], [PartAddress(table.id), PartAddress(api.id, part: post)])
        expectEqual(drawn[ChannelProperty.self], nil, "plain until a pick")
        expectEqual(w.offered, ["writes", "reads", "Plain arrow"])
        let before = try require(editor.arrowGeometry(of: drawn.id))
        try w.pick("writes")
        let turned = try require(w.arrows.first)
        expectEqual(turned.id, drawn.id, "the same arrow")
        expectEqual(turned[ChannelProperty.self], Writes.id)
        expectEqual([turned.props.start.binding?.address, turned.props.end.binding?.address], [PartAddress(api.id, part: post), PartAddress(table.id)])
        expect(turned.props.endArrowhead && !turned.props.startArrowhead, "its head at the table")
        let after = try require(editor.arrowGeometry(of: drawn.id))
        // It leaves the endpoint where it came in, and reaches the table where it left, but for its head's gap.
        expectClose(after.visiblePoint(at: .start), before.visiblePoint(at: .end), within: 12)
        expectClose(after.visiblePoint(at: .end), before.visiblePoint(at: .start), within: 12)
        expectEqual(editor.undoHistory.undoName, "Change Relation")
        editor.undo()
        expectEqual(editor.document[drawn.id]?.typed(as: Arrow.self)?.props, drawn.props, "one Undo: the plain arrow, as it was drawn")
        editor.undo()
        expectEqual(editor.document, start, "two: none")
    },
    test("a column drawn to an endpoint is its table, once a relation is picked; left plain, the arrow stays at the column") {
        let table = shape("table", "orders", at: 40), endpoint = shape("endpoint", "refund", at: 440)
        let w = KeyDragWindow(shapes: [table, endpoint])
        let column = try require(w.rows(table.id).last), far = w.bounds(endpoint.id), dot = w.rowDot(column)
        let note = try require(table.typed(as: DatabaseTable.self)?.props.columns.last?.id)
        w.drag(showing: dot.shown, from: dot.dot, to: CGPoint(x: far.midX, y: far.midY))
        expectEqual(w.arrows.first?.props.start.binding?.part, note)
        expectEqual(w.offered, ["writes", "reads", "Plain arrow"])
        try w.pick("reads")
        expectEqual(w.arrows.first?[ChannelProperty.self], Reads.id)
        expectEqual(w.arrows.first?.props.end.binding?.address, PartAddress(table.id), "the table, whatever its column")
    },
    test("two tables drawn together are offered a key: picked, the key column and its key take the plain arrow's place, one step, and the key is selected") {
        let orders = shape("table", "orders", at: 40, 60), customers = shape("table", "customers", at: 440, 260)
        let w = KeyDragWindow(shapes: [orders, customers]), editor = w.editor, start = editor.document
        let far = w.bounds(customers.id), own = w.ownDot(orders.id)
        w.drag(showing: own.shown, from: own.dot, to: CGPoint(x: far.midX, y: far.midY))
        let drawn = try require(w.arrows.first)
        expectEqual([drawn.props.start.binding?.address, drawn.props.end.binding?.address], [PartAddress(orders.id), PartAddress(customers.id)])
        expectEqual(w.offered, ["key", "Plain arrow"])
        try w.pick("key")
        let key = try require(w.arrows.first)
        expectEqual(w.arrows.count, 1, "in the plain arrow's place")
        expectEqual(key[ChannelProperty.self], ForeignKey.id)
        let columns = try require(editor.document[orders.id]?.typed(as: DatabaseTable.self)?.props.columns)
        expectEqual(columns.map(\.name), ["id", "customer_id", "note"])
        expectEqual(key.props.start.binding?.address, PartAddress(orders.id, part: columns[1].id))
        expectEqual(key.props.end.binding?.address, PartAddress(customers.id, part: try require(customers.typed(as: DatabaseTable.self)?.props.columns.first?.id)))
        expectEqual(editor.selectedShapeIDs, [key.id])
        expectEqual(editor.undoHistory.undoName, "Add Key Column")
        editor.undo()
        expectEqual(w.arrows.map(\.id), [drawn.id], "one Undo: the plain arrow, and no column")
        expectEqual(editor.document[orders.id]?.typed(as: DatabaseTable.self)?.props.columns.map(\.name), ["id", "note"])
        editor.undo()
        expectEqual(editor.document, start)
    },
    test("a table with no primary key has no key to offer: two tables drawn together are joined plainly, and nothing opens") {
        let orders = shape("table", "orders", at: 40, 60)
        let log = titled(DatabaseTable(frame: CGRect(x: 440, y: 260, width: 300, height: 24), columns: [Column(name: "message", type: "text")]), "log")
        let w = KeyDragWindow(shapes: [orders, log]), far = w.bounds(log.id), own = w.ownDot(orders.id)
        w.drag(showing: own.shown, from: own.dot, to: CGPoint(x: far.midX, y: far.midY))
        expectEqual(w.arrows.first?.props.end.binding?.address, PartAddress(log.id))
        expectEqual(w.offered, [])
        // Nor to itself: Itself in ⌘L's list is the loop a drag back onto it draws.
        let host = try require(w.editor.connectPicker)
        host.open(on: log.id)
        let rows = try require(host.picker?.rows)
        expectEqual(rows.last, .itself)
        host.pick(row: rows.count - 1)
        expectEqual(w.arrows.last?.props.start.binding?.address, PartAddress(log.id))
        expectEqual(w.arrows.last?.props.end.binding?.address, PartAddress(log.id))
    },
    test("a key is offered through a pill for the far table, and on what the tables are as it's picked: a pick after the primary key went changes nothing") {
        let orders = shape("table", "orders", at: 40, 60), customers = shape("table", "customers", at: 40, 420)
        let pill = AnyShapeRecord(ShapeRecord(Reference(frame: CGRect(x: 440, y: 180, width: 200, height: 40), target: ReferenceTarget(id: customers.id, label: "customers"))))
        let id = try require(customers.typed(as: DatabaseTable.self)?.props.columns.first?.id)
        for keepsKey in [true, false] {
            let w = KeyDragWindow(shapes: [orders, customers, pill]), editor = w.editor, far = w.bounds(pill.id), own = w.ownDot(orders.id)
            w.drag(showing: own.shown, from: own.dot, to: CGPoint(x: far.midX, y: far.midY))
            expectEqual(w.offered, ["key", "Plain arrow"])
            if !keepsKey { editor.transact("Change") { $0.update(customers.id, as: DatabaseTable.self) { $0.props.columns[0].primaryKey = false } } }
            let before = editor.document
            try w.pick("key")
            guard keepsKey else {
                expectEqual(editor.document, before)
                continue
            }
            expectEqual(w.arrows.count, 1)
            expectEqual(w.arrows.first?[ChannelProperty.self], ForeignKey.id)
            expectEqual(w.arrows.first?.props.end.binding?.address, PartAddress(pill.id, part: id), "at the pill, for the far key")
            expectEqual(editor.document[orders.id]?.typed(as: DatabaseTable.self)?.props.columns.map(\.name), ["id", "customer_id", "note"])
        }
    },
    test("an API as a whole is met at its server's line, never beside an endpoint: an arrow to a shape beside it, or from one, is level there on the side that faces it, wherever the API moves; one to a shape under it leaves below") {
        for (apiX, noteX) in [(40, 440), (440, 40)] as [(CGFloat, CGFloat)] {
            let api = shape("api", "orders API", at: apiX), note = shape("note", "Checkout", at: noteX)
            for outgoing in [true, false] {
                let w = KeyDragWindow(shapes: [api, note]), editor = w.editor
                let arrow = try require(editor.connect(ConnectEnd(outgoing ? api.id : note.id), to: ConnectEnd(outgoing ? note.id : api.id)))
                @MainActor func meets(_ what: String) throws {
                    let geometry = try require(editor.arrowGeometry(of: arrow)), shapes = try require(editor.shapeContext.geometry(of: api.id))
                    let server = try require(shapes.line), at = geometry.visiblePoint(at: outgoing ? .start : .end)
                    let near = noteX < apiX ? server.minX : server.maxX
                    // A head stands a gap out, where the curve has begun to turn.
                    expect(abs(at.y - server.midY) < 6 && abs(at.x - near) < 14, "\(what): level with its server, on the side that faces the note: \(at), \(server)")
                }
                try meets("made")
                editor.transact("Move") { $0.translate([api.id], by: CGPoint(x: 0, y: 60)) }
                try meets("moved")
            }
        }
        let api = shape("api", "orders API", at: 40, 60), note = shape("note", "Checkout", at: 110, 380)
        let w = KeyDragWindow(shapes: [api, note])
        let arrow = try require(w.editor.connect(ConnectEnd(api.id), to: ConnectEnd(note.id)))
        let start = try require(w.editor.arrowGeometry(of: arrow)).visiblePoint(at: .start), box = try require(w.editor.shapeContext.geometry(of: api.id)?.bounds)
        expectClose(start, CGPoint(x: box.midX, y: box.maxY), within: 2)
    },
    test("an arrow to an API as a whole keeps to its server's line whatever else comes in: calls at its endpoints move it to no row, and an expanded pill for the API is met at the server it draws") {
        let api = shape("api", "orders API", at: 440), notes = (0..<3).map { shape("note", "n\($0)", at: 40, CGFloat($0) * 220 - 100) }
        let w = KeyDragWindow(shapes: [api] + notes), editor = w.editor
        let endpoints = try require(api.typed(as: API.self)?.props.endpoints)
        editor.connect(ConnectEnd(notes[0].id), to: ConnectEnd(api.id, part: endpoints[0].id))
        editor.connect(ConnectEnd(notes[1].id), to: ConnectEnd(api.id, part: endpoints[1].id))
        let whole = try require(editor.connect(ConnectEnd(notes[2].id), to: ConnectEnd(api.id)))
        expectEqual(editor.connectionBundle(of: whole)?.entries ?? [:], [:])
        expectEqual(editor.connectionBundle(of: whole)?.landings ?? [:], [:])
        let server = try require(editor.shapeContext.geometry(of: api.id)?.line)
        let end = try require(editor.arrowGeometry(of: whole)).visiblePoint(at: .end)
        expect(end.y > server.minY && end.y < server.maxY, "\(end) \(server)")
        // Expanded, its pill draws the API under its name: the server there is where an arrow to the pill comes in.
        let pill = AnyShapeRecord(ShapeRecord(Reference(frame: CGRect(x: 440, y: 420, width: 260, height: 40), target: ReferenceTarget(id: api.id, label: "orders API"))))
        editor.transact { $0.insert(pill) }
        editor.selectedShapeIDs = [pill.id]
        editor.perform(.expandReference)
        w.wait(400)
        let drawn = try require(editor.shapeContext.geometry(of: pill.id)), line = try require(drawn.line, "the mirror says where its server is")
        expect(drawn.bounds.contains(line.center) && line.minX == drawn.bounds.minX && line.maxX == drawn.bounds.maxX, "\(line) \(drawn.bounds)")
        // Arrows from two rows of one shape too, which a shape met whole would give a place each at the rows it draws.
        let table = shape("table", "orders", at: 40, 700), columns = try require(table.typed(as: DatabaseTable.self)?.props.columns)
        editor.transact { $0.insert(table) }
        for column in columns {
            let arrow = try require(editor.connect(ConnectEnd(table.id, part: column.id), to: ConnectEnd(pill.id)))
            expectEqual(editor.connectionBundle(of: arrow)?.landings ?? [:], [:])
        }
        let toPill = try require(editor.connect(ConnectEnd(notes[2].id), to: ConnectEnd(pill.id)))
        let met = try require(editor.arrowGeometry(of: toPill)).visiblePoint(at: .end)
        expect(met.y > line.minY - 1 && met.y < line.maxY + 1 || abs(met.x - drawn.bounds.midX) < 1, "\(met) \(line)")
    },
    test("a pill for an endpoint, or for a table, is what it stands for: drawn to or by ⌘L, a note calls the endpoint, and a table and an endpoint are offered writes and reads") {
        let api = shape("api", "orders API", at: 40, 420), post = try require(api.typed(as: API.self)?.props.endpoints.last?.id)
        let pill = AnyShapeRecord(ShapeRecord(Reference(frame: CGRect(x: 440, y: 180, width: 260, height: 40), target: ReferenceTarget(id: api.id, label: "POST /orders", row: post))))
        for (from, says, offers) in [("note", "calls", []), ("table", "plain", ["writes", "reads", "Plain arrow"]), ("endpoint", "calls", [])] as [(String, String, [String])] {
            let near = shape(from, "A", at: 40, 160)
            for byKey in [false, true] {
                let w = KeyDragWindow(shapes: [api, pill, near]), editor = w.editor, far = w.bounds(pill.id)
                if byKey {
                    editor.connect([near.id, pill.id])
                } else {
                    let own = w.ownDot(near.id)
                    w.drag(showing: own.shown, from: own.dot, to: CGPoint(x: far.midX, y: far.midY))
                }
                let made = try require(w.arrows.first, "\(from), by \(byKey ? "⌘L" : "a drag")")
                expectEqual(made.props.end.binding?.shapeID, pill.id)
                expectEqual(made[ChannelProperty.self]?.rawValue ?? "plain", says, "\(from), by \(byKey ? "⌘L" : "a drag")")
                expectEqual(w.offered, offers, "\(from), by \(byKey ? "⌘L" : "a drag")")
                guard !offers.isEmpty else { continue }
                try w.pick("writes")
                let turned = try require(w.arrows.first)
                expectEqual([turned.props.start.binding?.shapeID, turned.props.end.binding?.shapeID], [pill.id, near.id], "from the pill")
                expectEqual(turned[ChannelProperty.self], Writes.id)
            }
        }
    },
    test("from a pill for an endpoint: a drag from its dot and ⌘L both write or read a table, offered both, and ⌘L's list opens on it, tables and endpoints first") {
        let api = shape("api", "orders API", at: 40, 420), post = try require(api.typed(as: API.self)?.props.endpoints.last?.id)
        let pill = AnyShapeRecord(ShapeRecord(Reference(frame: CGRect(x: 40, y: 160, width: 260, height: 40), target: ReferenceTarget(id: api.id, label: "POST /orders", row: post))))
        let table = shape("table", "orders", at: 440, 160), note = shape("note", "Checkout", at: 440, 320)
        for byKey in [false, true] {
            let w = KeyDragWindow(shapes: [api, pill, table, note]), editor = w.editor, box = w.bounds(pill.id), far = w.bounds(table.id)
            if byKey {
                editor.connect([pill.id, table.id])
            } else {
                w.drag(showing: CGPoint(x: box.midX, y: box.midY), from: CGPoint(x: box.maxX + 12, y: box.midY), to: CGPoint(x: far.midX, y: far.midY))
            }
            expectEqual(w.arrows.first?.props.start.binding?.shapeID, pill.id, byKey ? "⌘L" : "a drag")
            expectEqual(w.offered, ["writes", "reads", "Plain arrow"], byKey ? "⌘L" : "a drag")
        }
        let w = KeyDragWindow(shapes: [api, pill, table, note]), editor = w.editor
        expect(editor.connectPicker?.canOpen(on: pill.id) == true)
        let listed = try require(ConnectPicker(editor: editor, source: pill.id)).list.rows.compactMap { $0.item?.title }
        expectEqual(listed, ["orders API", "orders", "Checkout"], "what it calls, reads and writes, then the note; no Itself")
    },
    test("by name, as an agent draws them: a pair with nothing to mean is plain with nothing written; one written backwards, or with its row left out, is refused and says how to write it, and channel: none draws it") {
        let board = #"""
            api "orders API" endpoints: "GET /orders\nPOST /orders"
            table "orders" right of "orders API" (gap: 140) columns: "id uuid pk\ncustomer_id uuid"
            table "customers" below "orders" (gap: 60) columns: "id uuid pk"
            database "shop" below "orders API" (gap: 80) size: 300x120
            sticky-note "Checkout" below "shop" (gap: 60)
            subboard "storefront" right of "Checkout" (gap: 60)
            """#
        let w = try KeyDragWindow(board), editor = w.editor, start = editor.document
        @MainActor func drawn(_ edge: String) throws -> String {
            defer { while editor.document != start, editor.undoHistory.canUndo { editor.undo() } }
            _ = try drawnInProcess("edge " + edge, on: editor)
            return w.arrows.map { ($0.props.start.binding?.part == nil ? "" : "row ") + "-> " + ($0.props.end.binding?.part == nil ? "" : "row ") + ($0[ChannelProperty.self]?.rawValue ?? "plain") }
                .joined(separator: ", ")
        }
        for (edge, says) in [(#""Checkout" -> "orders API""#, "-> plain"), (#""orders API" -> "Checkout""#, "-> plain"), (#""orders API"."GET /orders" -> "storefront""#, "row -> plain"),
                             (#""shop" -> "orders API"."GET /orders""#, "-> row plain"), (#""orders" -> "Checkout""#, "-> plain"), (#""orders" -> "customers""#, "-> plain"),
                             (#""Checkout" -> "orders API"."GET /orders""#, "-> row calls"), (#""orders API"."POST /orders" -> "orders""#, "row -> writes")] {
            expectEqual(try drawn(edge), says, edge)
        }
        for (edge, hint) in [(#""orders" -> "orders API"."GET /orders""#,
                              #"writes and reads go from "orders API"."GET /orders" to "orders": write the edge that way, or channel: none draws a plain arrow between them anyway"#),
                             (#""orders".customer_id -> "customers""#, "channel: none draws a plain arrow between them anyway"),
                             (#""orders API"."GET /orders" -> "orders API""#, "channel: none draws a plain arrow between them anyway")] {
            let error = try refusedInProcess("edge " + edge, on: editor)
            expectEqual(error.reason, "no_channel", edge)
            expectEqual(error.hint, hint, edge)
        }
        expectEqual(try drawn(#""orders" -> "orders API"."GET /orders" channel: none"#), "-> row plain")
    },
    test("⌘L lists what a connection could mean something to first, then everything else, nearest first; an endpoint on its own is opened on as its row") {
        let shapes = [shape("note", "near note", at: 420, 180), shape("database", "status", at: 420, 400), shape("table", "orders", at: 1400, 180), shape("api", "orders API", at: 40, 180)]
        let w = KeyDragWindow(shapes: shapes), editor = w.editor
        @MainActor func titles(_ end: ConnectEnd) throws -> [String] {
            try require(ConnectPicker(editor: editor, source: end)).list.rows.compactMap { $0.item?.title }
        }
        let get = try require(shapes[3].typed(as: API.self)?.props.endpoints.first?.id)
        expectEqual(try titles(ConnectEnd(shapes[3].id, part: get)), ["orders", "near note", "status", "New class", "New table", "New API"],
                    "from an endpoint: the table, though it's farthest; then what it could go on to that isn't there")
        expectEqual(try titles(ConnectEnd(shapes[3].id)), ["orders", "near note", "status", "New class", "New table", "New API", "Itself"], "from the API")
        expectEqual(try titles(ConnectEnd(shapes[2].id)).first, "orders API", "from the table: the API, whose endpoints write and read it")
        expectEqual(try titles(ConnectEnd(shapes[0].id)).first, "orders API", "from a note: the API, whose endpoints it calls")
        let alone = shape("endpoint", "refund", at: 40, 500)
        editor.transact("Add") { $0.insert(alone) }
        let row = try require(alone.typed(as: StandaloneEndpoint.self)?.props.endpoint.id)
        expectEqual(ConnectPicker(editor: editor, source: alone.id)?.sourceEnd, ConnectEnd(alone.id, part: row))
        expect(editor.connectPicker?.canOpen(on: alone.id) == true)
    },
    test("an expanded reference takes on a row it draws what the row itself takes: every kind, dragged from its own dot and from a row, ends at the same row, on the same channel, offered the same") {
        var through: [String] = []
        for to in rowKinds {
            var said: [[String]] = []
            for expanded in [false, true] {
                let board = try RowsBoard(to, expanded: expanded, beside: kinds.enumerated().map { index, kind in
                    shape(kind, "A", at: index % 2 == 0 ? 40 : 460, 60 + CGFloat(index / 2) * 270)
                })
                let w = board.w, before = w.editor.document, aimed = try require(board.parts.last)
                said.append(zip(kinds, board.others).flatMap { kind, id in
                    [("", w.ownDot(id))].appending(w.rows(id).last.map { (".row", w.rowDot($0)) }).map { from, dot in
                        let lit = w.drag(showing: dot.shown, from: dot.dot, to: board.middle(aimed)), bound = w.arrows.first?.props.end.binding?.part
                        expectEqual(lit, bound, "\(kind)\(from) -> \(to): the row lit is the row bound")
                        expect(bound == nil || bound == aimed, "\(kind)\(from) -> \(to): the row aimed at")
                        return "\(kind)\(from) -> \(to): " + w.said(since: before, [id: "A", board.target: "B"])
                    }
                })
            }
            expectEqual(said[1].joined(separator: "\n"), said[0].joined(separator: "\n"))
            through += said[1]
        }
        // Some of them written out, so that the two agreeing says what it should.
        for line in ["note -> api: A -> B.row calls", "class.row -> api: A.row -> B.row calls", "endpoint.row -> endpoint: A.row -> B.row calls",
                     "table.row -> table: A.row -> B.row foreign-key", "database -> class: A -> B.row plain",
                     "table -> class: A -> B.row plain or writes, reads", "api.row -> table: A.row -> B plain or writes, reads"] {
            expect(through.contains(line), "\(line), of:\n\(through.joined(separator: "\n"))")
        }
    },
    test("one row of an expanded reference is joined to another there as in the shape itself; let go on its name, or on the line its shape has of its own, it's the shape as a whole, but an endpoint is its row") {
        for (to, rowToRow, named) in [("table", "B.row -> B.row foreign-key", "A.row -> B plain or key"), ("api", "B.row -> B.row calls", "A.row -> B plain"),
                                      ("class", "B.row -> B.row calls", "A.row -> B calls"), ("endpoint", nil, "A.row -> B.row calls")] as [(String, String?, String)] {
            let board = try RowsBoard(to, expanded: true, beside: [shape(to == "table" ? "table" : "class", "A", at: 40)]), w = board.w, before = w.editor.document
            let names = [board.others[0]: "A", board.target: "B"], rows = w.rows(board.target)
            if let rowToRow {
                let dot = w.rowDot(rows[0])
                w.drag(showing: dot.shown, from: dot.dot, to: CGPoint(x: rows[1].midX, y: rows[1].midY))
                expectEqual(w.said(since: before, names), rowToRow, to)
            }
            let from = w.rowDot(try require(w.rows(board.others[0]).last))
            let name = w.editor.camera.toView(try require(w.editor.document[board.target]?.box))
            w.drag(showing: from.shown, from: from.dot, to: CGPoint(x: name.midX, y: name.midY))
            expectEqual(w.said(since: before, names), named, "\(to), on its name")
            guard let line = w.line(board.target) else { continue }
            w.drag(showing: from.shown, from: from.dot, to: CGPoint(x: line.midX, y: line.midY))
            expectEqual(w.said(since: before, names), named, "\(to), on its own line")
        }
    },
    test("a row isn't joined to itself through an expanded reference to its own shape, either way round: nothing is lit and nothing made; another row there is joined") {
        for kind in ["table", "api", "class"] {
            let one = shape(kind, "B", at: 100, 500), w = KeyDragWindow(shapes: [one])
            w.widen(to: CGSize(width: 1300, height: 1200))
            let reference = AnyShapeRecord(ShapeRecord(Reference(frame: CGRect(x: 800, y: 460, width: 200, height: 40), target: ReferenceTarget(id: one.id, label: "B"))))
            w.editor.transact { $0.insert(reference) }
            w.editor.perform(.expandReference, on: [reference.id])
            w.wait(400)
            w.editor.selectedShapeIDs = []
            w.editor.undoHistory.seal()
            let before = w.editor.document, channel = kind == "table" ? "foreign-key" : "calls", names = [one.id: "B", reference.id: "R"]
            for (from, to) in [(one.id, reference.id), (reference.id, one.id)] {
                let dot = w.rowDot(w.rows(from)[0]), rows = w.rows(to)
                expectEqual(w.drag(showing: dot.shown, from: dot.dot, to: CGPoint(x: rows[0].midX, y: rows[0].midY)), nil, "\(kind): nothing lit")
                expectEqual(w.arrows.count, 0, "\(kind): nothing made")
                while w.editor.document != before, w.editor.undoHistory.canUndo { w.editor.undo() }
                w.drag(showing: dot.shown, from: dot.dot, to: CGPoint(x: rows[1].midX, y: rows[1].midY))
                expectEqual(w.said(since: before, names), "\(names[from]!).row -> \(names[to]!).row \(channel)")
            }
        }
    },
    test("an arrow drawn already is moved onto a row of an expanded reference as onto the row itself, dragged there or by the keys (⌥⌘→, then ↑ ↓ from row to row); one its rows don't take is let go of, as there") {
        for to in rowKinds {
            var said: [[String]] = []
            for expanded in [false, true] {
                let near = [shape("note", "N", at: 40, 40), shape("class", "C", at: 40, 320), shape("table", "T", at: 40, 480), shape("class", "D", at: 420, 320), shape("table", "U", at: 420, 480)]
                let board = try RowsBoard(to, expanded: expanded, beside: near), w = board.w, editor = w.editor
                @MainActor func row(_ index: Int) throws -> ConnectEnd { ConnectEnd(near[index].id, part: try require(editor.shapeContext.geometry(of: near[index].id)?.parts.frames.last?.id)) }
                let drawn = try [("a note's call", editor.connect(ConnectEnd(near[0].id), to: row(3))), ("a method's call", editor.connect(row(1), to: row(3))),
                                 ("a key", editor.connect(row(2), to: row(4))), ("a plain arrow", editor.connect(ConnectEnd(near[0].id), to: ConnectEnd(near[4].id)))]
                editor.menuDidPopUp()
                editor.undoHistory.seal()
                let before = editor.document
                var lines: [String] = []
                for (name, made) in drawn {
                    let arrow = try require(made, name)
                    /// Where its end is: a row of the target by its place, the target, another shape, or nowhere.
                    @MainActor func end() -> String {
                        guard let binding = editor.document[arrow]?.typed(as: Arrow.self)?.props.end.binding else { return "loose" }
                        guard binding.shapeID == board.target else { return "elsewhere" }
                        return binding.part.map { part in board.parts.firstIndex(of: part).map { "row \($0)" } ?? "no row of it" } ?? "whole"
                    }
                    @MainActor func restore() {
                        while editor.document != before, editor.undoHistory.canUndo { editor.undo() }
                        editor.selection = arrow
                    }
                    editor.selection = arrow
                    w.move(to: editor.camera.toView(try require(editor.arrowGeometry(of: arrow)).endHandle))
                    w.press()
                    w.drag(to: board.middle(try require(board.parts.last)), speed: 2)
                    w.wait(200)
                    w.release()
                    lines.append("\(name) dragged: \(end())")
                    restore()
                    w.window.makeFirstResponder(w.canvas)
                    w.window.press(.optionTab)
                    while let part = editor.focusedPart?.title, part != "End" { w.window.press(.optionTab) }
                    var walked: [String] = []
                    for chord in [Chord(Key.right, [.option, .command]), .down, .down, .up, .up, .up] {
                        w.window.press(chord)
                        walked.append(end())
                    }
                    lines.append("\(name) by the keys: \(walked.joined(separator: ", "))")
                    restore()
                    editor.selectedShapeIDs = []
                }
                said.append(lines)
            }
            expectEqual(said[1].joined(separator: "\n"), said[0].joined(separator: "\n"), to)
            expect(said[1].contains { $0.hasSuffix("dragged: row \(to == "endpoint" ? 0 : 1)") }, "\(to) takes one: \(said[1])")
        }
    },
])
