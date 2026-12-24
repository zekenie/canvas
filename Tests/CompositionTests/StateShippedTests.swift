import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import Connections
import Engineering
import Frames
import Geometry
import Queries
import Selection
import SlashCommands
import StickyNotes
import TestKit
import TextEditing
import Titles
import Topology

// States, shipped: a machine named by the keys, each state before it's there, one step each, the arrows real ones; the same name in two
// frames; a table's status drawn as states in a frame, one step; and what agents draw and ask of them.

@MainActor private func states(_ editor: CanvasEditor) -> [ShapeRecord<MachineState>] { editor.document.shapes.compactMap { $0.typed(as: MachineState.self) } }

@MainActor private func named(_ editor: CanvasEditor, _ title: String) throws -> ShapeID {
    try require(states(editor).last { $0[TitleProperty.self] == title }, title).id
}

/// Each arrow as `from -> to`, by the names now.
@MainActor private func moves(_ editor: CanvasEditor) -> [String] {
    editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }.map { arrow in
        [arrow.props.start.binding, arrow.props.end.binding].map { end in
            end.flatMap { editor.document[$0.shapeID] }.flatMap { editor.registry.title(of: $0) } ?? "?"
        }.joined(separator: " -> ")
    }.sorted()
}

@MainActor private func offered(_ editor: CanvasEditor) -> [String] {
    (editor.connectPicker?.picker?.list.rows ?? []).compactMap { $0.item?.title }
}

@MainActor private func said(_ editor: CanvasEditor, _ title: String) throws -> [String] {
    let label = editor.accessibleDescription(of: try named(editor, title))?.label ?? ""
    return (label.components(separatedBy: ", State").last ?? "").components(separatedBy: ", ").filter { !$0.isEmpty }
}

/// The titles of the shapes a query finds.
@MainActor private func asked(_ editor: CanvasEditor, _ query: String) throws -> [String] {
    let queries = try require(editor.queries)
    let result = try awaitResult { try await queries.run(QueryRequest(query, limit: QueryRequest.every, properties: .none)) }
    return result.rows.compactMap { editor.shape(inFile: $0.id).flatMap { editor.registry.title(of: $0) } }.sorted()
}

private let shop = #"""
table "orders" columns: "id uuid pk\nstatus order_status default 'pending'\ntotal_cents int\ncheck (status in ('pending', 'paid', 'shipped', 'void'))"
"""#

@MainActor let stateShippedTests = Suite("States, shipped", [
    test("a machine by the keys: /state pending, then ⌘L and a name ↩ for each next one, joined by an arrow, one step each, the last the end") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        let walk = w.walk()
        walk.press(Chord("/"))
        w.type("state pending", with: walk)
        walk.press(.return)
        walk.press(.escape)
        w.window.settle()
        expectEqual(editor.selectedShapeIDs, [try named(editor, "pending")])
        walk.press(Chord("l", .command))
        expectEqual(offered(editor).filter { $0.hasPrefix("New") }, ["New state", "New class", "New table", "New API"], "another state first")
        w.type("paid", with: walk)
        expectEqual(offered(editor).first, "New state paid")
        walk.press(.return)
        w.window.settle()
        expectEqual(undoTitle(w.window), "Undo New State")
        expectEqual(editor.selectedShapeIDs, [try named(editor, "paid")], "the next is named from here")
        expectEqual(editor.editingShapeID, nil)
        walk.press(Chord("l", .command))
        w.type("order_items", with: walk)
        expectEqual(offered(editor).first, "New state order_items", "whatever it looks like")
        walk.press(.escape)
        walk.press(Chord("l", .command))
        w.type("shipped", with: walk)
        walk.press(.return)
        w.window.settle()
        expectEqual(moves(editor), ["paid -> shipped", "pending -> paid"])
        expectEqual(try ["pending", "paid", "shipped"].map { try said(editor, $0) }, [[], [], ["end"]])
        let boxes = try ["pending", "paid", "shipped"].map { try require(editor.shapeContext.frame(of: try named(editor, $0))) }
        expect(zip(boxes, boxes.dropFirst()).allSatisfy { $0.maxX < $1.minX }, "left to right: \(boxes)")
        // Back to one that's there: the arrow alone, and the end is an end no more.
        walk.press(Chord("l", .command))
        w.type("paid", with: walk)
        expect(!offered(editor).contains("New state paid"), "\(offered(editor))")
        walk.press(.return)
        w.window.settle()
        expectEqual(moves(editor), ["paid -> shipped", "pending -> paid", "shipped -> paid"])
        expectEqual(try said(editor, "shipped"), [])
    },
    test("a name another frame's machine has is new in this one; from anything else no state is offered") {
        let w = try KeyDragWindow(#"""
        frame "Life of an order" size: 700x200
        state "pending" in "Life of an order"
        frame "Life of a refund" below "Life of an order" (gap: wide) size: 700x200
        state "asked" in "Life of a refund"
        state "failed" in "Life of a refund" right of "asked" (gap: wide)
        class "RefundsService" below "Life of a refund" (gap: wide) methods: "create(order)"
        """#), editor = w.editor
        @MainActor func first(_ words: String, from title: String) throws -> [String] {
            let source = try require(editor.document.shapes.first { $0[TitleProperty.self] == title })
            let picker = try require(ConnectPicker(editor: editor, source: ConnectEnd(source.id)))
            picker.setQuery(words)
            return picker.list.rows.compactMap { $0.item?.title }
        }
        expectEqual(try first("failed", from: "pending").first, "New state failed", "the refund's is another machine's")
        expect(try first("failed", from: "pending").contains("failed"), "but it's there to pick")
        expectEqual(try first("failed", from: "asked").first, "failed", "its own")
        expect(try !first("failed", from: "asked").contains("New state failed"))
        // Words with a space before a bracket are a name, not a method and what it takes; a call written out is still a call.
        for name in ["shipped (partial)", "waiting on (them).", "paid in full.now"] { expectEqual(try first(name, from: "pending").first, "New state \(name)") }
        expect(try !first("RefundsService.create(order, amount)", from: "pending").contains { $0.hasPrefix("New state") }, "a call")
        for words in ["", "failed", "archived"] { expect(try !first(words, from: "RefundsService").contains { $0.hasPrefix("New state") }, words) }
    },
    test("Create States on a table's status: a frame called for the column beside the table, a state for each value in it, the default the start, no arrows, one step; then its moves by ⌘L") {
        let w = try KeyDragWindow(shop), editor = w.editor
        let table = try require(editor.document.shapes.first)
        editor.selectedShapeIDs = [table.id]
        expect(editor.canPerform(.createStates))
        editor.perform(.createStates)
        expectEqual(states(editor).map { $0[TitleProperty.self] }, ["pending", "paid", "shipped", "void"])
        let frame = try require(editor.document.shapes.first { $0.kind == Frame.kind })
        expectEqual(frame[TitleProperty.self], "Life of orders.status")
        expect(states(editor).allSatisfy { editor.shapeContext.container(of: $0.id) == frame.id }, "all in it")
        expectEqual(editor.selectedShapeIDs, [frame.id])
        expectEqual(editor.editingShapeID, nil)
        expect(try !require(editor.shapeContext.frame(of: frame.id)).intersects(try require(editor.shapeContext.frame(of: table.id))))
        expectEqual(states(editor).map(\.props.start), [true, false, false, false])
        expect(moves(editor).isEmpty)
        expectEqual(editor.undoHistory.undoName, "Create States")
        editor.undo()
        expectEqual(editor.document.shapes.count, 1, "one step")
        editor.redo()
        expectEqual(states(editor).count, 4)
        // The start's dot is in the frame.
        let first = try require(editor.shapeContext.frame(of: states(editor)[0].id)), around = try require(editor.shapeContext.frame(of: frame.id))
        expect(first.minX - 32 > around.minX, "\(first) in \(around)")
        // Asked again, it's gone to: no second frame, no step, and none of the states warned of for a name two share.
        editor.selectedShapeIDs = [table.id]
        let made = editor.document
        editor.perform(.createStates)
        expectEqual(editor.document, made)
        expectEqual(editor.selectedShapeIDs, [frame.id])
        expectEqual(editor.undoHistory.undoName, "Create States", "the step that made it, and none after")
        // Called something else, it's the person's own, and another is made.
        editor.transact("Rename") { $0.update(frame.id) { $0[TitleProperty.self] = "How an order goes" } }
        editor.selectedShapeIDs = [table.id]
        editor.perform(.createStates)
        expectEqual(editor.document.shapes.filter { $0.kind == Frame.kind }.count, 2)
    },
    test("the next state named in a frame stays in it, the frame grown for it and what's below moved along; a name there is found from every one of them; its own is itself") {
        let w = try KeyDragWindow(shop), editor = w.editor
        let table = try require(editor.document.shapes.first)
        editor.createStates(of: [table.id])
        let frame = try require(editor.document.shapes.first { $0.kind == Frame.kind }).id
        @MainActor func box(_ id: ShapeID) throws -> CGRect { try require(editor.shapeContext.frame(of: id)) }
        let was = try box(frame)
        let below = ShapeID()
        editor.transact("Add Note") { $0.insert(ShapeRecord(id: below, StickyNote(frame: CGRect(x: was.minX + 40, y: was.maxY + 20, width: 200, height: 120)))) }
        @MainActor func go(_ name: String, from title: String) throws -> [String] {
            editor.selectedShapeIDs = [try named(editor, title)]
            editor.perform(.connect)
            w.window.settle()
            w.window.type(name)
            w.window.settle()
            let first = offered(editor)
            w.window.pressReturn()
            w.window.settle()
            return first
        }
        // In the row: `void` is where the next would be, so it's under it, and the frame is taller.
        expectEqual(try go("delivered", from: "shipped").first, "New state delivered")
        let delivered = try named(editor, "delivered"), now = try box(frame)
        expectEqual(editor.shapeContext.container(of: delivered), frame)
        expect(now.insetBy(dx: 16, dy: 16).contains(try box(delivered)), "in it: \(now)")
        expectEqual(now.origin, was.origin)
        expect(now.height > was.height && now.width < was.width + 60, "taller, and no wider than a longer name under it takes: \(was) to \(now)")
        expect(try box(below).minY >= now.maxY + 20, "moved along")
        expect(try !box(delivered).intersects(try box(named(editor, "void"))))
        editor.undo()
        expectEqual(try box(frame), was, "one step")
        expectEqual(editor.document[below]?.box?.minY, was.maxY + 20)
        editor.redo()
        // At the end of the row there's nothing right of it: level, and the frame is wider.
        expectEqual(try go("written_off", from: "void").first, "New state written_off")
        let last = try box(named(editor, "written_off")), wide = try box(frame), end = try box(named(editor, "void"))
        expectEqual(last.midY, end.midY)
        expect(last.minX >= end.maxX + 170 && wide.width > now.width && wide.contains(last), "\(last) in \(wide)")
        // Back to one that's there, and to itself.
        expectEqual(try go("paid", from: "delivered").first, "paid")
        let own = try go("paid", from: "paid")
        expectEqual(own.first, "Itself")
        expect(!own.contains { $0.hasPrefix("New") }, "\(own)")
        expect(moves(editor).contains("paid -> paid"))
    },
    test("a move back past a state goes round it, by ⌘L; and a machine whose states are in no one frame is one all the same") {
        let w = try KeyDragWindow(#"""
        state "pending" start: true
        state "paid" right of "pending" (gap: 170)
        state "shipped" right of "paid" (gap: 170)
        edge "pending" -> "paid"
        edge "paid" -> "shipped"
        """#), editor = w.editor
        editor.selectedShapeIDs = [try named(editor, "shipped")]
        editor.perform(.connect)
        w.window.settle()
        w.window.type("pending")
        w.window.pressReturn()
        w.window.settle()
        let back = try require(editor.document.shapes.last { $0.kind == Arrow.kind })
        let line = try require(editor.arrowGeometry(of: back.id)).bodyPoints(), paid = try require(editor.shapeContext.frame(of: try named(editor, "paid")))
        expect(line.map(\.y).max()! > paid.maxY && !zip(line, line.dropFirst()).contains { segment(from: $0, to: $1, crosses: paid.insetBy(dx: -4, dy: -4)) }, "\(line)")
        // The state it comes from put in a frame of its own: `paid` is still the one it means.
        let shipped = try named(editor, "shipped")
        editor.place(ShapeRecord(Frame(frame: .zero)), around: [shipped], padding: 40)
        let picker = try require(ConnectPicker(editor: editor, source: ConnectEnd(shipped)))
        picker.setQuery("paid")
        expectEqual(picker.list.rows.compactMap { $0.item?.title }.first, "paid")
    },
    test("Create States on a table with no name goes to its own column's states, never another's called the same") {
        let w = try KeyDragWindow(shop), editor = w.editor
        let first = try require(editor.document.shapes.first), other = ShapeID()
        editor.transact("Set Up") { transaction in
            transaction.update(first.id) { $0[TitleProperty.self] = nil }
            guard var table = first.typed(as: DatabaseTable.self) else { return }
            table.props.frame.origin.y += 1_500
            table.props.rules = [TableRule(text: "check (status in ('asked', 'sent'))")]
            table[TitleProperty.self] = nil
            transaction.insert(ShapeRecord(id: other, table.props))
        }
        editor.createStates(of: [first.id])
        expectEqual(states(editor).count, 4)
        expectEqual(editor.createStates(of: [other]).count, 2, "its own")
        expectEqual(states(editor).suffix(2).map { $0[TitleProperty.self] }, ["asked", "sent"])
        let made = editor.document
        expectEqual(editor.createStates(of: [first.id]).count, 4)
        expectEqual(editor.createStates(of: [other]).count, 2)
        expectEqual(editor.document, made, "and each gone to after")
    },
    test("a name another note has is that note, before Itself; one that only begins so comes after") {
        let w = try KeyDragWindow(#"""
        sticky-note "Order"
        frame "Archive" right of "Order" (gap: wide) size: 500x400
        sticky-note "Old" in "Archive"
        sticky-note "Order form" below "Archive" (gap: wide)
        """#), editor = w.editor
        let old = try require(editor.document.shapes.first { $0[TitleProperty.self] == "Old" }).id
        editor.transact("Rename") { $0.update(old) { $0[TitleProperty.self] = "Order" } }
        let source = try require(editor.document.shapes.first { $0[TitleProperty.self] == "Order" && editor.shapeContext.container(of: $0.id) == nil })
        let picker = try require(ConnectPicker(editor: editor, source: ConnectEnd(source.id)))
        picker.setQuery("order")
        expectEqual(picker.list.rows.compactMap { $0.item?.title }, ["Order", "Itself", "Order form"])
    },
    test("canvas draw's states: words, a start and a mark; its size its words' whatever it is given; a statement sets what it names; canvas query's words for where one starts, goes and ends") {
        let w = try KeyDragWindow(#"""
        frame "Life of an order" size: 1100x280
        state "pending" in "Life of an order" start: true text: "No money yet"
        state "paid" in "Life of an order" right of "pending" (gap: wide) text: "Card charged"
        state "shipped" in "Life of an order" right of "paid" (gap: wide)
        state "void" in "Life of an order" below "paid" diff: added
        edge "pending" -> "paid" text: "card clears"
        edge "paid" -> "shipped"
        edge "paid" -> "void" diff: added
        """#), editor = w.editor
        expectEqual(states(editor).map(\.props.text), ["No money yet", "Card charged", "", ""])
        expectEqual(states(editor).map(\.props.start), [true, false, false, false])
        expectEqual(try asked(editor, "state"), ["paid", "pending", "shipped", "void"])
        expectEqual(try asked(editor, "state[start=true]"), ["pending"])
        expectEqual(try asked(editor, #"state:edge-from("paid")"#), ["shipped", "void"], "what comes after")
        expectEqual(try asked(editor, "state:edge-from(state):not(:edge-to(state))"), ["shipped", "void"], "where it ends")
        expectEqual(try asked(editor, #"state[diff="added"]"#), ["void"])
        _ = try drawnInProcess(#"state "pending" start: false"#, on: editor)
        expectEqual(states(editor)[0].props.start, false)
        expectEqual(states(editor)[0].props.text, "No money yet", "what it doesn't name stays")
        _ = try drawnInProcess(#"state "lost" below board size: 300x200"#, on: editor)
        expect(try require(editor.shapeContext.frame(of: try named(editor, "lost"))).width < 100, "as big as its words, whatever size it's given")
        editor.selectedShapeIDs = []
        editor.perform(.discardChanges)
        expectEqual(try asked(editor, "state"), ["lost", "paid", "pending", "shipped"], "a marked state goes with its arrow")
        expectEqual(moves(editor), ["paid -> shipped", "pending -> paid"])
    },
])
